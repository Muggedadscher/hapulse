import Foundation
import Testing
@testable import HAPulseKit

/// History and activity of an entity against the web (`Fixtures/history.json`), and what the app draws from them.
@Suite struct HistoryTests {
    private let now = Date(timeIntervalSince1970: 1_781_516_460)

    private func same(_ got: [HistoryPoint], _ want: JSONValue?) -> Bool {
        let w = want?.array ?? []
        return got.count == w.count && zip(got, w).allSatisfy { a, b in
            a.state == b["state"]?.string && abs(a.start.timeIntervalSince1970 * 1000 - (b["start"]?.number ?? 0)) < 1
        }
    }

    @Test func answersLikeTheWeb() throws {
        let g = try Golden.load("history", as: JSONValue.self)
        let series = try #require(g["series"]?.array)
        #expect(series.count == 200)
        for c in series {
            let points = EntityHistory.parseStates(c["input"])
            #expect(same(points, c["points"]), "\(c)")
            #expect(EntityHistory.isNumeric(points) == c["numeric"]?.bool, "\(c)")
        }
        for c in g["logbook"]?.array ?? [] {
            let got = EntityHistory.parseLogbook(c["input"]), want = c["entries"]?.array ?? []
            #expect(got.map(\.state) == want.compactMap { $0["state"]?.string }, "\(c)")
            #expect(got.map { ($0.when.timeIntervalSince1970 * 1000).rounded() } == want.compactMap { $0["when"]?.number?.rounded() }, "\(c)")
        }
        #expect(EntityHistory.parseStates(nil).isEmpty && EntityHistory.parseLogbook(.object([:])).isEmpty)
    }

    @Test func demoPastLikeTheWeb() throws {
        let g = try Golden.load("history", as: JSONValue.self)
        let end = try #require(ISO8601.parse(g["now"]?.string ?? ""))
        let cases = try #require(g["demo"]?.array)
        #expect(cases.count == 22)
        for c in cases {
            let id = c["id"]?.string ?? ""
            let got = EntityHistory.demo(id, state: c["state"]?.string ?? "", start: end.addingTimeInterval(-(c["hours"]?.number ?? 0) * 3600), end: end)
            #expect(same(got, c["points"]), "\(id)")
        }
    }

    @Test func rangesAndTones() {
        #expect(HistoryRange(stored: "7d") == .week && HistoryRange(stored: "x") == .day && HistoryRange(stored: nil) == .day)
        #expect(EntityHistory.tone("off") == .neutral && EntityHistory.tone("heat") == .active && EntityHistory.tone("unknown") == .unavailable)
    }

    private func p(_ state: String, _ minute: Double) -> HistoryPoint { HistoryPoint(state: state, start: now.addingTimeInterval(minute * 60)) }

    @Test func stretches() {
        let end = now.addingTimeInterval(3600)
        // before the shown time, twice the same, after the end
        let s = EntityHistory.segments([p("off", -50), p("on", -10), p("on", 5), p("off", 30), p("on", 90)], start: now, end: end)
        #expect(s.map(\.state) == ["on", "off"])
        #expect(s.first?.from == now && s.first?.to == now.addingTimeInterval(1800) && s.last?.to == end)
        #expect(EntityHistory.segments([], start: now, end: end).isEmpty)
    }

    @Test func thousandsOfChanges() {
        let end = now.addingTimeInterval(30 * 86400)
        // 10 s of motion every 10 minutes for 30 days
        let points = (0..<4320).flatMap { i in [p("off", Double(i) * 10), p("on", Double(i) * 10 + 5), p("off", Double(i) * 10 + 5 + 1 / 6)] }
        let all = EntityHistory.segments(points, start: now, end: end)
        let few = EntityHistory.drawable(all)
        #expect(all.count > 8000 && few.count <= 300)
        #expect(few.first?.from == now && few.last?.to == end)
        #expect(zip(few, few.dropFirst()).allSatisfy { $0.to == $1.from })
        #expect(few.contains { $0.state == "on" })
        // a single short event in a month of nothing stays visible
        let one = EntityHistory.segments([p("off", 0), p("on", 1000), p("off", 1001)] + (0..<400).map { p($0.isMultiple(of: 2) ? "unknown" : "off", 2000 + Double($0)) }, start: now, end: end)
        #expect(EntityHistory.drawable(one).contains { $0.state == "on" })
        #expect(EntityHistory.drawable(Array(all.prefix(20))) == Array(all.prefix(20)))
    }

