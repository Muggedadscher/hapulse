import Foundation

/// Setting up a room's heating plan with one button, the rules without Home Assistant (port of `heatingSetup.ts`; the
/// calls and their order: `HeatingSetupService.swift`): which rooms have a thermostat but no plan, the ids of the new
/// entries, the start values and the automation's config.
///
/// A thermostat counts as controlled when an automation from the Advanced Heating blueprint uses it, in whatever area
/// and with or without the label, so a setup never puts a second automation on it.
public enum HeatingSetup {
    /// The blueprint behind every room's plan.
    public static let blueprint = "panhans/advanced_heating_control.yaml"
    /// On a thermostat: its room gets no plan ("Nicht nötig").
    public static let skipLabel = "ohne_heizplan"
    static let skipLabelName = "Ohne Heizplan"
    static let planLabelName = "Heizplan"
    static let automationCategory = "Heizung Zeitplan"
    static let helperCategory = "Zeitplan"
    static let range = 5.0...30.0

    /// The room part of the new ids: "Küche" → `kueche`, "Zimmer Jannick" → `zimmer_jannick`.
    public static func slug(_ name: String) -> String {
        var s = name.precomposedStringWithCanonicalMapping.lowercased()
        for (from, to) in [("ä", "ae"), ("ö", "oe"), ("ü", "ue"), ("ß", "ss")] { s = s.replacingOccurrences(of: from, with: to) }
        var out = ""
        for u in s.decomposedStringWithCompatibilityMapping.unicodeScalars {
            switch u {
            case "a"..."z", "0"..."9": out.unicodeScalars.append(u)
            case "\u{300}"..."\u{36F}": continue
            default: if !out.hasSuffix("_") { out.append("_") }
            }
        }
        out = out.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        return out.isEmpty ? "raum" : out
    }

    /// The automation's config id: fixed per area, so a second setup overwrites instead of adding a second automation.
    public static func automationId(_ areaId: String) -> String {
        "heizplan_" + String(String.UnicodeScalarView(areaId.unicodeScalars.flatMap { u -> [Unicode.Scalar] in
            switch u {
            case "a"..."z", "A"..."Z", "0"..."9", "_": [u]
            // JavaScript replaces each UTF-16 unit
            default: Array(repeating: "_", count: String(u).utf16.count)
            }
        }))
    }

    // MARK: rooms without a plan

    private static func modes(_ e: HAEntity?) -> [String] { e?.attributes["hvac_modes"]?.array?.compactMap(\.string) ?? [] }
    public static func canHeat(_ e: HAEntity?) -> Bool { modes(e).contains("heat") }
    /// It can also cool: not chosen in advance, the plan would put it on heat (an air conditioner).
    public static func canCool(_ e: HAEntity?) -> Bool { modes(e).contains("cool") || modes(e).contains("heat_cool") }

    public struct Room: Equatable, Sendable, Identifiable {
        public var areaId: String
        public var name: String
        /// The thermostats no plan controls, by entity id.
        public var thermostats: [String]
        /// Every one of them carries the label "Ohne Heizplan".
        public var skipped: Bool
        public var id: String { areaId }
    }

    /// A thermostat no plan controls, as the registries tell it (its state decides whether it counts now).
    struct Candidate: Equatable, Sendable {
        var id: String
        var areaId: String
        var room: String
        var skipped: Bool
    }

    static func candidates(_ r: Registries, plans: [String: HeatingPlanEntities], covered: Set<String>) -> [Candidate] {
        let areas = deviceAreas(r)
        let names = Dictionary(r.areas.map { ($0.areaId, $0.name) }, uniquingKeysWith: { _, last in last })
        let english = Locale(identifier: "en")
        return r.entities.filter { Rooms.domainOf($0.entityId) == "climate" && $0.disabledBy == nil && $0.hiddenBy == nil && !covered.contains($0.entityId) }
            .sorted { JSCompare.locale($0.entityId, $1.entityId, english) == .orderedAscending }
            .compactMap { e in
                guard let area = Rooms.areaId(of: e, deviceAreas: areas), let name = names[area], plans[area] == nil else { return nil }
                return Candidate(id: e.entityId, areaId: area, room: name, skipped: e.labels.contains(skipLabel))
            }
    }

    /// The rooms of the candidates that are reachable and offer heating, by name. An unavailable one says nothing: it
    /// may be back in a minute.
    static func rooms(_ candidates: [Candidate], locale: Locale = .current, entity: (String) -> HAEntity?) -> [Room] {
        var byArea: [String: Room] = [:]
        for c in candidates {
            guard let e = entity(c.id), e.state != "unavailable", e.state != "unknown", canHeat(e) else { continue }
            var room = byArea[c.areaId] ?? Room(areaId: c.areaId, name: c.room, thermostats: [], skipped: true)
            room.thermostats.append(c.id)
            room.skipped = room.skipped && c.skipped
            byArea[c.areaId] = room
        }
        return byArea.values.sorted {
            let c = JSCompare.locale($0.name, $1.name, locale)
            return c == .orderedSame ? JSCompare.locale($0.areaId, $1.areaId, locale) == .orderedAscending : c == .orderedAscending
        }
    }

