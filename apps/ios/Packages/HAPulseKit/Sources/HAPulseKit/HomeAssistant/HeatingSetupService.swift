import Foundation

/// Setting up a room's heating plan with one button (port of `ha/heatingSetup.ts`; the rules: `HeatingSetup`), for
/// admins only. Helpers, schedule, labels, categories and the entity registry go over the WebSocket, the automation
/// over REST. Every step looks first whether its entry exists, so a setup that stopped halfway finishes on the next
/// press without doubles; the room keeps its button until its automation has label and area.
///
/// Saving an automation makes Home Assistant reload its automations, and every room's automation sets its plan value
/// again; the window says so.
extension HomeSession {
    /// Rooms with a thermostat but no heating plan, the skipped ones included, by name. Empty for users without admin
    /// rights and until Home Assistant has told which thermostats a plan controls.
    public var heatingSetupRooms: [HeatingSetup.Room] {
        guard isAdmin, !heatingCandidates.isEmpty else { return [] }
        // the plans are known at once, the coverage a moment later
        return HeatingSetup.rooms(heatingCandidates) { entities[$0] }.filter { heatingPlans[$0.areaId] == nil }
    }

    /// The hints "Heizplan fehlt": without the rooms that need none.
    public var heatingMissing: [Hints.MissingPlan] {
        heatingSetupRooms.filter { !$0.skipped }.map { Hints.MissingPlan(areaId: $0.areaId, name: $0.name, thermostats: $0.thermostats) }
    }

    /// The thermostats an automation from the blueprint uses: one `search/related` for the blueprint, one per
    /// automation.
    private func coveredThermostats(_ r: Registries) async throws -> Set<String> {
        func related(_ type: String, _ id: String) async throws -> JSONValue {
            try await client.command(["type": "search/related", "item_type": .string(type), "item_id": .string(id)])
        }
        let automations = HeatingSetup.related(try await related("automation_blueprint", HeatingSetup.blueprint), "automation")
        var answers: [JSONValue?] = []
        for id in automations { answers.append(try await related("automation", id)) }
        return HeatingSetup.covered(automations, answers, r)
    }

    /// Asks anew which thermostats have no plan, after every fetch of the registries. While it runs the last answer
    /// stays (else the card would blink); when Home Assistant does not answer, no room counts as missing a plan.
    func loadHeatingCandidates() {
        coverageTask?.cancel()
        guard isAdmin, let r = registries else { return }
        coverageTask = Task { [weak self] in
            guard let self else { return }
            var next: [HeatingSetup.Candidate] = []
            do {
                next = HeatingSetup.candidates(r, plans: self.heatingPlans, covered: try await self.coveredThermostats(r))
            } catch {
                guard !Task.isCancelled else { return }
                self.log.error("heating setup: which thermostats have a plan is unknown: \(error)")
            }
            guard !Task.isCancelled else { return }
            if self.heatingCandidates != next { self.heatingCandidates = next }
        }
    }

    // MARK: before the button

    /// What keeps the window from offering the button; empty = ready. Reads only.
    public func checkHeatingSetup(_ areaId: String) async -> [HeatingSetup.Problem] {
        guard loaded, case .connected = status else { return [.offline] }
        guard isAdmin else { return [.denied] }
        var problems: [HeatingSetup.Problem] = []
        if entities[HeatingPlans.saveAutomation] == nil { problems.append(.saver) }
        do {
            let list = try await client.command(["type": "blueprint/list", "domain": "automation"])
            if list[HeatingSetup.blueprint] == nil || list[HeatingSetup.blueprint]?["error"] != nil { problems.append(.blueprint) }
        } catch {
            problems.append(Self.unauthorized(error) ? .denied : .offline)
        }
        if case .failure(let f) = await probeAutomation(areaId), let p = f.problem, !problems.contains(p) { problems.append(p) }
        return problems
    }

    private static func unauthorized(_ error: any Error) -> Bool { (error as? HAError)?.code == "unauthorized" }

    /// A GET on the room's automation: whether REST answers and lets this user in, and whether it is already saved.
    private func probeAutomation(_ areaId: String) async -> Result<Bool, HeatingSetup.Failure> {
        do {
            let status = try await configHTTP.automation(HeatingSetup.automationId(areaId), at: client.baseURL,
                                                         token: await client.accessToken(), body: nil)
            if status == 401 || status == 403 { return .failure(.init(step: .prepare, problem: .denied)) }
            if (200..<300).contains(status) { return .success(true) }
            if status == 404 { return .success(false) } // Home Assistant's answer for an id it does not have
            log.error("heating setup: REST answered \(status)") // a proxy, a redirect, an error: nothing is known
            return .failure(.init(step: .prepare, problem: .offline))
        } catch {
            log.error("heating setup: no answer over REST: \(error)")
            return .failure(.init(step: .prepare, problem: .offline))
        }
    }

