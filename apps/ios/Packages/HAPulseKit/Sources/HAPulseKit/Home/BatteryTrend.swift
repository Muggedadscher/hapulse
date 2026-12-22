import Foundation
import Observation

/// How a battery went over the last half year, from Home Assistant's long-term statistics (the web has only the detail's
/// history of at most 30 days, in which a sensor's battery does not move).
public enum BatteryTrend {
    /// One week of a battery.
    public struct Week: Equatable, Sendable, Identifiable {
        public var start: Date
        public var end: Date
        public var mean: Double
        public var min: Double
        public var max: Double
        public var id: Date { start }

        public init(start: Date, end: Date, mean: Double, min: Double, max: Double) {
            (self.start, self.end, self.mean, self.min, self.max) = (start, end, mean, min, max)
        }

        init?(_ row: JSONValue) {
            guard let start = row["start"]?.number, let end = row["end"]?.number, let mean = row["mean"]?.number, mean.isFinite else { return nil }
            self.init(start: Date(timeIntervalSince1970: start / 1000), end: Date(timeIntervalSince1970: end / 1000),
                      mean: mean, min: row["min"]?.number ?? mean, max: row["max"]?.number ?? mean)
        }
    }

    public static let weeksShown = 26

    /// Rows by sensor, oldest first; a week without a value has none.
    static func weeks(_ answer: JSONValue) -> [String: [Week]] {
        (answer.object ?? [:]).mapValues { ($0.array ?? []).compactMap(Week.init).sorted { $0.start < $1.start } }
    }

    public struct Drop: Equatable, Sendable {
        /// percentage points
        public var points: Int
        public var weeks: Int

        /// "−24 % in 8 Wochen", under the battery's name
        public func text(_ l: Localizer) -> String {
            l.t("system.batteries.drop", ["percent": .text(RoomTile.percent(Double(points), locale: l.locale.rawValue)), "weeks": .number(Double(weeks))])
        }

        /// "24 Prozentpunkte weniger als vor 8 Wochen", in the battery's window
        public func longText(_ l: Localizer) -> String {
            l.t("system.batteries.dropLong", ["points": .number(Double(points)), "weeks": .number(Double(weeks))])
        }
    }

    /// A battery that empties unusually fast: at least 15 points in at most eight weeks. `weeks` oldest first, the running
    /// one last. Counted since the battery was last changed or charged, or since a week without a value. A battery that
    /// moves more than 15 points within a week is one that gets charged (a phone, the house battery), which says nothing.
    public static func fastDrop(_ weeks: [Week]) -> Drop? {
        var run: [Week] = []
        for w in weeks.suffix(9).reversed() {
            if w.max - w.min > 15 { break }
            // an hour of room: a week can end an hour later where the clocks change
            if let next = run.last, w.mean < next.mean - 5 || next.start.timeIntervalSince(w.end) > 3600 { break }
            run.append(w)
        }
        guard run.count > 4, let now = run.first, let then = run.last else { return nil }
        let points = Int((then.mean - now.mean).rounded())
        return points >= 15 ? Drop(points: points, weeks: run.count - 1) : nil
    }
}

extension HomeSession {
    /// The weeks of the last half year of `ids`. A sensor without long-term statistics is missing in the answer.
    func batteryWeeks(_ ids: [String], now: Date) async throws -> [String: [BatteryTrend.Week]] {
        let start = now.addingTimeInterval(-Double(BatteryTrend.weeksShown) * 7 * 86400)
        return BatteryTrend.weeks(try await client.command([
            "type": "recorder/statistics_during_period", "start_time": .string(ISO8601.string(start)),
            "end_time": .string(ISO8601.string(now)), "statistic_ids": .array(ids.map(JSONValue.string)),
            "period": "week", "types": .array(["mean", "min", "max"].map(JSONValue.string)),
        ]))
    }
}

/// The weeks of the page's batteries, or of the one whose window is open. Read once and again every six hours; a failed
/// read is tried again. What was read stays while the connection is away.
@MainActor
@Observable
public final class BatteryTrendStore {
    public private(set) var weeks: [String: [BatteryTrend.Week]] = [:]
    /// Home Assistant has answered; a sensor missing in `weeks` then has no statistics.
    public private(set) var loaded = false
    @ObservationIgnored private var drops: [String: BatteryTrend.Drop] = [:]

    public init() {}

    public func drop(_ id: String) -> BatteryTrend.Drop? { weeks[id] == nil ? nil : drops[id] }

    /// Keeps `ids` fresh until the task is cancelled.
    public func run(_ session: HomeSession, ids: [String]) async {
        guard !ids.isEmpty else { return }
        while !Task.isCancelled {
            let wait: Double = await load(session, ids: ids) ? 6 * 3600 : 30
            try? await Task.sleep(for: .seconds(wait))
        }
    }

    func load(_ session: HomeSession, ids: [String], now: Date = .now) async -> Bool {
        guard let next = try? await session.batteryWeeks(ids, now: now), !Task.isCancelled else { return false }
        drops = next.compactMapValues(BatteryTrend.fastDrop)
        weeks = next
        loaded = true
        return true
    }
}
