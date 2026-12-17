import Foundation

/// A day of the week as Home Assistant's schedule names it, Monday first.
public enum HeatingWeekday: String, CaseIterable, Sendable, Comparable {
    case monday, tuesday, wednesday, thursday, friday, saturday, sunday
    /// 0 = Monday
    public var index: Int { Self.allCases.firstIndex(of: self)! }
    public static func < (a: Self, b: Self) -> Bool { a.index < b.index }

    /// The weekday of `date` in `calendar`.
    public init(_ date: Date, calendar: Calendar = .current) {
        self = Self.allCases[(calendar.component(.weekday, from: date) + 5) % 7]
    }
}

/// The comfort periods of every weekday, each list sorted by `from`.
public struct HeatingWeek: Equatable, Sendable {
    private var days: [HeatingWeekday: [TimePeriod]] = [:]
    public init() {}
    public subscript(day: HeatingWeekday) -> [TimePeriod] {
        get { days[day] ?? [] }
        set { days[day] = newValue }
    }
    public static func == (a: Self, b: Self) -> Bool { HeatingWeekday.allCases.allSatisfy { a[$0] == b[$0] } }
}

/// The entities behind one room's heating plan.
public struct HeatingPlanEntities: Equatable, Sendable {
    public var areaId: String
    /// `automation.*`: the plan is on while it is on.
    public var automation: String
    /// `schedule.*`: comfort while on, eco while off.
    public var schedule: String?
    /// `input_number.*_komfort` (or `_comfort`).
    public var comfort: String?
    /// `input_number.*_eco`.
    public var eco: String?
    /// The room's `climate.*` entities.
    public var thermostats: [String]
}

/// Heating plan per room (port of `heatingPlan.ts` and `heatingEdit.ts`; setup and the way through Home Assistant:
/// docs/HEIZPLAN.md). Times are wall-clock `HH:MM` in Home Assistant's time zone, the end of a day is `24:00`; like
/// the web, the status line uses the device's clock and assumes both run in the same zone.
public enum HeatingPlans {
    /// The automation that writes a schedule for any user. Has no label and no area.
    public static let saveAutomation = "automation.heizplan_speichern"
    /// Most comfort periods per day the save automation accepts.
    public static let maxBlocks = 10
    /// A first comfort period for a day without one.
    public static let newDayBlock = TimePeriod(from: "06:00", to: "22:00")

    /// The plans by area id. A room has one when an automation with the label sits in its area; schedule and helpers
    /// are optional. Disabled entries are ignored, hidden ones count. Several of a kind: the first by entity id.
    public static func find(_ registries: Registries) -> [String: HeatingPlanEntities] {
        var deviceAreas: [String: String?] = [:]
        for d in registries.devices { deviceAreas[d.id] = d.areaId }
        var byArea: [String: [String]] = [:]
        var thermostats: [String: [String]] = [:]
        let english = Locale(identifier: "en")
        for e in registries.entities.sorted(by: { JSCompare.locale($0.entityId, $1.entityId, english) == .orderedAscending })
        where e.disabledBy == nil {
            guard let area = Rooms.areaId(of: e, deviceAreas: deviceAreas) else { continue }
            if Rooms.isHeatingPlanEntry(e) { byArea[area, default: []].append(e.entityId) }
            else if Rooms.domainOf(e.entityId) == "climate" { thermostats[area, default: []].append(e.entityId) }
        }
        var plans: [String: HeatingPlanEntities] = [:]
        for (area, ids) in byArea {
            guard let automation = ids.first(where: { Rooms.domainOf($0) == "automation" && $0 != saveAutomation }) else { continue }
            let helpers = ids.filter { Rooms.domainOf($0) == "input_number" }
            plans[area] = HeatingPlanEntities(
                areaId: area, automation: automation, schedule: ids.first { Rooms.domainOf($0) == "schedule" },
                comfort: helpers.first { $0.hasSuffix("_komfort") || $0.hasSuffix("_comfort") },
                eco: helpers.first { $0.hasSuffix("_eco") }, thermostats: thermostats[area] ?? [])
        }
        return plans
    }

    // MARK: times and schedules

