import Foundation

/// The demo home's registries and stored helpers: what "Heizplan einrichten" creates, names and places, with Home
/// Assistant's own rules (ids from names, `_2` for a taken entity id, an entry only once the automation is loaded).
struct DemoRegistry: Sendable {
    let areas: JSONValue
    let devices: JSONValue
    private(set) var entities: [JSONObject]
    private(set) var labels: [JSONValue]
    /// By scope (`automation`, `helpers`).
    private(set) var categories: [String: [JSONValue]] = [:]
    /// The stored helpers by domain, in the order they were created.
    private(set) var items: [String: [JSONObject]] = ["input_number": [], "schedule": []]
    /// The automations' configs by config id.
    private(set) var automations: [String: JSONValue] = [:]
    var blueprints: [String] = [HeatingSetup.blueprint]
    /// Tests: a new automation appears only after this many reads of the entity registry.
    var automationDelay = 0
    private var loading: (entry: JSONObject, state: JSONObject, reads: Int)?

    /// What changes in the states, as `subscribe_entities` reports it.
    struct Events {
        var added: JSONObject = [:]
        var changed: [(id: String, attributes: JSONObject)] = []
        var removed: [String] = []
    }

    init(_ registries: JSONValue) {
        areas = registries["areas"] ?? .array([])
        devices = registries["devices"] ?? .array([])
        entities = (registries["entities"]?.array ?? []).compactMap(\.object)
        labels = [.object(["label_id": .string(Rooms.heatingPlanLabel), "name": .string(HeatingSetup.planLabelName)])]
    }

    /// Tests: an entry somebody else made.
    mutating func add(_ id: String, platform: String, unique: String) { entities.append(entry(id, platform, unique)) }
    mutating func setLabels(_ id: String, _ labels: [String]) {
        for i in entities.indices where entities[i]["entity_id"]?.string == id { entities[i]["labels"] = .array(labels.map(JSONValue.string)) }
    }
    mutating func setArea(_ id: String, _ area: String) {
        for i in entities.indices where entities[i]["entity_id"]?.string == id { entities[i]["area_id"] = .string(area) }
    }

    private var parsed: Registries { Registries(areas: areas, devices: devices, entities: .array(entities.map(JSONValue.object))) }

    /// Home Assistant's slugify, as far as the demo's names need it.
    private static func slug(_ s: String) -> String {
        let ascii = s.replacingOccurrences(of: "ß", with: "ss").decomposedStringWithCompatibilityMapping.lowercased()
        let kept = ascii.unicodeScalars.filter { $0.value < 0x300 || $0.value > 0x36F }
        var out = ""
        for u in kept {
            if ("a"..."z").contains(u) || ("0"..."9").contains(u) { out.unicodeScalars.append(u) } else if !out.hasSuffix("_") { out += "_" }
        }
        return out.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
    }

    /// The answer to a command; nil = not one of the registry's. `states` = the entity ids there are.
    mutating func answer(_ m: JSONObject, states: [String: JSONValue], _ events: inout Events) throws(HAError) -> JSONValue? {
        let type = m["type"]?.string ?? ""
        switch type {
        case "config/area_registry/list": return areas
        case "config/device_registry/list": return devices
        case "config/entity_registry/list":
            if let l = loading {
                if l.reads > 0 { loading?.reads -= 1 } else { loaded(l.entry, l.state, &events) }
            }
            return .array(entities.map(JSONValue.object))
        case "config/label_registry/list": return .array(labels)
        case "config/label_registry/create":
            let name = m["name"]?.string ?? ""
            let label: JSONValue = .object(["label_id": .string(Self.slug(name)), "name": .string(name)])
            guard !labels.contains(where: { $0["label_id"] == label["label_id"] }) else { throw HAError("invalid_info", "The label is there already") }
            labels.append(label)
            return label
        case "config/category_registry/list": return .array(categories[m["scope"]?.string ?? ""] ?? [])
        case "config/category_registry/create":
            let scope = m["scope"]?.string ?? "", name = m["name"]?.string ?? ""
            let category: JSONValue = .object(["category_id": .string("\(scope)_\(Self.slug(name))"), "name": .string(name)])
            categories[scope, default: []].append(category)
            return category
        case "blueprint/list":
            return .object(Dictionary(uniqueKeysWithValues: blueprints.map { ($0, .object(["metadata": .object([:])])) }))
        case "search/related": return related(m["item_type"]?.string ?? "", m["item_id"]?.string ?? "")
        case "config/entity_registry/update": return try update(m, states, &events)
        case "input_number/list", "schedule/list":
            return .array((items[Rooms.domain(type)] ?? []).map(JSONValue.object))
        case "input_number/create", "schedule/create":
            let domain = Rooms.domain(type), slug = Self.slug(m["name"]?.string ?? "")
            let known = Set((items[domain] ?? []).compactMap { $0["id"]?.string } + entities.filter { $0["platform"]?.string == domain }.compactMap { $0["unique_id"]?.string })
            var item = m.filter { !["type", "id"].contains($0.key) }
            let id = Self.free(slug) { known.contains($0) }
            item["id"] = .string(id)
            items[domain, default: []].append(item)
            let entity = Self.free("\(domain).\(id)") { e in states[e] != nil || entities.contains { $0["entity_id"]?.string == e } }
            entities.append(entry(entity, domain, id))
            var attributes = Self.attributes(domain, item)
            var state = HANumber.stateText(item["min"]?.number ?? 0)
            if domain == "schedule" {
                state = "off"
                attributes[DemoHA.weekAttribute] = .object(Dictionary(uniqueKeysWithValues: HeatingWeekday.allCases.map { ($0.rawValue, .array([])) }))
            }
            events.added[entity] = Self.state(entity, state, attributes)
            return .object(item)
        case "input_number/update", "schedule/update":
            let domain = Rooms.domain(type), id = m["\(domain)_id"]?.string ?? ""
            guard let i = items[domain]?.firstIndex(where: { $0["id"]?.string == id }) else { throw HAError("not_found", "Unable to find \(id)") }
            var item = m.filter { !["type", "id", "\(domain)_id"].contains($0.key) }
            item["id"] = .string(id)
            items[domain]?[i] = item
            if let e = entities.first(where: { $0["platform"]?.string == domain && $0["unique_id"]?.string == id })?["entity_id"]?.string {
                events.changed.append((e, Self.attributes(domain, item)))
            }
            return .object(item)
        default: return nil
        }
    }

