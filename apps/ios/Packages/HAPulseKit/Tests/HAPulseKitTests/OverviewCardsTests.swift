import Foundation
import Testing
@testable import HAPulseKit

/// The security and activity card of the overview against the web's rendered cards (`Fixtures/overviewCards.json`).
@Suite struct OverviewCardsTests {
    let g: JSONValue
    let l: Localizer
    let states: [String: String]

    init() throws {
        g = try Golden.load("overviewCards", as: JSONValue.self)
        l = Localizer(locale: .en)
        states = (g["states"]?.object ?? [:]).compactMapValues(\.string)
    }

    @Test func securityRows() throws {
        let homes = try #require(g["homes"]?.array)
        #expect(homes.count == 250)
        for (i, h) in homes.enumerated() {
            let list = (h["entities"]?.array ?? []).map(SecurityTests.entity)
            let card = SecurityOverview.card(list, l, states)
            guard let want = h["security"], want != .null else {
                #expect(card == nil, "home \(i)")
                continue
            }
            let got = try #require(card, "home \(i)")
            let rows = want["rows"]?.array ?? []
            #expect(got.rows.map(\.label) == rows.map { $0["label"]?.string ?? "" }, "home \(i)")
            #expect(got.rows.map(\.value) == rows.map { $0["value"]?.string ?? "" }, "home \(i)")
            #expect(got.rows.map { $0.tone?.rawValue } == rows.map { $0["tone"]?.string }, "home \(i)")
            for (a, b) in zip(got.rows, rows) where a.kind != .garage { // the web draws garages itself
                #expect(a.icon == "lucide.\(b["icon"]?.string ?? "")", "home \(i)")
            }
            #expect(got.allNormal == want["allNormal"]?.bool, "home \(i)")
        }
    }

    /// With Sentinel its cameras count, not Home Assistant's: "2 aktiv" while all of them record, else how many do.
    @Test func sentinelCameras() throws {
        let de = Localizer(locale: .de)
        func row(_ total: Int, _ active: Int) -> SecurityOverview.Row? {
            SecurityOverview.card([], de, states, sentinel: (total: total, active: active))?.rows.first { $0.kind == .cameras }
        }
        let all = try #require(row(2, 2)), some = try #require(row(4, 2))
        #expect(all.value == "2 aktiv" && all.tone == nil)
        #expect(some.value == "2 von 4 aktiv" && some.tone == .warn)
        #expect(row(0, 0) == nil)
        #expect(SecurityOverview.card([], de, states) == nil)
    }

    @Test func activityRows() throws {
        for (i, h) in try #require(g["homes"]?.array).enumerated() {
            let list = (h["entities"]?.array ?? []).map(SecurityTests.entity)
            let got = RecentActivity.list(list, l, states)
            let want = h["activity"]?.array ?? []
            #expect(got.map(\.name) == want.map { $0["name"]?.string ?? "" }, "home \(i)")
            #expect(got.map(\.text) == want.map { $0["text"]?.string ?? "" }, "home \(i)")
            for (a, b) in zip(got, want) where a.icon.hasPrefix("lucide.") {
                #expect(a.icon == "lucide.\(b["icon"]?.string ?? "")", "home \(i)")
            }
        }
    }

    private func item(_ id: String, _ state: String, _ deviceClass: String? = nil, at: Int64 = 0) -> HAEntity {
        HAEntity(entityId: id, state: state, attributes: deviceClass.map { ["device_class": .string($0)] } ?? [:], context: [:],
                 lastChangedMs: at, lastUpdatedMs: at)
    }

    @Test func aScheduleIsNoSwitch() {
        let list = [item("switch.schedule_pool", "triggered", at: 3), item("switch.pump", "off", at: 2), item("light.a", "on", at: 1)]
        #expect(RecentActivity.list(list, l, states).map(\.id) == ["switch.pump", "light.a"])
    }

    @Test func symbolsSayWhatChanged() {
        let list = [item("binary_sensor.motion", "on", "motion", at: 9), item("binary_sensor.cam_motion", "on", "motion", at: 8),
                    item("binary_sensor.door", "on", "door", at: 7), item("cover.garage", "open", "garage", at: 6),
                    item("cover.blind", "open", "blind", at: 5), item("media_player.tv", "playing", "tv", at: 4), item("light.a", "on", at: 3)]
        let got = RecentActivity.list(list, l, states, limit: 9, hasCamera: { $0.entityId.contains("cam_") })
        #expect(got.map(\.symbol) == ["person-standing", "video", "door-closed", "warehouse", "blinds", "tv", "lightbulb"].map { "lucide.\($0)" })
    }

    @Test func changesByDay() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let now = try #require(ISO8601.parse("2026-12-22T20:15:00Z"))
        let at = ["2026-12-22T20:09:00Z", "2026-12-21T23:30:00Z", "2026-12-21T22:51:00Z", "2026-12-19T08:00:00Z", "2025-12-30T08:00:00Z"]
        let items = try at.enumerated().map { i, t in
            RecentActivity.Item(id: "\(i)", icon: "", symbol: "", name: "", text: "", at: try #require(ISO8601.parse(t)))
        }
        let days = RecentActivity.days(items, calendar: cal)
        #expect(days.map { $0.items.map(\.id) } == [["0", "1"], ["2"], ["3"], ["4"]])
        #expect(days.map { RecentActivity.dayTitle($0.day, Localizer(locale: .de), now: now, calendar: cal) }
            == ["Heute", "Gestern", "Samstag, 19. Dezember", "Dienstag, 30. Dezember 2025"])
        func when(_ t: String, underDay: Bool = false) throws -> String {
            RecentActivity.when(try #require(ISO8601.parse(t)), Localizer(locale: .de), now: now, underDay: underDay, calendar: cal)
        }
        #expect(try when("2026-12-22T20:14:30Z") == "Jetzt")
        #expect(try when("2026-12-22T20:09:00Z") == "21:09")
        #expect(try when("2026-12-21T22:51:00Z") == "Gestern")
        #expect(try when("2026-12-21T22:51:00Z", underDay: true) == "23:51")
        #expect(try when("2026-12-19T08:00:00Z") == "19.12.")
    }
}
