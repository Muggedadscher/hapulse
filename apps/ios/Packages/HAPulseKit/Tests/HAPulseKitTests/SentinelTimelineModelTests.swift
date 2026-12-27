import Foundation
import Testing
@testable import SentinelKit

@MainActor
struct SentinelTimelineModelTests {
    private final class Player: SentinelTimelinePlayer {
        var live = true, position: Double?, settling = false, calls: [String] = []
        func play(at ts: Double) { live = false; position = ts; calls.append("play \(Int(ts))") }
        func goLive() { live = true; position = nil; calls.append("live") }
        func scrubBegin() { calls.append("begin") }
        func scrubMove(to ts: Double) { calls.append("move \(Int(ts))") }
        func scrubEnd(at ts: Double) { calls.append("end \(Int(ts))") }
    }

    private final class Clock { var now = 100_000_000.0 }

    private func event(_ ts: Double) -> SentinelEvent { SentinelEvent(id: "e\(Int(ts))", timestamp: ts, classes: ["person"]) }

    private func make(_ events: [Double] = []) -> (SentinelTimelineModel, Player, Clock) {
        let p = Player(), c = Clock()
        let m = SentinelTimelineModel(player: p, now: { c.now })
        m.setHeight(720)
        m.set(events: events.map(event), range: SentinelRange(from: 0, to: c.now + 1_200_000))
        return (m, p, c)
    }