    // MARK: the setup

    /// Creates what the room's plan needs and reads the registries again, so the room shows its plan. `onStep` tells
    /// the step that starts. Pressing again after a failure continues there.
    ///
    /// Runs in a task of its own: leaving the window does not stop it halfway.
    public func setUpHeating(_ request: HeatingSetup.Request, onStep: @escaping @MainActor (HeatingSetup.Step) -> Void = { _ in }) async throws(HeatingSetup.Failure) {
        // one at a time: two would look for free ids at the same moment
        guard !settingUpHeating else { throw .init(step: .prepare, problem: nil) }
        guard request.isValid else { throw .init(step: .prepare, problem: nil) }
        guard isAdmin else { throw .init(step: .prepare, problem: .denied) }
        settingUpHeating = true
        defer { settingUpHeating = false }
        let run = Task { () -> Result<Void, HeatingSetup.Failure> in
            do throws(HeatingSetup.Failure) {
                try await self.runHeatingSetup(request, onStep)
                return .success(())
            } catch { return .failure(error) }
        }
        try await working { await run.value }.get()
    }

    private struct Prepared {
        var label: String
        var automationCategory: String
        var helperCategory: String
        var ids: HeatingSetup.IDs
        var automationExists: Bool
        var numbers: [String: JSONObject]
        var schedules: [String: JSONObject]
    }

    private func runHeatingSetup(_ r: HeatingSetup.Request, _ onStep: @MainActor (HeatingSetup.Step) -> Void) async throws(HeatingSetup.Failure) {
        func step<T>(_ s: HeatingSetup.Step, _ run: () async throws -> T) async throws(HeatingSetup.Failure) -> T {
            onStep(s)
            do { return try await run() } catch let f as HeatingSetup.Failure { throw f } catch {
                log.error("heating setup: \(s.rawValue) failed: \(error)")
                throw .init(step: s, problem: Self.unauthorized(error) ? .denied : HAError.refused(error) ? nil : .offline)
            }
        }
        let ready = try await step(.prepare) { try await self.prepareHeating(r) }
        guard let prep = ready else {
            // this device set the room up and only the end is missing
            try await step(.finish) { try await self.finishHeating(r) }
            return
        }
        let helpers = try await step(.helpers) {
            (comfort: try await self.heatingHelper(r, prep, id: prep.ids.comfort, name: "Heizplan \(r.roomName) Komfort", suffix: "_komfort",
                                                   icon: "mdi:sun-thermometer", value: r.temps.comfort),
             eco: try await self.heatingHelper(r, prep, id: prep.ids.eco, name: "Heizplan \(r.roomName) Eco", suffix: "_eco",
                                               icon: "mdi:leaf", value: r.temps.eco))
        }
        let schedule = try await step(.schedule) { try await self.heatingSchedule(r, prep) }
        try await step(.automation) {
            let id = HeatingSetup.automationId(r.areaId)
            let status = try await self.configHTTP.automation(id, at: self.client.baseURL, token: await self.client.accessToken(),
                                                              body: HeatingSetup.automation(r, schedule: schedule, comfort: helpers.comfort, eco: helpers.eco))
            if status == 401 || status == 403 { throw HeatingSetup.Failure(step: .automation, problem: .denied) }
            guard (200..<300).contains(status) else { throw HAError("http_\(status)", "The automation was not saved (HTTP \(status))") }
            let entry = try await self.registryEntry("automation", id)
            self.heatingUnfinished[r.areaId] = entry.entityId // before: the answer to the placing may get lost
            try await self.place(entry, r.areaId, prep.label, scope: "automation", prep.automationCategory)
        }
        try await step(.finish) { try await self.finishHeating(r) }
    }

    private func finishHeating(_ r: HeatingSetup.Request) async throws {
        if let automation = heatingUnfinished[r.areaId] {
            // the room holds its value at once instead of at the next change
            _ = try await client.callService("automation", "trigger", target: ["entity_id": .string(automation)])
        }
        try await label(r.thermostats, HeatingSetup.skipLabel, on: false)
        try await readRegistries()
        heatingUnfinished[r.areaId] = nil
    }

