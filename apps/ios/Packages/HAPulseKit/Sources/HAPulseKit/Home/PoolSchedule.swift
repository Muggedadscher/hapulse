import Foundation

/// The pump's schedule (`switch.schedule_…` of the scheduler integration) as periods in which it is on, and back
/// (port of core `pool.ts`). The scheduler holds a day as slots without a gap, each switching the helper on or off, and
/// one set of them for all chosen days; on a day left out it does not switch at all.
extension Pool {
    /// Most periods a day in the editor, and the first one of an empty day.
    public static let maxPeriods = 10
    public static let firstPeriod = TimePeriod(from: "12:00", to: "14:00")

    public struct Schedule: Equatable, Sendable {
        public enum Repeat: String, Sendable { case `repeat`, single, pause }
        /// In the order of the week.
        public var days: [HeatingWeekday]
        /// When the pump is on: sorted, none touching another one.
        public var periods: [TimePeriod]
        /// What the scheduler does after a run; kept as it is.
        public var repeats: Repeat

        public init(days: [HeatingWeekday], periods: [TimePeriod], repeats: Repeat = .repeat) {
            self.days = days.sorted()
            self.periods = Pool.joined(periods)
            self.repeats = repeats
        }

        /// From the schedule's attributes (`parseScheduleAttributes`).
        public init(attributes a: [String: JSONValue]) {
            let actions = a["actions"]?.array ?? []
            var windows: [(Int, Int)] = []
            for (i, slot) in (a["timeslots"]?.array ?? []).enumerated() {
                guard i < actions.count, Pool.turnsOn(actions[i]) == true, let parts = slot.string?.split(separator: "-", omittingEmptySubsequences: false),
                      parts.count == 2, let start = BatteryControl.clock(String(parts[0])), let stop = BatteryControl.clock(String(parts[1])) else { continue }
                // 00:00 at the end is the end of the day
                windows.append((start, stop == 0 ? Pool.day : stop))
            }
            days = Self.days(a["weekdays"])
            periods = Pool.joined(windows)
            repeats = a["repeat_type"]?.string.flatMap(Repeat.init(rawValue:)) ?? .repeat
        }

        /// The scheduler's day words; nothing usable means every day (`parseWeekdays`).
        static func days(_ v: JSONValue?) -> [HeatingWeekday] {
            var out = Set<HeatingWeekday>()
            for token in v?.array ?? [] {
                switch JSString.of(token).lowercased() {
                case "daily": out.formUnion(HeatingWeekday.allCases)
                case "workday": out.formUnion(HeatingWeekday.allCases.prefix(5))
                case "weekend": out.formUnion(HeatingWeekday.allCases.suffix(2))
                case let t: if let d = HeatingWeekday.allCases.first(where: { $0.schedulerToken == t }) { out.insert(d) }
                }
            }
            return out.isEmpty ? HeatingWeekday.allCases : out.sorted()
        }

        /// Minutes a day the schedule is on.
        public var minutes: Int { periods.reduce(0) { $0 + TimePeriods.length($1) } }

        /// The data of `scheduler.edit` (`savePoolSchedule`): the service reads its schedule from the data, not from a target.
        func editData(_ schedule: String, switches entity: String) -> [String: JSONValue] {
            ["entity_id": .string(schedule),
             "weekdays": .array(days.count == 7 ? ["daily"] : days.map { .string($0.schedulerToken) }),
             "timeslots": .array(Pool.timeslots(periods, entity)),
             "repeat_type": .string(repeats.rawValue)]
        }
    }

    /// Whether a slot's action switches on; nil when it names no service.
    static func turnsOn(_ action: JSONValue?) -> Bool? {
        guard let s = action?["service"]?.string else { return nil }
        return s == "turn_on" || s.hasSuffix(".turn_on")
    }

    /// Sorted, periods that touch or overlap as one: the scheduler keeps no border between two "on" slots.
    public static func joined(_ periods: [TimePeriod]) -> [TimePeriod] {
        joined(periods.map { (TimePeriods.minutes($0.from), TimePeriods.minutes($0.to)) })
    }