    private static func deviceAreas(_ r: Registries) -> [String: String?] {
        Dictionary(r.devices.map { ($0.id, $0.areaId) }, uniquingKeysWith: { _, last in last })
    }

    /// The ids under `key` in a `search/related` answer.
    static func related(_ answer: JSONValue?, _ key: String) -> [String] { answer?[key]?.array?.compactMap(\.string) ?? [] }

    /// The thermostats the blueprint's automations use; `related[i]` = the `search/related` answer for
    /// `automations[i]`. The room's own setup automation does not cover the thermostats of its room: a setup that
    /// stopped before giving it label and area keeps the room's button, and pressing it finishes the setup.
    static func covered(_ automations: [String], _ related: [JSONValue?], _ r: Registries) -> Set<String> {
        let areas = deviceAreas(r)
        let byId = Dictionary(r.entities.map { ($0.entityId, $0) }, uniquingKeysWith: { _, last in last })
        var out = Set<String>()
        for (automation, answer) in zip(automations, related) {
            let own = byId[automation]
            let configId = own?.platform == "automation" ? own?.uniqueId : nil
            for id in Self.related(answer, "entity") where Rooms.domainOf(id) == "climate" {
                if let configId, let area = byId[id].flatMap({ Rooms.areaId(of: $0, deviceAreas: areas) }), automationId(area) == configId { continue }
                out.insert(id)
            }
        }
        return out
    }

    // MARK: what the window offers

    public struct Contact: Equatable, Sendable, Identifiable {
        public var id: String
        /// Windows and openings are chosen in advance, doors are offered.
        public var preselected: Bool
    }

    /// The contacts among the room's entities, chosen ones first; garage doors and everything else are left out.
    public static func contacts(_ ids: [String], entity: (String) -> HAEntity?) -> [Contact] {
        let english = Locale(identifier: "en")
        return ids.compactMap { id -> Contact? in
            guard Rooms.domainOf(id) == "binary_sensor" else { return nil }
            switch entity(id)?.attributes["device_class"]?.string {
            case "window", "opening": return Contact(id: id, preselected: true)
            case "door": return Contact(id: id, preselected: false)
            default: return nil
            }
        }.sorted { $0.preselected == $1.preselected ? JSCompare.locale($0.id, $1.id, english) == .orderedAscending : $0.preselected }
    }

    public struct Temps: Equatable, Sendable {
        public var min: Double
        public var max: Double
        public var step: Double
        public var comfort: Double
        public var eco: Double
    }

    /// `value` on the grid of `step`, within `min`…`max`.
    public static func snap(_ value: Double, min lo: Double, max hi: Double, step: Double) -> Double {
        let snapped = Pool.round(value / step) * step
        return Pool.round(Swift.min(hi, Swift.max(lo, snapped)) * 100) / 100
    }

    /// Range, step and start values for `thermostats`: the narrowest range all of them accept within 5–30 °C, the
    /// coarsest step, and for comfort and eco the target of the first one that is not off (else the minimum). Equal
    /// values: the room's temperature only changes once times are entered.
    public static func temps(_ thermostats: [HAEntity]) -> Temps {
        func all(_ key: String) -> [Double] { thermostats.compactMap { $0.attributes[key]?.number }.filter(\.isFinite) }
        var lo = Swift.max(range.lowerBound, all("min_temp").max() ?? range.lowerBound)
        var hi = Swift.min(range.upperBound, all("max_temp").min() ?? range.upperBound)
        if !(lo < hi) { (lo, hi) = (range.lowerBound, range.upperBound) }
        let step = all("target_temp_step").filter { $0 > 0 }.max().map { Swift.min(5, $0) } ?? 0.5
        let running = thermostats.lazy.filter { $0.state != "off" }.compactMap { $0.attributes["temperature"]?.number }.first
        let start = snap(running ?? lo, min: lo, max: hi, step: step)
        return Temps(min: lo, max: hi, step: step, comfort: start, eco: start)
    }

    // MARK: ids

    struct IDs: Equatable, Sendable {
        var comfort: String
        var eco: String
        var schedule: String
    }

    /// A stored helper or schedule with the area of its registry entry.
    struct Stored: Equatable, Sendable {
        var id: String
        var areaId: String?
        /// From YAML: shares the ids with the stored ones, but is never taken over.
        var yaml = false
    }

