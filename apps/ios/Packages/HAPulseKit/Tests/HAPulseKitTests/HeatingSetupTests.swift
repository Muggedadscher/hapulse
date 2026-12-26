import Foundation
import Testing
@testable import HAPulseKit

/// Setting up a room's heating plan: the rules against the web's results, the setup against the demo's Home Assistant.
@MainActor
@Suite(.serialized)
struct HeatingSetupTests {
    // MARK: rules, as the web computes them

    private func entities(_ v: JSONValue?) -> [HAEntity] {
        (v?.array ?? []).map {
            HAEntity(entityId: $0["entity_id"]?.string ?? "", state: $0["state"]?.string ?? "", attributes: $0["attributes"]?.object ?? [:],
                     context: [:], lastChangedMs: 0, lastUpdatedMs: 0)
        }
    }
    private func strings(_ v: JSONValue?) -> [String] { v?.array?.compactMap(\.string) ?? [] }

    @Test func namesAndIds() throws {
        let g = try Golden.load("heatingSetup", as: JSONValue.self)
        for n in g["names"]?.array ?? [] { #expect(HeatingSetup.slug(n["name"]!.string!) == n["slug"]?.string, "\(n)") }
        for a in g["areaIds"]?.array ?? [] { #expect(HeatingSetup.automationId(a["id"]!.string!) == a["automation"]?.string) }
        func stored(_ v: JSONValue?) -> [HeatingSetup.Stored] {
            (v?.array ?? []).map { .init(id: $0["id"]!.string!, areaId: $0["areaId"]?.string, yaml: $0["yaml"]?.bool ?? false) }
        }
        for c in g["ids"]?.array ?? [] {
            let ids = HeatingSetup.ids("kueche", "k1", numbers: stored(c["numbers"]), schedules: stored(c["schedules"]))
            #expect(ids?.comfort == c["result"]?["comfort"]?.string)
            #expect(ids?.eco == c["result"]?["eco"]?.string)
            #expect(ids?.schedule == c["result"]?["schedule"]?.string)
        }
        let taken = Set(strings(g["taken"]))
        for c in g["suffixed"]?.array ?? [] {
            #expect(HeatingSetup.suffixed(c["id"]!.string!, c["suffix"]!.string!, taken: taken) == c["result"]?.string, "\(c)")
        }
    }

    @Test func roomsWithoutAPlan() throws {
        let g = try Golden.load("heatingSetup", as: JSONValue.self)
        let cases = g["rooms"]?.array ?? []
        #expect(cases.count == 150)
        #expect(cases.contains { $0["result"]?.array?.isEmpty == false })
        for c in cases {
            let r = c["registries"]!
            let registries = Registries(areas: r["areas"]!, devices: r["devices"]!, entities: r["entities"]!)
            let covered = HeatingSetup.covered(strings(c["automations"]), c["related"]!.array!, registries)
            #expect(covered.sorted() == strings(c["covered"]))
            let states = Dictionary(uniqueKeysWithValues: entities(c["entities"]).map { ($0.entityId, $0) })
            let found = HeatingSetup.rooms(HeatingSetup.candidates(registries, plans: HeatingPlans.find(registries), covered: covered),
                                           locale: Locale(identifier: "en")) { states[$0] }
            let want = (c["result"]?.array ?? []).map {
                HeatingSetup.Room(areaId: $0["areaId"]!.string!, name: $0["name"]!.string!, thermostats: strings($0["thermostats"]), skipped: $0["skipped"]!.bool!)
            }
            // rooms of the same name: the web keeps the order of the registry, the app sorts them by id
            #expect(found.map(\.name) == want.map(\.name))
            #expect(found.sorted { $0.areaId < $1.areaId } == want.sorted { $0.areaId < $1.areaId })
        }
    }

    @Test func temperaturesContactsAndTheAutomation() throws {
        let g = try Golden.load("heatingSetup", as: JSONValue.self)
        for c in g["temps"]?.array ?? [] {
            let list = entities(c["thermostats"]), t = HeatingSetup.temps(list), w = c["result"]!
            #expect([t.min, t.max, t.step, t.comfort, t.eco] == ["min", "max", "step", "comfort", "eco"].map { w[$0]!.number! }, "\(c)")
            let prior = HeatingSetup.prior(list)
            #expect(prior.map(\.name) == (c["prior"]?.array ?? []).map { $0["name"]!.string! })
            #expect(prior.map(\.temperature) == (c["prior"]?.array ?? []).map { $0["temperature"]?.number })
        }
        let contacts = g["contacts"]!
        let states = Dictionary(uniqueKeysWithValues: entities(contacts["entities"]).map { ($0.entityId, $0) })
        #expect(HeatingSetup.contacts(strings(contacts["ids"])) { states[$0] } == (contacts["result"]?.array ?? []).map {
            .init(id: $0["id"]!.string!, preselected: $0["preselected"]!.bool!)
        })
        for a in g["automations"]?.array ?? [] {
            let r = HeatingSetup.Request(areaId: "k1", roomName: "Küche", thermostats: ["climate.a", "climate.b"], contacts: strings(a["contacts"]),
                                         temps: .init(min: 5, max: 30, step: 0.5, comfort: 20.5, eco: 17), description: "d")
            #expect(HeatingSetup.automation(r, schedule: "schedule.s", comfort: "input_number.k", eco: "input_number.e") == a["result"])
        }
    }

