import Foundation

/// The groups of a device's window (port of `DeviceEntityCategory`), in the web's order.
public enum DeviceCategory: String, CaseIterable, Sendable {
    case controls, sensors, config, diagnostic

    /// The title's text key.
    public var titleKey: String { "devices.modal.category.\(rawValue)" }
}

/// One entity of a device (port of `DeviceEntityRef`).
public struct DeviceEntityRef: Equatable, Sendable, Identifiable {
    public var entityId: String
    public var domain: String
    /// Home Assistant's full name, usually with the device's name in front (`Devices.rowName` takes it off).
    public var name: String
    public var category: DeviceCategory
    public var id: String { entityId }
}

/// A device of Home Assistant's registry with its entities (port of `DeviceModel`).
public struct DeviceModel: Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var areaId: String?
    /// nil also when the area no longer exists
    public var areaName: String?
    public var manufacturer: String?
    public var model: String?
    /// the integration most of the entities come from
    public var integration: String?
    /// every integration with an entity on this device, in registry order
    public var integrations: [String]
    /// the most common kind of its entities, controls first (the web picks its symbol by it)
    public var primaryDomain: String?
    public var entities: [DeviceEntityRef]
}

/// The four counts at the top of the page (port of `DevicesSummary`).
public struct DevicesSummary: Equatable, Sendable {
    public var integrations = 0
    public var devices = 0
    public var entities = 0
    public var rooms = 0
}

/// Port of `devices.ts` (`buildDeviceModels`, `summarizeDevices`, `deviceEntityCategory`) and of the rules of the web's
/// Devices page (`Devices.tsx`, `deviceMeta.tsx`, `DeviceCard.tsx`).
public enum Devices {
    static let controlDomains: Set<String> = [
        "light", "switch", "fan", "input_boolean", "climate", "cover", "lock", "media_player", "vacuum", "button",
        "humidifier", "valve", "siren", "number", "select", "input_number", "input_select", "input_button", "scene",
        "script", "lawn_mower", "water_heater", "alarm_control_panel",
    ]
    static let activeStates: Set<String> = [
        "on", "playing", "open", "unlocked", "heat", "cool", "heat_cool", "auto", "cleaning", "home", "armed_away",
        "armed_home", "armed_night",
    ]

    public static func category(domain: String, entityCategory: String?) -> DeviceCategory {
        switch entityCategory {
        case "diagnostic": .diagnostic
        case "config": .config
        default: controlDomains.contains(domain) ? .controls : .sensors
        }
    }

    // MARK: Building

    /// The devices with at least one entity that is enabled, has a state and is not in `hidden`; by room, then name,
    /// those without a room last. `hidden`: the entities the caller leaves out (hidden ones, Home Assistant's cameras
    /// while Sentinel is the source). Depends on the registries, not on live states beyond "there is one".
    public static func build(_ registries: Registries, hidden: Set<String> = [], locale: Locale = .current,
                             entity: (String) -> HAEntity?) -> [DeviceModel] {
        var areaNames: [String: String] = [:]
        for a in registries.areas { areaNames[a.areaId] = a.name }
        var byDevice: [String: [(entry: EntityEntry, live: HAEntity)]] = [:]
        for e in registries.entities {
            guard let device = nonEmpty(e.deviceId), nonEmpty(e.disabledBy) == nil, !hidden.contains(e.entityId),
                  let live = entity(e.entityId) else { continue }
            byDevice[device, default: []].append((e, live))
        }
        let models = registries.devices.compactMap { d -> DeviceModel? in
            guard let list = byDevice[d.id] else { return nil }
            let areaId = nonEmpty(d.areaId) ?? mostCommon(list.compactMap { nonEmpty($0.entry.areaId) })
            let platforms = list.compactMap { nonEmpty($0.entry.platform) }
            let domains = list.map { EntityDisplay.domainOf($0.entry.entityId) }
            let controls = domains.filter(controlDomains.contains)
            return DeviceModel(
                id: d.id, name: d.nameByUser ?? d.name ?? "Device", areaId: areaId,
                areaName: areaId.flatMap { areaNames[$0] }, manufacturer: d.manufacturer, model: d.model,
                integration: mostCommon(platforms), integrations: unique(platforms),
                primaryDomain: mostCommon(controls.isEmpty ? domains : controls),
                entities: list.map { e, live in
                    let domain = EntityDisplay.domainOf(e.entityId)
                    return DeviceEntityRef(entityId: e.entityId, domain: domain,
                                           name: live.friendlyName ?? e.originalName ?? prettyTail(e.entityId),
                                           category: category(domain: domain, entityCategory: e.entityCategory))
                })
        }
        // JavaScript's sort is stable: equal names keep the registry's order
        return models.enumerated().sorted { l, r in
            switch (l.element.areaName, r.element.areaName) {
            case (nil, _?): return false
            case (_?, nil): return true
            case let (a?, b?):
                let c = JSCompare.locale(a, b, locale)
                if c != .orderedSame { return c == .orderedAscending }
            case (nil, nil): break
            }
            let c = JSCompare.locale(l.element.name, r.element.name, locale)
            return c == .orderedSame ? l.offset < r.offset : c == .orderedAscending
        }.map(\.element)
    }

