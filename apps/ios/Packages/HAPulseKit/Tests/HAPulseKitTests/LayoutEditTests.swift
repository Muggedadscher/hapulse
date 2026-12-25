import Foundation
import Testing
@testable import HAPulseKit

/// Editing a room, the overview's chips and the pages: what each step writes (`LayoutEdit`), and that it keeps the rest.
struct LayoutEditTests {
    private func strings(_ v: JSONValue?) -> [String]? { v?.array?.compactMap(\.string) }

    // MARK: a room's sections

    @Test func theFirstMoveOfASectionWritesEverySection() throws {
        let shown: [RoomSectionKey] = [.light, .climate, .cover, .sensor]
        let c: JSONObject = ["roomSectionOrder": ["attic": ["sensor", "light"]], "theme": "x"]
        let patch = LayoutEdit.moveSection(area: "office", section: .climate, by: -1, shown: shown).patch(c)
        #expect(Set(patch.keys) == ["roomSectionOrder"])
        let map = try #require(patch["roomSectionOrder"]?.object)
        #expect(map["attic"] == ["sensor", "light"])
        #expect(strings(map["office"]) == ["scene", "nvrCameras", "climate", "light", "media_player", "cover", "garage", "switches",
                                          "button", "vacuum", "sensor", "other"])
        // the ends
        #expect(LayoutEdit.moveSection(area: "office", section: .light, by: -1, shown: shown).patch(c).isEmpty)
        #expect(LayoutEdit.moveSection(area: "office", section: .sensor, by: 1, shown: shown).patch(c).isEmpty)
        #expect(LayoutEdit.moveSection(area: "office", section: .scene, by: 1, shown: shown).patch(c).isEmpty)
    }

    /// Every single move from every stored order ends with the shown sections as they stand on the screen after it, and what
    /// the room does not show keeps its place.
    @Test func aMoveSwapsTwoNeighbours() throws {
        let entities = ["light.a", "climate.a", "cover.a", "switch.a", "sensor.a"]
        func build(_ stored: [String]?) -> [RoomSectionKey] {
            RoomSections.build(.init(domains: Dictionary(uniqueKeysWithValues: entities.map { (String($0.split(separator: ".")[0]), [$0]) }),
                                     domainOrder: ["light", "climate", "cover", "switch", "sensor"],
                                     entity: { HAEntity(entityId: $0, state: "on", attributes: [:], context: [:], lastChangedMs: 0, lastUpdatedMs: 0) }, editMode: true, storedSectionOrder: stored)).sections.map(\.key)
        }
        let orders: [[String]?] = [nil, [], ["sensor", "cover", "garage", "light"], ["nvrCameras", "cover", "climate", "later", "switches", "light", "sensor"]]
        for stored in orders {
            let shown = build(stored)
            for (i, key) in shown.enumerated() {
                for dir in [-1, 1] where shown.indices.contains(i + dir) {
                    var asked = shown
                    asked.swapAt(i, i + dir)
                    let c: JSONObject = stored.map { ["roomSectionOrder": ["office": .array($0.map(JSONValue.string))]] } ?? [:]
                    let patch = LayoutEdit.moveSection(area: "office", section: key, by: dir, shown: shown).patch(c)
                    let next = try #require(strings(patch["roomSectionOrder"]?["office"]))
                    #expect(build(next) == asked, "\(stored ?? []): \(key) \(dir)")
                    #expect(Set(next).count == next.count && Set(stored ?? []).isSubset(of: next))
                }
            }
        }
    }

    @Test func aSectionsWidth() {
        let c: JSONObject = ["roomSectionSpans": ["office:light": 2, "attic:light": 1]]
        #expect(LayoutEdit.sectionWidth(area: "office", section: .cover, span: 1).patch(c)
                == ["roomSectionSpans": ["office:light": 2, "attic:light": 1, "office:cover": 1]])
        #expect(LayoutEdit.sectionWidth(area: "office", section: .light, span: 2).patch(c).isEmpty)
        #expect(LayoutEdit.sectionWidth(area: "office", section: .light, span: 3).patch(c).isEmpty)
        #expect(RoomWidth.stored(c, area: "office", .light) == 2 && RoomWidth.stored(c, area: "attic", .light) == 1)
        #expect(RoomWidth.stored(c, area: "office", .cover) == nil && RoomWidth.stored(["roomSectionSpans": ["a:light": "x"]], area: "a", .light) == nil)
        #expect(RoomWidth.stored(["roomSectionSpans": ["a:light": 0, "b:light": 9]], area: "b", .light) == 2)
    }

    @Test func widthsInTheGrid() {
        // two halves fill the row, also of three columns
        for columns in 2...4 {
            #expect(RoomWidth.units(stored: 1, own: 1, columns: columns) * 2 == RoomWidth.units(stored: 2, own: 1, columns: columns))
            #expect(RoomWidth.units(stored: 2, own: 1, columns: columns) == columns * 2)
            // nothing stored: as before, in twice the columns
            #expect(RoomWidth.units(stored: nil, own: 1, columns: columns) == 2 && RoomWidth.units(stored: nil, own: 9, columns: columns) == columns * 2)
        }
        #expect(RoomWidth.tileColumns(stored: 2, own: 1, columns: 3, tiles: 7) == 3)
        #expect(RoomWidth.tileColumns(stored: 1, own: 1, columns: 3, tiles: 1) == 1)
        #expect(RoomWidth.tileColumns(stored: 1, own: 1, columns: 3, tiles: 2) == nil)
        #expect(RoomWidth.tileColumns(stored: 1, own: 1, columns: 4, tiles: 2) == 2)
        #expect(RoomWidth.tileColumns(stored: nil, own: 2, columns: 3, tiles: 2) == 2)
        #expect(RoomWidth.tileColumns(stored: nil, own: 5, columns: 3, tiles: 5) == nil)
    }

    // MARK: a room's tiles

    @Test func aTileMovesInItsSection() {
        let ids: [RoomSectionKey: [String]] = [.light: ["light.a", "light.b", "light.c"], .switches: ["switch.a"], .sensor: ["sensor.a"]]
        #expect(LayoutEdit.moveTile(area: "office", section: .light, id: "light.c", before: "light.a", ids: ids).patch([:])
                == ["entityOrder": ["office": ["light.c", "light.a", "light.b", "switch.a", "sensor.a"]]])
        #expect(LayoutEdit.moveTile(area: "office", section: .light, id: "light.a", before: nil, ids: ids).patch([:])
                == ["entityOrder": ["office": ["light.b", "light.c", "light.a", "switch.a", "sensor.a"]]])
        // already there, not of this section, before something else
        #expect(LayoutEdit.moveTile(area: "office", section: .light, id: "light.a", before: "light.b", ids: ids).patch([:]).isEmpty)
        #expect(LayoutEdit.moveTile(area: "office", section: .light, id: "switch.a", before: "light.b", ids: ids).patch([:]).isEmpty)
        #expect(LayoutEdit.moveTile(area: "office", section: .light, id: "light.a", before: "switch.a", ids: ids).patch([:]).isEmpty)
        #expect(LayoutEdit.moveTile(area: "office", section: .light, id: "light.a", before: "light.a", ids: ids).patch([:]).isEmpty)
    }

    @Test func aTilesMoveKeepsWhatIsStored() {
        let ids: [RoomSectionKey: [String]] = [.light: ["light.a", "light.b"], .switches: ["switch.a", "switch.b"]]
        // another admin turned the switches round meanwhile; a lamp without a state right now, another room and the chips stay
        let c: JSONObject = ["entityOrder": ["office": ["light.b", "light.gone", "light.a", "switch.b", "switch.a"],
                                             "attic": ["light.x"], "__home:chips": ["lights"]]]
        #expect(LayoutEdit.moveTile(area: "office", section: .light, id: "light.a", before: "light.b", ids: ids).patch(c)
                == ["entityOrder": ["office": ["light.a", "light.b", "light.gone", "switch.b", "switch.a"],
                                    "attic": ["light.x"], "__home:chips": ["lights"]]])
    }

    @Test func theTemperaturesSource() {
        let c: JSONObject = ["roomTemperatureSource": ["office": "sensor.a", "attic": "climate.b"]]
        #expect(LayoutEdit.temperatureSource(area: "office", entityId: "climate.a").patch(c)
                == ["roomTemperatureSource": ["office": "climate.a", "attic": "climate.b"]])
        #expect(LayoutEdit.temperatureSource(area: "office", entityId: nil).patch(c) == ["roomTemperatureSource": ["attic": "climate.b"]])
        #expect(LayoutEdit.temperatureSource(area: "office", entityId: "sensor.a").patch(c).isEmpty)
        #expect(LayoutEdit.temperatureSource(area: "kitchen", entityId: nil).patch(c).isEmpty)
    }

    // MARK: chips

    @Test func aChipMoves() {
        let shown: [SummaryChips.Chip] = [.people, .lights, .doors, .alarm, .media]
        #expect(LayoutEdit.moveChip(.media, before: .people, shown: shown).patch(["entityOrder": ["office": ["light.a"]]])
                == ["entityOrder": ["office": ["light.a"], "__home:chips": ["media", "people", "lights", "doors", "alarm"]]])
        // the pool's chip has no pump right now: it stays behind the one it stood behind
        #expect(LayoutEdit.moveChip(.media, before: nil, shown: [.media, .people]).patch(["entityOrder": ["__home:chips": ["media", "pool", "people"]]])
                == ["entityOrder": ["__home:chips": ["people", "media", "pool"]]])
        #expect(LayoutEdit.moveChip(.media, before: nil, shown: shown).patch([:]).isEmpty)
    }

    @Test func aChipGoesAndComesBack() throws {
        let all = SummaryChips.Chip.allCases.map(\.rawValue)
        // nothing stored means all
        let hidden = LayoutEdit.showChip(.garage, false).patch([:])
        #expect(strings(hidden["homeChips"]) == all.filter { $0 != "garage" })
        #expect(LayoutEdit.showChip(.garage, true).patch([:]).isEmpty)
        // and it stays hidden when the document is read again, also one from before the garage's chip
        for marks: JSONObject in [[:], ["poolChipMigrated": true, "garageChipMigrated": true, "locksChipMigrated": true]] {
            let old: JSONObject = marks.merging(["homeChips": ["people", "lights", "garage"]]) { a, _ in a }
            let doc = old.merging(LayoutEdit.showChip(.garage, false).patch(old)) { $1 }
            let read = SettingsRules.applyGlobal(current: ["customization": .object(SettingsRules.defaultCustomization)],
                                                 payload: ["customization": .object(doc)])
            let chips = try #require(strings(read["customization"]?["homeChips"]))
            #expect(!SummaryChips.enabled(chips).contains("garage") && chips.contains("lights"))
        }
        let back = LayoutEdit.showChip(.garage, true).patch(hidden)
        #expect(Set(strings(back["homeChips"]) ?? []) == Set(all))
        // the last one can not go: an empty list would show all again
        let one: JSONObject = ["homeChips": ["lights"], "poolChipMigrated": true, "garageChipMigrated": true, "locksChipMigrated": true]
        #expect(LayoutEdit.showChip(.lights, false).patch(one).isEmpty)
    }

    // MARK: pages

    private let natural = NavEdit(navOrder: [], hiddenNav: [])

    @Test func thePagesInTheirParts() {
        #expect(natural.bar == ["overview", "rooms", "nvr", "pool"])
        #expect(natural.more == ["devices", "automations", "energy", "security", "music", "scenes", "assistant", "system"])
        // a hidden page stands where it was and does not count
        let e = NavEdit(navOrder: ["overview", "nvr", "rooms", "settings"], hiddenNav: ["nvr", "assistant"])
        #expect(e.bar == ["overview", "nvr", "rooms", "settings", "pool"])
        #expect(e.more.first == "devices" && e.more.contains("assistant"))
        // five or fewer: all in the bar
        let few = NavEdit(navOrder: [], hiddenNav: ["pool", "devices", "automations", "energy", "security", "music", "scenes", "assistant"])
        #expect(few.bar == Navigation.ids && few.more.isEmpty)
        #expect(!NavEdit.canHide("overview") && !NavEdit.canHide("settings") && NavEdit.canHide("rooms"))
    }

    @Test func aPageMovesBetweenTheParts() throws {
        func parts(_ id: String, _ part: NavEdit.Part, _ before: String?, _ from: NavEdit) throws -> NavEdit {
            NavEdit(navOrder: try #require(from.moved(id, to: part, before: before)), hiddenNav: Array(from.hidden))
        }
        // into the bar's end: it is the fourth, the one there moves on
        var e = try parts("energy", .bar, nil, natural)
        #expect(e.bar == ["overview", "rooms", "nvr", "energy"] && e.more.prefix(2) == ["pool", "devices"])
        e = try parts("energy", .bar, "rooms", natural)
        #expect(e.bar == ["overview", "energy", "rooms", "nvr"] && e.more.first == "pool")
        // out of the bar: the next one goes up
        e = try parts("rooms", .more, "devices", natural)
        #expect(e.bar == ["overview", "nvr", "pool", "devices"] && e.more.first == "rooms")
        e = try parts("rooms", .more, nil, natural)
        #expect(e.more.last == "rooms" && Array(e.order.suffix(2)) == ["rooms", "settings"])
        // within a part
        e = try parts("rooms", .bar, nil, natural)
        #expect(e.bar == ["overview", "nvr", "pool", "rooms"] && e.more == natural.more)
        #expect(natural.moved("pool", to: .bar, before: nil) == nil && natural.moved("system", to: .more, before: nil) == nil)
        #expect(natural.moved("rooms", to: .bar, before: "nvr") == nil && natural.moved("rooms", to: .bar, before: "gone") == nil)
    }

    /// Dropped at the end of a part a page stays in that part, hidden or not; and no move loses or doubles a page.
    @Test func aPageStaysInThePartItWasDroppedIn() throws {
        let orders = [Navigation.ids, ["overview", "assistant", "devices", "nvr", "pool", "automations", "rooms", "energy", "settings"], ["settings", "music"]]
        for order in orders {
            for hidden in [[], ["devices"], ["rooms", "system"], ["nvr", "pool", "energy"], ["settings"]] {
                let e = NavEdit(navOrder: order, hiddenNav: hidden)
                for id in e.bar + e.more {
                    for part in [NavEdit.Part.bar, .more] where part == .bar || !e.more.isEmpty {
                        for before in [nil] + (part == .bar ? e.bar : e.more).filter({ $0 != id }).map(Optional.some) {
                            guard let moved = e.moved(id, to: part, before: before) else { continue }
                            #expect(moved.sorted() == e.order.sorted())
                            let next = NavEdit(navOrder: moved, hiddenNav: hidden)
                            // "Einstellungen" at the very end is the one page without a row
                            if id == "settings", part == .more, before == nil, !hidden.contains(id) { #expect(next.order.last == id); continue }
                            #expect((part == .bar ? next.bar : next.more).contains(id), "\(order) \(hidden) \(id) \(part) \(before ?? "end")")
                        }
                    }
                }
            }
        }
        // "Einstellungen" hidden by an old document has a row, or it could never be shown again
        #expect(NavEdit(navOrder: [], hiddenNav: ["settings"]).more.last == "settings")
        #expect(!natural.more.contains("settings"))
    }

    /// One step moves a page by one row, whatever is hidden (a page at the edge changes its part).
    @Test func aStepIsOneRow() throws {
        for hidden in [[], ["nvr"], ["pool", "devices"], ["overview"], ["rooms", "nvr"], ["settings"], ["pool", "devices", "automations", "energy", "security", "music", "scenes", "assistant"]] {
            let e = NavEdit(navOrder: ["overview", "rooms", "nvr"], hiddenNav: hidden)
            let list = e.bar + e.more
            for (i, id) in list.enumerated() {
                for dir in [-1, 1] {
                    guard let step = e.step(id, by: dir) else {
                        #expect(!list.indices.contains(i + dir))
                        continue
                    }
                    let next = NavEdit(navOrder: try #require(e.moved(id, to: step.part, before: step.before), "\(hidden) \(id) \(dir)"), hiddenNav: hidden)
                    var asked = list
                    asked.swapAt(i, i + dir)
                    #expect(next.bar + next.more == asked, "\(hidden) \(id) \(dir)")
                }
            }
        }
    }

    @Test func thePagesPatches() {
        #expect(LayoutEdit.showPage("music", false).patch(["hiddenNav": ["assistant"]]) == ["hiddenNav": ["assistant", "music"]])
        #expect(LayoutEdit.showPage("assistant", true).patch(["hiddenNav": ["assistant"]]) == ["hiddenNav": []])
        #expect(LayoutEdit.showPage("overview", false).patch([:]).isEmpty && LayoutEdit.showPage("settings", false).patch([:]).isEmpty)
        // one an old document hid comes back
        #expect(LayoutEdit.showPage("settings", true).patch(["hiddenNav": ["settings"]]) == ["hiddenNav": []])
        #expect(LayoutEdit.showPage("music", true).patch([:]).isEmpty)
        // a page of a newer web keeps its place
        let c: JSONObject = ["navOrder": .array((["overview", "lab"] + Navigation.ids.dropFirst()).map(JSONValue.string)), "navOrderV2Migrated": true]
        let order = strings(LayoutEdit.movePage("rooms", to: .bar, before: "overview").patch(c)["navOrder"])
        #expect(order?.prefix(4) == ["rooms", "overview", "lab", "nvr"] && order?.count == Navigation.ids.count + 1)
        // an order from before NVR and Pool stood in front: the step starts from what is shown, and is not turned again when read
        let old: JSONObject = ["navOrder": ["overview", "rooms", "devices"]]
        let patch = LayoutEdit.movePage("nvr", to: .bar, before: "overview").patch(old)
        let read = SettingsRules.migrateNavOrderV2(old.merging(patch) { $1 })
        #expect(strings(read["navOrder"])?.first == "nvr")
    }

    // MARK: saving

    @Test @MainActor func aStepIsSavedOnWhatHomeAssistantHolds() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setSystemData(HomeSession.globalKey, SettingsWriteTests.globalDoc)
        let s = try SettingsWriteTests().session(ha)
        await s.start()
        try await eventuallyMain("managed") { s.canEditLayout && s.managed }
        #expect(s.updateLayout(.temperatureSource(area: "office", entityId: "climate.office")))
        #expect(s.updateLayout(.sectionWidth(area: "office", section: .light, span: 1)))
        #expect(s.updateLayout(.moveSection(area: "office", section: .cover, by: -1, shown: [.light, .cover])))
        #expect(s.updateLayout(.showChip(.media, false)))
        #expect(s.updateLayout(.showPage("music", false)))
        #expect(s.updateLayout(.movePage("energy", to: .bar, before: "overview")))
        // shown at once
        #expect(!Navigation.layout(navOrder: s.settings.strings("navOrder"), hiddenNav: s.settings.strings("hiddenNav")).visible.contains("music"))
        #expect(s.settings.customization["roomTemperatureSource"]?["office"] == "climate.office")
        // nothing to change, nothing written
        #expect(!s.updateLayout(.showPage("music", false)))
        await s.flushSettings()
        let before = SettingsWriteTests.globalDoc["settings"]?["customization"]?.object ?? [:]
        let stored = try #require(await ha.systemValue(HomeSession.globalKey))
        let c = try #require(stored["settings"]?["customization"]?.object)
        #expect(c["navOrder"]?.array?.first == "energy" && c["hiddenNav"]?.array?.contains("music") == true)
        #expect(c["roomSectionSpans"]?["office:light"] == 1)
        let changed: Set<String> = ["roomTemperatureSource", "roomSectionSpans", "roomSectionOrder", "homeChips", "poolChipMigrated",
                                    "garageChipMigrated", "locksChipMigrated", "hiddenNav", "navOrder", "navOrderV2Migrated"]
        for (key, value) in before where !changed.contains(key) { #expect(c[key] == value, "\(key)") }
        #expect(Set(c.keys).subtracting(before.keys).isSubset(of: changed))
        await s.stop()
    }
}
