import Foundation
import Testing
@testable import HAPulseKit

/// Editing the system and the security page with the energy page's rules (`EnergyLayoutTests` has those): each page's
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
        let fields = PageLayout.all.flatMap { [$0.order, $0.hidden, $0.mobileHidden, $0.spans, $0.heights] }
        #expect(Set(fields).count == fields.count)
        #expect(Set(PageLayout.all.map(\.page)).count == PageLayout.all.count)
    }

    @Test func cardsTheAppDoesNotDrawKeepTheirPlace() {
        // Sentinel's card and the front door: nothing stored yet, the first change writes them where the web has them
        let shown = ["security_hero", "alarm_panel", "people", "locks", "garage", "doors"]
        #expect(PageLayout.security.moved("doors", by: -1, shown: shown, stored: [])
                == ["security_hero", "door", "alarm_panel", "nvr", "people", "locks", "doors", "garage"])
        #expect(PageLayout.security.dragged("doors", before: "people", shown: shown, stored: nil)
                == ["security_hero", "door", "alarm_panel", "nvr", "doors", "people", "locks", "garage"])
        // with Sentinel set up its card is one of the shown and moves like the others
        #expect(PageLayout.security.moved("nvr", by: 1, shown: ["security_hero", "alarm_panel", "nvr", "people", "locks"], stored: [])
                == ["security_hero", "door", "alarm_panel", "people", "nvr", "locks"])
        // stored: where it is; an older order without the garage has it after the locks
        #expect(PageLayout.security.moved("people", by: 1, shown: shown,
                                          stored: ["nvr", "security_hero", "alarm_panel", "people", "locks", "doors"])
                == ["nvr", "security_hero", "alarm_panel", "locks", "people", "garage", "doors"])
        // the front door where the user put it, not back at its default place after the head
        #expect(PageLayout.security.moved("people", by: 1, shown: shown,
                                          stored: ["security_hero", "alarm_panel", "people", "locks", "door", "garage", "doors"])
                == ["security_hero", "alarm_panel", "locks", "people", "door", "garage", "doors"])
        // an order that never had them stays without them, as the web leaves it
        #expect(PageLayout.security.moved("people", by: 1, shown: shown, stored: shown)
                == ["security_hero", "alarm_panel", "locks", "people", "garage", "doors"])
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
        for page in PageLayout.all { #expect(PageLayout.isValid(page.sizePatch(page.cards[0], .l, in: [:]))) }
        // nonsense in the document
        #expect(PageLayout.system.size("activity", in: ["systemSectionHeights": ["activity": 1e300]]).height == 4)
        #expect(PageLayout.system.size("activity", in: ["systemSectionSpans": "x", "tallSections": 3]).preset == .s)
        for page in PageLayout.all {
            let odd: JSONObject = [page.spans: [page.cards[0]: 1e300, "x": .null], page.heights: ["x": "3"]]
            #expect(page.size(page.cards[0], in: odd).span == 4)
            let patch = page.sizePatch(page.cards[0], .m, in: odd)
            #expect(PageLayout.isValid(patch) && patch[page.spans] == .object([page.cards[0]: 2]))
        }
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
}
