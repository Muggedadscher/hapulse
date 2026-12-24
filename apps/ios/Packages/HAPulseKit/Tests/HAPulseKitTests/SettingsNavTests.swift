import Testing
@testable import HAPulseKit

struct SettingsNavTests {
    private let words: [String: String] = [
        "settings.page.account": "Konto und Verbindung", "nav.assistant": "Assistent", "settings.page.about": "Über HAPulse",
        "settings.connection.signOut": "Abmelden", "settings.connection.row.status": "Status",
        "assistant.address.label": "Adresse des Assistenten", "settings.tafel.version": "Version",
    ]
    private func text(_ key: String) -> String { words[key] ?? key }

    @Test func demoHasNoAssistant() {
        let groups = SettingsNav.groups(assistant: false, admin: false, pad: false)
        #expect(groups.map(\.id) == [.you])
        #expect(SettingsNav.pages(assistant: false, admin: false, pad: false) == [.account, .about])
    }

    @Test func assistantStandsUnderHome() {
        let groups = SettingsNav.groups(assistant: true, admin: true, pad: false)
        #expect(groups.map(\.id) == [.you, .home]) // "Verwaltung" without pages yet is left out
        #expect(groups[1].pages == [.doorbell, .assistant])
        #expect(SettingsNav.pages(assistant: true, admin: true, pad: false) == [.doorbell, .assistant, .account, .about])
    }

    @Test func onlyAdminsSetUpTheDoorbell() {
        #expect(!SettingsNav.pages(assistant: true, admin: false, pad: true).contains(.doorbell))
        #expect(SettingsNav.pages(assistant: false, admin: true, pad: false).contains(.doorbell))
    }

    @Test func onlyAnIPadHangsOnAWall() {
        #expect(SettingsNav.groups(assistant: false, admin: false, pad: true) == [SettingsGroup(id: .you, pages: [.device])])
        #expect(!SettingsNav.pages(assistant: true, admin: true, pad: false).contains(.device))
    }

    @Test func titlesComeBeforeTexts() {
        let pages = SettingsNav.pages(assistant: true, admin: false, pad: false)
        let hits = SettingsNav.search("ass", pages: pages, text: text)
        #expect(hits == [SettingsHit(page: .assistant, key: "nav.assistant")])
        let out = SettingsNav.search("abmel", pages: pages, text: text)
        #expect(out == [SettingsHit(page: .account, key: "settings.connection.signOut")])
    }

    @Test func caseAndAccentsDoNotMatter() {
        let pages = SettingsNav.pages(assistant: false, admin: false, pad: false)
        #expect(SettingsNav.search(" uber ", pages: pages, text: text).map(\.page) == [.about])
        #expect(SettingsNav.search("VERSION", pages: pages, text: text) == [SettingsHit(page: .about, key: "settings.tafel.version")])
    }

    @Test func emptyQueryFindsNothing() {
        #expect(SettingsNav.search("  ", pages: SettingsPageID.allCases, text: text).isEmpty)
        #expect(SettingsNav.search("gibtsnicht", pages: SettingsPageID.allCases, text: text).isEmpty)
    }

    @Test func everyKeyIsInTheLocales() throws {
        let keys = SettingsPageID.allCases.flatMap { [$0.titleKey] + $0.textKeys } + SettingsGroupID.allCases.map(\.titleKey)
        let de = Localizer(locale: .de)
        for key in keys { #expect(de.t(key) != key, "missing text: \(key)") }
    }
}
