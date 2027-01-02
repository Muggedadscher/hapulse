import Foundation

/// The System page (port of the web's `System.tsx`, `SystemTafel.tsx`, `SystemMonitorCard.tsx` and `BatteriesCard.tsx`).
/// It only shows; nothing here is sent to Home Assistant.
public enum SystemPage {
    public static let cards = ["system_hero", "activity", "system_monitor", "batteries"]

    /// How full or busy something is, by the page's limits.
    public enum Load: String, Sendable { case ok, warning, critical }

    /// The page's cards in the user's order. `activity`, `monitor`, `batteries`: there is something to show. While editing nothing is
    /// left out for being hidden.
    public static func sections(activity: Bool = true, monitor: Bool, batteries: Bool, order: [String]?, hidden: [String], mobileHidden: [String],
                                compact: Bool, editing: Bool = false) -> [String] {
        let there = cards.filter { ($0 != "activity" || activity) && ($0 != "system_monitor" || monitor) && ($0 != "batteries" || batteries) }
        let ordered = RoomSections.applyStoredOrder(there, order)
        return editing ? ordered : ordered.filter { !hidden.contains($0) && !(compact && mobileHidden.contains($0)) }
    }

    /// The order while the user has set none; on a wide screen the batteries stand to the left of the monitor.
    public static func order(stored: [String], wide: Bool) -> [String] {
        !stored.isEmpty ? stored : wide ? ["system_hero", "activity", "batteries", "system_monitor"] : cards
    }

    /// Cards short enough to stand side by side in one of the page's two columns (`OverviewGrid.halves`).
    public static func isHalf(_ id: String) -> Bool { ["batteries", "system_monitor"].contains(id) }

    /// The page can have too few cards to end on a line: then its lists show this many rows at least, and does that not do
    /// either, the first of these that helps takes a row for itself (`OverviewGrid.sparse`).
    public static let fewest = 2
    public static let sparse = ["system_hero", "system_monitor", "batteries", "activity"]

    // MARK: Tafel

    /// One ring of the tafel.
    public struct Gauge: Equatable, Sendable, Identifiable {
        public enum Kind: String, CaseIterable, Sendable {
            case cpu, ram, disk
            public var titleKey: String { "system.hero.chip.\(rawValue)" }
        }

        public var kind: Kind
        public var entityId: String
        /// percent as Home Assistant reports it
        public var value: Double
        public var load: Load
        public var id: Kind { kind }
        /// the ring's filled part, 0…1
        public var fraction: Double { min(1, max(0, value / 100)) }

        /// the ring before it draws itself
        public var empty: Gauge {
            var g = self
            g.value = 0
            return g
        }

        public func text(_ l: Localizer) -> String { SystemPage.percentText(value, l) }
    }

    public struct Tafel: Equatable, Sendable {
        /// The server's own health: only its three figures count, not devices or batteries.
        public var level: SystemHealth.Level
        public var gauges: [Gauge]

        public var titleKey: String { "system.hero.status.\(level.rawValue)" }
    }

    public static func tafel(_ entities: [String: HAEntity], _ registries: Registries) -> Tafel {
        let (cpu, memory, disk) = SystemHealth.metrics(entities, registries)
        let gauges = [(Gauge.Kind.cpu, cpu, 75.0), (.ram, memory, 80), (.disk, disk, 80)].compactMap { kind, e, warn -> Gauge? in
            guard let e, let v = JSCompare.parseFloat(e.state) else { return nil }
            return Gauge(kind: kind, entityId: e.entityId, value: v, load: v > 90 ? .critical : v > warn ? .warning : .ok)
        }
        let loads = gauges.map(\.load)
        return Tafel(level: gauges.isEmpty ? .unknown : loads.contains(.critical) ? .critical : loads.contains(.warning) ? .warning : .healthy,
                     gauges: gauges)
    }

    /// Whole percent in the language's own form ("82 %", "82%"), halves up like `Math.round`.
    static func percentText(_ value: Double, _ l: Localizer) -> String {
        RoomTile.percent((value + 0.5).rounded(.down), locale: l.locale.rawValue)
    }

    // MARK: System monitor

    /// One value of Home Assistant's System Monitor integration.
    public struct Metric: Equatable, Sendable, Identifiable {
        /// The groups of the web's card; here they only set the order.
        public enum Family: Int, Sendable { case processor, memory, disk, network, system, other }

