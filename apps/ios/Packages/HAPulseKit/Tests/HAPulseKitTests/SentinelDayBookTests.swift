import Foundation
import Testing
@testable import SentinelKit

@MainActor
struct SentinelDayBookTests {
    private actor Server {
        var asked: [Double] = []
        var days: [Double: SentinelDay]
        var down = false
        init(_ days: [Double: SentinelDay]) { self.days = days }
        func set(_ d: Double, _ v: SentinelDay) { days[d] = v }
        func set(down v: Bool) { down = v }
        func answer(_ r: SentinelRange) throws -> SentinelDay {
            asked.append(r.from)
            if down { throw URLError(.timedOut) }
            return days[r.from] ?? SentinelDay()
        }
    }

    private let clock = SentinelClock(TimeZone(identifier: "Europe/Berlin")!)
    private let day: Double = 1_791_237_600_000 // 06.10.2026 00:00 in Berlin

    private func event(_ ts: Double) -> SentinelEvent { SentinelEvent(id: "e\(ts)", timestamp: ts, classes: ["person"]) }
    private func clip(_ ts: Double) -> SentinelClip { SentinelClip(id: "c\(ts)", startTime: ts, duration: 60_000) }

    private func book(_ s: Server, hours: Double = 12) -> SentinelDayBook {
        let now = day + hours * 3_600_000
        return SentinelDayBook(clock: clock, now: { now }) { try await s.answer($0) }
    }

    @Test func everyDayOnceAndTodayAgain() async {
        let s = Server([day: SentinelDay(clips: [clip(day + 1000)])]), b = book(s)
        #expect(clock.day(of: day) == day)
        async let one = b.load(day + 5)
        async let two = b.load(day + 6)
        let both = await (one, two)
        #expect(both.0 && both.1)
        await b.load(day)
        #expect(await s.asked == [day])
        await s.set(day, SentinelDay(clips: [clip(day + 1000), clip(day + 61_000)]))
        await b.load(day, again: true)
        #expect(await s.asked.count == 2 && b.merged.clips.count == 2)
        // tomorrow does not exist yet, nothing is asked for
        #expect(await b.load(clock.addDays(day, 1)))
        #expect(await s.asked.count == 2)
    }

    @Test func nothingOlderThanTheRecordings() async {
        let s = Server([:]), b = book(s)
        b.earliest = clock.addDays(day, -2) + 3_600_000
        await b.load(clock.addDays(day, -2))
        await b.load(clock.addDays(day, -4))
        #expect(await s.asked == [clock.addDays(day, -2)])
    }

    @Test func aFailureEndsWithTheNextAnswer() async {
        let s = Server([:]), b = book(s)
        await s.set(down: true)
        #expect(await !b.load(day))
        #expect(b.failed && b.days.isEmpty)
        await s.set(down: false)
        #expect(await b.load(day))
        #expect(!b.failed)
    }

    @Test func startAndNeighbours() async {
        let yesterday = clock.addDays(day, -1), h = 3_600_000.0
        let s = Server([day: SentinelDay(clips: [clip(day + h)], events: [event(day + h)]),
                        yesterday: SentinelDay(clips: [clip(yesterday + h), clip(yesterday + 3 * h)], events: [event(yesterday + h)])])
        let b = book(s)
        await b.loadAround(day)
        #expect(b.range.from == yesterday && b.range.to == day + 12 * h + 1_200_000)
        #expect(b.start(for: yesterday + h + 10) == yesterday + h + 10)
        #expect(b.start(for: yesterday + 2 * h) == yesterday + 3 * h)
        #expect(b.start(for: yesterday + 9 * h) == yesterday + 3 * h)
        #expect(b.start(for: clock.addDays(day, -5)) == nil)
        #expect(b.neighbour(of: day, later: true)?.timestamp == day + h && b.neighbour(of: day, later: false)?.timestamp == yesterday + h)
        #expect(b.neighbour(of: day, later: true, off: [.person]) == nil)
    }
}
