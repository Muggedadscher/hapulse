import Foundation

/// What started a run, read from Home Assistant's logbook ("state of binary_sensor.hall_motion").
public enum AutomationTrigger: Hashable, Sendable {
    case entity(String)
    case time
    case sun
    /// Home Assistant started or stopped
    case system
    /// something else, or Home Assistant did not say (started by hand, by a script)
    case other

    init(source: String?) {
        guard let source else { self = .other; return }
        // "state of X", "numeric state of X", "X via template", "time set in X"
        let words = source.split(whereSeparator: \.isWhitespace)
        if let id = words.first(where: { $0.wholeMatch(of: #/[a-z][a-z0-9_]*\.[a-z0-9_]+/#) != nil }) {
            self = id == "sun.sun" ? .sun : .entity(String(id))
            return
        }
        let s = source.lowercased()
        if s == "time" || s.hasPrefix("time ") { self = .time
        } else if s.hasPrefix("sun") { self = .sun
        } else if s.hasPrefix("home assistant") { self = .system
        } else { self = .other }
    }

    /// The Lucide symbol; `entity`: the one that started it, as far as Home Assistant still has it.
    public func icon(_ entity: HAEntity?) -> String {
        switch self {
        case .time: return "clock"
        case .sun: return "sun"
        case .system: return "power"
        case .other: return "workflow"
        case .entity(let id):
            if id.hasPrefix("schedule.") { return "calendar-clock" }
            if id.hasPrefix("automation.") { return "workflow" }
            guard let entity else { return "activity" }
            if entity.domain == "binary_sensor", let dc = entity.attributes["device_class"]?.string,
               dc == "motion" || dc == "occupancy" { return "footprints" }
            return EntityDisplay.icon(entity)
        }
    }
}

public struct AutomationRun: Equatable, Sendable {
    public var id: String
    public var when: Date
    /// nil: seen live, Home Assistant's logbook has not told yet
    public var trigger: AutomationTrigger?
}

public enum AutomationRuns {
    /// The runs in the answer of `logbook/get_events`, newest first. Switching an automation on or off is a row too, it
    /// carries a state and is no run.
    static func parse(_ rows: JSONValue?) -> [AutomationRun] {
        (rows?.array ?? []).compactMap { r in
            guard let id = r["entity_id"]?.string, id.hasPrefix("automation."), r["state"]?.string == nil,
                  let when = r["when"]?.number else { return nil }
            return AutomationRun(id: id, when: Date(timeIntervalSince1970: when), trigger: AutomationTrigger(source: r["source"]?.string))
        }.sorted(by: newestFirst)
    }

    static func newestFirst(_ a: AutomationRun, _ b: AutomationRun) -> Bool { a.when == b.when ? a.id < b.id : a.when > b.when }

    /// Runs per hour of the day (24 values). On the day the clock goes back both hours 2 count as one.
    public static func hours(_ runs: [AutomationRun], calendar: Calendar) -> [Int] {
        var out = Array(repeating: 0, count: 24)
        for r in runs { out[calendar.component(.hour, from: r.when)] += 1 }
        return out
    }

    /// One automation within an hour.
    public struct Row: Equatable, Sendable, Identifiable {
        public var id: String
        public var count: Int
        public var last: Date
        /// of the last run
        public var trigger: AutomationTrigger?
    }

    public struct Hour: Equatable, Sendable, Identifiable {
        public var hour: Int
        public var count: Int
        /// latest first
        public var rows: [Row]
        public var id: Int { hour }
        /// The automation that ran most in this hour.
        public var most: Row? { rows.max { ($0.count, $0.last) < ($1.count, $1.last) } }
    }

    /// The day by hour, latest first, hours without a run left out. `runs`: newest first, of one day.
    public static func byHour(_ runs: [AutomationRun], calendar: Calendar) -> [Hour] {
        var out: [Hour] = []
        for r in runs {
            let h = calendar.component(.hour, from: r.when)
            if out.last?.hour != h { out.append(Hour(hour: h, count: 0, rows: [])) }
            let at = out.count - 1
            out[at].count += 1
            if let i = out[at].rows.firstIndex(where: { $0.id == r.id }) {
                out[at].rows[i].count += 1
            } else {
                out[at].rows.append(Row(id: r.id, count: 1, last: r.when, trigger: r.trigger))
            }
        }
        return out
    }

    /// What started these runs, most often first, equal ones by their latest run. Runs still without a trigger are left out.
    public static func triggers(_ runs: [AutomationRun]) -> [(trigger: AutomationTrigger, count: Int)] {
        var count: [AutomationTrigger: Int] = [:], order: [AutomationTrigger] = []
        for r in runs {
            guard let t = r.trigger else { continue }
            if count[t] == nil { order.append(t) }
            count[t, default: 0] += 1
        }
        return order.enumerated().sorted {
            let a = count[$0.element] ?? 0, b = count[$1.element] ?? 0
            return a == b ? $0.offset < $1.offset : a > b
        }.map { ($0.element, count[$0.element] ?? 0) }
    }
}