        public enum Value: Equatable, Sendable {
            /// it does not answer
            case missing
            case text(String)
            /// how long ago Home Assistant's machine started
            case started(days: Int, hours: Int)
        }

        public var id: String
        public var family: Family
        public var name: String
        public var value: Value
        /// for the bar, 0…100; nil for everything that is no percentage
        public var percent: Double?

        /// How the row says it; "–" when nothing answers.
        public func text(_ l: Localizer) -> String {
            switch value {
            case .missing: return "–"
            case .text(let s): return s
            case .started(let days, let hours):
                let vars: [String: I18nArg] = ["hours": .number(Double(hours))]
                return days > 0 ? l.t("system.monitor.startedDays", vars.merging(["count": .number(Double(days))]) { $1 })
                    : l.t("system.monitor.startedHours", vars)
            }
        }

        public var load: Load { percent.map { $0 > 90 ? .critical : $0 > 75 ? .warning : .ok } ?? .ok }
    }

    /// Every value of the integration, by group, then id (the web: Home Assistant's order within a group).
    public static func metrics(_ entities: [String: HAEntity], _ registries: Registries, _ l: Localizer, now: Date) -> [Metric] {
        let deviceNames = deviceNames(registries)
        return registries.entities.filter { $0.platform == "systemmonitor" }.compactMap { r -> Metric? in
            guard let e = entities[r.entityId] else { return nil }
            let key = r.translationKey ?? r.uniqueId ?? r.entityId
            let missing = e.state == "unavailable" || e.state == "unknown"
            let percent = e.attributes["unit_of_measurement"]?.string == "%" ? JSCompare.parseFloat(e.state) : nil
            return Metric(id: r.entityId, family: family(key), name: metricName(e, device: r.deviceId.flatMap { deviceNames[$0] }),
                          value: missing ? .missing : value(e, key: key, l, now: now), percent: percent.map { min(100, max(0, $0)) })
        }
        .sorted { $0.family != $1.family ? $0.family.rawValue < $1.family.rawValue : $0.id < $1.id }
    }

    /// The card's rows: what the tafel's rings already say is left out while the tafel is on the page. Empty = no card,
    /// also when nothing answers.
    /// While editing the card is there whenever Home Assistant has its values, as on the web: with all of them where the
    /// rings would leave it empty, so it can be moved and hidden.
    public static func monitorRows(_ metrics: [Metric], gauges: [Gauge], tafelShown: Bool, editing: Bool = false) -> [Metric] {
        let rows = tafelShown ? metrics.filter { m in !gauges.contains { $0.entityId == m.id } } : metrics
        if rows.contains(where: { $0.value != .missing }) { return rows }
        return editing ? metrics : []
    }

    static func family(_ key: String) -> Metric.Family {
        func has(_ parts: String...) -> Bool { parts.contains { key.contains($0) } }
        if has("processor") || key.hasPrefix("cpu_") { return .processor }
        if has("memory", "swap") { return .memory }
        if has("disk", "io_pressure") { return .disk }
        if has("network", "throughput", "packets", "ipv4", "ipv6") { return .network }
        return has("last_boot", "uptime", "load_") ? .system : .other
    }

    /// Without the device's name in front ("System Monitor Prozessornutzung"), which the card's title already says.
    static func metricName(_ e: HAEntity, device: String?) -> String {
        let full = spaced(e.friendlyName ?? tail(e.entityId))
        guard let device, !device.isEmpty else { return full }
        let prefix = spaced(device) + " "
        guard full.hasPrefix(prefix) else { return full }
        let rest = JSString.trim(String(full.dropFirst(prefix.count)))
        return rest.isEmpty ? full : rest
    }

    private static func value(_ e: HAEntity, key: String, _ l: Localizer, now: Date) -> Metric.Value {
        if key.contains("last_boot") {
            guard let start = ISO8601.parse(e.state) else { return .missing }
            let hours = max(0, Int(now.timeIntervalSince(start) / 3600))
            return .started(days: hours / 24, hours: hours % 24)
        }
        let unit = Devices.nonEmpty(e.attributes["unit_of_measurement"]?.string)
        // the web cuts an address like 192.0.2.7 to its first number; only a whole number is one here
        guard let v = Double(e.state) else { return .text(unit.map { "\(e.state) \($0)" } ?? e.state) }
        if let unit, let factor = bytesPerUnit[unit], v.isFinite { return .text(sizeText(v * factor, l)) }
        let decimals = v < 10 ? 1 : 0
        let number = l.number(v, maxDecimals: decimals, minDecimals: decimals)
        return .text(unit.map { "\(number) \($0)" } ?? number)
    }

