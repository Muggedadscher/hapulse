import Foundation
import Observation

/// Today's runs of all automations, from Home Assistant's logbook, kept current while the page is open.
@MainActor
@Observable
public final class AutomationRunsStore {
    /// Newest first; nil until the first answer.
    public private(set) var runs: [AutomationRun]?
    /// The last request failed; what was read before stays.
    public private(set) var failed = false
    /// Midnight of the day the runs belong to.
    public private(set) var day: Date?
    private var generation = 0

    public init() {}

    /// Reads the day from its midnight on. An answer that a newer request overtook is dropped.
    public func load(_ session: HomeSession, now: Date = Date(), calendar: Calendar = .current) async {
        generation += 1
        let mine = generation
        let start = calendar.startOfDay(for: now)
        if day != start {
            day = start
            runs = nil
            failed = false
        }
        let ids = session.entities.entities.keys.filter { $0.hasPrefix("automation.") }.sorted()
        guard !ids.isEmpty else {
            runs = []
            return
        }
        let answer = try? await session.client.command([
            "type": "logbook/get_events", "start_time": .string(ISO8601.string(start)),
            "end_time": .string(ISO8601.string(now.addingTimeInterval(60))), "entity_ids": .array(ids.map(JSONValue.string)),
        ])
        guard mine == generation, !Task.isCancelled else { return }
        guard let answer else {
            failed = true
            return
        }
        failed = false
        let read = AutomationRuns.parse(answer).filter { $0.when >= start }
        // seen live and not in the answer yet: Home Assistant writes its database every few seconds
        let waiting = (runs ?? []).filter { r in r.trigger == nil && !read.contains { Self.same($0, r) } }
        runs = (read + waiting).sorted(by: AutomationRuns.newestFirst)
    }

    /// An automation ran while the page is open: counted at once, its trigger comes with the next `load`. True when it was
    /// new, so the caller knows that a `load` is due.
    @discardableResult
    public func follow(_ e: HAEntity) -> Bool {
        guard let runs, let day, e.domain == "automation",
              let when = e.attributes["last_triggered"]?.string.flatMap(ISO8601.parse), when >= day else { return false }
        let run = AutomationRun(id: e.entityId, when: when, trigger: nil)
        guard !runs.contains(where: { Self.same($0, run) || ($0.id == run.id && $0.when > when) }) else { return false }
        self.runs = (runs + [run]).sorted(by: AutomationRuns.newestFirst)
        return true
    }

    /// The logbook's time is that of the event, the entity's a moment later or earlier.
    private static func same(_ a: AutomationRun, _ b: AutomationRun) -> Bool {
        a.id == b.id && abs(a.when.timeIntervalSince(b.when)) < 0.5
    }
}
