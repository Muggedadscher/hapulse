import Foundation

/// One state interval: `state` held from `start` until the next point.
public struct HistoryPoint: Sendable, Hashable {
    public let state: String
    public let start: Date
    public init(state: String, start: Date) {
        self.state = state
        self.start = start
    }
}

/// One activity row: the entity changed to `state` at `when`.
public struct LogbookEntry: Sendable, Hashable {
    public let when: Date
    public let state: String
    public init(when: Date, state: String) {
        self.when = when
        self.state = state
    }
}

/// The time shown in the detail (web `HISTORY_RANGES`); the id is what the web stores in `detailHistoryRange`.
public enum HistoryRange: String, CaseIterable, Sendable, Hashable {
    case day = "24h", week = "7d", month = "30d"

    public var hours: Int {
        switch self {
        case .day: 24
        case .week: 7 * 24
        case .month: 30 * 24
        }
    }
    public var seconds: TimeInterval { Double(hours) * 3600 }
    /// The web's label on the segment.
    public var label: String {
        switch self {
        case .day: "24H"
        case .week: "7D"
        case .month: "30D"
        }
    }

    /// A stored id; an unknown one shows the day, as the web does.
    public init(stored: String?) { self = stored.flatMap(HistoryRange.init(rawValue:)) ?? .day }
}

/// History and activity of an entity: the answers of `history/history_during_period` and `logbook/get_events`
/// (packages/core/src/history.ts) and what the detail draws from them (`EntityDetailModal.tsx`).
public enum EntityHistory {
    // MARK: answers

    /// The compressed shape of the WebSocket (`s`, `lu` in seconds) and the REST shape, sorted by time.
    public static func parseStates(_ rows: JSONValue?) -> [HistoryPoint] {
        stableSorted((rows?.array ?? []).compactMap { r in
            guard r.object != nil, let state = r["s"]?.string ?? r["state"]?.string else { return nil }
            let when: Date? = if let lu = r["lu"]?.number { Date(timeIntervalSince1970: lu) }
                else if let s = r["last_updated"]?.string { ISO8601.parse(s) }
                else if let s = r["last_changed"]?.string { ISO8601.parse(s) } else { nil }
            return when.map { HistoryPoint(state: state, start: $0) }
        }, by: { $0.start < $1.start })
    }

    /// Only rows with a state (service calls and automations have none), newest first.
    public static func parseLogbook(_ rows: JSONValue?) -> [LogbookEntry] {
        stableSorted((rows?.array ?? []).compactMap { r in
            guard let when = r["when"]?.number, let state = r["state"]?.string else { return nil }
            return LogbookEntry(when: Date(timeIntervalSince1970: when), state: state)
        }, by: { $0.when > $1.when })
    }

    /// `sort` of Swift is not promised to keep equal times in order, the web's is.
    private static func stableSorted<T>(_ list: [T], by less: (T, T) -> Bool) -> [T] {
        list.enumerated().sorted { less($0.element, $1.element) || (!less($1.element, $0.element) && $0.offset < $1.offset) }.map(\.element)
    }

    // MARK: what to draw

    /// The number in a state, as JavaScript's `Number` reads it ("inf", "nan" and hex are words here).
    static func number(_ state: String) -> Double? {
        let s = state.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, s.allSatisfy({ $0.isASCII && ($0.isNumber || "+-.eE".contains($0)) }) else { return nil }
        return Double(s)
    }

    private static func missing(_ state: String) -> Bool { state == "unavailable" || state == "unknown" }

    /// A series of measured values (a chart), not of states (a bar).
    public static func isNumeric(_ points: [HistoryPoint]) -> Bool {
        let real = points.filter { !missing($0.state) }
        return !real.isEmpty && real.allSatisfy { number($0.state) != nil }
    }

