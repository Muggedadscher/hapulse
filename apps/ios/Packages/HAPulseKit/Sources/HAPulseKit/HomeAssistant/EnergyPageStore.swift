import Foundation
import Observation

extension HomeSession {
    /// Home Assistant's energy settings as the energy page reads them, and as the battery's parts read them; nil when
    /// nobody has set them up there.
    func energySetup() async throws -> (setup: EnergySetup, prefs: EnergyPrefs)? {
        do {
            let raw = try await client.command(["type": "energy/get_prefs"])
            let setup = EnergySetup(raw)
            return setup.isConfigured ? (setup, EnergyPrefs(raw)) : nil
        } catch let e as HAError where e.code == "not_found" || e.code == "unknown_command" {
            return nil
        }
    }
}

/// The data of the energy page (web `useEnergy` with `useEnergyCompare`): one period at a time; what is on screen stays
/// there, dimmed, while another period loads. A result is kept until Home Assistant has written the next hour, then
/// loaded again (the web loads once per visit); a failed load is tried again.
@MainActor
@Observable
public final class EnergyPageStore {
    public struct Loaded: Equatable, Sendable {
        public var window: EnergyPage.Window
        public var setup: EnergySetup
        /// The same settings for the battery card and its window.
        public var prefs: EnergyPrefs
        public var dashboard: EnergyDashboard
        public var bars: [EnergyPage.Bar]
        public var shares: EnergyPage.Shares
        /// The home's consumption against the same span of the period before, in whole percent.
        public var change: Int?
        public var period: EnergyPagePeriod { window.period }
    }

    public enum Phase: Equatable, Sendable {
        case loading
        case notConfigured
        case failed
        case ready(Loaded, stale: Bool)
    }

    private struct Kept {
        /// nil: not set up in Home Assistant
        var loaded: Loaded?
        var slot: Int
    }

    private var kept: [EnergyPagePeriod: Kept] = [:]
    private var last: Loaded?
    private var failed: Set<EnergyPagePeriod> = []

    public init() {}

    /// What the page shows for `period`.
    public func phase(_ period: EnergyPagePeriod, now: Date = .now, calendar: Calendar = .current) -> Phase {
        if let k = kept[period] {
            guard let own = k.loaded else { return .notConfigured }
            let current = own.window.bounds[0] == EnergyPage.window(period, now: now, calendar: calendar).bounds[0]
            return .ready(own, stale: !current)
        }
        if let last { return .ready(last, stale: true) }
        return failed.contains(period) ? .failed : .loading
    }

    /// Keeps `period` fresh until the task is cancelled.
    public func run(_ session: HomeSession, _ period: EnergyPagePeriod) async {
        while !Task.isCancelled {
            let wait = await step(session, period)
            try? await Task.sleep(for: .seconds(wait))
        }
    }

    private static let lag = 90.0, retry = 30.0
    private static func slot(_ t: Date) -> Int { Int(((t.timeIntervalSince1970 - lag) / 3600).rounded(.down)) }

    /// Loads when needed; returns the seconds until it is worth looking again.
    func step(_ session: HomeSession, _ period: EnergyPagePeriod, now: () -> Date = { Date() }, calendar: Calendar = .current) async -> Double {
        let start = now(), slot = Self.slot(start)
        let stale = kept[period].map { k in
            k.slot != slot || (k.loaded.map { $0.window.bounds[0] != EnergyPage.window(period, now: start, calendar: calendar).bounds[0] } ?? false)
        } ?? true
        if stale {
            do {
                kept[period] = Kept(loaded: try await Self.load(session, period, start, calendar), slot: slot)
                failed.remove(period)
            } catch {
                if kept[period] == nil { failed.insert(period) }
                return Self.retry
            }
        }
        if !Task.isCancelled, let loaded = kept[period]?.loaded { last = loaded }
        return max(1, Double(slot + 1) * 3600 + Self.lag - now().timeIntervalSince1970)
    }

    private static func load(_ session: HomeSession, _ period: EnergyPagePeriod, _ now: Date, _ calendar: Calendar) async throws -> Loaded? {
        guard let (setup, prefs) = try await session.energySetup() else { return nil }
        let window = EnergyPage.window(period, now: now, calendar: calendar)
        let ids = setup.statisticIds
        let stats = ids.isEmpty ? EnergyStatistics() : try await session.statistics(ids, bucket: window.bucket, window.bounds[0]..<now)
        let entities = session.entities.entities
        let dashboard = EnergyDashboard(setup, stats, entities: entities)
        let bars = EnergyPage.bars(window, dashboard.series, now: now)
        // the comparison only with the electricity; a failed one leaves the line out
        var change: Int?
        let electricity = setup.electricity, eIds = electricity.statisticIds
        if !eIds.isEmpty, let spans = EnergyPage.compareLoad(period, now: now, calendar: calendar) {
            async let a = session.statistics(eIds, bucket: spans.bucket, spans.current)
            async let b = session.statistics(eIds, bucket: spans.bucket, spans.previous)
            if let (cur, prev) = try? await (a, b) {
                change = Energy.change(EnergyDashboard(electricity, cur, entities: entities).homeConsumption,
                                       EnergyDashboard(electricity, prev, entities: entities).homeConsumption)
            }
        }
        return Loaded(window: window, setup: setup, prefs: prefs, dashboard: dashboard, bars: bars, shares: EnergyPage.shares(bars.map(\.flows)), change: change)
    }
}
