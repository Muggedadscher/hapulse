import Foundation
import Observation

extension HomeSession {
    /// Home Assistant's energy settings; nil when nobody has set them up there.
    func energyPrefs() async throws -> EnergyPrefs? {
        do {
            let prefs = EnergyPrefs(try await client.command(["type": "energy/get_prefs"]))
            return prefs.isConfigured ? prefs : nil
        } catch let e as HAError where e.code == "not_found" || e.code == "unknown_command" {
            return nil // "No prefs", or a Home Assistant without the energy integration
        }
    }

    /// Long-term statistics in kWh, whatever unit the sensor itself has (the web takes the sensor's).
    func statistics(_ ids: [String], bucket: String, _ span: Range<Date>) async throws -> EnergyStatistics {
        EnergyStatistics(try await client.command([
            "type": "recorder/statistics_during_period", "start_time": .string(ISO8601.string(span.lowerBound)),
            "end_time": .string(ISO8601.string(span.upperBound)), "statistic_ids": .array(ids.map(JSONValue.string)),
            "period": .string(bucket), "types": .array([.string("change")]), "units": .object(["energy": "kWh"]),
        ]))
    }

    /// The same per 5 minutes (Home Assistant keeps these as long as its states), as answered: a missing `change` must not
    /// read as zero.
    func shortStatistics(_ ids: [String], _ span: Range<Int64>) async throws -> JSONValue {
        func iso(_ ms: Int64) -> JSONValue { .string(ISO8601.string(Date(timeIntervalSince1970: Double(ms) / 1000))) }
        return try await client.command([
            "type": "recorder/statistics_during_period", "start_time": iso(span.lowerBound), "end_time": iso(span.upperBound),
            "statistic_ids": .array(ids.map(JSONValue.string)), "period": "5minute", "types": .array([.string("change")]),
            "units": .object(["energy": "kWh"]),
        ])
    }
}

/// The data of the overview's energy card (web `useEnergyWindow`). One period at a time, kept until Home Assistant has
/// written the next hour; what is on screen stays there while another period loads; a failed load is tried again.
@MainActor
@Observable
public final class EnergyStore {
    public struct Loaded: Equatable, Sendable {
        public var window: Energy.Window
        public var prefs: EnergyPrefs
        public var bars: [Energy.Bar]
        /// What the home used and what the panels produced (kWh).
        public var home: Double
        public var produced: Double
        /// Against the period before, in whole percent.
        public var change: Int?
        /// The statistics are not in yet: no value here is real, only the period and what the home has.
        public var blank = false

        public var period: EnergyPeriod { window.period }
    }

    private struct Kept {
        /// nil: not set up in Home Assistant
        var loaded: Loaded?
        var slot: Int
    }

    private var kept: [EnergyPeriod: Kept] = [:]
    private var last: Loaded?

    public init() {}

    /// What to show for `period`: its own result, else the last one on screen (`stale`: another period, or yesterday's).
    /// Before the first answer the card without its values when the home's settings are known (`start`), so that nothing
    /// below it moves when they come; nil without them and when energy is not set up. `change`: the comparison of the last start
    /// (nil: there was nothing to compare with, the card then has one text less).
    public func shown(_ period: EnergyPeriod, start: EnergyPrefs? = nil, change: Int? = usualChange, now: Date = .now, calendar: Calendar = .current) -> (data: Loaded, stale: Bool)? {
        if let k = kept[period] {
            guard let own = k.loaded else { return nil }
            return (own, !isCurrent(k, period, now, calendar))
        }
        if let last { return (last, true) }
        // not when the answer for another period was "not set up"
        guard let start, !kept.values.contains(where: { $0.loaded == nil }) else { return nil }
        return (Self.blank(period, start, change, now, calendar), false)
    }

    /// The day's result (the overview opens with it): its comparison is kept for the next start.
    public var day: Loaded? { kept[.day]?.loaded }

    /// As wide as most comparisons, where the last one is not known.
    public nonisolated static let usualChange = -18

    /// The figures are as wide as real ones, so the lines break where they will.
    private static func blank(_ period: EnergyPeriod, _ prefs: EnergyPrefs, _ change: Int?, _ now: Date, _ calendar: Calendar) -> Loaded {
        let window = Energy.window(period, now: now, calendar: calendar)
        return Loaded(window: window, prefs: prefs, bars: Energy.bars(window, prefs, EnergyStatistics(.null), now: now), home: 8.8, produced: 8.8,
                      change: change, blank: true)
    }

    /// Keeps `period` fresh until the task is cancelled.
    public func run(_ session: HomeSession, _ period: EnergyPeriod) async {
        while !Task.isCancelled {
            let wait = await step(session, period)
            try? await Task.sleep(for: .seconds(wait))
        }
    }

    /// Home Assistant writes an hour's row shortly after the hour: a result lasts from 90 s after one to 90 s after the next.
    private static let lag = 90.0, retry = 30.0
    private static func slot(_ t: Date) -> Int { Int(((t.timeIntervalSince1970 - lag) / 3600).rounded(.down)) }

    private func isCurrent(_ k: Kept, _ period: EnergyPeriod, _ now: Date, _ calendar: Calendar) -> Bool {
        k.loaded.map { $0.window.bounds[0] == Energy.window(period, now: now, calendar: calendar).bounds[0] } ?? true
    }

    /// Loads when needed; returns the seconds until it is worth looking again.
    func step(_ session: HomeSession, _ period: EnergyPeriod, now: () -> Date = { Date() }, calendar: Calendar = .current) async -> Double {
        let start = now(), slot = Self.slot(start)
        if kept[period].map({ $0.slot != slot || !isCurrent($0, period, start, calendar) }) ?? true {
            do {
                // kept even when the period was changed meanwhile: going back needs no second load
                kept[period] = Kept(loaded: try await Self.load(session, period, start, calendar), slot: slot)
            } catch {
                return Self.retry
            }
        }
        if !Task.isCancelled { last = kept[period]?.loaded }
        return max(1, Double(slot + 1) * 3600 + Self.lag - now().timeIntervalSince1970)
    }

    private static func load(_ session: HomeSession, _ period: EnergyPeriod, _ now: Date, _ calendar: Calendar) async throws -> Loaded? {
        guard let prefs = try await session.energyPrefs() else { return nil }
        let window = Energy.window(period, now: now, calendar: calendar), spans = Energy.compare(window, now: now, calendar: calendar)
        let ids = prefs.statisticIds
        async let current = session.statistics(ids, bucket: window.bucket, window.bounds[0]..<now)
        async let earlier = spans.previous.isEmpty ? nil : session.statistics(ids, bucket: window.bucket, spans.previous)
        let (stats, before) = try await (current, earlier)
        let change = before.flatMap {
            Energy.change(Energy.home(prefs, stats.before(spans.current.upperBound)), Energy.home(prefs, $0.before(spans.previous.upperBound)))
        }
        return Loaded(window: window, prefs: prefs, bars: Energy.bars(window, prefs, stats, now: now), home: Energy.home(prefs, stats),
                      produced: stats.sum(prefs.solar), change: change)
    }
}