    // MARK: the setup, against the demo's Home Assistant

    static let steps = HeatingSetup.Step.allCases

    /// The demo home with the bedroom called "Küche" (umlaut in the ids).
    private func home() throws -> DemoHA {
        var home = try DemoHome.load()
        var r = home.registries.object!
        r["areas"] = .array(r["areas"]!.array!.map { a in
            var o = a.object!
            if o["area_id"] == "bedroom" { o["name"] = "Küche" }
            return .object(o)
        })
        home.registries = .object(r)
        return DemoHA(home: home)
    }

    private func start(_ ha: DemoHA, admin: Bool = true) async throws -> HomeSession {
        await ha.setAdmin(admin)
        var o = HAClient.Options()
        o.pingInterval = .seconds(3600)
        let s = HomeSession(client: try HAClient(baseURL: URL(string: "https://demo.invalid")!, transport: ha, token: { DemoHA.token }, options: o))
        s.configHTTP = ha
        s.heatingRegistryWait = .milliseconds(900)
        await s.start()
        try await eventuallyMain("loaded") { s.loaded && s.user != nil && s.registries != nil && (!admin || !s.heatingSetupRooms.isEmpty) }
        return s
    }

    private let request = HeatingSetup.Request(areaId: "bedroom", roomName: "Küche", thermostats: ["climate.bedroom"], contacts: ["binary_sensor.fenster"],
                                               temps: .init(min: 5, max: 30, step: 0.5, comfort: 20, eco: 17), description: "Vorher: Aus")

    private func with(comfort: Double) -> HeatingSetup.Request {
        var r = request
        r.temps.comfort = comfort
        return r
    }

    private func entry(_ ha: DemoHA, _ id: String) async -> JSONObject? { await ha.registryNow.entities.first { $0["entity_id"]?.string == id } }

    private func failure(_ s: HomeSession, _ r: HeatingSetup.Request) async -> HeatingSetup.Failure? {
        do { try await s.setUpHeating(r); return nil } catch { return error }
    }

    /// The service calls as `domain.service entity value`.
    private func services(_ ha: DemoHA) async -> [String] {
        await ha.calls.map { c in
            let value = c["service_data"]?["value"]?.number.map { " \($0)" } ?? ""
            return "\(c["domain"]!.string!).\(c["service"]!.string!) \(c["target"]?["entity_id"]?.string ?? "")\(value)"
        }
    }

    private func created(_ ha: DemoHA) async -> [String] { await ha.commands.compactMap { $0["type"]?.string }.filter { $0.hasSuffix("/create") } }

