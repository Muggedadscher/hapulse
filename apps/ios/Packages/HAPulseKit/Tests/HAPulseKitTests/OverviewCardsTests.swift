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
}