    public static func summary(_ devices: [DeviceModel]) -> DevicesSummary {
        DevicesSummary(integrations: Set(devices.flatMap(\.integrations)).count, devices: devices.count,
                       entities: devices.reduce(0) { $0 + $1.entities.count },
                       rooms: Set(devices.compactMap { nonEmpty($0.areaId) }).count)
    }

    /// One device with its hidden entities too, for editing its window (the web's window reads the registry as well);
    /// nil when it is gone or nothing of it has a state.
    public static func device(_ id: String, _ registries: Registries, hidden: Set<String> = [], locale: Locale = .current,
                              entity: (String) -> HAEntity?) -> DeviceModel? {
        build(Registries(areas: registries.areas, devices: registries.devices.filter { $0.id == id },
                         entities: registries.entities.filter { $0.deviceId == id }),
              hidden: hidden, locale: locale, entity: entity).first
    }

    /// Every entity of the device is hidden: then the page leaves it out.
    public static func isHidden(_ device: DeviceModel, _ hidden: [String]) -> Bool {
        !hidden.isEmpty && !device.entities.isEmpty && device.entities.allSatisfy { hidden.contains($0.entityId) }
    }

    /// The stored list of hidden entities after hiding or showing `ids` (web `toggleHide`, `toggleHideAll`): the others
    /// keep their place, new ones go to the end.
    public static func hiding(_ ids: [String], _ hide: Bool, in stored: [String]) -> [String] {
        guard hide else { return stored.filter { !ids.contains($0) } }
        return stored + unique(ids.filter { !stored.contains($0) })
    }

    /// The window's groups that have an entity.
    public static func groups(_ device: DeviceModel) -> [(category: DeviceCategory, entities: [DeviceEntityRef])] {
        DeviceCategory.allCases.compactMap { c in
            let list = device.entities.filter { $0.category == c }
            return list.isEmpty ? nil : (c, list)
        }
    }

    // MARK: State

    /// An entity of the device is on, open, playing … (the web's coloured symbol).
    public static func isActive(_ device: DeviceModel, entity: (String) -> HAEntity?) -> Bool {
        device.entities.contains { entity($0.entityId).map { activeStates.contains($0.state) } ?? false }
    }

    /// Nothing of the device answers.
    public static func isUnavailable(_ device: DeviceModel, entity: (String) -> HAEntity?) -> Bool {
        !device.entities.isEmpty && device.entities.allSatisfy { (entity($0.entityId)?.state ?? "unavailable") == "unavailable" }
    }

    // MARK: Names

    private static let integrationKeys = [
        "hue": "hue", "tplink": "tplink", "nest": "nest", "zwave_js": "zwaveJs", "zha": "zha", "cast": "cast",
        "generic": "generic", "manual_alarm": "manualAlarm", "roborock": "roborock", "systemmonitor": "systemmonitor",
        "person": "person", "met": "met", "sun": "sun", "mqtt": "mqtt", "spotify": "spotify",
    ]

    /// The readable name of an integration (port of `integrationLabel`): known ones translated, else the slug in words.
    public static func integrationLabel(_ platform: String?, _ l: Localizer) -> String {
        guard let platform = nonEmpty(platform) else { return l.t("devices.integration.unknown") }
        if platform == "homeassistant" { return "Home Assistant" }
        if let key = integrationKeys[platform] { return l.t("devices.integration.\(key)") }
        return titleCased(platform)
    }

