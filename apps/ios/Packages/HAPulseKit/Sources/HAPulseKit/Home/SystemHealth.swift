import Foundation

/// The home's health as the web shows it at the top of Devices and in the sidebar (port of `useSystemHealth.ts` with the
/// metrics of `systemMonitor.ts`).
public struct SystemHealth: Equatable, Sendable {
    public enum Level: String, Sendable { case healthy, warning, critical, unknown }

    public var level: Level
    /// The text key of the title, `count` for the two that count something.
    public var titleKey: String
    public var count: Int?

    public func title(_ l: Localizer) -> String { l.t(titleKey, count.map { ["count": .number(Double($0))] }) }

    /// CPU, memory and disk of the System Monitor integration, then unavailable entities, then batteries at 20 % or less.
    /// Hidden entities do not count for the last two.
    public init(_ entities: [String: HAEntity], registries: Registries, hidden: Set<String> = []) {
        let (cpu, memory, disk) = Self.metrics(entities, registries)
        let load = [cpu, memory, disk].map { $0.flatMap { JSCompare.parseFloat($0.state) } }
        let critical = load.contains { $0 ?? 0 > 90 }
        let warning = load[0] ?? 0 > 75 || load[1] ?? 0 > 80 || load[2] ?? 0 > 80
        var unavailable = 0, low = 0
        for (id, e) in entities where !hidden.contains(id) {
            if e.state == "unavailable" { unavailable += 1 }
            if e.domain == "sensor", e.attributes["device_class"]?.string == "battery",
               let v = JSCompare.parseFloat(e.state), v <= 20 { low += 1 }
        }
        let known = load.contains { $0 != nil }
        level = critical ? .critical : warning || unavailable > 0 || low > 0 ? .warning : known ? .healthy : .unknown
        let name = critical ? "critical" : warning ? "warning" : unavailable > 0 ? "unavailable" : low > 0 ? "lowBattery"
            : known ? "healthy" : "unknown"
        titleKey = "nav.systemStatus.\(name)"
        count = unavailable > 0 ? unavailable : low > 0 ? low : nil
    }

    /// The three figures, found by the integration's own keys, which are never translated; the entity id is the last
    /// resort. Of several disks the shortest id is the root. Ties go by id (the web: Home Assistant's order).
    static func metrics(_ entities: [String: HAEntity], _ registries: Registries) -> (cpu: HAEntity?, memory: HAEntity?, disk: HAEntity?) {
        let own = registries.entities.filter { $0.platform == "systemmonitor" }
            .compactMap { r in entities[r.entityId].map { (key: r.translationKey ?? r.uniqueId ?? r.entityId, entity: $0) } }
            .sorted { $0.entity.entityId.utf16.lexicographicallyPrecedes($1.entity.entityId.utf16) }
        func pick(_ key: String, not: String? = nil) -> HAEntity? {
            // `min(by:)` keeps the first of equal ones, like a stable sort
            own.filter { $0.key == key }.min { $0.entity.entityId.utf16.count < $1.entity.entityId.utf16.count }?.entity
                ?? own.first { $0.entity.entityId.contains(key) && !(not.map($0.entity.entityId.contains) ?? false) }?.entity
        }
        return (pick("processor_use", not: "nice"), pick("memory_use_percent"), pick("disk_use_percent"))
    }
}