    @Test func geometry() {
        let (m, _, c) = make()
        // two hours on screen, the line at 35 %, newer above
        func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-6 }
        #expect(near(m.px * 7_200_000, 720) && near(m.y(c.now), 252) && near(m.y(c.now - 600_000), 312) && near(m.y(c.now + 600_000), 192))
        #expect(abs(m.time(y: m.y(12_345_678)) - 12_345_678) < 0.01)
        m.setHeight(360)
        #expect(near(m.px * 7_200_000, 360))
        let marks = m.marks(SentinelClock(TimeZone(identifier: "UTC")!))
        #expect(marks.step == 1_800_000 && marks.labels.allSatisfy { $0.truncatingRemainder(dividingBy: 1_800_000) == 0 })
        #expect(marks.ticks.contains { $0.size == 1 } && marks.ticks.filter { $0.size == 2 }.map(\.ts) == marks.labels)
    }

    @Test func followsThePicture() {
        let (m, p, c) = make()
        c.now += 100
        m.tick()
        c.now += 60_000
        #expect(m.tick())
        for _ in 0..<60 { c.now += 16; m.tick() }
        #expect(abs(m.center - c.now) * m.px < 0.2)
        // away in a glide, not at once
        p.play(at: 90_000_000)
        c.now += 16
        #expect(m.tick() && m.center > 90_000_000 && m.center < 100_000_000)
        for _ in 0..<120 { c.now += 16; m.tick() }
        #expect(m.center == 90_000_000)
        // the picture is still on its way to where the finger left the line
        p.settling = true
        p.position = 80_000_000
        c.now += 100
        #expect(!m.tick() && m.center == 90_000_000)
        p.settling = false
        m.reduceMotion = true
        #expect(!m.tick() && m.center == 80_000_000)
    }

    @Test func aFingerScrubs() {
        let (m, p, c) = make([99_000_000, 98_000_000])
        m.move(to: 5)
        #expect(p.calls.isEmpty)
        m.begin()
        // still at live: nothing starts
        m.move(to: c.now - 2000)
        #expect(p.calls == ["begin"])
        m.move(to: c.now - 60_000)
        m.move(to: 98_500_000)
        #expect(p.calls == ["begin", "play 99940000", "begin", "move 98500000"] && m.passed == 1)
        // while it moves the timeline does not follow the picture
        m.tick()
        #expect(m.center == 98_500_000)
        c.now += 60
        m.move(to: 97_000_000)
        #expect(m.passed == 2)
        // neither before the loaded days nor into the future
        m.move(to: -5)
        #expect(m.center == 0)
        m.move(to: c.now + 900_000)
        #expect(m.center == c.now && m.arrived == 1)
        m.move(to: 99_000_000)
        m.end()
        #expect(p.calls.last == "end 99000000" && !m.moving)
    }

    @Test func aTouchAtLiveChangesNothing() {
        let (m, p, _) = make()
        m.begin()
        m.end()
        #expect(p.calls.isEmpty && p.live)
        // nor does one while a recording plays
        p.play(at: 90_000_000)
        m.begin()
        m.end()
        #expect(p.calls == ["play 90000000"])
    }

    @Test func groupsAndPictures() {
        let (m, p, c) = make([99_000_000, 98_990_000, 98_600_000, 97_000_000])
        #expect(m.groups.map(\.events.count) == [2, 1, 1])
        // 40 points below the first one: no room for its picture
        #expect(m.pictured == ["e99000000", "e97000000"])
        #expect(m.group(at: m.y(98_600_000) + 10, onPicture: false)?.newest.timestamp == 98_600_000)
        #expect(m.group(at: m.y(98_600_000) - 5, onPicture: true)?.newest.timestamp == 99_000_000)
        #expect(m.group(at: m.y(99_000_000) - 60, onPicture: false) == nil)
        // a single one opens, two are pulled apart first
        #expect(m.open(m.groups[1], clips: [])?.timestamp == 98_600_000 && p.calls.isEmpty)
        #expect(m.open(m.groups[0], clips: [SentinelClip(id: "c", startTime: 98_000_000, duration: 2_000_000)]) == nil)
        #expect(p.calls == ["play 98995000"])
        for _ in 0..<120 { c.now += 16; m.tick() }
        #expect(m.groups.allSatisfy { $0.events.count == 1 } && m.center == 98_995_000)
        #expect(m.y(98_990_000) - m.y(99_000_000) > 14)
    }

    /// A long event ends at the capsule above it instead of running into it, and a tap in between means the nearer one.
    @Test func barsDoNotOverlap() {
        let (m, _, c) = make()
        let long = SentinelEvent(id: "long", timestamp: 98_970_000, startTs: 98_700_000, endTs: 98_995_000, classes: ["person"])
        m.set(events: [event(99_002_000), event(99_000_000), long], range: SentinelRange(from: 0, to: c.now + 1_200_000))
        m.zoom(to: 0.001) // a point per second
        m.begin()
        m.move(to: 99_000_000)
        #expect(m.groups.map(\.events.count) == [2, 1])
        let bars = m.bars
        #expect(bars.map(\.group) == m.groups && bars[1].top - bars[0].bottom >= 3 - 1e-9 && bars[0].bottom - bars[0].top >= 16)
        #expect(abs(bars[1].bottom - m.y(98_700_000)) < 1)
        #expect(m.group(at: bars[0].bottom - 1, onPicture: false)?.events.count == 2)
        #expect(m.group(at: bars[1].top + 1, onPicture: false)?.newest.id == "long")
    }

    /// An event is a bar as long as it lasted: a tap anywhere on it means it, and it stays while a part is on screen.
    @Test func aBarIsAsLongAsTheEvent() {
        let (m, _, c) = make()
        let long = SentinelEvent(id: "long", timestamp: 98_000_000, startTs: 97_900_000, endTs: 98_300_000, classes: ["person"])
        m.set(events: [event(99_000_000), long], range: SentinelRange(from: 0, to: c.now + 1_200_000))
        m.zoom(to: 0.001) // a point per second
        m.begin()
        m.move(to: 98_400_000)
        #expect(m.groups.last?.span(now: c.now) == SentinelRange(from: 97_900_000, to: 98_300_000))
        #expect(m.groups.first?.span(now: c.now) == SentinelRange(from: 99_000_000, to: 99_000_000))
        #expect(m.group(at: m.y(98_290_000), onPicture: false)?.newest.id == "long")
        #expect(m.group(at: m.y(98_330_000), onPicture: false) == nil)
        // its trigger has left the screen at the bottom, its end has not
        m.move(to: 98_000_000 + (800 - 252) / m.px)
        #expect(abs(m.y(98_000_000) - 800) < 1 && m.shown.contains { $0.newest.id == "long" })
    }

    @Test func zoomKeepsTheLine() {
        let (m, _, _) = make()
        let at = m.center
        m.zoom(to: 1)
        #expect(m.px == m.maxPx && m.center == at)
        m.zoom(to: 0)
        #expect(m.px == m.minPx && m.center == at)
    }

    @Test("a clip brings the timeline closer, closing it goes back")
    func closerForAClip() {
        let (m, _, c) = make()
        func run() { for _ in 0..<120 { c.now += 16; m.tick() } }
        func near(_ a: Double, _ b: Double) -> Bool { abs(a / b - 1) < 1e-9 }
        let far = m.px, clip = SentinelRange(from: 98_000_000, to: 98_180_000)
        m.closer(to: clip)
        // the clip's bar comes in meanwhile
        m.setHeight(600)
        run()
        #expect(near(m.px * 180_000, 150))
        // a longer one is on screen already
        m.closer(to: SentinelRange(from: 98_000_000, to: 98_600_000))
        run()
        #expect(near(m.px * 180_000, 150))
        m.setHeight(720)
        m.back()
        run()
        #expect(near(m.px, far))
        // nothing is closer than the two minutes the finger reaches
        m.closer(to: SentinelRange(from: 98_000_000, to: 98_010_000))
        run()
        #expect(near(m.px, m.maxPx))
        // two fingers meanwhile: their scale stays
        m.zoom(to: m.px / 2)
        let own = m.px
        m.back()
        run()
        #expect(m.px == own)
    }

    @Test("the day on the line and the days on screen change with midnight only")
    func theDays() {
        let p = Player(), c = Clock()
        let clock = SentinelClock(.gmt)
        let midnight = clock.day(of: c.now)
        let m = SentinelTimelineModel(player: p, at: midnight + 60_000, clock: clock, now: { c.now })
        m.setHeight(720)
        let before = clock.addDays(midnight, -1)
        #expect(m.day == midnight)
        #expect(m.days == SentinelRange(from: before, to: midnight))
        m.set(events: [], range: SentinelRange(from: clock.addDays(midnight, -2), to: c.now + 1_200_000))
        m.begin()
        m.move(to: midnight - 60_000)
        #expect(m.day == before)
        #expect(m.days.to == midnight)
        m.move(to: midnight - 7_200_000)
        #expect(m.days.to == before)
    }

    @Test("an edge on the line holds the timeline there, the finger takes it along")
    func held() {
        let (m, p, c) = make()
        var edge: Double? = 99_000_000, heard: [Double] = []
        m.hold = { edge }
        m.onMoved = { heard.append($0); edge = $0 }
        m.reduceMotion = true
        m.tick()
        #expect(m.center == 99_000_000 && p.live)
        m.begin()
        m.move(to: 98_000_000)
        m.end()
        m.tick()
        #expect(heard == [98_000_000] && m.center == 98_000_000)
        edge = nil
        p.goLive()
        m.tick()
        #expect(m.center == c.now)
    }
}