    /// The name of an entity in its device's window: without the device's name in front, which the window's head already
    /// says ("Air Filter Child lock" → "Child lock"). The entity that carries the device's own name keeps it.
    public static func rowName(_ name: String, device: String) -> String {
        guard !device.isEmpty, let r = name.range(of: device, options: [.anchored, .caseInsensitive]) else { return name }
        let rest = name[r.upperBound...]
        // "Lamp" is not the front of "Lampshade"
        guard let first = rest.first, !first.isLetter, !first.isNumber else { return name }
        let trimmed = rest.drop { !$0.isLetter && !$0.isNumber }
        guard let head = trimmed.first else { return name }
        return head.uppercased() + trimmed.dropFirst()
    }

    // MARK: Helpers

    static func nonEmpty(_ s: String?) -> String? { s.flatMap { $0.isEmpty ? nil : $0 } }

    /// The most common item; of several equally common ones the first to get there.
    static func mostCommon(_ items: [String]) -> String? {
        var counts: [String: Int] = [:]
        var best: (item: String, n: Int)?
        for i in items {
            let n = counts[i, default: 0] + 1
            counts[i] = n
            if n > best?.n ?? 0 { best = (i, n) }
        }
        return best?.item
    }

    static func unique(_ items: [String]) -> [String] {
        var seen = Set<String>()
        return items.filter { seen.insert($0).inserted }
    }

    private static func prettyTail(_ entityId: String) -> String {
        let parts = entityId.split(separator: ".", omittingEmptySubsequences: false)
        return titleCased(parts.count > 1 ? String(parts[1]) : entityId)
    }

    /// `s.replace(/_/g, ' ').replace(/\b\w/g, upper)`: only ASCII letters, digits and `_` are word characters there.
    static func titleCased(_ slug: String) -> String {
        var out = "", inWord = false
        for u in slug.unicodeScalars {
            let c = u == "_" ? " " : u
            let word = c.isASCII && (c.properties.isAlphabetic || ("0"..."9").contains(c))
            out += word && !inWord ? String(c).uppercased() : String(c)
            inWord = word
        }
        return out
    }
}

/// Search and filters of the Devices page. Built once per list: the text of 1,300 entities is not put together again for
/// every letter typed.
public struct DeviceSearch: Sendable {
    /// What the person set; nil = all.
    public struct Filter: Equatable, Sendable {
        public var text = ""
        public var room: String?
        public var integration: String?

        public init(text: String = "", room: String? = nil, integration: String? = nil) {
            self.text = text
            self.room = room
            self.integration = integration
        }

        /// A room or an integration is chosen (the filter button shows it; the search field shows its own text).
        public var hasChoice: Bool { room != nil || integration != nil }
        public var isEmpty: Bool { !hasChoice && JSString.trim(text).isEmpty }
    }

    public struct Option: Equatable, Sendable, Identifiable {
        public var id: String
        public var label: String
    }

    public let devices: [DeviceModel]
    /// The rooms that have a device, by name.
    public let rooms: [Option]
    /// The integrations that have a device, by their readable name.
    public let integrations: [Option]
    private let texts: [String]

    public init(_ devices: [DeviceModel], _ l: Localizer, locale: Locale = .current) {
        self.devices = devices
        var names: [String: String] = [:]
        for d in devices { if let id = d.areaId, let name = Devices.nonEmpty(d.areaName) { names[id] = name } }
        func sorted(_ list: [Option], _ locale: Locale) -> [Option] {
            list.sorted {
                let c = JSCompare.locale($0.label, $1.label, locale)
                return c == .orderedSame ? $0.id < $1.id : c == .orderedAscending
            }
        }
        rooms = sorted(names.map { Option(id: $0.key, label: $0.value) }, locale)
        let labels = Dictionary(uniqueKeysWithValues: Set(devices.flatMap(\.integrations)).map { ($0, Devices.integrationLabel($0, l)) })
        integrations = sorted(labels.map { Option(id: $0.key, label: $0.value) }, Locale(identifier: l.locale.rawValue))
        texts = devices.map { d in
            ([d.name, d.areaName ?? "", d.manufacturer ?? "", d.model ?? ""] + d.integrations.map { labels[$0] ?? $0 }
                + d.entities.map(\.name) + d.entities.map(\.entityId)).joined(separator: " ").lowercased()
        }
    }

