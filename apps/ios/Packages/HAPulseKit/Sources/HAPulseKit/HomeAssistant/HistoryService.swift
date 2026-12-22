import Foundation
import Observation

extension HomeSession {
    /// The states of one entity over the time (web `fetchHistory`).
    func history(_ id: String, start: Date, end: Date) async throws -> [HistoryPoint] {
        let res = try await client.command([
            "type": "history/history_during_period", "start_time": .string(ISO8601.string(start)), "end_time": .string(ISO8601.string(end)),
            "entity_ids": .array([.string(id)]), "minimal_response": true, "no_attributes": true,
        ])
        return EntityHistory.parseStates(res[id])
    }

    /// A sensor's readings, every change (web `getHistory` with `fetchSensorHistory`).
    public func sensorHistory(_ id: String, start: Date, end: Date) async throws -> [BatteryHistory.Point] {
        let res = try await client.command([
            "type": "history/history_during_period", "start_time": .string(ISO8601.string(start)), "end_time": .string(ISO8601.string(end)),
            "entity_ids": .array([.string(id)]), "minimal_response": true, "no_attributes": true, "significant_changes_only": false,
        ])
        return BatteryHistory.points(res[id])
    }

    /// The changes of one entity, newest first (web `fetchLogbook`).
    func logbook(_ id: String, start: Date, end: Date) async throws -> [LogbookEntry] {
        let res = try await client.command([
            "type": "logbook/get_events", "start_time": .string(ISO8601.string(start)), "end_time": .string(ISO8601.string(end)),
            "entity_ids": .array([.string(id)]),
        ])
        return EntityHistory.parseLogbook(res)
    }
}

/// History and activity of the open detail. The old series stays while another range loads (the web dims it), another
/// entity starts empty; an answer that comes too late is dropped.
@MainActor
@Observable
public final class EntityHistoryStore {
    /// What was loaded, together with its time, so axes and series always fit.
    public struct Loaded: Sendable, Equatable {
        public let id: String
        public let range: HistoryRange
        /// When it was read; what happened since is added by `follow`.
        public var end: Date
        public var points: [HistoryPoint]
        /// nil when the logbook did not answer (it can fail alone).
        public var entries: [LogbookEntry]?
        /// Home Assistant did not answer: nothing is known, which is not the same as "no history".
        public let failed: Bool
        /// Measured values (a chart) instead of states (a bar).
        public fileprivate(set) var numeric: Bool

        public init(id: String, range: HistoryRange, end: Date, points: [HistoryPoint], entries: [LogbookEntry]?, failed: Bool = false) {
            self.id = id
            self.range = range
            self.end = end
            self.points = points
            self.entries = entries
            self.failed = failed
            numeric = EntityHistory.isNumeric(points)
        }

        public var start: Date { end.addingTimeInterval(-range.seconds) }
        /// The last real change; nil when the series only holds the state it began with.
        public var lastChange: Date? {
            zip(points, points.dropFirst()).reversed().first { $0.state != $1.state }?.1.start
        }
    }

    public private(set) var loaded: Loaded?
    public private(set) var loading = false
    private var generation = 0

    public init() {}

    public func load(_ session: HomeSession, _ id: String, _ range: HistoryRange, now: @Sendable () -> Date = { Date() }) async {
        generation += 1
        let mine = generation
        if loaded?.id != id { loaded = nil }
        loading = true
        let end = now(), start = end.addingTimeInterval(-range.seconds)
        // one of them can fail alone (an entity left out of the logbook)
        async let h = try? session.history(id, start: start, end: end)
        async let l = try? session.logbook(id, start: start, end: end)
        let (points, entries) = await (h, l)
        // a newer request took over; a closed detail cancels this one
        guard mine == generation else { return }
        loading = false
        guard !Task.isCancelled else { return }
        loaded = Loaded(id: id, range: range, end: end, points: points ?? [], entries: entries, failed: points == nil)
        if let e = session.entities[id] { follow(e) }
    }

    /// A change while the detail is open, or one Home Assistant has not written to its database yet (it does so every
    /// few seconds): added at the end instead of reading everything again.
    public func follow(_ e: HAEntity) {
        guard var l = loaded, l.id == e.entityId, !l.failed, l.points.last?.state != e.state else { return }
        let at = e.lastChanged
        guard at > l.points.last?.start ?? l.start, at >= l.start else { return }
        l.points.append(HistoryPoint(state: e.state, start: at))
        // measured values are no activity (Home Assistant's logbook leaves them out too)
        if EntityHistory.number(e.state) == nil, let last = l.entries, at > last.first?.when ?? .distantPast, last.first?.state != e.state {
            l.entries = [LogbookEntry(when: at, state: e.state)] + last
        }
        l.end = max(l.end, at)
        l.numeric = EntityHistory.isNumeric(l.points)
        loaded = l
    }
}
