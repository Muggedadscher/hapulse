import Foundation
import Observation

/// The battery's charge of the last 8 days for its window (web `useSocHistory`): loaded while connected, again every
/// 5 minutes, all batteries as one series with a point a minute. `points` stays nil until the first answer; `failed`
/// when the first load failed (a later failure keeps what was there).
@MainActor
@Observable
public final class BatteryHistoryStore {
    public private(set) var points: [BatteryHistory.Point]?
    public private(set) var failed = false
    /// when the shown series was loaded (ms): the window's "now"
    public private(set) var at: Int64 = 0

    public init() {}

    public static let reload: Duration = .seconds(300)

    /// Loads now and then every 5 minutes until cancelled.
    public func run(_ session: HomeSession, ids: [String], capacities: [Double]?) async {
        guard !ids.isEmpty else { return }
        while !Task.isCancelled {
            await load(session, ids: ids, capacities: capacities)
            try? await Task.sleep(for: Self.reload)
        }
    }

    func load(_ session: HomeSession, ids: [String], capacities: [Double]?, now: Date = .now) async {
        let nowMs = Int64((now.timeIntervalSince1970 * 1000).rounded(.down))
        let start = now.addingTimeInterval(-Double(BatteryHistory.loadDays * BatteryHistory.day) / 1000)
        do {
            var raw: [[BatteryHistory.Point]] = []
            for id in ids { raw.append(try await session.sensorHistory(id, start: start, end: now)) }
            guard !Task.isCancelled else { return }
            let first = raw.compactMap { $0.first?.t }.min()
            points = first.map { BatteryHistory.combined(raw, capacities: capacities, start: $0, end: nowMs, step: BatteryHistory.phaseStep) } ?? []
            failed = false
            at = nowMs
        } catch {
            if points == nil { failed = true }
        }
    }
}