    /// The devices that match every part of the filter, in the list's order.
    public func matches(_ f: Filter) -> [DeviceModel] {
        let q = JSString.trim(f.text).lowercased()
        return zip(devices, texts).compactMap { d, text in
            if let room = f.room, d.areaId != room { return nil }
            if let i = f.integration, !d.integrations.contains(i) { return nil }
            return q.isEmpty || text.contains(q) ? d : nil
        }
    }

    /// One room of the list; `id` nil = the devices without a room, always last.
    public struct Section: Equatable, Sendable, Identifiable {
        public var id: String?
        public var name: String?
        public var devices: [DeviceModel]

        public init(id: String?, name: String?, devices: [DeviceModel]) {
            self.id = id
            self.name = name
            self.devices = devices
        }
    }

    /// The devices by room, in the order they come. A room that Home Assistant no longer knows counts as none.
    public static func sections(_ devices: [DeviceModel]) -> [Section] {
        var out: [Section] = [], index: [String?: Int] = [:]
        for d in devices {
            let id = d.areaName == nil ? nil : d.areaId
            if let i = index[id] {
                out[i].devices.append(d)
            } else {
                index[id] = out.count
                out.append(Section(id: id, name: d.areaName, devices: [d]))
            }
        }
        return out
    }
}

/// What a row of the device's window offers (port of `DeviceEntityRow`).
public enum DeviceRowControl: Equatable, Sendable {
    case toggle(on: Bool)
    /// `busy`: the lock moves or does not answer; nothing is sent then
    case lock(locked: Bool, busy: Bool)
    case climate(Double)
    case number(NumberStep)
    case garage(canOpen: Bool, canStop: Bool, canClose: Bool)
    case cover
    case media(playing: Bool)
    case vacuum(cleaning: Bool)
    case choice(current: String, options: [String])
    case press, activate, run
    /// only the state, as text
    case state

    static let toggles: Set<String> = ["light", "switch", "fan", "input_boolean", "humidifier", "siren"]

    public init(_ e: HAEntity) {
        switch e.domain {
        case let d where Self.toggles.contains(d): self = .toggle(on: e.state == "on")
        case "lock": self = .lock(locked: e.state == "locked", busy: Locks.busy(e.state))
        case "climate": self = e.attributes["temperature"]?.number.map(Self.climate) ?? .state
        case "number", "input_number": self = NumberStep(e).map(Self.number) ?? .state
        case "cover" where Garage.isGarageDoor(e):
            self = .garage(canOpen: Garage.canAct(e, .open), canStop: Garage.canStop(e), canClose: Garage.canAct(e, .close))
        case "cover": self = .cover
        case "media_player": self = .media(playing: e.state == "playing")
        case "vacuum": self = .vacuum(cleaning: e.state == "cleaning")
        case "select", "input_select":
            let options = (e.attributes["options"]?.array ?? []).compactMap(\.string)
            // a state that is no option (unknown, unavailable) stays readable as the current choice
            self = .choice(current: e.state, options: options.contains(e.state) ? options : [e.state] + options)
        case "button", "input_button": self = .press
        case "scene": self = .activate
        case "script": self = .run
        default: self = .state
        }
    }
}

/// A `number` or `input_number` with its grid.
public struct NumberStep: Equatable, Sendable {
    public var value: Double
    public var step: Double
    public var min: Double
    public var max: Double
    public var unit: String?

    public init?(_ e: HAEntity) {
        guard let v = JSCompare.parseFloat(e.state), v.isFinite else { return nil }
        func num(_ key: String, _ fallback: Double) -> Double {
            guard let a = e.attributes[key], let n = a.number ?? JSCompare.parseFloat(JSString.of(a)), n.isFinite else { return fallback }
            return n
        }
        value = v
        step = num("step", 1)
        min = num("min", -.infinity)
        max = num("max", .infinity)
        unit = Devices.nonEmpty(e.attributes["unit_of_measurement"]?.string)
    }

    /// The value to send for one step, within min and max, three decimals (`Math.round`, halves up).
    public func stepped(from: Double, up: Bool) -> Double {
        let next = Swift.min(max, Swift.max(min, from + (up ? step : -step)))
        return (next * 1000 + 0.5).rounded(.down) / 1000
    }

    public func text(_ value: Double, _ l: Localizer) -> String {
        l.number(value, maxDecimals: 3) + (unit.map { " \($0)" } ?? "")
    }
}
