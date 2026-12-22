import Foundation
import Testing
@testable import HAPulseKit

/// Doors and windows without a connection never count as closed (`contacts.ts`, `contactText.ts`).
struct ContactsTests {
    static func contact(_ id: String, _ state: String, _ dc: String = "door") -> HAEntity {
        ChipWindowsTests.e("binary_sensor.\(id)", state, ["device_class": .string(dc)])
    }

    @Test func summaryToneAndOrder() {
        let list = [Self.contact("a", "off"), Self.contact("b", "unavailable"), Self.contact("c", "on"), Self.contact("d", "unknown")]
        let s = Contacts.summary(list)
        #expect(s == Contacts.Summary(total: 4, open: 1, unavailable: 2))
        #expect(Contacts.tone(s) == .open)
        #expect(Contacts.tone(Contacts.summary([list[0], list[1]])) == .unavailable)
        #expect(Contacts.tone(Contacts.summary([list[0]])) == .closed)
        #expect(Contacts.sorted(list).map(\.entityId) == ["c", "b", "d", "a"].map { "binary_sensor.\($0)" })
    }

    @Test func windowListsThemBeforeTheClosedOnes() {
        let list = [Self.contact("a", "off"), Self.contact("b", "unavailable"), Self.contact("c", "on"),
                    Self.contact("w", "off", "window"), Self.contact("x", "unknown", "window")]
        let o = ChipWindows.openings(Dictionary(uniqueKeysWithValues: list.map { ($0.entityId, $0) }), hidden: [])
        #expect(o.doors == ["binary_sensor.c", "binary_sensor.b", "binary_sensor.a"])
        #expect(o.windows == ["binary_sensor.x", "binary_sensor.w"])
    }

    @Test func texts() {
        let l = Localizer(locale: .de)
        func text(_ s: Contacts.Summary) -> String { Contacts.text(l, s, openKey: "home.summaryChips.openCount", calm: "zu") }
        #expect(text(.init(total: 3, open: 1, unavailable: 2)) == "1 offen")
        #expect(text(.init(total: 3, unavailable: 2)) == "2 nicht erreichbar")
        #expect(text(.init(total: 3)) == "zu")
        let doors = [Self.contact("a", "off"), Self.contact("b", "unavailable")]
        #expect(SecurityPage.sensorCount(l, doors, motion: false) == "1 nicht erreichbar")
        #expect(SecurityPage.sensorCount(l, doors, motion: true) == l.t("security.sensorSection.total", ["count": 2]))
        // a lock is only at fault when it is jammed
        #expect(Locks.problemText(l, Locks.Summary(total: 1, problem: 1, unreachable: 1)) == "1 nicht erreichbar")
        #expect(Locks.problemText(l, Locks.Summary(total: 2, problem: 2, unreachable: 1)) == "2 Störungen")
    }
}