    /// A time from Home Assistant as `HH:MM`: seconds are cut, `24:00:00` and `23:59:59.999999` become `24:00`.
    public static func normalizeTime(_ value: JSONValue?) -> String? {
        guard let s = value?.string, let m = JSString.trim(s).wholeMatch(of: /([0-9]{1,2}):([0-9]{2})(?::([0-9]{2})(?:\.[0-9]+)?)?/),
              let h = Int(m.1), let min = Int(m.2) else { return nil }
        let sec = m.3.flatMap { Int($0) } ?? 0
        if h == 24, min == 0, sec == 0 { return "24:00" }
        if h > 23 || min > 59 || sec > 59 { return nil }
        if h == 23, min == 59, sec == 59 { return "24:00" }
        return TimePeriods.time(h * 60 + min)
    }

    /// The week from a `schedule.get_schedule` response. A day Home Assistant leaves out has no periods; nil when the
    /// entity is missing or a period cannot be read, so the UI says "not available" instead of showing a wrong plan.
    public static func parseWeek(_ response: JSONValue?, _ scheduleId: String) -> HeatingWeek? {
        guard let raw = response?[scheduleId], raw.object != nil else { return nil }
        var week = HeatingWeek()
        for day in HeatingWeekday.allCases {
            guard let value = raw[day.rawValue] else { continue }
            guard let list = value.array else { return nil }
            var blocks: [TimePeriod] = []
            for item in list {
                guard let from = normalizeTime(item["from"]), let to = normalizeTime(item["to"]), from != "24:00" else { return nil }
                // shorter than a minute is empty once the seconds are cut: left out
                if TimePeriods.minutes(from) < TimePeriods.minutes(to) { blocks.append(TimePeriod(from: from, to: to)) }
            }
            week[day] = TimePeriods.sorted(blocks)
        }
        return week
    }

    /// true when the save automation accepts these periods (mirrors its check): `HH:MM`, `from` before `to`, no
    /// overlap (touching is fine), at most `maxBlocks`.
    public static func valid(_ blocks: [TimePeriod]) -> Bool {
        if blocks.count > maxBlocks { return false }
        var end = 0
        for b in TimePeriods.sorted(blocks) {
            guard b.from.wholeMatch(of: /([01][0-9]|2[0-3]):[0-5][0-9]/) != nil,
                  b.to.wholeMatch(of: /([01][0-9]|2[0-3]):[0-5][0-9]|24:00/) != nil else { return false }
            let from = TimePeriods.minutes(b.from), to = TimePeriods.minutes(b.to)
            if from >= to || from < end { return false }
            end = to
        }
        return true
    }

    /// true when `actual` has the periods of `expected` on each of `days`.
    public static func matches(_ expected: HeatingWeek, _ actual: HeatingWeek, _ days: [HeatingWeekday]) -> Bool {
        days.allSatisfy { TimePeriods.same(expected[$0], actual[$0]) }
    }

    /// `variables.tage` for the save automation: `days` in week order, each with its sorted periods.
    public static func saveDays(_ week: HeatingWeek, _ days: [HeatingWeekday]) -> JSONValue {
        .array(HeatingWeekday.allCases.filter(days.contains).map { day in
            .object(["tag": .string(day.rawValue), "bloecke": .array(TimePeriods.sorted(week[day]).map {
                .object(["from": .string($0.from), "to": .string($0.to)])
            })])
        })
    }

    /// Days with the same periods, as the window lists them.
    public struct DayGroup: Equatable, Sendable {
        public var days: [HeatingWeekday]
        public var blocks: [TimePeriod]
    }

    public enum GroupKind: String, Sendable { case daily, weekdays, weekend, custom }

    /// The week as groups of days with equal periods, ordered by their first day.
    public static func dayGroups(_ week: HeatingWeek) -> [DayGroup] {
        var groups: [DayGroup] = []
        for day in HeatingWeekday.allCases {
            let blocks = TimePeriods.sorted(week[day])
            if let i = groups.firstIndex(where: { $0.blocks == blocks }) { groups[i].days.append(day) }
            else { groups.append(DayGroup(days: [day], blocks: blocks)) }
        }
        return groups
    }

    public static func groupKind(_ days: [HeatingWeekday]) -> GroupKind {
        switch Set(days) {
        case Set(HeatingWeekday.allCases): .daily
        case Set(HeatingWeekday.allCases.prefix(5)): .weekdays
        case [.saturday, .sunday]: .weekend
        default: .custom
        }
    }

    // MARK: editing

