import Foundation

/// How the heating plan's times, lengths and days read in the app's language (web `heatingFormat.ts`,
/// `HeatingStatus.tsx`). Times come as `HH:MM`, the end of a day as `24:00`; they are shown with the locale's clock,
/// where a 24-hour one keeps `24:00`.
public struct HeatingText: Sendable {
    let l: Localizer
    let locale: Locale

    public init(_ l: Localizer) {
        self.l = l
        locale = Locale(identifier: l.locale.rawValue)
    }

    /// The names and times are those of fixed wall-clock values: any one time zone does.
    private static let gmt = TimeZone(secondsFromGMT: 0)!
    /// Monday, 5 January 2026, 00:00.
    private static let monday = Date(timeIntervalSince1970: 1_767_571_200)

    private func style(_ s: Date.FormatStyle) -> Date.FormatStyle {
        var s = s.locale(locale)
        s.timeZone = Self.gmt
        return s
    }

    public func time(_ t: String) -> String {
        let m = TimePeriods.minutes(t)
        let text = Self.monday.addingTimeInterval(Double(m % 1440) * 60).formatted(style(.dateTime.hour().minute()))
        let clock = locale.hourCycle
        guard m >= 1440, clock == .zeroToTwentyThree || clock == .oneToTwentyFour else { return text }
        return text.replacing(/^0?0/, with: "24")
    }

    /// "06:00–08:30"
    public func range(_ p: TimePeriod) -> String { "\(time(p.from))–\(time(p.to))" }

    /// "06:00–08:30, 16:30–22:00"
    public func ranges(_ p: [TimePeriod]) -> String { p.map(range).joined(separator: ", ") }

    /// "14 Std. 30 Min."; a part that is zero is left out, except the minutes of a period under an hour.
    public func duration(_ p: TimePeriod) -> String { durationParts(p).joined(separator: " ") }

    /// The same as its one or two parts, which stand under each other in the ring (web `periodDurationParts`).
    public func durationParts(_ p: TimePeriod) -> [String] {
        let total = TimePeriods.length(p)
        // `Duration`, not `Measurement`: its format style exists in the Linux Foundation too (CI)
        func part(_ minutes: Int, _ unit: Duration.UnitsFormatStyle.Unit) -> String {
            Duration.seconds(minutes * 60).formatted(.units(allowed: [unit], width: .abbreviated).locale(locale))
        }
        let (h, m) = (total / 60, total % 60)
        if h == 0 { return [part(m, .minutes)] }
        return m == 0 ? [part(h * 60, .hours)] : [part(h * 60, .hours), part(m, .minutes)]
    }

    public enum Width: Sendable { case long, short, narrow }

    /// "Montag", "Mo", "M"
    public func day(_ d: HeatingWeekday, _ width: Width) -> String {
        let symbol: Date.FormatStyle.Symbol.Weekday = switch width { case .long: .wide; case .short: .abbreviated; case .narrow: .narrow }
        return Self.monday.addingTimeInterval(Double(d.index) * 86_400).formatted(style(.dateTime.weekday(symbol)))
    }

    /// The short name on a day's chip, without an abbreviation's dot.
    public func chip(_ d: HeatingWeekday) -> String {
        let s = day(d, .short)
        return s.hasSuffix(".") ? String(s.dropLast()) : s
    }

    /// "Täglich", "Werktags", "Wochenende", one long name, or short ones in a list.
    public func days(_ days: [HeatingWeekday]) -> String {
        switch HeatingPlans.groupKind(days) {
        case .daily: l.t("heatingPlan.group.daily")
        case .weekdays: l.t("heatingPlan.group.weekdays")
        case .weekend: l.t("heatingPlan.group.weekend")
        case .custom: days.count == 1 ? day(days[0], .long) : days.map { day($0, .short) }.joined(separator: ", ")
        }
    }

    /// Short names in week order, three and more in a row as a span ("Mo–Fr", "Mo, Mi–Fr").
    public func span(_ days: [HeatingWeekday]) -> String {
        var runs: [[HeatingWeekday]] = []
        for d in HeatingWeekday.allCases where days.contains(d) {
            if let last = runs.last?.last, last.index == d.index - 1 { runs[runs.count - 1].append(d) } else { runs.append([d]) }
        }
        return runs.map { r in
            r.count >= 3 ? "\(day(r[0], .short))–\(day(r[r.count - 1], .short))" : r.map { day($0, .short) }.joined(separator: ", ")
        }.joined(separator: ", ")
    }

    /// "21", "20,5"
    public func temperature(_ v: Double?) -> String { v.map { l.number($0, maxDecimals: 1) } ?? "—" }

    public func phase(_ p: HeatingPlans.Phase) -> String { l.t("heatingPlan.phase.\(p.rawValue)") }

    /// "Komfort bis 20:00", "Eco bis morgen 05:30", "Fenster offen · Heizung aus" …
    public func status(_ s: HeatingPlans.Status, deviates: Bool) -> String {
        let phase = I18nArg.text(phase(s.phase))
        func with(_ key: String) -> String { l.t("heatingPlan.status.with", ["phase": phase, "detail": .text(l.t("heatingPlan.detail.\(key)"))]) }
        if s.phase == .off { return with("off") }
        if s.phase == .window { return with("window") }
        if deviates { return with("deviates") }
        guard let until = s.until else { return self.phase(s.phase) }
        let time = I18nArg.text(time(until.time))
        switch until.dayOffset {
        case 0: return l.t("heatingPlan.status.until", ["phase": phase, "time": time])
        case 1: return l.t("heatingPlan.status.untilTomorrow", ["phase": phase, "time": time])
        default: return l.t("heatingPlan.status.untilDay", ["phase": phase, "time": time, "day": .text(day(until.weekday, .short))])
        }
    }

    /// Today's comfort times in words; nil while the schedule loads.
    public func today(_ plan: HeatingPlanState, now: Date, calendar: Calendar = .current) -> String? {
        if plan.weekFailed { return l.t("heatingPlan.noSchedule") }
        guard let blocks = plan.week?[HeatingWeekday(now, calendar: calendar)] else { return nil }
        return blocks.isEmpty ? l.t("heatingPlan.todayEcoOnly") : l.t("heatingPlan.todayComfort", ["ranges": .text(ranges(blocks))])
    }
}
