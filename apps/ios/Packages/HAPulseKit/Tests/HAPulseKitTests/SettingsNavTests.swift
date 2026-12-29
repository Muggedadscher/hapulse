import Testing
@testable import HAPulseKit

struct SettingsNavTests {
    private let words: [String: String] = [
        "settings.page.account": "Konto und Verbindung", "nav.assistant": "Assistent", "settings.page.about": "Über HAPulse",
        "settings.connection.signOut": "Abmelden", "settings.connection.row.status": "Status",
        "assistant.address.label": "Adresse des Assistenten", "notify.live": "Live-Anzeigen", "settings.tafel.version": "Version",
        "settings.page.connections": "Verbindungen", "cameraSource.room.title": "Kameras",
        "settings.page.backup": "Sicherung",
        "settings.page.pages": "Seiten", "settings.pages.bar": "Unten in der Leiste",
    ]
    private func text(_ key: String) -> String { words[key] ?? key }

    @Test func demoHasNoAssistant() {
        let groups = SettingsNav.groups(assistant: false, admin: false, pad: false)
        #expect(groups.map(\.id) == [.you])
        #expect(SettingsNav.pages(assistant: false, admin: false, pad: false) == [.account, .about])
    }

    @Test func assistantStandsUnderHome() {
        let groups = SettingsNav.groups(assistant: true, admin: false, pad: false)
        #expect(groups.map(\.id) == [.you, .home])
        #expect(groups[1].pages == [.assistant])
        #expect(SettingsNav.pages(assistant: true, admin: false, pad: false) == [.assistant, .account, .about])
    }

    @Test func onlyAnAdminManages() {
        let groups = SettingsNav.groups(assistant: false, admin: true, pad: false)
        #expect(groups.map(\.id) == [.you, .home, .admin])
        #expect(groups[1].pages == [.rooms, .devices, .doorbell])
        #expect(groups[2].pages == [.connections, .pages, .everyone, .look])
        let pages = SettingsNav.pages(assistant: false, admin: true, pad: false)
        let others = SettingsNav.pages(assistant: true, admin: false, pad: false)
        #expect(pages == [.rooms, .devices, .doorbell, .connections, .pages, .everyone, .look, .account, .about])
        #expect(SettingsNav.search("sicherung", pages: pages, text: text) == [SettingsHit(page: .everyone, key: "settings.page.backup")])
        #expect(SettingsNav.search("sicherung", pages: others, text: text).isEmpty)
        #expect(SettingsNav.search("kamera", pages: pages, text: text) == [SettingsHit(page: .connections, key: "cameraSource.room.title")])
        #expect(SettingsNav.search("leiste", pages: pages, text: text) == [SettingsHit(page: .pages, key: "settings.pages.bar")])
        #expect(SettingsNav.search("kamera", pages: others, text: text).isEmpty && SettingsNav.search("leiste", pages: others, text: text).isEmpty)
    }

    @Test func onlyAdminsSetUpTheDoorbell() {
        #expect(!SettingsNav.pages(assistant: true, admin: false, pad: true).contains(.doorbell))
        #expect(SettingsNav.pages(assistant: false, admin: true, pad: false).contains(.doorbell))
    }

    @Test func onlyAnIPadHangsOnAWall() {
        #expect(SettingsNav.groups(assistant: false, admin: false, pad: true) == [SettingsGroup(id: .you, pages: [.device])])
        #expect(!SettingsNav.pages(assistant: true, admin: true, pad: false).contains(.device))
    }

    @Test func onlyAHomeWithTheServiceNotifies() {
        #expect(SettingsNav.groups(assistant: false, admin: false, pad: true, push: true)[0].pages == [.notifications, .device])
        #expect(SettingsNav.pages(assistant: false, admin: false, pad: false, push: true) == [.notifications, .account, .about])
        #expect(!SettingsNav.pages(assistant: true, admin: true, pad: true).contains(.notifications))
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
        #expect(SettingsNav.search("live-anzeigen", pages: SettingsPageID.allCases, text: text) == [SettingsHit(page: .notifications, key: "notify.live")])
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
