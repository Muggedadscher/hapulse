import Foundation
import Testing
@testable import HAPulseKit

/// What the overview shows is worked out from `HomeSummary` instead of all entities: the answers must be the same.
@MainActor
@Suite(.serialized)
struct HomeSummaryTests {
    static let states = ["binary_sensor": ["on", "off"], "lock": ["locked", "unlocked", "jammed"], "cover": ["open", "closed", "opening"],
                         "person": ["home", "not_home"], "alarm_control_panel": ["disarmed", "triggered", "pending"],
                         "media_player": ["playing", "off"], "climate": ["heat", "off"]]

    static func demo() throws -> [String: HAEntity] {
        try DemoHome.load().entities.reduce(into: [:]) { out, e in
            out[e.key] = HAEntity(entityId: e.key, state: e.value["state"]?.string ?? "", attributes: e.value["attributes"]?.object ?? [:],
                                  context: [:], lastChangedMs: 0, lastUpdatedMs: 0)
        }
    }

    /// The demo home many times over with other states, some kinds the overview does not know and some hidden ones.
    @Test func answersAreTheSameAsOverAllEntities() throws {
        let demo = try Self.demo()
        try #require(demo.count > 100)
        var random = Seeded(state: 7)
        let l = Localizer(locale: .de), now = Date.now, locale = Locale(identifier: "de")
        var answers = (chips: Set<String>(), hints: 0, bins: 0, rows: 0)
        for round in 0..<8 {
            var all = demo
            for id in demo.keys.sorted() where Int.random(in: 0..<3, using: &random) > 0 {
                all[id]!.state = ((Self.states[Rooms.domainOf(id)] ?? ["on", "off", "5"]) + ["unavailable"]).randomElement(using: &random)!
                all[id]!.lastChangedMs = Int64(now.timeIntervalSince1970 * 1000) - Int64.random(in: 0..<9_000_000, using: &random)
            }
            for i in 0..<40 { // like a light's name, but another kind
                var e = all["light.living_room_ceiling"]!
                e.entityId = ["light_x.a\(i)", "device_tracker.a\(i)", "sensor.a\(i)", "update.a\(i)"][i % 4]
                all[e.entityId] = e
            }
            let hidden = Set(all.keys.sorted().filter { _ in round > 0 && Int.random(in: 0..<12, using: &random) == 0 })
            let ids = Dictionary(grouping: all.keys.sorted(), by: Rooms.domainOf)
            let few = HomeSummary(idsByDomain: ids, hidden: hidden) { all[$0] }
            let visible = all.filter { !hidden.contains($0.key) }, sorted = visible.values.sorted { $0.entityId < $1.entityId }

            #expect(few.sorted.count < sorted.count)
            #expect(few.sorted.map(\.entityId) == few.sorted.map(\.entityId).sorted())
            #expect(few.sorted == sorted.filter { HomeSummary.holds($0) } && few.byId.count == few.sorted.count)
            let chips = ChipCounts.count(visible, poolPump: SummaryChips.poolPump, poolRequired: SummaryChips.poolRequired)
            #expect(ChipCounts.count(few.byId, poolPump: SummaryChips.poolPump, poolRequired: SummaryChips.poolRequired) == chips)
            let bins = Waste.bins(sorted, now: now, locale: locale)
            #expect(Waste.bins(few.sorted, now: now, locale: locale) == bins)
            let hints = Hints.collect(sorted, now: now, waste: bins, locale: locale)
            let fewHints = Hints.collect(few.sorted, now: now, waste: bins, locale: locale)
            #expect(fewHints.hints == hints.hints && fewHints.recheckAt == hints.recheckAt)
            let card = SecurityOverview.card(sorted, l, [:])
            #expect(SecurityOverview.card(few.sorted, l, [:]) == card)
            #expect(RecentActivity.list(few.sorted, l, [:], limit: 50) == RecentActivity.list(sorted, l, [:], limit: 50))
            answers.chips.insert("\(chips.lightsOn) \(chips.poolPresent)"); answers.hints += hints.hints.count
            answers.bins += bins.count; answers.rows += card?.rows.count ?? 0
        }
        // the comparison above means something only if there was something to say
        #expect(answers.chips.count > 3 && answers.hints > 5 && answers.bins > 8 && answers.rows > 8, "\(answers)")
    }

    /// A tracker or a reading leaves a view that asks for the summary alone; a lamp and a newly found bin do not.
    @Test func aViewIsLeftAloneByTheRest() async throws {
        let ha = FakeHA()
        var o = HAClient.Options()
        o.pingInterval = .seconds(3600)
        let s = HomeSession(client: try HAClient(baseURL: URL(string: "https://ha.example")!, transport: ha, token: { "good" }, options: o))
        await s.start()
        func now(_ id: String, _ state: String, _ a: JSONObject = [:]) -> (String, JSONValue) {
            (id, ["s": .string(state), "a": .object(a), "c": "x", "lc": 1_798_000_000])
        }
        func change(_ id: String, _ plus: JSONValue) async { await ha.push("subscribe_entities", ["c": .object([id: ["+": plus]])]) }
        try await eventuallyMainAsync("subscribed") { await ha.received.contains { $0["type"]?.string == "subscribe_entities" } }
        await ha.push("subscribe_entities", ["a": .object(Dictionary(uniqueKeysWithValues: [
            now("light.a", "off"), now("device_tracker.p", "home"), now("sensor.t", "20"), now("switch.s", "on")]))])
        try await eventuallyMain("loaded") { s.loaded }
        #expect(s.summary.sorted.map(\.entityId) == ["light.a", "switch.s"])

        let view = ViewStandIn(s) { _ = $0.summary; _ = $0.weatherEntity; _ = $0.musicSpeakers() }
        view.watch()
        await change("device_tracker.p", ["s": "not_home"])
        await change("sensor.t", ["s": "21"])
        try await eventuallyMain("both shown") { s.entities["sensor.t"]?.state == "21" && s.entities["device_tracker.p"]?.state == "not_home" }
        try await Task.sleep(for: .milliseconds(50))
        #expect(view.seen == 0)

        await change("light.a", ["s": "on"])
        try await eventuallyMain("the lamp") { view.seen == 1 }
        #expect(s.summary.byId["light.a"]?.state == "on")
        await change("sensor.t", ["a": ["types": .array(["Papier"]), "daysTo": 1]])
        try await eventuallyMain("the bin") { view.seen == 2 }
        #expect(s.summary.byId["sensor.t"] != nil)
        await ha.push("subscribe_entities", ["r": .array(["switch.s"])])
        try await eventuallyMain("gone") { view.seen == 3 }
        #expect(s.summary.sorted.map(\.entityId) == ["light.a", "sensor.t"])
        await s.close()
    }
}

private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
