import Foundation
import Observation

/// The loaded days of one camera: every day is asked for once, today again while the page is open, and all of them make
/// one continuous range (web `CameraPage` `ensureDay`/`mergedNow`/`goToDay`). Nothing older than the oldest recording
/// is asked for.
@MainActor @Observable public final class SentinelDayBook {
    public private(set) var days: [Double: SentinelDay] = [:]
    public private(set) var merged = SentinelMergedDays([:])
    /// The recordings without the seams between their segments, for the timeline's band; made once per change, there are
    /// over a thousand segments a day.
    public private(set) var runs: [SentinelRange] = []
    /// The last load failed and none has worked since.
    public private(set) var failed = false
    /// `stats.earliest`; nil = unknown, no limit
    @ObservationIgnored public var earliest: Double?
    public let clock: SentinelClock

    @ObservationIgnored private var running: [Double: Task<Bool, Never>] = [:]
    @ObservationIgnored private let now: @MainActor () -> Double
    @ObservationIgnored private let fetch: @Sendable (SentinelRange) async throws -> SentinelDay

    public init(clock: SentinelClock = SentinelClock(), now: @escaping @MainActor () -> Double = { Date().timeIntervalSince1970 * 1000 },
                fetch: @escaping @Sendable (SentinelRange) async throws -> SentinelDay) {
        self.clock = clock
        self.now = now
        self.fetch = fetch
    }

    public convenience init(client: SentinelClient, camera: String) {
        self.init { try await client.day(camera: camera, $0) }
    }

    public var today: Double { clock.day(of: now()) }

    /// What the timeline spans: from the oldest loaded midnight to a little above now.
    public var range: SentinelRange {
        SentinelRange(from: merged.oldestDay ?? today, to: min(clock.dayEnd(today), now() + 1_200_000))
    }

    public func has(_ feature: String) -> Bool { days.values.contains { $0.has(feature) } }

    /// The day containing `ts`; true = it is there now (or lies outside of what exists). `again` asks for a day that is
    /// already loaded once more. A day on its way is waited for, not asked for twice.
    @discardableResult
    public func load(_ ts: Double, again: Bool = false) async -> Bool {
        let day = clock.day(of: ts)
        if day > today { return true }
        if let earliest, clock.dayEnd(day) < clock.day(of: earliest) { return true }
        if let task = running[day] { return await task.value }
        if days[day] != nil, !again { return true }
        let range = SentinelRange(from: day, to: clock.dayEnd(day))
        let task = Task { [fetch] () -> Bool in
            let loaded = try? await fetch(range)
            running[day] = nil
            // left while it loaded: no failure
            if loaded == nil, Task.isCancelled { return false }
            failed = loaded == nil
            guard let loaded else { return false }
            if days[day] != loaded {
                days[day] = loaded
                merged = SentinelMergedDays(days)
                runs = SentinelClips.runs(merged.clips)
            }
            return true
        }
        running[day] = task
        return await task.value
    }

    /// A day with its neighbours: an event at midnight needs both.
    @discardableResult
    public func loadAround(_ ts: Double) async -> Bool {
        async let day = load(ts)
        async let before = load(clock.addDays(ts, -1))
        async let after = load(clock.addDays(ts, 1))
        let all = await (day, before, after)
        return all.0
    }

    /// Where playback starts for a wish within a loaded day: there, else at that day's next recording, else at its last
    /// one; nil = that day has none.
    public func start(for ts: Double) -> Double? {
        if SentinelClips.index(at: ts, in: merged.clips) != nil { return ts }
        let from = clock.day(of: ts), to = clock.dayEnd(ts)
        let own = merged.clips.filter { $0.startTime >= from && $0.startTime < to }
        return (own.first { $0.startTime >= ts } ?? own.last)?.startTime
    }

    /// The event before or after a moment (keys p and n).
    public func neighbour(of ts: Double, later: Bool, off: Set<SentinelEventClass> = []) -> SentinelEvent? {
        let events = merged.events.filter { !$0.hidden(off: off) }
        return later ? events.first { $0.timestamp > ts + 500 } : events.last { $0.timestamp < ts - 500 }
    }
}