    static func joined(_ windows: [(Int, Int)]) -> [TimePeriod] {
        var out: [(Int, Int)] = []
        func clamp(_ m: Int) -> Int { max(0, min(day, m)) }
        for w in windows.map({ (clamp($0.0), clamp($0.1)) }).filter({ $0.1 > $0.0 }).sorted(by: { $0.0 < $1.0 }) {
            if let last = out.last, w.0 <= last.1 { out[out.count - 1].1 = max(last.1, w.1) } else { out.append(w) }
        }
        return out.map { TimePeriod(from: TimePeriods.time($0.0), to: TimePeriods.time($0.1)) }
    }

    /// The whole day as slots without a gap, on within the periods and off between them (`buildScheduleTimeslots`).
    static func timeslots(_ periods: [TimePeriod], _ entity: String) -> [JSONValue] {
        var slots: [(from: Int, to: Int, on: Bool)] = []
        var at = 0
        for p in joined(periods) {
            let from = TimePeriods.minutes(p.from), to = TimePeriods.minutes(p.to)
            if from > at { slots.append((at, from, false)) }
            slots.append((from, to, true))
            at = to
        }
        if at < day { slots.append((at, day, false)) }
        return slots.map { s in
            .object(["start": .string(BatteryControl.hhmm(s.from)), "stop": .string(BatteryControl.hhmm(s.to)),
                     "actions": .array([.object(["service": .string("input_boolean.turn_\(s.on ? "on" : "off")"), "entity_id": .string(entity)])])])
        }
    }

    /// The edited schedule of an open editor (web `PoolTimesPage`): taken once when it opens, so what Home Assistant
    /// reports meanwhile does not reset it.
    public struct ScheduleDraft: Equatable, Sendable {
        /// The schedule as it was read.
        public let start: Schedule
        public private(set) var days: [HeatingWeekday]
        /// Sorted; touching periods stay apart until saved.
        public var periods: [TimePeriod]

        public init(_ s: Schedule) {
            start = s
            days = s.days
            periods = s.periods
        }

        public mutating func toggle(_ day: HeatingWeekday) {
            days = days.contains(day) ? days.filter { $0 != day } : (days + [day]).sorted()
        }

        /// The periods with one more; nil when there is no room.
        public var added: [TimePeriod]? { TimePeriods.add(periods, max: Pool.maxPeriods, first: Pool.firstPeriod) }

        /// What would be saved.
        public var result: Schedule { Schedule(days: days, periods: periods, repeats: start.repeats) }
        /// Without a change there is nothing to send (`poolTimesChanged`).
        public var changed: Bool { result != start }
        /// Home Assistant's scheduler needs a day.
        public var valid: Bool { !days.isEmpty }
    }

    // MARK: runtime per day

    /// Days the chart asks for; older ones than Home Assistant keeps are left out.
    public static let chartDays = 14

    public struct DayRuntime: Equatable, Sendable, Identifiable {
        /// Local midnight.
        public var start: Date
        /// The day's runtime in the sensor's unit.
        public var value: Double
        /// false: nothing is known of the day (which is not the same as "did not run").
        public var hasData: Bool
        public var id: Date { start }

        public init(start: Date, value: Double, hasData: Bool) {
            self.start = start
            self.value = value
            self.hasData = hasData
        }
    }

    /// Local midnights of the last `days` calendar days, oldest first (`poolDayStarts`).
    static func dayStarts(_ now: Date, days: Int, calendar: Calendar = .current) -> [Date] {
        let ms = Int64((now.timeIntervalSince1970 * 1000).rounded(.down))
        return (0..<days).reversed().map { Date(timeIntervalSince1970: Double(BatteryHistory.localHour(ms, -24 * $0, calendar)) / 1000) }
    }

    /// The sensor counts up through the day and starts anew at midnight: a day's highest reading is its runtime
    /// (`dailyRuntimeBars`).
    static func runtimes(_ points: [BatteryHistory.Point], dayStarts: [Date]) -> [DayRuntime] {
        let starts = dayStarts.map { Int64(($0.timeIntervalSince1970 * 1000).rounded()) }
        return dayStarts.indices.map { i in
            let end = i + 1 < starts.count ? starts[i + 1] : .max
            let values = points.filter { $0.t >= starts[i] && $0.t < end }.map(\.v)
            return DayRuntime(start: dayStarts[i], value: max(0, values.max() ?? 0), hasData: !values.isEmpty)
        }
    }
}

extension HeatingWeekday {
    /// "mon", as the scheduler writes it.
    var schedulerToken: String { String(rawValue.prefix(3)) }
}