    /// What `isNumeric` will say of this entity, before its history is there.
    public static func measures(_ e: HAEntity) -> Bool {
        missing(e.state) ? e.attributes["unit_of_measurement"]?.string?.isEmpty == false : number(e.state) != nil
    }

    public enum Tone: String, Sendable { case active, neutral, unavailable }

    /// States drawn as "off"; everything else is active (web `NEUTRAL_STATES`).
    private static let neutral: Set<String> = [
        "off", "closed", "idle", "standby", "paused", "locked", "disarmed", "not_home", "away", "clear", "ok", "dry", "docked", "none",
    ]

    public static func tone(_ state: String) -> Tone {
        missing(state) ? .unavailable : neutral.contains(state) ? .neutral : .active
    }

    public struct Segment: Sendable, Hashable {
        public let state: String
        public let from: Date, to: Date
        public var length: TimeInterval { to.timeIntervalSince(from) }
        public init(state: String, from: Date, to: Date) {
            self.state = state
            self.from = from
            self.to = to
        }
    }

    /// The states over the shown time, cut to it; the same state twice in a row is one stretch.
    public static func segments(_ points: [HistoryPoint], start: Date, end: Date) -> [Segment] {
        var out: [Segment] = []
        for (i, p) in points.enumerated() {
            let from = max(p.start, start), to = i + 1 < points.count ? min(points[i + 1].start, end) : end
            guard to > from else { continue }
            if let last = out.last, last.state == p.state, last.to == from {
                out[out.count - 1] = Segment(state: p.state, from: last.from, to: to)
            } else {
                out.append(Segment(state: p.state, from: from, to: to))
            }
        }
        return out
    }

    /// At most `count` stretches for drawing (a motion sensor changes thousands of times a month): the time is cut into
    /// slots; a slot with several states shows an active one, so a short event never disappears.
    public static func drawable(_ segments: [Segment], count: Int = 300) -> [Segment] {
        guard segments.count > count, count > 0, let start = segments.first?.from, let end = segments.last?.to, end > start else { return segments }
        let width = end.timeIntervalSince(start) / Double(count)
        func weight(_ s: Segment) -> Int { tone(s.state) == .active ? 2 : tone(s.state) == .neutral ? 1 : 0 }
        var best = [Segment?](repeating: nil, count: count)
        for s in segments {
            let a = min(count - 1, Int(s.from.timeIntervalSince(start) / width))
            let b = min(count - 1, max(a, Int((s.to.timeIntervalSince(start) / width).rounded(.up)) - 1))
            for i in a...b where best[i].map({ weight(s) > weight($0) }) ?? true { best[i] = s }
        }
        var out: [Segment] = []
        for (i, s) in best.enumerated() {
            guard let s else { continue }
            let from = start.addingTimeInterval(width * Double(i)), to = i == count - 1 ? end : start.addingTimeInterval(width * Double(i + 1))
            if let last = out.last, last.state == s.state, last.to == from { out[out.count - 1] = Segment(state: s.state, from: last.from, to: to) }
            else { out.append(Segment(state: s.state, from: from, to: to)) }
        }
        return out
    }

    public struct Value: Sendable, Hashable {
        public let time: Date
        public let value: Double
        public init(time: Date, value: Double) {
            self.time = time
            self.value = value
        }
    }

    /// The measured values, the first one moved to the start of the shown time. More than `count` of them are thinned
    /// out per slot to the lowest and highest, so peaks and the written minimum and maximum stay right. The last value
    /// holds until the end: a sensor that has nothing new to say has not stopped measuring.
    public static func values(_ points: [HistoryPoint], start: Date, end: Date, count: Int = 400) -> [Value] {
        var all = points.compactMap { p in number(p.state).map { Value(time: min(max(p.start, start), end), value: $0) } }
        if let last = all.last, last.time < end, points.last.map({ !missing($0.state) }) ?? false { all.append(Value(time: end, value: last.value)) }
        guard all.count > count, count >= 2, end > start else { return all }
        let slots = count / 2, width = end.timeIntervalSince(start) / Double(slots)
        var out: [Value] = []
        var i = 0
        while i < all.count {
            let slot = min(slots - 1, Int(all[i].time.timeIntervalSince(start) / width))
            var lo = i, hi = i, j = i
            while j < all.count, min(slots - 1, Int(all[j].time.timeIntervalSince(start) / width)) == slot {
                if all[j].value < all[lo].value { lo = j }
                if all[j].value > all[hi].value { hi = j }
                j += 1
            }
            out += lo == hi ? [all[lo]] : [all[min(lo, hi)], all[max(lo, hi)]]
            i = j
        }
        return out
    }

