import Foundation

/// The made-up energy statistics of the demo (port of core `demoEnergyStatistics`): a daily curve with peaks in the
/// morning and evening, the sun around midday; the same numbers as the web's demo for the same hours.
public enum DemoEnergy {
    /// Deterministic in [0, 1) from a seed.
    static func random(_ seed: Double) -> Double {
        let x = sin(seed * 12.9898) * 43758.5453
        return x - x.rounded(.down)
    }

    private static func dayCurve(_ h: Double) -> Double {
        0.25 + 0.6 * exp(-pow((h - 8) / 2, 2)) + 0.9 * exp(-pow((h - 19) / 2.5, 2))
    }

    private static func solarCurve(_ h: Double) -> Double { max(0, exp(-pow((h - 13) / 3.2, 2))) }

    /// One bucket's value of a statistic at an hour of the day; what kind it is, its id says.
    static func value(_ id: String, hour: Int, seed: Double) -> Double {
        let jitter = 0.85 + random(seed) * 0.3, h = Double(hour)
        if id.contains("solar") { return solarCurve(h) * 1.6 * jitter }
        if id.contains("grid_return") { return solarCurve(h) * 0.5 * jitter }
        if id.contains("grid_consumption") { return max(0, dayCurve(h) - solarCurve(h) * 0.7) * 0.9 * jitter }
        if id.contains("battery_in") { return solarCurve(h) * 0.4 * jitter }
        if id.contains("battery_out") { return (hour >= 18 || hour < 7 ? 0.4 : 0.05) * jitter }
        if id.contains("water") { return (dayCurve(h) * 0.02 + 0.005) * jitter }
        if id.contains("dishwasher") { return (hour == 20 ? 0.6 : 0.01) * jitter }
        if id.contains("washer") { return (hour == 10 ? 0.5 : 0.01) * jitter }
        if id.contains("fridge") { return 0.06 * jitter }
        if id.contains("oven") { return (hour == 18 ? 0.8 : 0) * jitter }
        if id.contains("ev") { return (hour >= 1 && hour < 5 ? 2.2 : 0) * jitter }
        return dayCurve(h) * 0.1 * jitter
    }

    /// The first moment of the month after the one `t` is in.
    private static func nextMonth(_ t: Date, _ calendar: Calendar) -> Date {
        let c = calendar.dateComponents([.year, .month], from: t)
        let first = calendar.date(from: DateComponents(year: c.year, month: c.month, day: 1, hour: 12)) ?? t
        return calendar.startOfDay(for: calendar.date(byAdding: .month, value: 1, to: first) ?? t)
    }

    /// `recorder/statistics_during_period` for the demo: a bucket per hour, per local day or per local month (summed over its hours).
    public static func statistics(_ ids: [String], bucket: String, start: Date, end: Date, calendar: Calendar = .current) -> JSONValue {
        let s = start.timeIntervalSince1970 * 1000, e = end.timeIntervalSince1970 * 1000
        var out: JSONObject = [:]
        for id in ids {
            var rows: [JSONValue] = [], t = s
            while t < e, rows.count <= 5000 {
                let at = Date(timeIntervalSince1970: t / 1000)
                // a day or month bucket ends at the next local day or month, like Home Assistant's
                let next = bucket == "day"
                    ? calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: at) ?? at).timeIntervalSince1970 * 1000
                    : bucket == "month" ? nextMonth(at, calendar).timeIntervalSince1970 * 1000 : t + 3_600_000
                let to = min(next, e)
                var change = 0.0
                if bucket == "day" || bucket == "month" {
                    // a representative day per day; the web counts a month as 30 days of hours at most
                    let most = bucket == "day" ? 24.0 : 24 * 30
                    for h in 0..<Int(min(most, (to - t) / 3_600_000).rounded()) { change += value(id, hour: h % 24, seed: t / 3_600_000 + Double(h)) }
                } else {
                    change = value(id, hour: calendar.component(.hour, from: at), seed: t / 3_600_000)
                }
                rows.append(.object(["start": .number(t), "end": .number(to), "change": .number((change * 1000).rounded() / 1000)]))
                t = to
            }
            out[id] = .array(rows)
        }
        return .object(out)
    }
}

/// The made-up half year of the demo's batteries: slowly down to what they hold now. The one in the hallway empties fast.
enum DemoBatteries {
    static func statistics(_ ids: [String], start: Date, end: Date, calendar: Calendar = .current, now: (String) -> Double?) -> JSONValue {
        var iso = calendar
        iso.firstWeekday = 2
        // Home Assistant's weeks start on Monday
        let first = iso.dateInterval(of: .weekOfYear, for: start)?.start ?? start
        var weeks: [Date] = []
        while let t = iso.date(byAdding: .weekOfYear, value: weeks.count, to: first), t < end { weeks.append(t) }
        var out: JSONObject = [:]
        for id in ids {
            guard let v = now(id) else { continue }
            out[id] = .array(weeks.enumerated().map { i, t in
                let ago = Double(weeks.count - 1 - i)
                let mean = min(100, v + (id == "sensor.hallway_motion_battery" ? min(ago, 11) * 3 : ago * 0.6))
                let to = iso.date(byAdding: .weekOfYear, value: 1, to: t) ?? t
                return .object(["start": .number(t.timeIntervalSince1970 * 1000), "end": .number(to.timeIntervalSince1970 * 1000),
                                "mean": .number(mean), "min": .number(max(0, mean - 1)), "max": .number(min(100, mean + 1))])
            })
        }
        return .object(out)
    }
}