    private static let bytesPerUnit: [String: Double] = [
        "B": 1, "kB": 1e3, "KB": 1e3, "MB": 1e6, "GB": 1e9, "TB": 1e12,
        "KiB": 1024, "MiB": 1_048_576, "GiB": 1_073_741_824, "TiB": 1_099_511_627_776,
    ]

    /// Decimal units like Apple's storage figures: one decimal below 100 GB or TB, else whole numbers. The next unit
    /// starts where the smaller one would round to 1000.
    static func sizeText(_ bytes: Double, _ l: Localizer) -> String {
        for (size, unit) in [(1e12, "TB"), (1e9, "GB"), (1e6, "MB"), (1e3, "kB")] where abs(bytes) >= size * 0.9995 {
            let v = bytes / size
            let decimals = size >= 1e9 && abs((v * 10 + 0.5).rounded(.down) / 10) < 100 ? 1 : 0
            return "\(l.number(v, maxDecimals: decimals, minDecimals: decimals)) \(unit)"
        }
        return "\(l.number(bytes, maxDecimals: 0)) B"
    }

    // MARK: Batteries

    /// A device's battery.
    public struct Battery: Equatable, Sendable, Identifiable {
        public enum Level: String, Sendable { case ok, medium, low, critical }

        /// the sensor
        public var id: String
        public var deviceId: String?
        public var name: String
        /// only when the name does not say it already
        public var room: String?
        /// what the sensor reports; nil = nothing (the web leaves such a battery out)
        public var charge: Double?

        /// whole percent, 0…100
        public var percent: Int? { charge.map { Int(min(100, max(0, ($0 + 0.5).rounded(.down)))) } }
        /// counts as weak in the tafel and in the home's health
        public var isLow: Bool { charge.map { $0 <= 20 } ?? false }
        /// "50 %"; "–" without a value
        public func text(_ l: Localizer) -> String { percent.map { SystemPage.percentText(Double($0), l) } ?? "–" }
        public var level: Level? { percent.map { $0 <= 10 ? .critical : $0 <= 25 ? .low : $0 <= 50 ? .medium : .ok } }
    }

    /// Every battery sensor that is not hidden: the lowest first, those without a value last, by name.
    /// `ownName`: the name the user gave an entity in HAPulse.
    public static func batteries(_ entities: [String: HAEntity], _ registries: Registries, hidden: Set<String> = [],
                                 locale: Locale = .current, ownName: (String) -> String? = { _ in nil }) -> [Battery] {
        let sensors = entities.values.filter {
            $0.domain == "sensor" && $0.attributes["device_class"]?.string == "battery" && !hidden.contains($0.entityId)
        }
        let ids = Set(sensors.map(\.entityId))
        let entries = Dictionary(registries.entities.filter { ids.contains($0.entityId) }.map { ($0.entityId, $0) }) { a, _ in a }
        let devices = Dictionary(registries.devices.map { ($0.id, $0) }) { a, _ in a }
        let areas = Dictionary(registries.areas.map { ($0.areaId, $0.name) }) { a, _ in a }
        let perDevice = Dictionary(grouping: entries.values.compactMap { Devices.nonEmpty($0.deviceId) }) { $0 }.mapValues(\.count)
        return sensors.map { e in
            let entry = entries[e.entityId]
            let device = Devices.nonEmpty(entry?.deviceId).flatMap { devices[$0] }
            let deviceName = Devices.nonEmpty(device?.nameByUser) ?? Devices.nonEmpty(device?.name)
            let name = ownName(e.entityId) ?? batteryName(e, device: perDevice[device?.id ?? ""] == 1 ? deviceName : nil)
            let area = (Devices.nonEmpty(entry?.areaId) ?? Devices.nonEmpty(device?.areaId)).flatMap { areas[$0] }
            let charge = JSCompare.parseFloat(e.state)
            return Battery(id: e.entityId, deviceId: device?.id, name: name,
                           room: area.flatMap { name.range(of: $0, options: .caseInsensitive) == nil ? $0 : nil },
                           charge: charge?.isFinite == true ? charge : nil)
        }
        .sorted { a, b in
            switch (a.charge, b.charge) {
            case (_?, nil): return true
            case (nil, _?): return false
            case let (x?, y?) where x != y: return x < y
            default:
                let c = JSCompare.locale(a.name, b.name, locale)
                return c == .orderedSame ? a.id < b.id : c == .orderedAscending
            }
        }
    }

