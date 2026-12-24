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
        #expect(PageLayout.isValid(["systemSectionOrder": ["batteries"], "tallSections": ["system:batteries"]]))
        #expect(PageLayout.isValid(["securitySectionSpans": ["locks": 1], "securitySectionHeights": [:]]))
        #expect(!PageLayout.isValid([:]))
        #expect(!PageLayout.isValid(["systemSectionOrder": ["batteries"], "securitySectionOrder": ["locks"]]))
        #expect(!PageLayout.isValid(["hiddenEntities": ["light.a"]]))
        #expect(!PageLayout.isValid(["hiddenSystemSections": .null]))
        #expect(!PageLayout.isValid(["systemSectionSpans": ["batteries": .null]]))
        #expect(!PageLayout.isValid(["systemSectionSpans": ["batteries": .number(.nan)]]))
        #expect(!PageLayout.isValid(["securitySectionOrder": "locks"]))
        // no two pages share a field, but for the list of tall cards
        let fields = PageLayout.all.flatMap { [$0.order, $0.hidden, $0.mobileHidden, $0.spans, $0.heights] }.filter { !$0.isEmpty }
        #expect(Set(fields).count == fields.count)
        #expect(Set(PageLayout.all.map(\.page)).count == PageLayout.all.count)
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
        let shown = HomeSections.visible(order: [], hidden: [], mobileHidden: [], compact: false, hasRooms: true, hasWaste: false,
                                         hasNvr: false, hasHints: false, editing: true).filter { !["hero", "climate", "blinds"].contains($0) }
        #expect(shown == ["hints", "scenes", "energy", "devices", "security", "activity", "rooms"])
        #expect(home.moved("security", by: -1, shown: shown, stored: [])
                == ["hints", "scenes", "hero", "energy", "security", "devices", "climate", "blinds", "waste", "nvr", "activity", "rooms"])
        // past the rooms and back, the others where they were
        let stored = ["hints", "hero", "energy", "scenes", "devices", "climate", "blinds", "security", "waste", "nvr", "activity", "rooms"]
        let sorted = ["hints", "energy", "scenes", "devices", "security", "activity", "rooms"]
        #expect(home.dragged("rooms", before: "hints", shown: sorted, stored: stored) == ["rooms"] + stored.dropLast())
        #expect(home.dragged("hints", before: nil, shown: sorted, stored: stored) == stored.dropFirst() + ["hints"])
        #expect(home.moved("rooms", by: 1, shown: sorted, stored: stored) == nil)

        // hints and rooms always take the whole width; scenes and favourites do until they have a width
        #expect(home.cards.filter { !home.hasSize($0) } == ["hints", "rooms"])
        #expect(home.sizePatch("rooms", .s, in: [:]).isEmpty)
        #expect(home.preset("scenes", in: [:]) == nil && home.preset("devices", in: [:]) == nil)
        #expect(home.preset("energy", in: [:]) == .s)
        #expect(home.preset("scenes", in: ["homeSectionSpans": ["scenes": 2]]) == .m)
        let patch = home.sizePatch("energy", .l, in: ["homeSectionSpans": ["scenes": 4], "homeSectionHeights": ["energy": 3], "tallSections": ["energy:hero"]])
        #expect(patch == ["homeSectionSpans": ["scenes": 4, "energy": 2], "homeSectionHeights": ["energy": 0], "tallSections": ["energy:hero", "home:energy"]])
        #expect(PageLayout.isValid(patch))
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
            for missing in [["hero", "climate", "blinds"], ["hero", "climate", "blinds", "waste", "nvr"]] {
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
        // three columns put the cards in another order until the user has one
        let shown = SystemPage.order(stored: [], columns: 3)
        #expect(PageLayout.system.moved("batteries", by: -1, shown: shown, stored: [])
                == ["system_hero", "batteries", "activity", "system_monitor"])
        // without the monitor (Home Assistant has none now) it keeps its place
        #expect(PageLayout.system.moved("activity", by: -1, shown: ["system_hero", "activity", "batteries"],
                                        stored: ["system_monitor", "system_hero", "activity", "batteries"])
                == ["system_monitor", "activity", "system_hero", "batteries"])
    }

    @Test func eachPagesSizes() {
        let c: JSONObject = ["systemSectionSpans": ["activity": 2], "securitySectionSpans": ["motion": 3],
                             "tallSections": ["energy:hero", "system:activity", "security:locks"], "securitySectionHeights": ["locks": 2]]
        // without a stored width: security has the web's, system one column where the web has two, so nothing is chosen
        #expect(PageLayout.system.size("batteries", in: c).span == 1)
        #expect(PageLayout.system.preset("batteries", in: c) == nil)
        #expect(PageLayout.system.preset("batteries", in: ["systemSectionSpans": ["batteries": 1]]) == .s)
        #expect(PageLayout.system.preset("activity", in: c) == .l)
        #expect(PageLayout.security.preset("security_hero", in: c) == .m)
        #expect(PageLayout.security.preset("motion", in: c) == nil)
        // a height cap from the web: no preset, and S, M or L lifts it
        #expect(PageLayout.security.size("locks", in: c) == .init(span: 2, height: 2, tall: false))
        let patch = PageLayout.security.sizePatch("locks", .m, in: c)
        #expect(patch["securitySectionHeights"] == ["locks": 0])
        #expect(patch["securitySectionSpans"] == ["motion": 3, "locks": 2])
        #expect(patch["tallSections"] == ["energy:hero", "system:activity"])
        #expect(PageLayout.isValid(patch))
        for page in PageLayout.all {
            for id in page.cards where page.hasSize(id) { #expect(PageLayout.isValid(page.sizePatch(id, .l, in: [:]))) }
        }
        // nonsense in the document
        #expect(PageLayout.system.size("activity", in: ["systemSectionHeights": ["activity": 1e300]]).height == 4)
        #expect(PageLayout.system.size("activity", in: ["systemSectionSpans": "x", "tallSections": 3]).preset == .s)
        for page in PageLayout.all {
            guard let id = page.cards.first(where: page.hasSize) else { continue }
            let odd: JSONObject = [page.spans: [id: 1e300, "x": .null], page.heights: ["x": "3"]]
            #expect(page.size(id, in: odd).span == 4)
            let patch = page.sizePatch(id, .m, in: odd)
            #expect(PageLayout.isValid(patch) && patch[page.spans] == .object([id: 2]))
        }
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
        // the web has no order and no size here: the app never writes one
        #expect(music.moved("queue", by: -1, shown: music.cards, stored: nil) == nil)
        #expect(music.dragged("queue", before: "zones", shown: music.cards, stored: nil) == nil)
        #expect(music.sizePatch("queue", .l, in: c).isEmpty)
        #expect(!PageLayout.isValid(["musicSectionOrder": ["library"]]))
        #expect(!PageLayout.isValid(["musicSectionSpans": ["library": 1]]))
        #expect(!PageLayout.isValid(["hiddenMusicSections": [], "tallSections": ["music:library"]]))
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

        // sizes: a room is one column wide as on the web, head and activity are not, so nothing is chosen there
        #expect(scenes.preset("room_office", in: [:]) == .s)
        #expect(scenes.preset("hero", in: [:]) == nil && scenes.preset("activity", in: [:]) == nil)
        #expect(scenes.preset("hero", in: ["sceneSectionSpans": ["hero": 1]]) == .s)
        let patch = scenes.sizePatch("room_office", .l, in: ["sceneSectionSpans": ["hero": 4], "sceneSectionHeights": ["room_office": 2], "tallSections": ["home:energy"]])
        #expect(patch == ["sceneSectionSpans": ["hero": 4, "room_office": 2], "sceneSectionHeights": ["room_office": 0],
                          "tallSections": ["home:energy", "scenes:room_office"]])
        #expect(PageLayout.isValid(patch))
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
        #expect(s.updateLayout(scenes.sizePatch("room_kitchen", .m, in: s.settings.customization)))
        await s.flushSettings()
        let stored = try #require(await ha.systemValue(HomeSession.globalKey))
        #expect(stored["rev"] == 7)
        let c = try #require(stored["settings"]?["customization"]?.object)
        #expect(c["sceneSectionOrder"] == ["hero", "room_kitchen", "room_office", "activity"])
        #expect(c["hiddenSceneSections"] == ["room_office"])
        #expect(c["mobileHiddenSceneSections"] == ["activity"])
        #expect(c["sceneSectionSpans"]?["room_kitchen"] == 2)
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
        // a category is as wide here as on the web, the head and the activity are not until they have a width
        #expect(page.preset("cat_pool", in: [:]) == .s)
        #expect(page.preset("hero", in: [:]) == nil && page.preset("activity", in: [:]) == nil)
        #expect(page.preset("hero", in: ["automationSectionSpans": ["hero": 2]]) == .m)
        let patch = page.sizePatch("cat_pool", .l, in: ["automationSectionSpans": ["hero": 1], "tallSections": ["system:activity"]])
        #expect(patch == ["automationSectionSpans": ["hero": 1, "cat_pool": 2], "automationSectionHeights": ["cat_pool": 0],
                          "tallSections": ["system:activity", "automations:cat_pool"]])
        #expect(PageLayout.isValid(patch))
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

    /// A second admin limits another card while our first change is on its way: ours, worked out from what is shown here,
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
            "homeSectionHeights": ["security": 1], "homeSectionSpans": ["security": 3], "tallSections": ["energy:usage"],
            "hiddenSections": ["waste"], "mobileHiddenSections": ["scenes"],
        ]]))
        await ha.injectAfterSystemWrite(.object(other))
        #expect(s.updateLayout { home.columnsPatch("activity", 2, in: $0) })
        #expect(s.updateLayout { home.sizePatch("scenes", .l, in: $0) })
        #expect(s.updateLayout { home.capPatch("energy", 2, in: $0) })
        #expect(s.updateLayout { home.listed(home.hidden, "waste", true, in: $0) })
        #expect(s.updateLayout { home.listed(home.mobileHidden, "activity", true, in: $0) })
        // nothing to change, or not a layout change
        #expect(!s.updateLayout { home.listed(home.mobileHidden, "activity", true, in: $0) })
        #expect(!s.updateLayout { home.capPatch("hints", 2, in: $0) })
        #expect(!s.updateLayout { _ in ["scryptedToken": "x"] })
        await s.flushSettings()
        let c = try #require(await ha.systemValue(HomeSession.globalKey)?["settings"]?["customization"]?.object)
        #expect(c["homeSectionHeights"] == ["security": 1, "scenes": 0, "energy": 2])
        #expect(c["homeSectionSpans"]?["security"] == 3)
        #expect(c["tallSections"] == ["energy:usage", "home:scenes"])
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
        let shown = ["hints", "scenes", "energy", "devices", "security", "activity", "rooms"]
        let order = try #require(home.moved("activity", by: -1, shown: shown, stored: s.settings.strings(home.order)))
        #expect(s.updateLayout([home.order: .array(order.map(JSONValue.string))]))
        #expect(s.updateLayout(home.toggled(home.hidden, "energy", in: s.settings.customization)))
        #expect(s.updateLayout(home.toggled(home.mobileHidden, "scenes", in: s.settings.customization)))
        #expect(s.updateLayout(home.sizePatch("security", .m, in: s.settings.customization)))
        // hiding a device from its menu goes into the same document
        #expect(s.setHidden(["light.x"], true))
        #expect(!s.updateLayout(home.sizePatch("hints", .m, in: s.settings.customization)))
        await s.flushSettings()
        let stored = try #require(await ha.systemValue(HomeSession.globalKey))
        #expect(stored["rev"]?.number == (before["rev"]?.number ?? 0) + 5)
        var c = try #require(stored["settings"]?["customization"]?.object)
        #expect(c["homeSectionOrder"]?.array?.compactMap(\.string) == order)
        #expect(c["hiddenSections"]?.array?.compactMap(\.string) == ["blinds", "energy"])
        #expect(c["mobileHiddenSections"]?.array?.compactMap(\.string) == ["activity", "scenes"])
        #expect(c["homeSectionSpans"] == ["hero": 2, "security": 2])
        #expect(c["tallSections"]?.array?.compactMap(\.string) == ["energy:usage"])
        #expect(c["hiddenEntities"]?.array?.compactMap(\.string) == ["light.old", "light.x"])
        #expect(c["futureField"] == 7)
        // and nothing else changed
        var old = try #require(before["settings"]?["customization"]?.object)
        for key in ["homeSectionOrder", "hiddenSections", "mobileHiddenSections", "homeSectionSpans", "homeSectionHeights", "tallSections", "hiddenEntities"] {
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
        #expect(s.updateLayout(security.sizePatch("locks", .l, in: s.settings.customization)))
        #expect(s.updateLayout(system.sizePatch("batteries", .l, in: s.settings.customization)))
        #expect(!s.updateLayout(["hiddenSystemSections": [], "hiddenSecuritySections": []]))
        await s.flushSettings()
        let stored = try #require(await ha.systemValue(HomeSession.globalKey))
        #expect(stored["rev"] == 7) // four writes on rev 3, the refused patch none
        let c = try #require(stored["settings"]?["customization"]?.object)
        #expect(c["hiddenSystemSections"] == ["activity"])
        #expect(c["mobileHiddenSecuritySections"] == ["motion"])
        #expect(c["securitySectionSpans"]?["locks"] == 2)
        #expect(c["systemSectionSpans"]?["batteries"] == 2)
        #expect(c["tallSections"] == ["security:locks", "system:batteries"])
        #expect(stored["settings"]?["theme"] == "ocean")
        // back to where it was
        #expect(s.updateLayout(system.toggled(system.hidden, "activity", in: s.settings.customization)))
        await s.flushSettings()
        #expect(await ha.systemValue(HomeSession.globalKey)?["settings"]?["customization"]?["hiddenSystemSections"] == [])
        await s.stop()
    }

    // MARK: the "⋯" window and what a size means for the card

    /// As the web's `useGlasSectionEdit`: a width leaves the rest, a cap ends "L", no cap leaves it.
    @Test func columnsAndCap() {
        let c: JSONObject = ["homeSectionSpans": ["energy": 2, "security": 1, "bad": "x"], "homeSectionHeights": ["security": 2],
                             "tallSections": ["home:energy", "energy:solar"]]
        let page = PageLayout.home
        #expect(page.columnsPatch("energy", 3, in: c) == ["homeSectionSpans": ["energy": 3, "security": 1]])
        #expect(page.capPatch("energy", 3, in: c) == ["homeSectionHeights": ["security": 2, "energy": 3], "tallSections": ["energy:solar"]])
        #expect(page.capPatch("security", 0, in: c) == ["homeSectionHeights": ["security": 0]])
        for patch in [page.columnsPatch("energy", 3, in: c), page.capPatch("energy", 3, in: c), page.capPatch("security", 0, in: c)] {
            #expect(PageLayout.isValid(patch))
        }
        // out of range, a card without a size, a page without sizes: nothing
        #expect(page.columnsPatch("energy", 5, in: c).isEmpty && page.columnsPatch("energy", 0, in: c).isEmpty)
        #expect(page.capPatch("energy", 5, in: c).isEmpty && page.capPatch("energy", -1, in: c).isEmpty)
        #expect(page.columnsPatch("rooms", 2, in: c).isEmpty && page.capPatch("hints", 1, in: c).isEmpty)
        #expect(PageLayout.music.columnsPatch("queue", 2, in: c).isEmpty && PageLayout.music.capPatch("queue", 2, in: c).isEmpty)
        // three columns are no preset
        let own = c.merging(page.columnsPatch("energy", 3, in: c)) { $1 }
        #expect(page.preset("energy", in: own) == nil && page.preset("energy", in: c) == .l)
    }

    @Test func aSizeOnlyCountsOnTheIPad() {
        let c: JSONObject = ["homeSectionHeights": ["security": 2, "rooms": 1], "energySectionHeights": ["hero": 1],
                             "tallSections": ["home:energy", "home:security", "home:rooms"]]
        #expect(PageLayout.home.isTall("energy", in: c, compact: false) && !PageLayout.home.isTall("energy", in: c, compact: true))
        // the cap wins, and a card without a size has neither
        #expect(!PageLayout.home.isTall("security", in: c, compact: false) && !PageLayout.home.isTall("rooms", in: c, compact: false))
        #expect(PageLayout.home.surfaceCap("security", in: c, compact: false) == 230)
        #expect(PageLayout.home.surfaceCap("security", in: c, compact: true) == nil && PageLayout.home.surfaceCap("energy", in: c, compact: false) == nil)
        #expect(PageLayout.home.surfaceCap("rooms", in: c, compact: false) == nil)
        // a head without a title has the whole height
        #expect(PageLayout.energy.surfaceCap("hero", in: c, compact: false) == 180)
        // the web's heights
        #expect(PageLayout.caps == [180, 280, 400, 560])
        for page in PageLayout.all { #expect(page.untitled.isSubset(of: page.cards)) }
    }
}