    /// What the times page edits: the chosen days and the periods they get.
    public struct Draft: Equatable, Hashable, Sendable {
        public var days: [HeatingWeekday]
        public var blocks: [TimePeriod]
        /// The periods are a proposal that Home Assistant does not hold yet: ✓ saves them also when nothing was touched.
        public var proposed: Bool
        public init(days: [HeatingWeekday], blocks: [TimePeriod], proposed: Bool = false) {
            self.days = days
            self.blocks = blocks
            self.proposed = proposed
        }

        /// Whether there is something to save, or to lose.
        public func edited(_ days: [HeatingWeekday], _ blocks: [TimePeriod]) -> Bool {
            proposed || days != self.days || !TimePeriods.same(blocks, self.blocks)
        }
    }

    /// A group's days and periods, or for "times for other days" the days without a comfort period with a first one.
    public static func draft(_ week: HeatingWeek, _ group: DayGroup?) -> Draft {
        if let group { return Draft(days: group.days, blocks: group.blocks) }
        return Draft(days: HeatingWeekday.allCases.filter { week[$0].isEmpty }, blocks: [newDayBlock], proposed: true)
    }

    public static func addBlock(_ blocks: [TimePeriod]) -> [TimePeriod]? {
        TimePeriods.add(blocks, max: maxBlocks, first: newDayBlock)
    }

    /// The week with `blocks` on each of `days`; the other days keep theirs.
    public static func week(_ week: HeatingWeek, days: [HeatingWeekday], blocks: [TimePeriod]) -> HeatingWeek {
        var next = week
        for d in days { next[d] = blocks }
        return next
    }

    /// Of `days`, those whose periods would change with `blocks`, in week order.
    public static func changedDays(_ week: HeatingWeek, _ days: [HeatingWeekday], _ blocks: [TimePeriod]) -> [HeatingWeekday] {
        HeatingWeekday.allCases.filter { days.contains($0) && !TimePeriods.same(week[$0], blocks) }
    }

    // MARK: status line

    public enum Phase: String, Sendable { case off, window, comfort, eco, unknown }

    /// When the current phase ends: a wall-clock time `dayOffset` days from today.
    public struct Until: Equatable, Sendable {
        public var time: String
        public var dayOffset: Int
        public var weekday: HeatingWeekday
    }

    public struct Status: Equatable, Sendable {
        public var phase: Phase
        /// nil when the phase does not end or the end is unknown
        public var until: Until?
    }

    /// What the plan does now and until when. The phase follows the schedule entity (what the automation acts on);
    /// the end comes from the periods or, when they are not loaded or do not fit that state, from `next_event`.
    public static func status(automationOn: Bool, scheduleOn: Bool?, windowOpen: Bool = false, week: HeatingWeek?,
                              nextEvent: String? = nil, now: Date, calendar: Calendar = .current) -> Status {
        if !automationOn { return Status(phase: .off) }
        if windowOpen { return Status(phase: .window) }
        let day = HeatingWeekday(now, calendar: calendar).index
        let c = calendar.dateComponents([.hour, .minute, .second], from: now)
        let minute = Double((c.hour ?? 0) * 60 + (c.minute ?? 0)) + Double(c.second ?? 0) / 60
        let inBlock = week.flatMap { blockAt($0, day, minute) }
        guard let on = scheduleOn ?? week.map({ _ in inBlock != nil }) else { return Status(phase: .unknown) }
        let phase: Phase = on ? .comfort : .eco
        if let week {
            if on, let inBlock { return Status(phase: phase, until: comfortEnd(week, day, inBlock)) }
            if !on, inBlock == nil { return Status(phase: phase, until: ecoEnd(week, day, minute)) }
        }
        return Status(phase: phase, until: until(iso: nextEvent, now: now, calendar: calendar))
    }

    private static func dayBlocks(_ week: HeatingWeek, _ day: Int) -> [TimePeriod] {
        TimePeriods.sorted(week[HeatingWeekday.allCases[day % 7]].filter { TimePeriods.length($0) > 0 })
    }

    private static func blockAt(_ week: HeatingWeek, _ day: Int, _ minute: Double) -> TimePeriod? {
        dayBlocks(week, day).first { Double(TimePeriods.minutes($0.from)) <= minute && minute < Double(TimePeriods.minutes($0.to)) }
    }

    private static func until(_ day: Int, _ offset: Int, _ minutes: Int) -> Until {
        Until(time: TimePeriods.time(minutes), dayOffset: offset, weekday: HeatingWeekday.allCases[(day + offset) % 7])
    }