    /// The ids for a room, with `_2`, `_3`, … after the slug while one of them belongs to another room or comes from
    /// YAML. A stored one in this room or in none (an earlier setup that stopped halfway) is taken over.
    static func ids(_ slug: String, _ areaId: String, numbers: [Stored], schedules: [Stored]) -> IDs? {
        func free(_ list: [Stored], _ id: String) -> Bool {
            guard let item = list.first(where: { $0.id == id }) else { return true }
            return !item.yaml && (item.areaId == nil || item.areaId == areaId)
        }
        for n in 1..<100 {
            let stem = n == 1 ? slug : "\(slug)_\(n)"
            let ids = IDs(comfort: "heizplan_\(stem)_komfort", eco: "heizplan_\(stem)_eco", schedule: "zeitplan_heizung_\(stem)")
            if free(numbers, ids.comfort), free(numbers, ids.eco), free(schedules, ids.schedule) { return ids }
        }
        return nil
    }

    /// Home Assistant puts `_2` at the end when an entity id is taken; HAPulse finds the helpers by their ending. The
    /// entity id to rename to, or nil when it already ends so.
    static func suffixed(_ entityId: String, _ suffix: String, taken: Set<String>) -> String? {
        if entityId.hasSuffix(suffix) { return nil }
        guard let dot = entityId.firstIndex(of: ".") else { return nil }
        var stem = String(entityId[entityId.index(after: dot)...]).replacing(/_[0-9]+$/, with: "")
        if stem.hasSuffix(suffix) { stem.removeLast(suffix.count) }
        return (2..<100).lazy.map { "\(entityId[..<dot]).\(stem)_\($0)\(suffix)" }.first { !taken.contains($0) }
    }

    // MARK: the automation

    /// What a setup creates.
    public struct Request: Equatable, Sendable {
        public var areaId: String
        public var roomName: String
        public var thermostats: [String]
        public var contacts: [String]
        public var temps: Temps
        /// The automation's description, in the app's language, with the thermostats' state before.
        public var description: String

        public init(areaId: String, roomName: String, thermostats: [String], contacts: [String], temps: Temps, description: String) {
            self.areaId = areaId
            self.roomName = roomName
            self.thermostats = thermostats
            self.contacts = contacts
            self.temps = temps
            self.description = description
        }

        /// Something to control, and temperatures the helpers can hold.
        var isValid: Bool {
            let t = temps
            return !thermostats.isEmpty && thermostats.allSatisfy { Rooms.domainOf($0) == "climate" }
                && [t.min, t.max, t.step, t.comfort, t.eco].allSatisfy(\.isFinite) && t.min < t.max && t.step > 0
                && (t.min...t.max).contains(t.comfort) && (t.min...t.max).contains(t.eco)
        }
    }

    /// The config for `POST /api/config/automation/config/<id>`.
    static func automation(_ r: Request, schedule: String, comfort: String, eco: String) -> JSONValue {
        var input: JSONObject = [
            "input_log_level": "info",
            "input_physical_change": false,
            "input_schedulers": [.string(schedule)],
            "input_temperature_comfort": .string(comfort),
            "input_temperature_comfort_static": .number(r.temps.comfort),
            "input_temperature_eco": .string(eco),
            "input_temperature_eco_static": .number(r.temps.eco),
            "input_trvs": .array(r.thermostats.map(JSONValue.string)),
        ]
        if !r.contacts.isEmpty { input["input_windows"] = .array(r.contacts.map(JSONValue.string)) }
        return .object([
            "alias": .string("Advanced Heating \(r.roomName)"),
            "description": .string(r.description),
            "use_blueprint": .object(["path": .string(blueprint), "input": .object(input)]),
        ])
    }

    /// A thermostat before the setup, for the description (and setting it back by hand).
    public struct Prior: Equatable, Sendable {
        public var name: String
        public var mode: String
        public var temperature: Double?
    }

    public static func prior(_ thermostats: [HAEntity]) -> [Prior] {
        thermostats.map { Prior(name: $0.friendlyName ?? $0.entityId, mode: $0.state, temperature: $0.attributes["temperature"]?.number) }
    }

    // MARK: how it goes

    /// The steps, for the progress and the error.
    public enum Step: String, CaseIterable, Sendable { case prepare, helpers, schedule, automation, finish }

    /// Why it cannot be set up.
    public enum Problem: String, Sendable, CaseIterable {
        case blueprint, saver, denied, offline
        /// Another plan has taken one of the thermostats meanwhile (the app only; the web does not look again).
        case taken
    }

    public struct Failure: Error, Equatable, Sendable {
        public var step: Step
        public var problem: Problem?
    }
}