    /// The device's name for a sensor that carries it in front ("Thermostat Bad Batterie"); a sensor with another name was
    /// named by hand and keeps it, without the English word "battery" as in the web. `device` nil: none, or several
    /// batteries on it.
    static func batteryName(_ e: HAEntity, device: String?) -> String {
        let full = spaced(e.friendlyName ?? tail(e.entityId))
        if let device, full == spaced(device) || full.hasPrefix(spaced(device) + " ") { return spaced(device) }
        let bare = full.replacingOccurrences(of: #"(?<![A-Za-z0-9_])battery(?![A-Za-z0-9_])"#, with: "", options: [.regularExpression, .caseInsensitive])
        let name = JSString.trim(bare.replacingOccurrences(of: "  ", with: " "))
        return name.isEmpty ? tail(e.entityId) : name
    }

    // MARK: Unavailable

    /// Everything that does not answer, sorted by what the person can do about it.
    public struct Unavailable: Equatable, Sendable {
        public struct Item: Equatable, Sendable, Identifiable {
            public var device: DeviceModel
            public var down: Int
            public var total: Int { device.entities.count }
            public var id: String { device.id }
        }

        public struct Room: Equatable, Sendable, Identifiable {
            public var id: String
            public var name: String
            public var devices: [Item]
        }

        public struct Integration: Equatable, Sendable, Identifiable {
            /// nil: Home Assistant does not say which
            public var platform: String?
            public var entityIds: [String]
            public var id: String { platform ?? "" }
        }

        /// devices of a room of which nothing answers
        public var rooms: [Room] = []
        /// devices of a room of which a part does not answer
        public var partly: [Item] = []
        /// everything without a room, the most first
        public var elsewhere: [Integration] = []

        public var devicesOut: Int { rooms.reduce(0) { $0 + $1.devices.count } }
        /// every entity, the number the tafel shows
        public var count: Int {
            rooms.reduce(0) { $0 + $1.devices.reduce(0) { $0 + $1.down } } + partly.reduce(0) { $0 + $1.down }
                + elsewhere.reduce(0) { $0 + $1.entityIds.count }
        }
    }

    /// `devices`: the home's devices where the caller has them already (`Devices.build`).
    public static func unavailable(_ entities: [String: HAEntity], _ registries: Registries, devices: [DeviceModel]? = nil,
                                   hidden: Set<String> = [], locale: Locale = .current) -> Unavailable {
        var out = Unavailable()
        var left = Set(entities.values.lazy.filter { $0.state == "unavailable" && !hidden.contains($0.entityId) }.map(\.entityId))
        guard !left.isEmpty else { return out }
        for d in devices ?? Devices.build(registries, hidden: hidden, locale: locale, entity: { entities[$0] }) {
            guard let areaId = d.areaId, let area = d.areaName else { continue }
            let down = d.entities.map(\.entityId).filter(left.contains)
            guard !down.isEmpty else { continue }
            left.subtract(down)
            let item = Unavailable.Item(device: d, down: down.count)
            if down.count < d.entities.count {
                out.partly.append(item)
            } else if let i = out.rooms.firstIndex(where: { $0.id == areaId }) {
                out.rooms[i].devices.append(item)
            } else {
                out.rooms.append(.init(id: areaId, name: area, devices: [item]))
            }
        }
        let platforms = Dictionary(registries.entities.map { ($0.entityId, $0.platform) }) { a, _ in a }
        out.elsewhere = Dictionary(grouping: left) { Devices.nonEmpty(platforms[$0] ?? nil) }
            .map { Unavailable.Integration(platform: $0.key, entityIds: $0.value.sorted()) }
            .sorted { $0.entityIds.count != $1.entityIds.count ? $0.entityIds.count > $1.entityIds.count : $0.id < $1.id }
        return out
    }

    // MARK: Helpers

    private static func deviceNames(_ r: Registries) -> [String: String] {
        Dictionary(r.devices.compactMap { d in
            (Devices.nonEmpty(d.nameByUser) ?? Devices.nonEmpty(d.name)).map { (d.id, $0) }
        }) { _, b in b }
    }

    private static func spaced(_ s: String) -> String { s.replacingOccurrences(of: "_", with: " ") }
    private static func tail(_ id: String) -> String { String(id.drop { $0 != "." }.dropFirst()) }
}
