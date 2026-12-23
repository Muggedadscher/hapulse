import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import HAPulseKit
import Testing
@testable import SentinelKit

@MainActor
struct SentinelOverviewTests {
    private static let cams = #"[{"id":"33","name":"Hof","recording":true,"online":true,"eventsToday":4,"lastEventTs":1000},{"id":"40","name":"Tor","recording":true,"online":false,"eventsToday":0}]"#
    private static let stats = #"{"cameras":2,"recording":1,"eventsToday":4,"segments":9,"bytes":1073741824,"earliest":null,"retentionDays":14,"diskFree":100,"diskTotal":200,"minFreeBytes":10}"#

    private func server() async -> (FakeSentinel, SentinelClient) {
        let http = FakeSentinel()
        await http.set("api/cameras", 200, Self.cams)
        await http.set("api/stats", 200, Self.stats)
        await http.set("api/recent-events", 200, #"[{"camera":"33","cameraName":"Hof","ts":1000,"classes":["person"],"score":0.9}]"#)
        return (http, SentinelClient(origin: "https://192.0.2.7:10443", token: "tok", http: http))
    }

    @Test func loadsAndKeepsOldDataWhileUnreachable() async {
        let (http, c) = await server(), s = SentinelOverviewStore()
        #expect(s.phase == .loading)
        // the histogram is missing (an older server): the rest shows
        await s.refresh(c)
        #expect(s.phase == .ready && s.cameras.count == 2 && s.recent.count == 1 && s.histogram.isEmpty && !s.stale)
        await http.set("api/events-histogram", 200, #"{"buckets":[0,3]}"#)
        await s.refresh(c)
        #expect(s.histogram == [0, 3])
        await http.set("api/stats", 503, "{}")
        await s.refresh(c)
        #expect(s.phase == .ready && s.stale && s.errorStatus == 503 && s.cameras.count == 2)
        // the token no longer counts: nothing old on screen
        await http.set("api/cameras", 401, "{}")
        await http.set("api/stats", 401, "{}")
        await s.refresh(c)
        #expect(s.phase == .failed && s.errorStatus == 401)
        #expect(s.cameras.isEmpty && s.recent.isEmpty && s.stats == nil && s.histogram.isEmpty)
    }

    @Test func anotherSentinelStartsFromNothing() async {
        let (_, c) = await server(), s = SentinelOverviewStore()
        await s.refresh(c)
        await s.refresh(SentinelClient(origin: "https://192.0.2.8:10443", token: "tok", http: FakeSentinel()))
        #expect(s.phase == .failed && s.errorStatus == 0 && s.cameras.isEmpty && s.stats == nil)
    }

    @Test func tafel() {
        let l = Localizer(locale: .de)
        func cam(_ online: Bool, _ stalled: Bool) -> SentinelCamera { SentinelCamera(id: "1", name: "x", recording: true, online: online, stalled: stalled, eventsToday: 0) }
        var st = SentinelStats(cameras: 3, recording: 1, eventsToday: 1234, segments: 1, bytes: 912_043_225_907, earliest: 1, retentionDays: 14,
                               diskFree: 2e12, diskTotal: 4e12, minFreeBytes: 1e11)
        let now = 14 * SentinelClock.dayMs + 1
        let bad = SentinelTafel(cameras: [cam(true, false), cam(false, true), cam(false, false)], stats: st, now: now, l)
        #expect(bad.parts == ["1 Kamera offline", "1 Aufnahme hängt"] && bad.tone == .danger)
        #expect(bad.figures.map(\.value) == ["1.234", "1/3", "849,4", "14"] && bad.figures.map(\.unit) == [nil, nil, "GB", "Tage"])
        let good = SentinelTafel(cameras: [cam(true, false), cam(true, false), cam(true, false)], stats: st, now: 3_600_000, l)
        #expect(good.parts == ["Alle Kameras online"] && good.tone == .ok && good.figures[3].value == "<1 Tag" && good.figures[3].unit == nil)
        st.storageOk = false
        #expect(SentinelTafel(cameras: [], stats: st, now: now, l).parts == [l.t("nvr.hero.storageProblem")])
    }

    @Test func wordsForSmallTilesAndNotes() {
        let l = Localizer(locale: .de)
        func cam(_ name: String, recording: Bool = true, online: Bool = true, stalled: Bool = false) -> SentinelCamera {
            SentinelCamera(id: name, name: name, recording: recording, online: online, stalled: stalled, eventsToday: 7)
        }
        let list = [cam("a"), cam("b", online: false), cam("c", online: false, stalled: true), cam("d", recording: false, online: false)]
        #expect(list.map { $0.shortProblem(l) } == [nil, "Offline", "Hängt", nil])
        #expect(SentinelProblems.parts(list, l) == ["1 Kamera offline", "1 Aufnahme hängt"])
        #expect(SentinelProblems.parts([list[0], list[3]], l).isEmpty)
        #expect(SentinelRooms.notRecording(list).map(\.name) == ["b", "c"])
        #expect(list[0].eventsText(l) == "7 heute")
    }

    @Test func dayPrefix() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Berlin")!
        func at(_ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Double {
            cal.date(from: DateComponents(year: 2026, month: m, day: d, hour: h, minute: min))!.timeIntervalSince1970 * 1000
        }
        let de = Locale(identifier: "de")
        #expect(SentinelText.dayPrefix(at(10, 6, 0), now: at(10, 6, 12), locale: de, calendar: cal) == nil)
        #expect(SentinelText.dayPrefix(at(10, 6, 13), now: at(10, 6, 12), locale: de, calendar: cal) == nil)
        #expect(SentinelText.dayPrefix(at(10, 3, 9), now: at(10, 6, 12), locale: de, calendar: cal) == "3.10.")
        #expect(SentinelText.dayPrefix(at(10, 3, 9), now: at(10, 6, 12), locale: Locale(identifier: "en"), calendar: cal) == "10/3")
        // the 23-hour day: just after midnight the day before is still yesterday
        #expect(SentinelText.dayPrefix(at(3, 28, 23, 30), now: at(3, 30, 0, 15), locale: de, calendar: cal) == "28.3.")
        #if !os(Linux)
        #expect(SentinelText.dayPrefix(at(3, 29, 0, 30), now: at(3, 30, 0, 15), locale: de, calendar: cal) == "gestern")
        #endif
    }
}
