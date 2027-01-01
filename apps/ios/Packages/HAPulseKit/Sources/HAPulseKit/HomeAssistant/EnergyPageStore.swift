import Foundation
import Observation

/// Home Assistant's energy settings, as the energy page and as the overview's card read them.
public struct EnergyStart: Equatable, Sendable {
    public var setup: EnergySetup
    public var prefs: EnergyPrefs
}

extension HomeSession {
    /// Home Assistant's energy settings as the energy page reads them, and as the battery's parts read them; nil when
    /// nobody has set them up there.
    func energySetup() async throws -> EnergyStart? {
        do {
            let raw = try await client.command(["type": "energy/get_prefs"])
            let setup = EnergySetup(raw)
            return setup.isConfigured ? EnergyStart(setup: setup, prefs: EnergyPrefs(raw)) : nil
        } catch let e as HAError where e.code == "not_found" || e.code == "unknown_command" {
            return nil
        }
    }
}

/// The data of the energy page (web `useEnergy` with `useEnergyCompare`): one period at a time; what is on screen stays
/// there, dimmed, while another period loads. A result is kept until Home Assistant has written the next hour, then
/// loaded again; a failed load is tried again. The session holds it (`HomeSession.energyPage`): who opens the page again
/// finds the last figures, and nothing of it outlives the home. Before the first figures the cards stand there without
/// their values (`Loaded.blank`).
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
        /// Only the page's shape, from the energy settings: the values are still to come.
        public var blank = false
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

    /// What the page shows for `period`. `start`: the energy settings as the session knows them, for the page's shape
    /// before the first figures; without them the page is `.loading`.
    public func phase(_ period: EnergyPagePeriod, start: EnergyStart? = nil, entities: @autoclosure () -> [String: HAEntity] = [:], now: Date = .now,
                      calendar: Calendar = .current) -> Phase {
        if let k = kept[period] {
            guard let own = k.loaded else { return .notConfigured }
            let current = own.window.bounds[0] == EnergyPage.window(period, now: now, calendar: calendar).bounds[0]
            return .ready(own, stale: !current)
        }
        if let last { return .ready(last, stale: true) }
        if failed.contains(period) { return .failed }
        return start.map { .ready(Self.blank($0, period, entities(), now, calendar), stale: false) } ?? .loading
    }

    /// The figures are as wide as real ones, so the lines break where they will.
    private static func blank(_ start: EnergyStart, _ period: EnergyPagePeriod, _ entities: [String: HAEntity], _ now: Date, _ calendar: Calendar) -> Loaded {
        let window = EnergyPage.window(period, now: now, calendar: calendar), usual = 8.8
        var d = EnergyDashboard(start.setup, EnergyStatistics(), entities: entities)
        d.homeConsumption = usual
        (d.solarProduced, d.batteryIn, d.batteryOut, d.gridConsumed, d.gridReturned) = (usual, usual, usual, usual, usual)
        (d.gasConsumed, d.waterConsumed, d.devicesTotal) = (usual, usual, usual)
        if d.cost != nil { d.cost = usual }
        for i in d.devices.indices { d.devices[i].consumed = usual }
        for i in d.water.indices { d.water[i].consumed = usual }
        var shares = EnergyPage.Shares()
        (shares.home, shares.produced) = (usual, usual)
        shares.homePct = (40, 30, 30, 70)
        shares.solarPct = (40, 30, 30, 70)
        let compares = !start.setup.electricity.statisticIds.isEmpty && EnergyPage.compareLoad(period, now: now, calendar: calendar) != nil
        return Loaded(window: window, setup: start.setup, prefs: start.prefs, dashboard: d, bars: EnergyPage.bars(window, [], now: now),
                      shares: shares, change: compares ? EnergyStore.usualChange : nil, blank: true)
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
        guard let start = try await session.energySetup() else { return nil }
        let setup = start.setup
        let window = EnergyPage.window(period, now: now, calendar: calendar)
        let ids = setup.statisticIds
        // all at once: the page does not wait for the comparison after its own figures
        async let compared = compare(session, setup.electricity, period, now, calendar)
        let stats = ids.isEmpty ? EnergyStatistics() : try await session.statistics(ids, bucket: window.bucket, window.bounds[0]..<now)
        let entities = session.entities.entities
        let dashboard = EnergyDashboard(setup, stats, entities: entities)
        let bars = EnergyPage.bars(window, dashboard.series, now: now)
        return Loaded(window: window, setup: setup, prefs: start.prefs, dashboard: dashboard, bars: bars,
                      shares: EnergyPage.shares(bars.map(\.flows)), change: await compared)
    }

    /// The comparison only with the electricity; a failed one leaves the line out.
    private static func compare(_ session: HomeSession, _ electricity: EnergySetup, _ period: EnergyPagePeriod, _ now: Date,
                                _ calendar: Calendar) async -> Int? {
        let ids = electricity.statisticIds
        guard !ids.isEmpty, let spans = EnergyPage.compareLoad(period, now: now, calendar: calendar) else { return nil }
        async let a = session.statistics(ids, bucket: spans.bucket, spans.current)
        async let b = session.statistics(ids, bucket: spans.bucket, spans.previous)
        guard let (cur, prev) = try? await (a, b) else { return nil }
        let entities = session.entities.entities
        return Energy.change(EnergyDashboard(electricity, cur, entities: entities).homeConsumption,
                             EnergyDashboard(electricity, prev, entities: entities).homeConsumption)
    }
}
