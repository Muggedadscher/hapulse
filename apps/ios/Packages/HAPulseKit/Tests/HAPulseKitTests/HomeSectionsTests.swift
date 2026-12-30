import Foundation
import Testing
@testable import HAPulseKit

/// The overview's sections (`Home.tsx`) and its room tiles (`GlasRoomTile.tsx`, `roomTone.ts`).
@Suite struct HomeSectionsTests {
    @Test func defaultOrderAndConditions() {
        let all = HomeSections.visible(order: [], hidden: [], mobileHidden: [], compact: true,
                                       hasWaste: true, hasNvr: true, hasHints: true)
        #expect(all == HomeSections.ids)
        let none = HomeSections.visible(order: [], hidden: [], mobileHidden: [], compact: true,
                                        hasWaste: false, hasNvr: false, hasHints: false)
        #expect(none == ["scenes", "devices", "climate", "energy", "security", "blinds", "activity"])
    }

    @Test func storedOrderHiddenAndMobileHidden() {
        let ids = HomeSections.visible(order: ["rooms", "activity", "hero", "scenes"], hidden: ["energy"], mobileHidden: ["activity"], compact: false,
                                       hasWaste: false, hasNvr: false, hasHints: false)
        // the rooms and the main room of an older order are gone
        #expect(ids == ["activity", "scenes", "devices", "climate", "security", "blinds"])
        let phone = HomeSections.visible(order: ["rooms", "activity", "hero", "scenes"], hidden: ["energy"], mobileHidden: ["activity"], compact: true,
                                         hasWaste: false, hasNvr: false, hasHints: false)
        #expect(!phone.contains("activity"))
    }

    @Test func editingShowsEveryCard() {
        // hidden ones, on phones too, and those without content; a card the home cannot have stays out
        let ids = HomeSections.visible(order: ["rooms", "activity", "hero", "scenes"], hidden: ["energy"], mobileHidden: ["activity"], compact: true,
                                       hasWaste: false, hasNvr: false, hasHints: false, editing: true)
        #expect(ids == ["activity", "scenes", "hints", "devices", "climate", "energy", "security", "blinds"])
        let all = HomeSections.visible(order: [], hidden: HomeSections.ids, mobileHidden: [], compact: false,
                                       hasWaste: true, hasNvr: true, hasHints: true, editing: true)
        #expect(all == HomeSections.ids)
    }

    @Test func roomTone() {
        #expect(RoomTile.tone(iconName: "grid-2x2", isStatus: true, lightsOn: 3) == .warn)
        #expect(RoomTile.tone(iconName: "flame", isStatus: true, lightsOn: 0) == .alarm)
        #expect(RoomTile.tone(iconName: "something", isStatus: true, lightsOn: 0) == .warn)
        #expect(RoomTile.tone(iconName: "sofa", isStatus: false, lightsOn: 1) == .on)
        #expect(RoomTile.tone(iconName: "sofa", isStatus: false, lightsOn: 0) == nil)
    }

    @Test func lines() {
        let de = Localizer(locale: .de), en = Localizer(locale: .en)
        let a = RoomTile.lines(en, name: "Kitchen", iconName: "utensils", isStatus: false, temperature: 21.46, humidity: 45.4,
                               lights: 2, lightsOn: 1, devices: 7)
        #expect(a.line1 == "21.5° · 45%")
        #expect(a.line2 == "1 light on")
        #expect(a.isStatus == false)
        let b = RoomTile.lines(de, name: "Bad", iconName: "grid-2x2", isStatus: true, temperature: 20, humidity: nil,
                               lights: 1, lightsOn: 1, devices: 3)
        #expect(b.line1 == "20,0°")
        #expect(b.line2 == de.t("hints.windowOpen", ["count": 1]))
        #expect(b.isStatus)
        // no climate: the devices, and only the lights below
        let c = RoomTile.lines(en, name: "Hall", iconName: "door-open", isStatus: false, temperature: nil, humidity: nil,
                               lights: 0, lightsOn: 0, devices: 1)
        #expect(c.line1 == "1 device")
        #expect(c.line2 == nil)
        // climate and no lights: the devices below
        let d = RoomTile.lines(en, name: "Cellar", iconName: "box", isStatus: false, temperature: nil, humidity: 60,
                               lights: 0, lightsOn: 0, devices: 2)
        #expect(d.line2 == "2 devices")
        #expect(d.accessibilityLabel == en.t("home.roomsQuickAccess.roomAria", ["name": "Cellar"]) + ", 60%, 2 devices")
    }