    @Test func createsTheHelpersTheScheduleAndTheAutomation() async throws {
        let ha = try home()
        let s = try await start(ha)
        #expect(s.heatingMissing == [.init(areaId: "bedroom", name: "Küche", thermostats: ["climate.bedroom"])])
        #expect(await s.checkHeatingSetup("bedroom") == [])
        var steps: [HeatingSetup.Step] = []
        try await s.setUpHeating(request) { steps.append($0) }
        #expect(steps == Self.steps)
        #expect(!s.settingUpHeating)

        let r = await ha.registryNow
        #expect(r.items["input_number"]?.map { $0["id"]?.string } == ["heizplan_kueche_komfort", "heizplan_kueche_eco"])
        #expect(r.items["input_number"]?.map { $0["name"]?.string } == ["Heizplan Küche Komfort", "Heizplan Küche Eco"])
        #expect(r.items["input_number"]?.allSatisfy { $0["initial"] == nil && $0["min"] == 5 && $0["max"] == 30 && $0["step"] == 0.5 && $0["mode"] == "slider" } == true)
        #expect(r.items["schedule"]?.map { $0["name"]?.string } == ["Zeitplan Heizung Küche"])
        for id in ["input_number.heizplan_kueche_komfort", "input_number.heizplan_kueche_eco", "schedule.zeitplan_heizung_kueche"] {
            let e = await entry(ha, id)
            #expect(e?["area_id"] == "bedroom" && e?["labels"] == ["heizplan"] && e?["categories"] == .object(["helpers": "helpers_zeitplan"]), "\(id)")
        }
        let automation = await entry(ha, "automation.advanced_heating_kuche")
        #expect(automation?["area_id"] == "bedroom" && automation?["labels"] == ["heizplan"])
        #expect(automation?["categories"] == .object(["automation": "automation_heizung_zeitplan"]))
        #expect(r.automations["heizplan_bedroom"] == HeatingSetup.automation(request, schedule: "schedule.zeitplan_heizung_kueche",
                                                                            comfort: "input_number.heizplan_kueche_komfort", eco: "input_number.heizplan_kueche_eco"))
        #expect(await services(ha) == ["input_number.set_value input_number.heizplan_kueche_komfort 20.0", "input_number.set_value input_number.heizplan_kueche_eco 17.0",
                                       "automation.trigger automation.advanced_heating_kuche"])
        // the room has its plan at once, the offer and the hint are gone
        let plan = try #require(s.heatingPlans["bedroom"])
        #expect(plan.comfort == "input_number.heizplan_kueche_komfort" && plan.eco == "input_number.heizplan_kueche_eco")
        #expect(plan.schedule == "schedule.zeitplan_heizung_kueche" && plan.thermostats == ["climate.bedroom"])
        try await eventuallyMain("no offer") { s.heatingSetupRooms.isEmpty && s.entities["input_number.heizplan_kueche_komfort"]?.state == "20" }
        #expect(s.entities["input_number.heizplan_kueche_komfort"]?.friendlyName == "Heizplan Küche Komfort")
        await s.stop()
    }

    @Test func waitsForTheAutomationToAppear() async throws {
        let ha = try home()
        await ha.editRegistry { $0.automationDelay = 2 }
        let s = try await start(ha)
        s.heatingRegistryWait = .seconds(15) // as in the app: two looks take 0.8 s, more on a busy machine
        try await s.setUpHeating(request)
        #expect(await entry(ha, "automation.advanced_heating_kuche")?["area_id"] == "bedroom")
        await s.stop()
    }

    @Test func anAutomationThatNeverAppearsIsAFailure() async throws {
        let ha = try home()
        await ha.editRegistry { $0.automationDelay = 1000 }
        let s = try await start(ha)
        #expect(await failure(s, request) == .init(step: .automation, problem: nil))
        #expect(s.heatingSetupRooms.map(\.areaId) == ["bedroom"]) // the button stays
        await s.stop()
    }

    /// Stopped before the automation was saved: the next press continues without doubles, with its own values.
    @Test func continuesBeforeTheAutomationWithoutDoubles() async throws {
        let ha = try home()
        let s = try await start(ha)
        await ha.refuse("automation/config")
        #expect(await failure(s, request) == .init(step: .automation, problem: nil))
        #expect(await ha.registryNow.automations.isEmpty)
        #expect(s.heatingSetupRooms.map(\.areaId) == ["bedroom"])
        let before = await services(ha).count
        try await s.setUpHeating(with(comfort: 22))
        let r = await ha.registryNow
        #expect(r.items["input_number"]?.count == 2 && r.items["schedule"]?.count == 1)
        #expect(await created(ha).filter { $0.hasPrefix("input_number") }.count == 2)
        #expect(await Array(services(ha).dropFirst(before)) == [
            "input_number.set_value input_number.heizplan_kueche_komfort 22.0", "input_number.set_value input_number.heizplan_kueche_eco 17.0",
            "automation.trigger automation.advanced_heating_kuche"])
        await s.stop()
    }

    /// Stopped after the automation was saved, before it was placed: the values are left alone then.
    @Test func continuesAfterTheAutomationWithoutTouchingTheValues() async throws {
        let ha = try home()
        let s = try await start(ha)
        // the update of the automation's entry is the fourth: two helpers and the schedule come before it
        await ha.refuseAfter("config/entity_registry/update", 3)
        #expect(await failure(s, request)?.step == .automation)
        #expect(await entry(ha, "automation.advanced_heating_kuche")?["area_id"] == .null)
        await s.refresh()
        try await eventuallyMain("still offered") { s.heatingSetupRooms.map(\.areaId) == ["bedroom"] }
        let before = await services(ha).count
        try await s.setUpHeating(with(comfort: 22))
        #expect(await entry(ha, "automation.advanced_heating_kuche")?["area_id"] == "bedroom")
        #expect(await Array(services(ha).dropFirst(before)) == ["automation.trigger automation.advanced_heating_kuche"])
        #expect(await ha.registryNow.entities.filter { $0["unique_id"] == "heizplan_bedroom" }.count == 1)
        await s.stop()
    }

    /// An entity id somebody else holds: Home Assistant numbers the new one, HAPulse needs its ending.
    @Test func renamesANumberedEntityId() async throws {
        let ha = try home()
        await ha.editRegistry { $0.add("input_number.heizplan_kueche_komfort", platform: "template", unique: "t1") }
        let s = try await start(ha)
        try await s.setUpHeating(request)
        #expect(await entry(ha, "input_number.heizplan_kueche_2_komfort")?["unique_id"] == "heizplan_kueche_komfort")
        #expect(await ha.registryNow.automations["heizplan_bedroom"]?["use_blueprint"]?["input"]?["input_temperature_comfort"] == "input_number.heizplan_kueche_2_komfort")
        #expect(s.heatingPlans["bedroom"]?.comfort == "input_number.heizplan_kueche_2_komfort")
        await s.stop()
    }

    @Test func leavesAYamlHelperAlone() async throws {
        let ha = try home()
        await ha.editRegistry { $0.add("input_number.heizplan_kueche_komfort", platform: "input_number", unique: "heizplan_kueche_komfort") }
        let s = try await start(ha)
        try await s.setUpHeating(request)
        #expect(await ha.registryNow.items["input_number"]?.map { $0["id"]?.string } == ["heizplan_kueche_2_komfort", "heizplan_kueche_2_eco"])
        let yaml = await entry(ha, "input_number.heizplan_kueche_komfort")
        #expect(yaml?["area_id"] == .null && yaml?["labels"] == [])
        await s.stop()
    }

    // MARK: what stops it

    @Test func withoutRestNothingIsCreated() async throws {
        let ha = try home()
        let s = try await start(ha)
        await ha.setRestFailure(HAError("unreachable", "no answer"))
        #expect(await s.checkHeatingSetup("bedroom") == [.offline])
        #expect(await failure(s, request) == .init(step: .prepare, problem: .offline))
        #expect(await created(ha).isEmpty)
        await s.stop()
    }

    @Test func namesWhatIsMissing() async throws {
        var home = try DemoHome.load()
        home.entities[HeatingPlans.saveAutomation] = nil
        let ha = DemoHA(home: home)
        await ha.editRegistry { $0.blueprints = [] }
        let s = try await start(ha)
        #expect(await s.checkHeatingSetup("bedroom") == [.saver, .blueprint])
        await s.stop()
        try await eventuallyMain("offline") { s.status == .idle }
        #expect(await s.checkHeatingSetup("bedroom") == [.offline])
    }

    @Test func onlyAdmins() async throws {
        let ha = try home()
        let s = try await start(ha, admin: false)
        #expect(s.heatingSetupRooms.isEmpty && s.heatingMissing.isEmpty)
        #expect(await s.checkHeatingSetup("bedroom") == [.denied])
        #expect(await failure(s, request) == .init(step: .prepare, problem: .denied))
        await #expect(throws: HAError.self) { try await s.skipHeatingSetup(["climate.bedroom"], true) }
        #expect(await !ha.commands.contains { !($0["type"]?.string ?? "").hasSuffix("/list") })
        await s.stop()
    }

    /// Home Assistant took the admin rights away since the app connected.
    @Test func aRefusedSaveNamesTheRights() async throws {
        let ha = try home()
        let s = try await start(ha)
        await ha.setAdmin(false)
        #expect(await s.checkHeatingSetup("bedroom") == [.denied])
        #expect(await failure(s, request) == .init(step: .prepare, problem: .denied))
        await s.stop()
    }

    /// Another automation took the thermostat while the window was open.
    @Test func aThermostatTakenMeanwhileIsLeftAlone() async throws {
        let ha = try home()
        let s = try await start(ha)
        _ = try await ha.automation("1700", at: URL(string: "https://demo.invalid")!, token: DemoHA.token,
                                    body: HeatingSetup.automation(request, schedule: "schedule.x", comfort: "input_number.x", eco: "input_number.y"))
        #expect(await failure(s, request) == .init(step: .prepare, problem: .taken))
        #expect(await created(ha).isEmpty)
        await s.stop()
    }

    @Test func refusesUnusableRequestsAndASecondOneAtTheSameTime() async throws {
        let ha = try home()
        let s = try await start(ha)
        for change: (inout HeatingSetup.Request) -> Void in [{ $0.thermostats = [] }, { $0.temps.comfort = 40 }, { $0.temps.eco = .nan }, { $0.thermostats = ["light.x"] }] {
            var r = request
            change(&r)
            #expect(await failure(s, r)?.step == .prepare)
        }
        #expect(await created(ha).isEmpty)
        async let first = failure(s, request)
        async let second = failure(s, request)
        let results = await [first, second]
        #expect(results.filter { $0 == nil }.count == 1)
        #expect(await created(ha).filter { $0.hasPrefix("input_number") }.count == 2)
        await s.stop()
    }

    /// Another device set the room up long ago and it was refined in Home Assistant; this app still offers it.
    @Test func aFinishedPlanOfTheRoomIsNeverOverwritten() async throws {
        let ha = try home()
        let old = try await start(ha)
        let refined: JSONValue = .object(["alias": "Advanced Heating Küche", "description": "refined"])
        _ = try await ha.automation("heizplan_bedroom", at: #require(URL(string: "https://demo.invalid")), token: DemoHA.token, body: refined)
        await ha.editRegistry {
            $0.setLabels("automation.advanced_heating_kuche", ["heizplan"])
            $0.setArea("automation.advanced_heating_kuche", "bedroom")
        }
        #expect(old.heatingSetupRooms.map(\.areaId) == ["bedroom"])
        let (before, commands) = (await services(ha), await created(ha))
        #expect(await failure(old, with(comfort: 25)) == .init(step: .prepare, problem: .taken))
        #expect(await ha.registryNow.automations["heizplan_bedroom"] == refined)
        #expect(await services(ha) == before)
        #expect(await created(ha) == commands)
        #expect(old.heatingSetupRooms.isEmpty && old.heatingPlans["bedroom"] != nil) // it shows the plan now
        await old.stop()
    }

    /// Only the end failed: the next press does just that, the automation stays as it is.
    @Test func finishesWhatOnlyMissedItsEnd() async throws {
        let ha = try home()
        let s = try await start(ha)
        await ha.refuse("automation.trigger")
        #expect(await failure(s, request) == .init(step: .finish, problem: nil))
        let (saved, commands) = (await ha.registryNow.automations, await created(ha))
        try await s.setUpHeating(with(comfort: 25))
        #expect(await ha.registryNow.automations == saved)
        #expect(await created(ha) == commands)
        #expect(await services(ha).last == "automation.trigger automation.advanced_heating_kuche")
        #expect(s.heatingPlans["bedroom"] != nil && s.heatingSetupRooms.isEmpty)
        // done: from now on it is a plan like any other
        #expect(await failure(s, request) == .init(step: .prepare, problem: .taken))
        await s.stop()
    }

    /// A proxy's error page says nothing about the automation.
    @Test func onlyA404MeansThereIsNone() async throws {
        let ha = try home()
        let s = try await start(ha)
        for status in [301, 500, 502] {
            await ha.setConfigStatus(status)
            #expect(await s.checkHeatingSetup("bedroom") == [.offline])
            #expect(await failure(s, request) == .init(step: .prepare, problem: .offline))
        }
        #expect(await created(ha).isEmpty)
        await ha.setConfigStatus(nil)
        #expect(await s.checkHeatingSetup("bedroom") == [])
        await s.stop()
    }

    /// The demo's scenes show a radiator, chosen in advance as in the design; the demo home itself has an air conditioner.
    @Test func theDemoSceneHasARadiator() async throws {
        let plain = try await start(home())
        #expect(HeatingSetup.canCool(plain.entities["climate.bedroom"]))
        await plain.stop()
        let ha = try home()
        await ha.stage(.open)
        let s = try await start(ha)
        let thermostat = s.entities["climate.bedroom"]
        #expect(HeatingSetup.canHeat(thermostat) && !HeatingSetup.canCool(thermostat))
        #expect(HeatingSetup.temps([thermostat].compactMap { $0 }).comfort == 21)
        #expect(s.heatingMissing.map(\.areaId) == ["bedroom"])
        await s.stop()
    }

    // MARK: "Nicht nötig"

    @Test func skippingKeepsOtherLabels() async throws {
        let ha = try home()
        let s = try await start(ha)
        try await s.skipHeatingSetup(["climate.bedroom"], true)
        #expect(await entry(ha, "climate.bedroom")?["labels"] == ["ohne_heizplan"])
        try await eventuallyMain("skipped") { s.heatingSetupRooms.map(\.skipped) == [true] && s.heatingMissing.isEmpty }
        // the setup takes it off again
        await ha.editRegistry { $0.setLabels("climate.bedroom", ["wohnen", "ohne_heizplan"]) }
        try await s.setUpHeating(request)
        #expect(await entry(ha, "climate.bedroom")?["labels"] == ["wohnen"])
        await s.stop()
    }

    @Test func notNeededAndBack() async throws {
        let ha = try home()
        await ha.editRegistry { $0.setLabels("climate.bedroom", ["wohnen"]) }
        let s = try await start(ha)
        try await s.skipHeatingSetup(["climate.bedroom"], true)
        #expect(await entry(ha, "climate.bedroom")?["labels"] == ["wohnen", "ohne_heizplan"])
        try await s.skipHeatingSetup(["climate.bedroom"], false)
        #expect(await entry(ha, "climate.bedroom")?["labels"] == ["wohnen"])
        try await eventuallyMain("offered again") { s.heatingMissing.map(\.areaId) == ["bedroom"] }
        await s.stop()
    }
}