    /// nil = the room has its plan already, made here a moment ago: only the end is missing.
    private func prepareHeating(_ r: HeatingSetup.Request) async throws -> Prepared? {
        let exists = try await probeAutomation(r.areaId).get()
        let entries = try await entityEntries()
        guard let known = registries else { throw HAError.notConnected }
        let fresh = Registries(areas: known.areas, devices: known.devices, entities: entries)
        // Another admin may have given the room or one of the thermostats a plan since the window opened, and changed it
        // in Home Assistant since: saving over it would undo that. A setup that stopped halfway has neither label nor
        // area on its automation yet.
        let plan = HeatingPlans.find(fresh)[r.areaId]
        if let plan, plan.automation == heatingUnfinished[r.areaId] { return nil }
        let covered = try await coveredThermostats(fresh)
        guard plan == nil, covered.isDisjoint(with: r.thermostats) else {
            try? await readRegistries() // the room shows the plan it has
            throw HeatingSetup.Failure(step: .prepare, problem: .taken)
        }
        let numbers = try await storedItems("input_number"), schedules = try await storedItems("schedule")
        guard let ids = HeatingSetup.ids(HeatingSetup.slug(r.roomName), r.areaId, numbers: Self.stored(numbers, "input_number", entries),
                                         schedules: Self.stored(schedules, "schedule", entries))
        else { throw HAError("no_free_id", "No free id for the heating plan") }
        return Prepared(label: try await ensureLabel(Rooms.heatingPlanLabel, HeatingSetup.planLabelName),
                        automationCategory: try await ensureCategory("automation", HeatingSetup.automationCategory),
                        helperCategory: try await ensureCategory("helpers", HeatingSetup.helperCategory),
                        ids: ids, automationExists: exists, numbers: numbers, schedules: schedules)
    }

    /// One temperature helper: created with the id as its name (umlauts as ae/…), then named; its entity id must end
    /// with `suffix`. The start value is set as long as the room's automation is not saved: nothing reads the helper
    /// before, and a new one starts at its minimum.
    private func heatingHelper(_ r: HeatingSetup.Request, _ prep: Prepared, id wanted: String, name: String, suffix: String,
                               icon: String, value: Double) async throws -> String {
        let fields: JSONObject = ["min": .number(r.temps.min), "max": .number(r.temps.max), "step": .number(r.temps.step), "mode": "slider",
                                  "unit_of_measurement": "°C", "icon": .string(icon)]
        var id = wanted
        let existing = prep.numbers[wanted]
        // still named by its id: an earlier setup stopped before naming it
        if existing == nil || existing?["name"]?.string == wanted {
            if existing == nil { id = try await create("input_number", fields.merging(["name": .string(wanted)]) { $1 }).id }
            _ = try await client.command(fields.merging(["type": "input_number/update", "input_number_id": .string(id), "name": .string(name)]) { $1 })
        }
        var entry = try await registryEntry("input_number", id)
        // also the states: a YAML entity has no registry entry but holds its id
        let taken = Set(try await entityEntries().map(\.entityId)).union(entities.entities.keys)
        if let rename = HeatingSetup.suffixed(entry.entityId, suffix, taken: taken) {
            _ = try await client.command(["type": "config/entity_registry/update", "entity_id": .string(entry.entityId), "new_entity_id": .string(rename)])
            entry.entityId = rename
        }
        try await place(entry, r.areaId, prep.label, scope: "helpers", prep.helperCategory)
        if !prep.automationExists {
            _ = try await client.callService("input_number", "set_value", data: ["value": .number(value)], target: ["entity_id": .string(entry.entityId)])
        }
        return entry.entityId
    }

    private func heatingSchedule(_ r: HeatingSetup.Request, _ prep: Prepared) async throws -> String {
        var id = prep.ids.schedule
        let existing = prep.schedules[id]
        if existing == nil || existing?["name"]?.string == id {
            var item = existing ?? [:]
            if existing == nil { (id, item) = try await create("schedule", ["name": .string(id), "icon": "mdi:calendar-clock"]) }
            // an update takes the whole schedule (missing days become empty): its periods go along
            item["id"] = nil
            _ = try await client.command(item.merging(["type": "schedule/update", "schedule_id": .string(id), "icon": "mdi:calendar-clock",
                                                       "name": .string("Zeitplan Heizung \(r.roomName)")]) { $1 })
        }
        let entry = try await registryEntry("schedule", id)
        try await place(entry, r.areaId, prep.label, scope: "helpers", prep.helperCategory)
        return entry.entityId
    }

    // MARK: "Nicht nötig"