    @Test func percentLikeIntl() {
        // The space before "%" depends on the ICU data (Node 22 and swift-foundation write U+00A0, newer CLDR
        // has U+202F in some languages), so both count as the same no-break space here.
        func p(_ v: Double, _ locale: String) -> String {
            RoomTile.percent(v, locale: locale).replacingOccurrences(of: "\u{202F}", with: "\u{00A0}")
        }
        #expect(p(45, "en") == "45%")
        #expect(p(45, "de") == "45\u{00A0}%")
        #expect(p(45.6, "en") == "46%")
        // half away from zero, like Intl
        #expect(p(44.5, "en") == "45%")
        #expect(p(45.5, "en") == "46%")
        #expect(p(46, "fr") == "46\u{00A0}%")
        #expect(p(46, "sv") == "46\u{00A0}%")
        #expect(p(46, "es") == "46\u{00A0}%")
        #expect(p(46, "it") == "46%")
        #expect(p(46, "pt") == "46%")
    }

    @Test func columnsFollowTheWidth() {
        #expect([0, 361, 599, 600, 794, 909, 910, 984, 1219, 1220, 3000].map { HomeGrid.columns($0) } == [1, 1, 1, 2, 2, 2, 3, 3, 3, 4, 4])
        #expect(HomeGrid.columns(.infinity) == 1)
    }

    @Test func fixedWidths() {
        #expect(HomeSections.ids.filter { HomeGrid.span($0) == HomeGrid.maxColumns } == ["hints", "scenes", "devices"])
        #expect(HomeSections.ids.filter { HomeGrid.span($0) == 2 } == ["nvr"])
        #expect([0, 2, 3].allSatisfy { HomeGrid.span("nvr", cameras: $0) == HomeGrid.maxColumns })
        // two columns: the camera's events stand beside it; without any it is one card among the others
        #expect(HomeGrid.span("nvr", columns: 2, cameras: 1) == 2)
        #expect(HomeGrid.span("nvr", columns: 2, cameras: 1, events: false) == 1)
        #expect(HomeGrid.span("nvr", columns: 3, cameras: 1, events: false) == 2)
        #expect(["energy", "climate", "blinds", "security", "waste", "activity"].allSatisfy { HomeGrid.span($0) == 1 })
    }

    @Test func cardsCloseUp() {
        // three columns: the fourth card goes below the shortest, the full row below everything, the last not above it
        let r = HomeGrid.place([(1, 100), (1, 300), (1, 200), (1, 50), (4, 80), (1, 10)], columns: 3)
        #expect(r.slots.map(\.column) == [0, 1, 2, 0, 0, 0])
        #expect(r.slots.map(\.y) == [0, 0, 0, 120, 320, 420])
        #expect(r.slots.map(\.span) == [1, 1, 1, 1, 3, 1])
        #expect(r.height == 430)
        // a wide card that only fits further down holds the next one back, though a place above it is free
        let wide = HomeGrid.place([(1, 100), (2, 100), (2, 40), (1, 40)], columns: 2)
        #expect(wide.slots.map(\.y) == [0, 120, 240, 300])
        #expect(HomeGrid.place([], columns: 3).height == 0)
    }

    /// The security page: head, alarm and cameras are wide, the short lists after them stand beside them.
    @Test func narrowCardsFillTheGap() {
        let cards: [(span: Int, height: Double)] = [(2, 200), (2, 100), (4, 300), (1, 120), (2, 80), (1, 60), (1, 60), (1, 400)]
        let r = HomeGrid.place(cards, columns: 3, fills: true)
        #expect(r.slots.map(\.column) == [0, 0, 0, 2, 0, 2, 2, 2])
        // the last one is too high for what is left above the cameras
        #expect(r.slots.map(\.y) == [0, 220, 340, 0, 660, 140, 220, 660])
        #expect(r.height == 1060)
        // one card per row: nothing to fill, the order stays
        let phone = HomeGrid.place(cards, columns: 1, fills: true), before = HomeGrid.place(cards, columns: 1)
        #expect(phone.slots == before.slots && phone.height == before.height)
        #expect(HomeGrid.place([], columns: 3, fills: true).height == 0)
        // no two cards lie on each other, whatever the columns
        for columns in 1...4 {
            let slots = HomeGrid.place(cards, columns: columns, fills: true).slots
            for (i, a) in slots.enumerated() {
                #expect(a.column >= 0 && a.column + a.span <= columns)
                for (j, b) in slots.enumerated() where j > i && a.column < b.column + b.span && b.column < a.column + a.span {
                    #expect(a.y + cards[i].height + HomeGrid.gap <= b.y || b.y + cards[j].height + HomeGrid.gap <= a.y, "\(columns): \(i) and \(j)")
                }
            }
        }
    }
}