    // MARK: activity

    /// The rows under day titles, newest first.
    public static func days(_ entries: [LogbookEntry], calendar: Calendar = .current) -> [(day: Date, rows: [LogbookEntry])] {
        var out: [(day: Date, rows: [LogbookEntry])] = []
        for e in entries {
            let day = calendar.startOfDay(for: e.when)
            if out.last?.day == day { out[out.count - 1].rows.append(e) } else { out.append((day, [e])) }
        }
        return out
    }

    // MARK: demo

    /// The web's made-up past of a demo entity: the same every time, ending on `state` (`generateDemoHistory`).
    /// - Parameter other: the state it changes from and to; nil = a flat bar.
    static func demo(_ id: String, state: String, start: Date, end: Date) -> [HistoryPoint] {
        var rand = SeededRandom(id)
        if let current = number(state) {
            let spread = max(abs(current) * 0.15, 1)
            let step = max(end.timeIntervalSince(start) / 96, 300)
            var value = current + (rand.next() - 0.5) * spread
            var points: [HistoryPoint] = []
            var t = start
            while t < end {
                value += (rand.next() - 0.5) * spread * 0.4
                value += (current - value) * 0.08
                // rounds halves up like `Math.round`
                points.append(HistoryPoint(state: JSString.jsNumber((value * 10 + 0.5).rounded(.down) / 10), start: t))
                t += step
            }
            points.append(HistoryPoint(state: state, start: end.addingTimeInterval(-1)))
            return points
        }
        let other = counterpart(id, state)
        guard other != state else { return [HistoryPoint(state: state, start: start)] }
        var back: [HistoryPoint] = []
        var cursor = end
        var s = state
        while cursor > start {
            cursor -= (10 + rand.next() * 110) * 60
            back.append(HistoryPoint(state: s, start: max(cursor, start)))
            s = s == state ? other : state
        }
        return back.reversed()
    }

    private static func counterpart(_ id: String, _ state: String) -> String {
        switch id.split(separator: ".").first {
        case "binary_sensor", "switch", "light", "input_boolean", "fan": state == "on" ? "off" : "on"
        case "lock": state == "locked" ? "unlocked" : "locked"
        case "cover": state == "open" ? "closed" : "open"
        case "media_player": state == "playing" ? "idle" : "playing"
        case "person", "device_tracker": state == "home" ? "not_home" : "home"
        case "climate": state == "heat" ? "off" : "heat"
        case "alarm_control_panel": state == "disarmed" ? "armed_home" : "disarmed"
        default: state
        }
    }

    /// The web's small seeded generator (`seededRandom`, mulberry32).
    struct SeededRandom {
        private var a: UInt32
        init(_ seed: String) {
            var h: UInt32 = 1_779_033_703
            for c in seed.utf16 {
                h = (h ^ UInt32(c)) &* 3_432_918_353
                h = (h << 13) | (h >> 19)
            }
            a = h
        }
        mutating func next() -> Double {
            a = a &+ 0x6d2b_79f5
            var t = (a ^ (a >> 15)) &* (1 | a)
            t = (t &+ ((t ^ (t >> 7)) &* (61 | t))) ^ t
            return Double(t ^ (t >> 14)) / 4_294_967_296
        }
    }
}
