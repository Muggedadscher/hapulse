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

    @Test func spans() {
        func span(_ id: String, columns: Int = 3) -> Int { ScenesPage.span(id, columns: columns) }
        #expect(span("hero") == 4)
        #expect(span("room_a") == 1)
        #expect([1, 2, 3, 4].map { span("activity", columns: $0) } == [1, 2, 1, 1])
    }

    @Test func theRoomsColumnsEndTogether() {
        // evenly split: no room across both
        #expect(ScenesPage.wideRooms(rows: [1, 1], scenes: [2, 2]) == [])
        #expect(ScenesPage.wideRooms(rows: [3, 1, 1], scenes: [6, 2, 2]) == [])
        #expect(ScenesPage.wideRooms(rows: [2], scenes: [3]) == [])
        // the three scenes of the last room in one row across both
        #expect(ScenesPage.wideRooms(rows: [1, 1, 2], scenes: [2, 2, 3]) == [2])
        // two rooms that differ: both across
        #expect(ScenesPage.wideRooms(rows: [1, 2], scenes: [2, 3]) == [0, 1])
        #expect([2, 3, 4, 6, 12].map { ScenesPage.wideTiles($0, else: 4) } == [4, 3, 4, 3, 4])
        #expect(ScenesPage.wideLast(["hero", "room_a", "room_b", "activity"], ["room_a"]) == ["hero", "room_b", "room_a", "activity"])
        #expect(ScenesPage.wideLast(["hero", "activity"], ["room_a"]) == ["hero", "activity"])
    }

    @Test func tilesSideBySide() {
        func tiles(_ names: [String], span: Int = 1, columns: Int = 3, width: Double = 940, letter: Double = 7.3) -> Int {
            ScenesPage.tileColumns(span: span, columns: columns, width: width, names: names, letter: letter)
        }
        // two columns on an iPad in portrait, three in landscape beside the sidebar
        #expect([704, 992, 1056, 1336].map { HomeGrid.columns($0, narrowest: ScenesPage.minColumnWidth) } == [2, 2, 3, 3])
        #expect(tiles(["Morgenkaffee", "Heimkommen"], width: 1056) == 2)
        // three columns of 300: tiles of 145 with 77 for the name
        #expect(tiles(["Fokus", "Schlafen"]) == 2)
        #expect(tiles(["Fokus", "Besprechung"]) == 1)
        #expect(tiles(["Helles Licht", "Sonnenuntergang"]) == 1)
        #expect(tiles(["Sonnenuntergang"], columns: 2) == 2)
        #expect(tiles(["Sonnenuntergang"], span: 4) == 3)
        #expect(tiles(["Fokus"], letter: 20) == 1)
        #expect(tiles([]) == 2)
    }

    @Test func namesNextToTheRoom() {
        var scene = Self.scene("schlafen_zimmer_jannick", "unknown")
        scene.attributes["friendly_name"] = .string("Schlafen Zimmer Jannick")
        #expect(ScenesPage.name(scene, own: nil, room: "Zimmer Jannick") == "Schlafen")
        #expect(ScenesPage.name(scene, own: "Gute Nacht Zimmer Jannick", room: "Zimmer Jannick") == "Gute Nacht Zimmer Jannick")
        #expect(ScenesPage.name(scene, own: nil, room: nil) == "Schlafen Zimmer Jannick")
        // a scene that is called like its room keeps its name
        #expect(ScenesPage.name(scene, own: nil, room: "Schlafen Zimmer Jannick") == "Schlafen Zimmer Jannick")
        scene.attributes["friendly_name"] = nil
        #expect(ScenesPage.name(scene, own: nil, room: "Zimmer Jannick") == "schlafen")
    }

    @Test func timesInWords() throws {
        let de = Localizer(locale: .de)
        let berlin = try #require(TimeZone(identifier: "Europe/Berlin"))
        let now = try #require(JSDate.parse("2026-12-22T20:00:00Z"))
        func text(_ ago: Double) -> String { ScenesPage.timeText(de, now.addingTimeInterval(-ago), now: now, timeZone: berlin) }
        #expect(text(-5) == "Gerade eben") // Home Assistant's clock is ahead
        #expect(text(59) == "Gerade eben")
        #expect(text(3599).lowercased() == "vor 59min")
        #expect(text(3600).lowercased() == "vor 1h")
        #expect(text(86_400) == "Gestern")
        #expect(text(6.9 * 86_400).lowercased() == "vor 6 tagen")
        #expect(text(7 * 86_400) == "15. Dezember 2026")
        #expect(ScenesPage.timeText(de, try #require(JSDate.parse("2025-07-08T22:30:00Z")), now: now, timeZone: berlin) == "9. Juli 2025")
    }

    /// In the demo home a scene that runs notes the time, as Home Assistant does, and counts as active.
    @MainActor @Test func demoSceneNotesWhenItRan() async throws {
        let demo = DemoHA(home: try DemoHome.load())
        var o = HAClient.Options()
        o.pingInterval = .seconds(3600)
        let s = HomeSession(client: try HAClient(baseURL: URL(string: "https://demo.invalid")!, transport: demo, token: { DemoHA.token }, options: o))
        await s.start()
        try await eventuallyMain("loaded") { s.entities["scene.living_room_relax"] != nil }
        #expect(ScenesPage.activatedAt(s.entities["scene.living_room_relax"]!) == nil)
        try await s.call("scene", "turn_on", target: ["entity_id": .string("scene.living_room_relax")])
        try await eventuallyMain("ran") { ScenesPage.activatedAt(s.entities["scene.living_room_relax"]!) != nil }
        let all = s.entities.entities, scenes = all.values.filter { $0.domain == "scene" }.sorted { $0.entityId < $1.entityId }
        #expect(ScenesPage.usage(scenes, now: .now).last?.entityId == "scene.living_room_relax")
        #expect(ActiveScenes.ids(scenes, states: { all[$0] }, now: .now) == ["scene.kitchen_cooking", "scene.living_room_relax"])
        await s.close()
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