    @Test func thinnedValuesKeepThePeaks() {
        let end = now.addingTimeInterval(86400)
        var points = (0..<8640).map { p(String(20 + Double($0 % 7) / 10), Double($0) / 6) }
        points[5000] = HistoryPoint(state: "99", start: points[5000].start)
        points[6000] = HistoryPoint(state: "-5", start: points[6000].start)
        points[7000] = HistoryPoint(state: "unavailable", start: points[7000].start)
        let v = EntityHistory.values(points, start: now, end: end)
        #expect(v.count <= 400 && v.map(\.value).max() == 99 && v.map(\.value).min() == -5)
        #expect(zip(v, v.dropFirst()).allSatisfy { $0.time <= $1.time })
        // the value from before the shown time starts at its left edge
        #expect(EntityHistory.values([p("21", -30), p("22", 10)], start: now, end: end).first?.time == now)
    }

    @Test func daysNewestFirst() {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        let e = [0.0, -60, -1500, -1510].map { LogbookEntry(when: now.addingTimeInterval($0 * 60), state: "on") }
        #expect(EntityHistory.days(e, calendar: c).map(\.rows.count) == [2, 2])
    }

    @Test func rangeIsSavedWhereTheWebKeepsIt() {
        var user: JSONObject = ["favorites": .array(["light.a"])], snap: JSONObject = ["customization": ["x": 1]]
        SettingsWrite.apply(.init(historyRange: .week), toUser: &user)
        SettingsWrite.apply(.init(historyRange: .month), toSnapshot: &snap)
        #expect(user["detailHistoryRange"] == "7d" && user["favorites"] == .array(["light.a"]))
        #expect(snap["customization"]?["detailHistoryRange"] == "30d" && snap["customization"]?["x"] == 1)
        #expect(SettingsState(raw: snap).historyRange == .month)
    }
}

@MainActor
@Suite(.serialized)
struct HistoryStoreTests {
    private func demo() async throws -> HomeSession {
        var o = HAClient.Options()
        o.pingInterval = .seconds(3600)
        let s = HomeSession(client: try HAClient(baseURL: URL(string: "https://demo.invalid")!, transport: DemoHA(home: try DemoHome.load()),
                                                 token: { DemoHA.token }, options: o))
        await s.start()
        try await eventuallyMain("loaded") { s.loaded }
        return s
    }

    @Test func loadsAndFollows() async throws {
        let s = try await demo(), store = EntityHistoryStore()
        let id = "light.living_room_ceiling"
        await store.load(s, id, .day)
        let l = try #require(store.loaded)
        #expect(!store.loading && !l.failed && !l.numeric && l.points.last?.state == "on" && l.entries?.first?.state == "on")
        let before = try #require(l.entries).count
        #expect(before > 3)

        // switched while it is open: there at once, and again after a new reading
        s.send("light", "turn_off", target: ["entity_id": .string(id)])
        try await eventuallyMain("off") { s.entities[id]?.state == "off" }
        store.follow(try #require(s.entities[id]))
        #expect(store.loaded?.entries?.first?.state == "off" && store.loaded?.entries?.count == before + 1)
        store.follow(try #require(s.entities[id]))
        #expect(store.loaded?.entries?.count == before + 1)
        await store.load(s, id, .week)
        #expect(store.loaded?.range == .week && store.loaded?.points.last?.state == "off" && store.loaded?.entries?.first?.state == "off")

        // measured values: a chart, no activity
        await store.load(s, "sensor.living_room_temperature", .day)
        #expect(store.loaded?.numeric == true && store.loaded?.entries?.isEmpty == true)
        await s.stop()
    }

    /// The place kept for a history is the one it then takes: a chart or a bar.
    @Test func whatWillComeIsKnownBefore() async throws {
        let s = try await demo(), store = EntityHistoryStore()
        for id in ["light.living_room_ceiling", "sensor.living_room_temperature"] {
            await store.load(s, id, .day)
            #expect(store.loaded?.numeric == EntityHistory.measures(try #require(s.entities[id])), "\(id)")
        }
        var gone = try #require(s.entities["sensor.living_room_temperature"])
        gone.state = "unavailable"
        #expect(EntityHistory.measures(gone))
        await s.stop()
    }

    @Test func noAnswerIsNotNoChanges() async throws {
        let s = try await demo(), store = EntityHistoryStore()
        await s.stop()
        await store.load(s, "light.living_room_ceiling", .day)
        #expect(store.loaded?.failed == true && store.loaded?.entries == nil && store.loading == false)
    }

    @Test func theLastRequestWins() async throws {
        let s = try await demo(), store = EntityHistoryStore()
        // The month request starts first; `async let` fixes no order, so the day request only starts once the month
        // request is under way (or already done, then the day request wins anyway).
        let first = Task { await store.load(s, "light.living_room_ceiling", .month) }
        while !store.loading && store.loaded == nil { await Task.yield() }
        await store.load(s, "sensor.living_room_temperature", .day)
        await first.value
        #expect(store.loading == false && store.loaded != nil)
        let last = store.loaded
        #expect(last?.id == "sensor.living_room_temperature" && last?.range == .day)
        await s.stop()
    }
}
