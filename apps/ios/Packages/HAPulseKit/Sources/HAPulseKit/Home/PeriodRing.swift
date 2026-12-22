import Foundation

/// The 24-hour ring of the period editor (port of `scheduleRingMath.ts`): midnight at the top,
/// clockwise. The rules of the periods themselves are `TimePeriods`.
public enum PeriodRing {
    /// How far a drag that starts on both knobs turns before it picks one, in degrees.
    public static let pickTurn = 1.5

    /// The angle in degrees of point (x, y) around (cx, cy): 0 at the top, clockwise, 0 ≤ angle < 360.
    public static func angle(x: Double, y: Double, cx: Double, cy: Double) -> Double {
        (atan2(x - cx, cy - y) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }

    public static func angle(minutes: Double) -> Double { minutes / Double(TimePeriods.day) * 360 }

    /// The signed turn in degrees from one angle to another, the short way round: + is clockwise.
    public static func turn(from: Double, to: Double) -> Double {
        ((to - from + 540).truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) - 180
    }

    /// Which knob a drag moves when it starts where both knobs lie (a whole day, a period of a few minutes): the end in
    /// the direction of the drag while it can still move that way, so the period grows first.
    public static func overlapEdge(_ periods: [TimePeriod], _ index: Int, clockwise: Bool) -> TimePeriods.Edge {
        let p = periods[index]
        if clockwise {
            return TimePeriods.minutes(p.to) < TimePeriods.edgeRange(periods, index, .to).upperBound ? .to : .from
        }
        return TimePeriods.minutes(p.from) > TimePeriods.edgeRange(periods, index, .from).lowerBound ? .from : .to
    }

    /// The period under an angle; `slack` degrees around its ends count too (the arc's round caps). The nearest wins.
    public static func period(_ periods: [TimePeriod], at angle: Double, slack: Double = 0) -> Int? {
        var best: (index: Int, distance: Double)?
        for (i, p) in periods.enumerated() {
            let from = self.angle(minutes: Double(TimePeriods.minutes(p.from))), to = self.angle(minutes: Double(TimePeriods.minutes(p.to)))
            let inside = angle >= from && angle <= to
            let distance = inside ? 0 : min(abs(turn(from: from, to: angle)), abs(turn(from: to, to: angle)))
            if distance <= slack, distance < (best?.distance ?? .infinity) { best = (i, distance) }
        }
        return best?.index
    }
}

extension TimePeriods {
    /// How far a whole period can move, in minutes, without crossing midnight or a neighbour.
    public static func shiftRange(_ periods: [TimePeriod], _ index: Int) -> ClosedRange<Int> {
        let p = periods[index]
        let lo = index > 0 ? minutes(periods[index - 1].to) : 0
        let hi = index + 1 < periods.count ? minutes(periods[index + 1].from) : day
        return min(0, lo - minutes(p.from))...max(0, hi - minutes(p.to))
    }

    /// Periods with one moved as a whole so that it starts at `from` (snapped); it keeps its length and stops at its
    /// neighbours and at midnight. `periods` must be sorted.
    public static func shift(_ periods: [TimePeriod], _ index: Int, from start: Double) -> [TimePeriod] {
        let p = periods[index], range = shiftRange(periods, index)
        let by = min(range.upperBound, max(range.lowerBound, snap(start) - minutes(p.from)))
        var out = periods
        out[index].from = time(minutes(p.from) + by)
        out[index].to = time(minutes(p.to) + by)
        return out
    }
}