    /// The end of the comfort run that `block` (today) belongs to; nil when it never ends.
    private static func comfortEnd(_ week: HeatingWeek, _ day: Int, _ block: TimePeriod) -> Until? {
        var offset = 0
        var end = TimePeriods.minutes(block.to)
        while true {
            if end < TimePeriods.day {
                guard let next = dayBlocks(week, day + offset).first(where: { TimePeriods.minutes($0.from) == end }) else {
                    return until(day, offset, end)
                }
                end = TimePeriods.minutes(next.to)
                continue
            }
            guard let first = dayBlocks(week, day + offset + 1).first(where: { TimePeriods.minutes($0.from) == 0 }) else {
                return until(day, offset, end)
            }
            offset += 1
            if offset > 7 { return nil } // comfort without a gap all week
            end = TimePeriods.minutes(first.to)
        }
    }

    /// The start of the next period after `minute` today; nil when the week has none.
    private static func ecoEnd(_ week: HeatingWeek, _ day: Int, _ minute: Double) -> Until? {
        for offset in 0...7 {
            for b in dayBlocks(week, day + offset) {
                let from = TimePeriods.minutes(b.from)
                if offset > 0 || Double(from) > minute { return until(day, offset, from) }
            }
        }
        return nil
    }

    /// `next_event` as an end on the device's clock; midnight counts as `24:00` of the day before.
    private static func until(iso: String?, now: Date, calendar: Calendar) -> Until? {
        guard let iso, let at = JSDate.parse(iso), at > now else { return nil }
        var offset = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: at)).day ?? 0
        let c = calendar.dateComponents([.hour, .minute], from: at)
        var minutes = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        if minutes == 0, offset > 0 {
            offset -= 1
            minutes = TimePeriods.day
        }
        return until(HeatingWeekday(now, calendar: calendar).index, offset, minutes)
    }

    // MARK: the room around the plan

    /// The room's window and door contacts (binary sensors of class window, door or opening).
    public static func windowSensors(_ ids: [String], _ entity: (String) -> HAEntity?) -> [String] {
        ids.filter { id in
            Rooms.domainOf(id) == "binary_sensor"
                && ["window", "door", "opening"].contains(entity(id)?.attributes["device_class"]?.string ?? "")
        }
    }

    /// How long after the last change of the plan (or a window) a thermostat may still differ from it.
    public static let followGrace: TimeInterval = 3 * 60

    /// true when a thermostat does not hold what the plan wants, longer than the grace time after the last change.
    /// Only while comfort or eco runs; an unavailable thermostat says nothing. Half the thermostat's step is allowed.
    public static func deviates(phase: Phase, expected: Double?, thermostats: [HAEntity?], changedAt: Date, now: Date) -> Bool {
        guard phase == .comfort || phase == .eco, let expected, expected.isFinite,
              now.timeIntervalSince(changedAt) >= followGrace else { return false }
        return thermostats.contains { t in
            guard let t, t.state != "unavailable", t.state != "unknown" else { return false }
            if t.state == "off" { return true }
            guard let target = t.attributes["temperature"]?.number else { return false }
            return abs(target - expected) > (t.attributes["target_temp_step"]?.number ?? 0.5) / 2 + 0.01
        }
    }

    // MARK: temperature helpers

    /// A temperature helper (`input_number`) with its range.
    public struct Helper: Equatable, Sendable {
        public var id: String
        public var value: Double?
        public var min: Double
        public var max: Double
        public var step: Double
        public var unit: String

        public init?(_ e: HAEntity?) {
            guard let e else { return nil }
            func num(_ key: String, _ fallback: Double) -> Double {
                switch e.attributes[key] {
                case .number(let n)? where n.isFinite: n
                case .string(let s)?: Double(s.trimmingCharacters(in: .whitespaces)) ?? fallback
                default: fallback
                }
            }
            id = e.entityId
            value = JSCompare.parseFloat(e.state).flatMap { $0.isFinite ? $0 : nil }
            min = num("min", 5)
            max = num("max", 30)
            step = num("step", 0.5)
            let u = e.attributes["unit_of_measurement"]?.string
            unit = u?.isEmpty == false ? u! : "°C"
        }

        /// A stepper value on the helper's grid, within its range (`stepHeatingValue`).
        public func stepped(_ value: Double, _ delta: Double) -> Double {
            let grid = step > 0 ? step : 0.5
            let next = ((value + delta * grid) / grid + 0.5).rounded(.down) * grid
            return Swift.min(max, Swift.max(min, (next * 100).rounded() / 100))
        }
    }
}