    /// The room needs no plan (`skip`), or it does after all: the label "Ohne Heizplan" on its thermostats.
    public func skipHeatingSetup(_ thermostats: [String], _ skip: Bool) async throws {
        guard isAdmin else { throw HAError("unauthorized", "Admins only") }
        try await working {
            let label = skip ? try await ensureLabel(HeatingSetup.skipLabel, HeatingSetup.skipLabelName) : HeatingSetup.skipLabel
            try await self.label(thermostats, label, on: skip)
            try await readRegistries()
        }
    }

    /// Puts `label` on the entities or takes it off; their other labels stay as Home Assistant has them now.
    private func label(_ ids: [String], _ label: String, on: Bool) async throws {
        for e in try await entityEntries() where ids.contains(e.entityId) && e.labels.contains(label) != on {
            let labels = on ? e.labels + [label] : e.labels.filter { $0 != label }
            _ = try await client.command(["type": "config/entity_registry/update", "entity_id": .string(e.entityId),
                                          "labels": .array(labels.map(JSONValue.string))])
        }
    }

    // MARK: Home Assistant's registries and stored helpers

    private func ensureLabel(_ id: String, _ name: String) async throws -> String {
        let list = try await client.command(["type": "config/label_registry/list"])
        if list.array?.contains(where: { $0["label_id"]?.string == id }) == true { return id }
        return try Self.id(try await client.command(["type": "config/label_registry/create", "name": .string(name)]), "label_id")
    }

    private func ensureCategory(_ scope: String, _ name: String) async throws -> String {
        let list = try await client.command(["type": "config/category_registry/list", "scope": .string(scope)])
        if let found = list.array?.first(where: { $0["name"]?.string == name }) { return try Self.id(found, "category_id") }
        return try Self.id(try await client.command(["type": "config/category_registry/create", "scope": .string(scope), "name": .string(name)]), "category_id")
    }

    private static func id(_ answer: JSONValue, _ key: String) throws -> String {
        guard let id = answer[key]?.string else { throw HAError.protocolError }
        return id
    }

    private func storedItems(_ domain: String) async throws -> [String: JSONObject] {
        let list = try await client.command(["type": .string("\(domain)/list")])
        guard let items = list.array else { throw HAError.protocolError }
        return Dictionary(items.compactMap { i in i["id"]?.string.flatMap { id in i.object.map { (id, $0) } } }, uniquingKeysWith: { _, last in last })
    }

    private func create(_ domain: String, _ fields: JSONObject) async throws -> (id: String, item: JSONObject) {
        let item = try await client.command(fields.merging(["type": .string("\(domain)/create")]) { $1 })
        return (try Self.id(item, "id"), item.object ?? [:])
    }

    /// The stored entries of `platform` with their area, and the YAML ones (in the registry, not in the list).
    private static func stored(_ items: [String: JSONObject], _ platform: String, _ entries: [EntityEntry]) -> [HeatingSetup.Stored] {
        let own = entries.filter { $0.platform == platform }
        return items.keys.map { id in HeatingSetup.Stored(id: id, areaId: own.first { $0.uniqueId == id }?.areaId) }
            + own.compactMap { e in e.uniqueId.flatMap { items[$0] == nil ? HeatingSetup.Stored(id: $0, areaId: e.areaId, yaml: true) : nil } }
    }

    private func entityEntries() async throws -> [EntityEntry] {
        let list = try await client.command(["type": "config/entity_registry/list"])
        guard list.array != nil else { throw HAError.protocolError }
        return Registries(areas: .null, devices: .null, entities: list).entities
    }

    /// The registry entry of a stored helper, schedule or automation; waits while Home Assistant is still adding it
    /// (an automation loads after the POST has answered).
    private func registryEntry(_ platform: String, _ uniqueId: String) async throws -> EntityEntry {
        let deadline = ContinuousClock.now + heatingRegistryWait
        while true {
            if let e = try await entityEntries().first(where: { $0.platform == platform && $0.uniqueId == uniqueId }) { return e }
            guard ContinuousClock.now < deadline else { throw HAError("no_entry", "No registry entry for \(platform) \(uniqueId)") }
            try await Task.sleep(for: .milliseconds(400))
        }
    }

    /// Area, label and category of a new entry; the labels it has stay.
    private func place(_ e: EntityEntry, _ areaId: String, _ label: String, scope: String, _ category: String) async throws {
        let labels = e.labels.contains(label) ? e.labels : e.labels + [label]
        _ = try await client.command(["type": "config/entity_registry/update", "entity_id": .string(e.entityId), "area_id": .string(areaId),
                                      "labels": .array(labels.map(JSONValue.string)), "categories": .object([scope: .string(category)])])
    }
}