    /// `POST` (with `body`) or `GET /api/config/automation/config/<id>`; the HTTP status.
    mutating func automation(_ id: String, _ body: JSONValue?, states: [String: JSONValue], _ events: inout Events) -> Int {
        guard let body else { return automations[id] == nil ? 404 : 200 }
        let new = automations.updateValue(body, forKey: id) == nil
        guard new else { return 200 }
        let name = body["alias"]?.string ?? id
        let entity = Self.free("automation.\(Self.slug(name))") { e in states[e] != nil || entities.contains { $0["entity_id"]?.string == e } }
        let state = Self.state(entity, "on", ["friendly_name": .string(name), "id": .string(id), "last_triggered": .null, "current": 0, "mode": "single"])
        if automationDelay > 0 {
            loading = (entry(entity, "automation", id), [entity: state], automationDelay)
        } else { loaded(entry(entity, "automation", id), [entity: state], &events) }
        return 200
    }

    private mutating func loaded(_ entry: JSONObject, _ state: JSONObject, _ events: inout Events) {
        entities.append(entry)
        events.added.merge(state) { $1 }
        loading = nil
    }

    private mutating func update(_ m: JSONObject, _ states: [String: JSONValue], _ events: inout Events) throws(HAError) -> JSONValue {
        let id = m["entity_id"]?.string ?? ""
        guard let i = entities.firstIndex(where: { $0["entity_id"]?.string == id }) else { throw HAError("not_found", "Entity not found") }
        if let to = m["new_entity_id"]?.string {
            guard states[to] == nil, !entities.contains(where: { $0["entity_id"]?.string == to }) else { throw HAError("invalid_info", "Entity with this ID is already registered") }
            entities[i]["entity_id"] = .string(to)
            if var e = states[id]?.object {
                e["entity_id"] = .string(to)
                events.removed.append(id)
                events.added[to] = .object(e)
            }
        }
        for key in ["area_id", "labels"] { if let v = m[key] { entities[i][key] = v } }
        if let c = m["categories"]?.object {
            entities[i]["categories"] = .object((entities[i]["categories"]?.object ?? [:]).merging(c) { $1 })
        }
        return .object(["entity_entry": .object(entities[i])])
    }

    /// `search/related` for the heating blueprint and its automations.
    private func related(_ type: String, _ id: String) -> JSONValue {
        let plans = HeatingPlans.find(parsed).values
        /// what a setup saved: the automation's entity id and the entities in its inputs
        let made = entities.compactMap { e -> (String, [JSONValue])? in
            guard e["platform"]?.string == "automation", let entity = e["entity_id"]?.string, let config = e["unique_id"]?.string.flatMap({ automations[$0] }),
                  config["use_blueprint"]?["path"]?.string == HeatingSetup.blueprint else { return nil }
            return (entity, config["use_blueprint"]?["input"]?["input_trvs"]?.array ?? [])
        }
        switch type {
        case "automation_blueprint":
            let ids = Set(plans.map(\.automation)).union(made.map(\.0))
            return id == HeatingSetup.blueprint && !ids.isEmpty ? .object(["automation": .array(ids.sorted().map(JSONValue.string))]) : .object([:])
        case "automation":
            if let own = made.first(where: { $0.0 == id }) { return .object(["entity": .array(own.1)]) }
            guard let plan = plans.first(where: { $0.automation == id }) else { return .object([:]) }
            return .object(["entity": .array(plan.thermostats.map(JSONValue.string))])
        default: return .object([:])
        }
    }

    private static func free(_ id: String, taken: (String) -> Bool) -> String {
        guard taken(id) else { return id }
        return (2...).lazy.map { "\(id)_\($0)" }.first { !taken($0) } ?? id
    }

    private func entry(_ id: String, _ platform: String, _ unique: String) -> JSONObject {
        ["entity_id": .string(id), "platform": .string(platform), "unique_id": .string(unique), "area_id": .null, "device_id": .null,
         "entity_category": .null, "hidden_by": .null, "disabled_by": .null, "original_name": .null, "icon": .null, "labels": .array([])]
    }

    private static func attributes(_ domain: String, _ item: JSONObject) -> JSONObject {
        var a: JSONObject = ["friendly_name": item["name"] ?? "", "icon": item["icon"] ?? .null, "editable": true]
        if domain == "input_number" { for k in ["min", "max", "step", "mode", "unit_of_measurement"] { a[k] = item[k] } }
        return a
    }

    private static func state(_ id: String, _ state: String, _ attributes: JSONObject) -> JSONValue {
        let now = JSONValue.string(ISO8601.string(Date()))
        return .object(["entity_id": .string(id), "state": .string(state), "attributes": .object(attributes), "last_changed": now, "last_updated": now])
    }
}

private extension Rooms {
    /// `input_number/list` → `input_number`.
    static func domain(_ command: String) -> String { String(command.prefix { $0 != "/" }) }
}
