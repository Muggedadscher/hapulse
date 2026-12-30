import Foundation
import Testing
@testable import HAPulseKit

/// Editing the overview, the system, the security and the scenes page with the energy page's rules (`EnergyLayoutTests` has those): each page's
/// own fields, texts and cards, and that nothing else can be written.
@MainActor
@Suite(.serialized)
struct PageLayoutTests {
    // MARK: rules

    @Test func everyCardHasItsTexts() throws {
        for page in PageLayout.all {
            for locale in AppLocale.allCases {
                let l = Localizer(locale: locale)
                for id in page.cards {
                    for key in [page.nameKey(id), page.hideKey(id), page.hideMobileKey(id)] {
                        #expect(l.t(key) != key, "\(locale.rawValue): \(key)")
                    }
                }
            }
        }
        let de = Localizer(locale: .de)
        #expect(PageLayout.security.cards.map { de.t(PageLayout.security.nameKey($0)) }
                == ["Übersicht", "Haustür", "Alarmzentrale", "Kameras", "Sentinel NVR", "Personen", "Schlösser", "Garagentore", "Türen", "Fenster", "Bewegung"])
        #expect(PageLayout.system.cards.map { de.t(PageLayout.system.hideKey($0)) }
                == ["Systemübersicht ausblenden", "Aktivität ausblenden", "Systemmonitor ausblenden", "Batterien ausblenden"])
        #expect(de.t(PageLayout.energy.hideKey("usage")) == "Verbrauch ausblenden")
    }

    @Test func onlyOnePagesFieldsAtATime() {
        #expect(PageLayout.isValid(["systemSectionOrder": ["batteries"], "hiddenSystemSections": []]))
        #expect(!PageLayout.isValid([:]))
        #expect(!PageLayout.isValid(["systemSectionOrder": ["batteries"], "securitySectionOrder": ["locks"]]))
        #expect(!PageLayout.isValid(["hiddenEntities": ["light.a"]]))
        #expect(!PageLayout.isValid(["hiddenSystemSections": .null]))
        // the sizes of before F148 are not written any more, by no page
        for field in ["homeSectionSpans", "systemSectionSpans", "securitySectionHeights"] { #expect(!PageLayout.isValid([field: ["locks": 1]])) }
        #expect(!PageLayout.isValid(["systemSectionOrder": ["batteries"], "tallSections": ["system:batteries"]]))
        #expect(!PageLayout.isValid(["securitySectionOrder": "locks"]))
        // no two pages share a field
        let fields = PageLayout.all.flatMap { [$0.order, $0.hidden, $0.mobileHidden] }.filter { !$0.isEmpty }
        #expect(Set(fields).count == fields.count)
    }

    @Test func cardsTheAppDoesNotDrawKeepTheirPlace() {
        // Sentinel's card: nothing stored yet, the first change writes it where the web has it
        let shown = ["security_hero", "alarm_panel", "people", "locks", "garage", "doors"]
        #expect(PageLayout.security.moved("doors", by: -1, shown: shown, stored: [])
                == ["security_hero", "alarm_panel", "nvr", "people", "locks", "doors", "garage"])
        #expect(PageLayout.security.dragged("doors", before: "people", shown: shown, stored: nil)
                == ["security_hero", "alarm_panel", "nvr", "doors", "people", "locks", "garage"])
        // with Sentinel set up its card is one of the shown and moves like the others
        #expect(PageLayout.security.moved("nvr", by: 1, shown: ["security_hero", "alarm_panel", "nvr", "people", "locks"], stored: [])
                == ["security_hero", "alarm_panel", "people", "nvr", "locks"])
        // stored: where it is; an older order without the garage has it after the locks
        #expect(PageLayout.security.moved("people", by: 1, shown: shown,
                                          stored: ["nvr", "security_hero", "alarm_panel", "people", "locks", "doors"])
                == ["nvr", "security_hero", "alarm_panel", "locks", "people", "garage", "doors"])
        // the front door (only in a home with its controller) moves like the others; without it, it stays where the user put it
        #expect(PageLayout.security.moved("door", by: 1, shown: ["security_hero", "door", "alarm_panel", "people"], stored: [])
                == ["security_hero", "alarm_panel", "door", "nvr", "people"])
        #expect(PageLayout.security.moved("people", by: 1, shown: shown,
                                          stored: ["security_hero", "alarm_panel", "people", "locks", "door", "garage", "doors"])
                == ["security_hero", "alarm_panel", "locks", "people", "door", "garage", "doors"])
        // an order that never had them stays without them, as the web leaves it
        #expect(PageLayout.security.moved("people", by: 1, shown: shown, stored: shown)
                == ["security_hero", "alarm_panel", "locks", "people", "garage", "doors"])
    }

    @Test func theOverview() {
        let home = PageLayout.home, de = Localizer(locale: .de)
        // the card of the favourites is called as in the app, not "Geräte"
        #expect(de.t(home.nameKey("devices")) == "Favoriten")
        #expect(de.t(home.hideKey("devices"), ["label": "Favoriten"]) == "Favoriten ausblenden")
        #expect(de.t(home.hideMobileKey("devices"), ["label": "Favoriten"]) == "Favoriten auf Mobilgeräten ausblenden")
        #expect(de.t(home.hideKey("security"), ["label": "Sicherheit"]) == "Sicherheit ausblenden")

        // what the app does not draw, or not in this home, gets the web's place with the first change
        let shown = HomeSections.visible(order: [], hidden: [], mobileHidden: [], compact: false, hasWaste: false,
                                         hasNvr: false, hasHints: false, editing: true)
        #expect(shown == ["hints", "scenes", "devices", "climate", "energy", "security", "blinds", "activity"])
        #expect(home.moved("security", by: -1, shown: shown, stored: [])
                == ["hints", "nvr", "scenes", "devices", "climate", "security", "energy", "blinds", "waste", "activity"])
        // from one end to the other, the others where they were
        let stored = ["hints", "energy", "scenes", "devices", "climate", "blinds", "security", "waste", "nvr", "activity"]
        let sorted = stored.filter { !["waste", "nvr"].contains($0) }
        #expect(home.dragged("activity", before: "hints", shown: sorted, stored: stored) == ["activity"] + stored.dropLast())
        #expect(home.dragged("hints", before: nil, shown: sorted, stored: stored) == stored.dropFirst() + ["hints"])
        #expect(home.moved("activity", by: 1, shown: sorted, stored: stored) == nil)

        #expect(!PageLayout.isValid(["hiddenSections": [], "hiddenEnergySections": []]))
        // the other settings of the overview are not the layout's
        #expect(!PageLayout.isValid(["homeChips": ["lights"]]) && !PageLayout.isValid(["entityOrder": [:]]))
    }

    /// Whatever is stored, a move changes only the moved card's place in the order the web shows (`applyStoredOrder`).
    @Test func aMoveOnTheOverviewLeavesTheWebsOtherCards() throws {
        let home = PageLayout.home
        let orders: [[String]] = [
            [], ["rooms", "hints"], ["security", "activity", "hero", "waste", "devices", "scenes", "hints", "blinds", "climate"],
            ["hints", "new_card", "hero", "energy", "scenes", "devices", "climate", "blinds", "security", "waste", "nvr", "activity", "rooms"],
            HomeSections.ids.reversed(),
        ]
        for stored in orders {
            let web = RoomSections.applyStoredOrder(HomeSections.ids, stored)
            for missing in [[], ["waste", "nvr"]] {
                let shown = web.filter { !missing.contains($0) }
                for id in shown {
                    for before in shown.filter({ $0 != id }).map(Optional.some) + [nil] {
                        guard let order = home.dragged(id, before: before, shown: shown, stored: stored) else { continue }
                        var asked = shown.filter { $0 != id }
                        asked.insert(id, at: before.flatMap(asked.firstIndex) ?? asked.count)
                        #expect(order.filter(shown.contains) == asked, "\(stored): \(id) before \(before ?? "the end")")
                        #expect(RoomSections.applyStoredOrder(HomeSections.ids, order).filter { $0 != id } == web.filter { $0 != id })
                        #expect(Set(order).isSuperset(of: HomeSections.ids) && Set(order).count == order.count)
                        // a card of a newer web stays
                        #expect(order.contains("new_card") == stored.contains("new_card"))
                    }
                }
            }
        }
    }

    @Test func theSystemPagesFirstChangeStartsFromWhatIsShown() {
        // a wide screen puts the cards in another order until the user has one
        let shown = SystemPage.order(stored: [], wide: true)
        #expect(PageLayout.system.moved("batteries", by: -1, shown: shown, stored: [])
                == ["system_hero", "batteries", "activity", "system_monitor"])
        // without the monitor (Home Assistant has none now) it keeps its place
        #expect(PageLayout.system.moved("activity", by: -1, shown: ["system_hero", "activity", "batteries"],
                                        stored: ["system_monitor", "system_hero", "activity", "batteries"])
                == ["system_monitor", "activity", "system_hero", "batteries"])
    }

    @Test func theMusicPageOnlyHidesCards() {
        let music = PageLayout.music
        let de = Localizer(locale: .de)
        #expect(music.cards.map { de.t(music.nameKey($0)) } == ["Läuft gerade", "Zonen", "Player", "Warteschlange", "Bibliothek"])
        #expect(music.cards.map { de.t(music.hideKey($0)) }
                == ["Wiedergabe ausblenden", "Zonen ausblenden", "Player ausblenden", "Warteschlange ausblenden", "Bibliothek ausblenden"])
        let c: JSONObject = ["hiddenMusicSections": ["zones"], "musicSectionOrder": ["library"]]
        #expect(music.toggled(music.hidden, "queue", in: c) == ["hiddenMusicSections": ["zones", "queue"]])
        #expect(music.toggled(music.hidden, "zones", in: c) == ["hiddenMusicSections": []])
        #expect(PageLayout.isValid(music.toggled(music.mobileHidden, "library", in: c)))
        // the web has no order here: the app never writes one
        #expect(music.moved("queue", by: -1, shown: music.cards, stored: nil) == nil)
        #expect(music.dragged("queue", before: "zones", shown: music.cards, stored: nil) == nil)
        #expect(!PageLayout.isValid(["musicSectionOrder": ["library"]]))
    }

    @Test func theScenesPageHasACardPerRoom() {
        let scenes = PageLayout.scenes
        // the room's name goes into the web's words; without one (no room) it is "Allgemein"
        let de = Localizer(locale: .de)
        #expect(["hero", "room_general", "activity"].map { de.t(scenes.nameKey($0)) } == ["Übersicht", "Allgemein", "Letzte Aktivität"])
        #expect(de.t(scenes.hideKey("room_office"), ["label": .text("Büro")]) == "Büro ausblenden")
        #expect(de.t(scenes.hideMobileKey("room_office"), ["label": .text("Büro")]) == "Büro auf Mobilgeräten ausblenden")
        #expect(de.t(scenes.hideKey("activity"), ["label": .text("Letzte Aktivität")]) == "Aktivität ausblenden")
        for locale in AppLocale.allCases {
            let l = Localizer(locale: locale)
            for key in [scenes.nameKey("room_x"), scenes.hideKey("room_x"), scenes.hideMobileKey("room_x")] {
                #expect(l.t(key, ["label": .text("X")]) != key, "\(locale.rawValue): \(key)")
            }
        }

        // order: rooms and fixed cards alike, written as shown (web `handleReorder`)
        let shown = ["hero", "room_bedroom", "room_office", "room_general", "activity"]
        #expect(scenes.moved("room_office", by: -1, shown: shown, stored: []) == ["hero", "room_office", "room_bedroom", "room_general", "activity"])
        #expect(scenes.dragged("activity", before: "hero", shown: shown, stored: nil) == ["activity", "hero", "room_bedroom", "room_office", "room_general"])
        #expect(scenes.moved("activity", by: 1, shown: shown, stored: []) == nil)
        // no scene ran yet: the activity is not there and keeps its place; so does a room not shown now
        #expect(scenes.moved("room_office", by: -1, shown: ["hero", "room_bedroom", "room_office"],
                             stored: ["activity", "hero", "room_bedroom", "room_attic", "room_office"])
                == ["activity", "hero", "room_office", "room_bedroom", "room_attic"])
        // a room another device just put first stays first
        #expect(scenes.moved("activity", by: -1, shown: shown, stored: ["room_new", "hero"] + shown.dropFirst() + ["gone"])
                == ["room_new", "hero", "room_bedroom", "room_office", "activity", "room_general"])

        #expect(!PageLayout.isValid(["sceneSectionOrder": ["hero"], "systemSectionOrder": ["batteries"]]))

        // hidden cards are there while editing, the ones hidden on phones too
        #expect(ScenesPage.sections(shown, order: ["activity"], hidden: ["hero"], mobileHidden: ["room_office"], editing: true, compact: true)
                == ["activity", "hero", "room_bedroom", "room_office", "room_general"])
    }

    @Test func aScenesPageChangeIsSaved() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setSystemData(HomeSession.globalKey, SettingsWriteTests.globalDoc)
        let s = try SettingsWriteTests().session(ha)
        await s.start()
        try await eventuallyMain("managed") { s.canEditLayout && s.managed }
        let scenes = PageLayout.scenes
        let shown = ["hero", "room_office", "room_kitchen", "activity"]
        let order = try #require(scenes.moved("room_kitchen", by: -1, shown: shown, stored: s.settings.strings(scenes.order)))
        #expect(s.updateLayout([scenes.order: .array(order.map(JSONValue.string))]))
        #expect(s.updateLayout(scenes.toggled(scenes.hidden, "room_office", in: s.settings.customization)))
        #expect(s.updateLayout(scenes.toggled(scenes.mobileHidden, "activity", in: s.settings.customization)))
        await s.flushSettings()
        let stored = try #require(await ha.systemValue(HomeSession.globalKey))
        #expect(stored["rev"] == 6)
        let c = try #require(stored["settings"]?["customization"]?.object)
        #expect(c["sceneSectionOrder"] == ["hero", "room_kitchen", "room_office", "activity"])
        #expect(c["hiddenSceneSections"] == ["room_office"])
        #expect(c["mobileHiddenSceneSections"] == ["activity"])
        #expect(stored["settings"]?["theme"] == "ocean")
        await s.stop()
    }

    @Test func aCategorysCard() {
        let page = PageLayout.automations, de = Localizer(locale: .de)
        // its name comes from the page and goes into the words
        #expect(de.t(page.hideKey("cat_pool"), ["label": "Pool"]) == "Pool ausblenden")
        #expect(de.t(page.hideMobileKey("cat_pool"), ["label": "Pool"]) == "Pool auf Mobilgeräten ausblenden")
        #expect(["hero", "activity"].map { de.t(page.hideKey($0), ["label": "x"]) } == ["Übersicht ausblenden", "Aktivität ausblenden"])
        // it moves among the others; a category the app does not know yet and the activity (nothing ran) keep their place
        let shown = ["hero", "cat_licht", "cat_pool", "cat_pool_2"]
        #expect(page.moved("cat_pool", by: -1, shown: shown, stored: []) == ["hero", "activity", "cat_pool", "cat_licht", "cat_pool_2"])
        #expect(page.dragged("cat_pool_2", before: "hero", shown: shown, stored: ["hero", "activity", "cat_gone", "cat_licht", "cat_pool"])
                == ["cat_pool_2", "hero", "activity", "cat_gone", "cat_licht", "cat_pool"])
    }

    @Test func theMonitorCardCanBeEditedWhenTheRingsSayItAll() {
        let gauge = SystemPage.Gauge(kind: .cpu, entityId: "sensor.cpu", value: 5, load: .ok)
        let metric = SystemPage.Metric(id: "sensor.cpu", family: .processor, name: "Processor use", value: .missing, percent: nil)
        #expect(SystemPage.monitorRows([metric], gauges: [gauge], tafelShown: true).isEmpty)
        #expect(SystemPage.monitorRows([metric], gauges: [gauge], tafelShown: true, editing: true) == [metric])
        #expect(SystemPage.monitorRows([], gauges: [], tafelShown: true, editing: true).isEmpty)
    }

    // MARK: saving

    /// Without Home Assistant's categories the page groups by name; an order saved then would replace theirs.
    @Test func automationsAreEditedOnlyWithTheirCategories() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.refuse("config/category_registry/list")
        let s = try SettingsWriteTests().session(ha)
        await s.start()
        try await eventuallyMain("the refusal") { s.automationCategories != nil }
        #expect(!s.automationCategoriesRead)
        await s.stop()
        let t = try SettingsWriteTests().session(ha)
        await t.start()
        try await eventuallyMain("the categories") { t.automationCategoriesRead }
        try await eventuallyMain("may edit") { t.canEditLayout }
        #expect(t.updateLayout(PageLayout.automations.toggled("hiddenAutomationSections", "cat_pool", in: t.settings.customization)))
        await t.flushSettings()
        #expect(t.settings.strings("hiddenAutomationSections") == ["cat_pool"])
        await t.stop()
    }

    /// A second admin moves another card while our first change is on its way: ours, worked out from what is shown here,
    /// must not take theirs back.
    @Test func aCardAnotherAdminChangedMeanwhileStays() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setSystemData(HomeSession.globalKey, SettingsWriteTests.globalDoc)
        let s = try SettingsWriteTests().session(ha)
        await s.start()
        try await eventuallyMain("managed") { s.canEditLayout && s.managed }
        let home = PageLayout.home
        var other = try #require(SettingsWriteTests.globalDoc.object)
        other["rev"] = 99
        other["settings"] = .object(SettingsRules.mergeGlobal(other["settings"]?.object ?? [:], ["customization": [
            "homeSectionHeights": ["security": 1], "homeSectionSpans": ["security": 3], "homeSectionOrder": ["rooms"],
            "hiddenSections": ["waste"], "mobileHiddenSections": ["scenes"],
        ]]))
        await ha.injectAfterSystemWrite(.object(other))
        #expect(s.updateLayout { home.listed(home.hidden, "waste", true, in: $0) })
        #expect(s.updateLayout { home.listed(home.mobileHidden, "activity", true, in: $0) })
        // nothing to change, or not a layout change
        #expect(!s.updateLayout { home.listed(home.mobileHidden, "activity", true, in: $0) })
        #expect(!s.updateLayout { _ in ["homeSectionSpans": ["security": 1]] })
        #expect(!s.updateLayout { _ in ["scryptedToken": "x"] })
        await s.flushSettings()
        let c = try #require(await ha.systemValue(HomeSession.globalKey)?["settings"]?["customization"]?.object)
        #expect(c["homeSectionOrder"] == ["rooms"])
        // sizes stored before stay as they are
        #expect(c["homeSectionHeights"] == ["security": 1] && c["homeSectionSpans"] == ["security": 3])
        #expect(c["hiddenSections"] == ["waste"])
        #expect(c["mobileHiddenSections"] == ["scenes", "activity"])
        await s.stop()
    }

    @Test func theOverviewIsSavedForEverybody() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        // a house in use: other fields, other pages' marks and another card's values must survive
        var doc = try #require(SettingsWriteTests.globalDoc.object)
        var settings = try #require(doc["settings"]?.object)
        settings["customization"] = .object([
            "uiStyle": "glas", "hiddenSections": .array(["blinds"]), "mobileHiddenSections": .array(["activity"]),
            "homeSectionSpans": .object(["hero": 2]), "tallSections": .array(["energy:usage"]), "hiddenEntities": .array(["light.old"]),
            "entityOrder": .object(["kitchen": .array(["light.a", "light.b"])]), "roomOrder": .array(["kitchen"]), "futureField": 7,
        ])
        doc["settings"] = .object(settings)
        await ha.setSystemData(HomeSession.globalKey, .object(doc))
        let s = try SettingsWriteTests().session(ha)
        await s.start()
        try await eventuallyMain("managed") { s.canEditLayout && s.managed }
        let before = try #require(await ha.systemValue(HomeSession.globalKey))
        let home = PageLayout.home
        let shown = ["hints", "scenes", "energy", "devices", "security", "activity"]
        let order = try #require(home.moved("activity", by: -1, shown: shown, stored: s.settings.strings(home.order)))
        #expect(s.updateLayout([home.order: .array(order.map(JSONValue.string))]))
        #expect(s.updateLayout(home.toggled(home.hidden, "energy", in: s.settings.customization)))
        #expect(s.updateLayout(home.toggled(home.mobileHidden, "scenes", in: s.settings.customization)))
        // hiding a device from its menu goes into the same document
        #expect(s.setHidden(["light.x"], true))
        await s.flushSettings()
        let stored = try #require(await ha.systemValue(HomeSession.globalKey))
        #expect(stored["rev"]?.number == (before["rev"]?.number ?? 0) + 4)
        var c = try #require(stored["settings"]?["customization"]?.object)
        #expect(c["homeSectionOrder"]?.array?.compactMap(\.string) == order)
        #expect(c["hiddenSections"]?.array?.compactMap(\.string) == ["blinds", "energy"])
        #expect(c["mobileHiddenSections"]?.array?.compactMap(\.string) == ["activity", "scenes"])
        #expect(c["homeSectionSpans"] == ["hero": 2])
        #expect(c["tallSections"]?.array?.compactMap(\.string) == ["energy:usage"])
        #expect(c["hiddenEntities"]?.array?.compactMap(\.string) == ["light.old", "light.x"])
        #expect(c["futureField"] == 7)
        // and nothing else changed
        var old = try #require(before["settings"]?["customization"]?.object)
        #expect(c["nvrOnTopMigrated"] == true && c["hintsSectionMigrated"] == true)
        for key in ["homeSectionOrder", "nvrOnTopMigrated", "hintsSectionMigrated", "hiddenSections", "mobileHiddenSections", "hiddenEntities"] {
            c[key] = nil
            old[key] = nil
        }
        #expect(c == old)
        await s.stop()
    }

    @Test func bothPagesGoIntoTheAdminDocument() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setSystemData(HomeSession.globalKey, SettingsWriteTests.globalDoc)
        let s = try SettingsWriteTests().session(ha)
        await s.start()
        try await eventuallyMain("managed") { s.canEditLayout && s.managed }
        let system = PageLayout.system, security = PageLayout.security
        #expect(s.updateLayout(system.toggled(system.hidden, "activity", in: s.settings.customization)))
        #expect(s.updateLayout(security.toggled(security.mobileHidden, "motion", in: s.settings.customization)))
        #expect(!s.updateLayout(["hiddenSystemSections": [], "hiddenSecuritySections": []]))
        await s.flushSettings()
        let stored = try #require(await ha.systemValue(HomeSession.globalKey))
        #expect(stored["rev"] == 5) // two writes on rev 3, the refused patch none
        let c = try #require(stored["settings"]?["customization"]?.object)
        #expect(c["hiddenSystemSections"] == ["activity"])
        #expect(c["mobileHiddenSecuritySections"] == ["motion"])
        #expect(stored["settings"]?["theme"] == "ocean")
        // back to where it was
        #expect(s.updateLayout(system.toggled(system.hidden, "activity", in: s.settings.customization)))
        await s.flushSettings()
        #expect(await ha.systemValue(HomeSession.globalKey)?["settings"]?["customization"]?["hiddenSystemSections"] == [])
        await s.stop()
    }
}
