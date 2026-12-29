import Foundation
import Testing
@testable import HAPulseKit

/// Editing the energy page: the rules (web `Energy.tsx` edit mode, `useGlasSectionEdit`) and
/// how the session saves them.
@MainActor
@Suite(.serialized)
struct EnergyLayoutTests {
    // MARK: rules

    @Test func movingKeepsTheCardsTheAppDoesNotShow() {
        let shown = ["hero", "battery", "usage", "solar"]
        // the web's ‹ › on the same list
        #expect(EnergyLayout.moved("usage", by: -1, shown: shown, stored: nil) == ["hero", "usage", "battery", "solar"])
        #expect(EnergyLayout.moved("hero", by: 1, shown: shown, stored: nil) == ["battery", "hero", "usage", "solar"])
        // the ends do nothing, an unknown card neither
        #expect(EnergyLayout.moved("hero", by: -1, shown: shown, stored: nil) == nil)
        #expect(EnergyLayout.moved("solar", by: 1, shown: shown, stored: nil) == nil)
        #expect(EnergyLayout.moved("gas", by: 1, shown: shown, stored: nil) == nil)
        // "now" is stored (the web shows it), the app does not: it keeps its place
        let stored = ["hero", "now", "battery", "usage", "solar"]
        #expect(EnergyLayout.moved("battery", by: -1, shown: shown, stored: stored) == ["battery", "hero", "now", "usage", "solar"])
        #expect(EnergyLayout.moved("usage", by: -1, shown: shown, stored: stored) == ["hero", "now", "usage", "battery", "solar"])
        // an id the app does not know keeps its place: the web is updated first, so it can be a card newer than this app
        // (the web itself drops ids it does not know); a known card not set up now ("gas") stays too, the web ignores it
        #expect(EnergyLayout.moved("solar", by: -1, shown: shown, stored: ["foo", "hero", "battery", "usage", "solar"])
                == ["foo", "hero", "battery", "solar", "usage"])
        #expect(EnergyLayout.moved("solar", by: -1, shown: shown, stored: ["gas", "hero", "battery", "usage", "solar"])
                == ["gas", "hero", "battery", "solar", "usage"])
    }

    @Test func draggingIsTheWebsMovesInARow() {
        let shown = ["hero", "battery", "usage", "solar", "devices"]
        let stored = ["hero", "now", "battery", "usage", "solar", "devices"]
        // before a later card, before an earlier one, to the end
        let late = EnergyLayout.dragged("battery", before: "devices", shown: shown, stored: stored)
        var arrows = EnergyLayout.moved("battery", by: 1, shown: shown, stored: stored)
        arrows = EnergyLayout.moved("battery", by: 1, shown: ["hero", "usage", "battery", "solar", "devices"], stored: arrows)
        #expect(late == arrows)
        #expect(late == ["hero", "now", "usage", "solar", "battery", "devices"])
        #expect(EnergyLayout.dragged("solar", before: "hero", shown: shown, stored: stored)
                == ["solar", "hero", "now", "battery", "usage", "devices"])
        #expect(EnergyLayout.dragged("hero", before: nil, shown: shown, stored: nil)
                == ["battery", "usage", "solar", "devices", "hero"])
        // where it already is, unknown cards: nothing
        #expect(EnergyLayout.dragged("usage", before: "solar", shown: shown, stored: stored) == nil)
        #expect(EnergyLayout.dragged("devices", before: nil, shown: shown, stored: stored) == nil)
        #expect(EnergyLayout.dragged("gas", before: "hero", shown: shown, stored: stored) == nil)
        #expect(EnergyLayout.dragged("usage", before: "gas", shown: shown, stored: stored) == nil)
    }

    @Test func editModeShowsHiddenCards() throws {
        let d = try #require(Self.dashboard())
        let order = ["usage", "hero"]
        let normal = EnergyPage.sections(d, now: false, battery: true, order: order, hidden: ["usage"], mobileHidden: [], compact: false)
        let edit = EnergyLayout.editSections(d, now: false, battery: true, order: order)
        #expect(!normal.contains("usage"))
        #expect(edit.first == "usage")
        #expect(Set(edit).isSuperset(of: normal))
    }

    @Test func hidingSwitchesOneCard() {
        let c: JSONObject = ["hiddenEnergySections": ["gas", "water"]]
        #expect(EnergyLayout.toggled("hiddenEnergySections", "water", in: c) == ["hiddenEnergySections": ["gas"]])
        #expect(EnergyLayout.toggled("hiddenEnergySections", "solar", in: c) == ["hiddenEnergySections": ["gas", "water", "solar"]])
        #expect(EnergyLayout.toggled("mobileHiddenEnergySections", "hero", in: c) == ["mobileHiddenEnergySections": ["hero"]])
    }

    @Test func theAdminDocumentKeepsWhatThePatchDoesNotName() throws {
        var doc = try #require(SettingsWriteTests.globalDoc.object)
        var settings = try #require(doc["settings"]?.object)
        settings["customization"] = .object(["uiStyle": "glas", "hapulseUrl": "https://hp.example", "energySectionOrder": ["gas"],
                                             "futureField": 1])
        doc["settings"] = .object(settings)
        doc["secrets"] = .object(["scryptedToken": "old"])
        doc["futureTop"] = "keep"
        let date = Date(timeIntervalSince1970: 1_766_390_400.123)
        let next = try #require(SettingsWrite.globalDoc(.object(doc), patch: ["energySectionOrder": ["hero", "usage"]],
                                                        by: .object(["id": "u", "name": "Ann"]), at: date))
        #expect(next["rev"] == 4)
        #expect(next["updatedAt"] == "2025-12-22T08:00:00.123Z")
        #expect(next["updatedBy"] == .object(["id": "u", "name": "Ann"]))
        #expect(next["activatedBy"] == doc["activatedBy"])
        #expect(next["futureTop"] == "keep")
        #expect(next["secrets"] == nil) // not shared: never written along
        let c = try #require(next["settings"]?["customization"]?.object)
        #expect(c["energySectionOrder"] == ["hero", "usage"])
        #expect(c["uiStyle"] == "glas" && c["hapulseUrl"] == "https://hp.example" && c["futureField"] == 1)
        #expect(next["settings"]?["theme"] == "ocean")
        // shared tokens stay as they are
        doc["shareSecrets"] = true
        #expect(SettingsWrite.globalDoc(.object(doc), patch: [:], by: .object(["id": "u", "name": "Ann"]), at: date)?["secrets"] == ["scryptedToken": "old"])
        // a document no app could read is never written
        #expect(SettingsWrite.globalDoc(.object(doc), patch: [:], by: .null, at: date) == nil)
        // nothing readable: nothing to write
        #expect(SettingsWrite.globalDoc(.null, patch: [:], by: .null, at: date) == nil)
        #expect(SettingsWrite.globalDoc(.object(["v": 2]), patch: [:], by: .null, at: date) == nil)
    }

    // MARK: saving

    private func session(_ ha: DemoHA) throws -> HomeSession {
        try SettingsWriteTests().session(ha)
    }

    @Test func withManagementTheAdminDocumentIsWritten() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setSystemData(HomeSession.globalKey, SettingsWriteTests.globalDoc)
        let s = try session(ha)
        s.deviceSecrets = .init(sentinelOrigin: "https://nvr.example", sentinelToken: "device-secret")
        await s.start()
        try await eventuallyMain("managed") { s.canSaveSettings && s.managed && s.isAdmin }
        #expect(s.canEditLayout)
        #expect(s.updateLayout(["hiddenEnergySections": ["gas"]]))
        #expect(s.settings.strings("hiddenEnergySections") == ["gas"]) // at once
        await s.flushSettings()
        // another admin changes something else afterwards: the next write keeps it
        var other = try #require(await ha.systemValue(HomeSession.globalKey)?.object)
        var settings = try #require(other["settings"]?.object)
        var c = try #require(settings["customization"]?.object)
        c["roomOrder"] = ["kitchen"]
        settings["customization"] = .object(c)
        other["settings"] = .object(settings)
        other["rev"] = 7
        await ha.setSystemData(HomeSession.globalKey, .object(other))
        try await eventuallyMain("other admin") { s.settings.strings("roomOrder") == ["kitchen"] }
        s.updateLayout(["energySectionOrder": ["usage", "hero"]])
        await s.flushSettings()
        let stored = try #require(await ha.systemValue(HomeSession.globalKey))
        #expect(stored["rev"] == 8)
        #expect(stored["updatedBy"] == .object(["id": "user_alice", "name": "Alice"]))
        let sc = try #require(stored["settings"]?["customization"]?.object)
        #expect(sc["hiddenEnergySections"] == ["gas"])
        #expect(sc["energySectionOrder"] == ["usage", "hero"])
        #expect(sc["roomOrder"] == ["kitchen"])
        #expect(sc["uiStyle"] == "glas")
        // the device's tokens never go into the admin's document
        #expect(sc["scryptedToken"] == nil && sc["scryptedUrl"] == nil && stored["secrets"] == nil)
        #expect(await ha.userValue(HomeSession.snapshotKey) == nil)
        try await eventuallyMain("settled") { s.settings.strings("energySectionOrder") == ["usage", "hero"] && s.settings.sentinelToken == "device-secret" }
        // only layout fields, each of its type
        #expect(!s.updateLayout(["energySectionOrder": .null]))
        #expect(!s.updateLayout(["hiddenEnergySections": [1]]))
        // nobody sets a size any more
        #expect(!s.updateLayout(["energySectionSpans": ["hero": 2]]))
        #expect(!s.updateLayout(["scryptedToken": "x"]))
        #expect(!s.updateLayout(["energySectionOrder": ["hero"], "theme": "x"]))
        #expect(!s.updateLayout([:]))
        await s.stop()
    }

    @Test func anotherAdminsNewerDocumentWins() async throws {
        for echoFirst in [true, false] {
            let ha = DemoHA(home: try DemoHome.load())
            await ha.setSystemData(HomeSession.globalKey, SettingsWriteTests.globalDoc)
            await ha.setSystemEchoFirst(echoFirst)
            let s = try session(ha)
            await s.start()
            try await eventuallyMain("managed") { s.canEditLayout && s.managed }
            // between our write and its result another admin writes a newer document
            var other = try #require(SettingsWriteTests.globalDoc.object)
            other["rev"] = 99
            other["settings"] = .object(SettingsRules.mergeGlobal(other["settings"]?.object ?? [:],
                                                                  ["customization": ["roomOrder": ["kitchen"], "energySectionOrder": ["gas"]]]))
            await ha.injectAfterSystemWrite(.object(other))
            s.updateLayout(["energySectionOrder": ["usage", "hero"]])
            await s.flushSettings()
            try await eventuallyMain("other admin's document") {
                s.settings.strings("roomOrder") == ["kitchen"] && s.settings.strings("energySectionOrder") == ["gas"]
            }
            await s.stop()
        }
    }

    @Test func aRefusedWriteKeepsTheNextOne() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setSystemData(HomeSession.globalKey, SettingsWriteTests.globalDoc)
        let s = try session(ha)
        await s.start()
        try await eventuallyMain("managed") { s.canEditLayout && s.managed }
        await ha.refuseNextSystemWrites(1)
        s.updateLayout(EnergyLayout.toggled("hiddenEnergySections", "gas", in: s.settings.customization))
        s.updateLayout(["energySectionOrder": ["usage", "hero"]])
        await s.flushSettings()
        try await eventuallyMain("settled") {
            s.settings.strings("hiddenEnergySections").isEmpty && s.settings.strings("energySectionOrder") == ["usage", "hero"]
        }
        #expect(await ha.systemValue(HomeSession.globalKey)?["rev"] == 4)
        await s.stop()
    }

    @Test func aFailedWriteShowsWhatHomeAssistantHas() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setSystemData(HomeSession.globalKey, SettingsWriteTests.globalDoc)
        let s = try session(ha)
        await s.start()
        try await eventuallyMain("managed") { s.canEditLayout && s.managed }
        // Home Assistant refuses (the user lost admin rights meanwhile)
        await ha.setAdmin(false)
        s.updateLayout(["hiddenEnergySections": ["water"]])
        #expect(s.settings.strings("hiddenEnergySections") == ["water"])
        await s.flushSettings()
        try await eventuallyMain("reverted") { s.settings.strings("hiddenEnergySections").isEmpty }
        let stored = await ha.systemValue(HomeSession.globalKey)
        #expect(stored?["rev"] == 3)
        await s.stop()
    }

    @Test func withoutManagementTheSnapshotIsWritten() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setUserData(HomeSession.snapshotKey, .object([
            "theme": "ocean", "mode": "dark", "language": "auto", "appIconHidden": false,
            "customization": .object(["favorites": ["light.a"], "futureField": 7]),
        ]))
        let s = try session(ha)
        s.deviceSecrets = .init(sentinelOrigin: "https://nvr.example", sentinelToken: "device-secret")
        await s.start()
        try await eventuallyMain("ready") { s.canEditLayout && !s.managed }
        s.updateLayout(["energySectionOrder": ["solar", "hero"]])
        s.updateLayout(EnergyLayout.toggled("mobileHiddenEnergySections", "gas", in: s.settings.customization))
        await s.flushSettings()
        let c = try #require(await ha.userValue(HomeSession.snapshotKey)?["customization"]?.object)
        #expect(c["energySectionOrder"] == ["solar", "hero"])
        #expect(c["mobileHiddenEnergySections"] == ["gas"])
        #expect(c["favorites"] == ["light.a"] && c["futureField"] == 7)
        #expect(c["scryptedToken"] == nil)
        #expect(await ha.systemValue(HomeSession.globalKey) == nil)
        await s.stop()
    }

    @Test func onlyAnAdminMayEdit() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setAdmin(false)
        let s = try session(ha)
        await s.start()
        try await eventuallyMain("ready") { s.canSaveSettings && s.user != nil }
        #expect(!s.canEditLayout)
        #expect(!s.updateLayout(["hiddenEnergySections": ["gas"]]))
        await s.flushSettings()
        #expect(await ha.userValue(HomeSession.snapshotKey) == nil)
        await s.stop()

        let ha2 = DemoHA(home: try DemoHome.load())
        await ha2.setUserData(HomeSession.snapshotKey, .object(["theme": "ocean", "mode": "dark", "language": "auto",
                                                                "customization": .object(["editingEnabled": false])]))
        let s2 = try session(ha2)
        await s2.start()
        // the former switch "Bearbeiten", once off, counts no more (as on the web since F99)
        try await eventuallyMain("ready") { s2.canSaveSettings && s2.isAdmin }
        #expect(s2.canEditLayout)
        #expect(s2.updateLayout(["hiddenEnergySections": ["gas"]]))
        await s2.flushSettings()
        await s2.stop()
    }

    static func dashboard() -> EnergyDashboard? {
        var d = EnergyDashboard(EnergySetup(.object([:])), EnergyStatistics())
        d.hasGrid = true; d.hasSolar = true; d.hasWater = true
        d.devices = [.init(id: "sensor.a", name: "A", consumed: 1)]
        return d
    }
}
