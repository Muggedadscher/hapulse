import Foundation

/// The pool page's words (the texts of the web's pool cards and `poolFormat.ts`), in the app's language. Clock times and
/// weekdays read as in the heating plan (`HeatingText`).
public struct PoolText: Sendable {
    let l: Localizer
    let calendar: Calendar
    let locale: Locale
    let plan: HeatingText

    public init(_ l: Localizer, calendar: Calendar = .current) {
        self.l = l
        self.calendar = calendar
        locale = Locale(identifier: l.locale.rawValue)
        plan = HeatingText(l)
    }

    // MARK: times and lengths

    /// A clock time in the device's zone.
    public func time(_ d: Date) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: d)
        return time(minutes: (c.hour ?? 0) * 60 + (c.minute ?? 0))
    }

    /// A clock time from minutes past midnight.
    public func time(minutes: Int) -> String { plan.time(TimePeriods.time(minutes)) }

    /// "30 min", "1,5 h" (`formatManualDuration`): one decimal, so exact only for the offered lengths.
    public func duration(_ minutes: Int) -> String {
        minutes < 60 ? "\(minutes) min" : "\(l.number(Double(minutes) / 60)) h"
    }

    /// The mode in the app's language, not the words of the helper in Home Assistant ("Ausgeschalten"); an option the
    /// app does not know keeps its own name.
    public func mode(_ option: String) -> String {
        switch Pool.ModeTone(option) {
        case .off: l.t("pool.pump.idle")
        case .auto: l.t("pool.mode.auto")
        case .manual: l.t("pool.mode.manual")
        case .neutral: option
        }
    }

    /// "1 Std. 5 Min.": exact.
    public func length(_ minutes: Int) -> String { plan.duration(TimePeriod(from: "00:00", to: TimePeriods.time(minutes))) }

    /// "8,5 h"
    public func hours(_ v: Double?) -> String { v.map { l.number($0) + " h" } ?? "—" }

    /// The seconds left as "1:59" from an hour on (hours and minutes), below it "59:59" (`formatRingCountdown`), with
    /// what they are ("Std. übrig", "Min. übrig").
    public func countdown(_ seconds: Int) -> (value: String, unit: String) {
        let s = max(0, seconds)
        let (big, small, key) = s >= 3600 ? (s / 3600, s % 3600 / 60, "pool.manual.leftHours") : (s / 60, s % 60, "pool.manual.leftMinutes")
        return (String(format: "%d:%02d", big, small), l.t(key))
    }

    /// "1:59:59", "59:59" (`formatCountdown`, in the pool's window).
    public func clock(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }

    enum Until: Equatable { case today, tomorrow, day(HeatingWeekday) }

    /// The day a run ends, by local midnights (`formatUntil`).
    func until(_ end: Date, now: Date) -> Until {
        // rounded: the days of a clock change have 23 or 25 hours, and a day may begin at 01:00
        let days = Pool.round(calendar.startOfDay(for: end).timeIntervalSince(calendar.startOfDay(for: now)) / 86_400)
        return days <= 0 ? .today : days == 1 ? .tomorrow : .day(HeatingWeekday(end, calendar: calendar))
    }

    /// "Läuft bis 15:11", "Läuft bis morgen, 15:11", "Läuft bis Mi, 15:11".
    public func runsUntil(_ end: Date, now: Date) -> String {
        switch until(end, now: now) {
        case .today: l.t("pool.manual.runsUntil", ["time": .text(time(end))])
        case .tomorrow: l.t("pool.manual.runsUntilTomorrow", ["time": .text(time(end))])
        case .day(let d): l.t("pool.manual.runsUntilDay", ["day": .text(plan.day(d, .short)), "time": .text(time(end))])
        }
    }

    // MARK: pump

    /// "Läuft", "Aus", "Nicht verfügbar".
    public func pump(_ p: Pool.Power) -> String {
        switch p {
        case .on: l.t("pool.pump.running")
        case .off: l.t("pool.pump.idle")
        case .unreachable: l.t("entityState.unavailable")
        }
    }

    /// "Grund: Sonne"
    public func reason(_ r: Pool.Reason) -> String {
        let name = switch r {
        case .battery: l.t("pool.reason.battery")
        case .sun: l.t("pool.reason.sun")
        case .target: l.t("pool.reason.target")
        case .schedule: l.t("pool.reason.schedule")
        case .minRun: l.t("pool.reason.minRun")
        case .other(let raw): raw
        }
        return l.t("pool.reason.label", ["reason": .text(name)])
    }

    // MARK: filter time

    /// "Kein Ziel", "Ziel erreicht", "Noch 2,5 h".
    public func status(_ s: Pool.TargetStatus) -> String {
        guard let rest = s.rest else { return l.t(s == .reached ? "pool.target.reached" : "pool.target.none") }
        return l.t("pool.target.rest", ["duration": .text(duration(Pool.restMinutes(rest)))])
    }

    public func line(_ line: PoolState.TargetLine) -> String {
        switch line {
        case .startsBy(let at): l.t("pool.target.startsBy", ["time": .text(time(at))])
        case .runningNow: l.t("pool.target.runningNow")
        case .missed: l.t("pool.target.missed")
        }
    }

    public func finishBy(_ minutes: Int?) -> String { minutes.map { time(minutes: $0) } ?? "—" }

    /// The note below the filter time: how it is reached, or that the mode does not act on it.
    public func note(_ s: PoolState) -> String {
        s.targetApplies ? l.t("pool.target.how", ["time": .text(finishBy(s.target?.finishBy))]) : l.t("pool.target.onlyAuto")
    }

    /// "5,5 / 8 h" (the pool's window).
    public func progress(_ t: PoolState.Target) -> String? {
        guard let runtime = t.runtime, let hours = t.hours else { return nil }
        return "\(l.number(runtime)) / \(l.number(hours)) h"
    }

    // MARK: sun and battery

    public func percent(_ v: Double?) -> String { v.map { l.number($0, maxDecimals: 0) + " %" } ?? "—" }
    public func power(_ v: Double?, unit: String) -> String { v.map { "\(l.number($0, maxDecimals: 0)) \(unit)" } ?? "—" }

    public func battery(_ s: PoolState.Battery.Status) -> String {
        switch s {
        case .surplus: l.t("pool.battery.surplus")
        case .full: l.t("pool.battery.full")
        case .none: l.t("pool.battery.noSurplus")
        }
    }

    // MARK: schedule

    /// "12:00–14:00"
    public func range(_ p: TimePeriod) -> String { plan.range(p) }

    /// "2 Std. 15 Min. pro Tag"
    public func perDay(_ periods: [TimePeriod]) -> String {
        l.t("pool.times.perDay", ["duration": .text(length(periods.reduce(0) { $0 + TimePeriods.length($1) }))])
    }

    /// "schaltet ein", "schaltet aus"; nil when it is not known.
    public func action(_ n: PoolState.Schedule.Next) -> String? {
        n.on.map { l.t($0 ? "pool.schedule.turnsOn" : "pool.schedule.turnsOff") }
    }

    // MARK: runtime per day

    /// One decimal below ten, none from ten on.
    public func runtime(_ v: Double) -> String { l.number(v, maxDecimals: v < 10 ? 1 : 0) }

    /// "Heute", else "Mi. 17.6." (written by Foundation, as in the battery's window).
    public func day(_ d: Pool.DayRuntime, now: Date) -> String {
        if calendar.isDate(d.start, inSameDayAs: now) { return l.t("pool.chart.today") }
        return d.start.formatted(Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .weekday(.abbreviated).day().month(.defaultDigits))
    }

    /// "Mi" below a bar.
    public func dayShort(_ d: Pool.DayRuntime) -> String { plan.chip(HeatingWeekday(d.start, calendar: calendar)) }
}
