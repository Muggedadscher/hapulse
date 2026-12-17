import Foundation

/// One period of a day as `HH:MM`: `from` up to `23:59`, `to` up to `24:00` (port of `timePeriods.ts`).
public struct TimePeriod: Equatable, Hashable, Sendable {
    public var from: String
    public var to: String
    public init(from: String, to: String) {
        self.from = from
        self.to = to
    }
}

/// The rules for editing the periods of a day: steps of five minutes, every period at least one step long, none
/// crossing midnight or another one; touching periods stay apart.
public enum TimePeriods {
    public enum Edge: String, Sendable, CaseIterable { case from, to }

    public static let step = 5
    static let day = 24 * 60

    /// Minutes since midnight of an `HH:MM` time (`24:00` = 1440).
    public static func minutes(_ time: String) -> Int {
        let p = time.split(separator: ":").compactMap { Int($0) }
        return p.count >= 2 ? p[0] * 60 + p[1] : 0
    }

    /// `HH:MM` of minutes since midnight; 1440 is `24:00`.
    public static func time(_ minutes: Int) -> String {
        let m = min(day, max(0, minutes))
        return m == day ? "24:00" : String(format: "%02d:%02d", m / 60, m % 60)
    }

    /// Minutes snapped to the step (halves up, like `Math.round`).
    public static func snap(_ minutes: Double) -> Int {
        Int((minutes / Double(step) + 0.5).rounded(.down)) * step
    }

    public static func sorted(_ periods: [TimePeriod]) -> [TimePeriod] {
        periods.enumerated().sorted { a, b in
            let l = (minutes(a.element.from), minutes(a.element.to), a.offset)
            let r = (minutes(b.element.from), minutes(b.element.to), b.offset)
            return l < r
        }.map(\.element)
    }

    /// The range one edge can move in without crossing its own other edge or a neighbour. It always holds the edge's
    /// own value: a period shorter than a step (set elsewhere) can grow, never flip.
    public static func edgeRange(_ periods: [TimePeriod], _ index: Int, _ edge: Edge) -> ClosedRange<Int> {
        let p = periods[index]
        let cur = minutes(edge == .from ? p.from : p.to)
        let (lo, hi): (Int, Int) = switch edge {
        case .from: (index > 0 ? minutes(periods[index - 1].to) : 0, minutes(p.to) - step)
        case .to: (minutes(p.from) + step, index + 1 < periods.count ? minutes(periods[index + 1].from) : day)
        }
        return min(lo, cur)...max(hi, cur)
    }

    /// Periods with one edge moved to `minutes` (snapped, kept within `edgeRange`). `periods` must be sorted.
    public static func move(_ periods: [TimePeriod], _ index: Int, _ edge: Edge, to minutes: Double) -> [TimePeriod] {
        let range = edgeRange(periods, index, edge)
        let value = time(min(range.upperBound, max(range.lowerBound, snap(minutes))))
        var out = periods
        if edge == .from { out[index].from = value } else { out[index].to = value }
        return out
    }

    /// The periods with one more: in the largest free stretch, an hour (at most a quarter of it) after its start, up
    /// to two hours long. A day without periods gets `first`. nil when the day is full or `max` is reached.
    public static func add(_ periods: [TimePeriod], max: Int, first: TimePeriod) -> [TimePeriod]? {
        if periods.count >= max { return nil }
        let sorted = sorted(periods)
        if sorted.isEmpty { return [first] }
        var best = (start: 0, end: 0)
        var cursor = 0
        for p in sorted + [TimePeriod(from: "24:00", to: "24:00")] {
            let end = minutes(p.from)
            if end - cursor > best.end - best.start { best = (cursor, end) }
            cursor = minutes(p.to)
        }
        let gap = best.end - best.start
        let lead = min(60, gap / 4 / step * step)
        let length = min(120, (gap - 2 * lead) / step * step)
        if lead < step || length < 15 { return nil }
        return Self.sorted(sorted + [TimePeriod(from: time(best.start + lead), to: time(best.start + lead + length))])
    }

    public static func remove(_ periods: [TimePeriod], _ index: Int) -> [TimePeriod] {
        periods.enumerated().filter { $0.offset != index }.map(\.element)
    }

    /// Length in minutes (`24:00` counts as the end of the day).
    public static func length(_ p: TimePeriod) -> Int { minutes(p.to) - minutes(p.from) }

    /// A time from a time field for one edge, in minutes: snapped; for the end of a period `00:00` is the end of the day.
    public static func field(_ minutes: Int, _ edge: Edge) -> Int { edge == .to && minutes == 0 ? day : snap(Double(minutes)) }

    public static func same(_ a: [TimePeriod], _ b: [TimePeriod]) -> Bool { sorted(a) == sorted(b) }
}
