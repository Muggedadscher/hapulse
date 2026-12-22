import Foundation
import Testing
@testable import HAPulseKit

/// The scenes page against core `scenesPage.ts` (`Fixtures/scenesPage.json`) and the rules of `pages/Scenes.tsx`.
@Suite struct ScenesPageTests {
    static func scene(_ id: String, _ state: String) -> HAEntity {
        SecurityTests.entity(.object(["entity_id": .string("scene.\(id)"), "state": .string(state), "attributes": .object([:]),
                                      "last_changed": .string("2026-06-15T12:00:00Z"), "last_updated": .string("2026-06-15T12:00:00Z")]))
    }

    @Test func countsAndRoomsAsTheWeb() throws {
        let g = try Golden.load("scenesPage", as: JSONValue.self)
        let now = try #require(g["now"]?.string.flatMap(JSDate.parse))
        let utc = try #require(TimeZone(identifier: "UTC"))
        let cases = try #require(g["cases"]?.array)
        #expect(cases.count == 150)
        #expect(g["activityMax"]?.number == Double(ScenesPage.activityMax))
        for (i, c) in cases.enumerated() {
            let scenes = (c["scenes"]?.array ?? []).map(SecurityTests.entity)
            let usage = ScenesPage.usage(scenes, now: now, timeZone: utc)
            #expect(usage.activated.map(\.entityId) == c["activated"]?.array?.compactMap(\.string), "case \(i)")
            #expect(Double(usage.today) == c["today"]?.number, "case \(i)")
            let ids = ScenesPage.areaIds(c["areas"]?.array?.compactMap(\.string) ?? [], name: { g["names"]?[$0]?.string },
                                         locale: Locale(identifier: "en"))
            #expect(ids == c["areaIds"]?.array?.compactMap(\.string), "case \(i)")
        }
    }

    @Test func todayIsTheViewersDay() throws {
        let berlin = try #require(TimeZone(identifier: "Europe/Berlin")), utc = try #require(TimeZone(identifier: "UTC"))
        let now = try #require(JSDate.parse("2026-12-22T00:30:00Z"))
        let late = [Self.scene("a", "2026-12-21T23:30:00Z")] // 00:30 in Berlin, the day before in UTC
        #expect(ScenesPage.usage(late, now: now, timeZone: berlin).today == 1)
        #expect(ScenesPage.usage(late, now: now, timeZone: utc).today == 0)
    }

    @Test func neverUsedAndUnavailableAreNoActivation() {
        let usage = ScenesPage.usage([Self.scene("a", "unknown"), Self.scene("b", "unavailable")], now: .now)
        #expect(usage.last == nil)
        #expect(usage.today == 0)
    }

    @Test func sectionsFollowTheSettings() {
        let all = ["hero", "room_a", "room_b", "activity"]
        func ids(_ order: [String]?, editing: Bool = false, compact: Bool = false) -> [String] {
            ScenesPage.sections(all, order: order, hidden: ["room_a"], mobileHidden: ["activity"], editing: editing, compact: compact)
        }
        #expect(ids(nil) == ["hero", "room_b", "activity"])
        #expect(ids(nil, compact: true) == ["hero", "room_b"])
        // a room that is gone is dropped, a new one comes at the end
        #expect(ids(["room_b", "room_gone", "hero"]) == ["room_b", "hero", "activity"])
        #expect(ids(["activity"], editing: true, compact: true) == ["activity", "hero", "room_a", "room_b"])
        #expect(ScenesPage.areaId(section: ScenesPage.sectionId(area: "kueche")) == "kueche")
        #expect(ScenesPage.areaId(section: "hero") == nil)
    }

    @Test func spansAsTheWeb() {
        #expect(ScenesPage.span("hero", stored: nil) == 2)
        #expect(ScenesPage.span("room_a", stored: nil) == 1)
        #expect(ScenesPage.span("room_a", stored: .object(["room_a": .number(9)])) == 4)
        #expect(ScenesPage.span("activity", stored: .object(["activity": .number(0)])) == 1)
    }

    /// The scene's own room first, else its device's, else none; the same registry shape as Home Assistant sends.
    @Test func areaOfAScene() {
        func entry(_ id: String, area: String? = nil, device: String? = nil) -> JSONValue {
            .object(["entity_id": .string(id), "area_id": area.map(JSONValue.string) ?? .null, "device_id": device.map(JSONValue.string) ?? .null,
                     "hidden_by": .string("user")])
        }
        let registries = Registries(
            areas: .array([]),
            devices: .array([.object(["id": .string("hue"), "area_id": .string("bad")]), .object(["id": .string("lose"), "area_id": .null])]),
            entities: .array([entry("scene.own", area: "kueche", device: "hue"), entry("scene.device", device: "hue"),
                              entry("scene.nowhere", device: "lose"), entry("light.other", area: "bad")]))
        let scenes = ["own", "device", "nowhere", "unregistered"].map { Self.scene($0, "unknown") }
        #expect(ScenesPage.areas(scenes, registries: registries) == [
            "scene.own": "kueche", "scene.device": "bad", "scene.nowhere": "general", "scene.unregistered": "general",
        ])
    }
}
