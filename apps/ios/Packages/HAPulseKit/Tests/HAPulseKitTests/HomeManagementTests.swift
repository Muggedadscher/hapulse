import Foundation
import Testing
@testable import HAPulseKit

/// Rooms, names, look, settings for everybody and the backup, against the demo's Home Assistant.
@MainActor
@Suite(.serialized)
struct HomeManagementTests {
    private func session(_ ha: DemoHA) throws -> HomeSession {
        var o = HAClient.Options()
        o.pingInterval = .seconds(3600)
        return HomeSession(client: try HAClient(baseURL: URL(string: "https://demo.invalid")!, transport: ha, token: { DemoHA.token }, options: o))
    }

    private func ready(_ ha: DemoHA) async throws -> HomeSession {
        let s = try session(ha)
        await s.start()
        try await eventuallyMain("ready") { s.canSaveSettings && !s.rooms.isEmpty && s.user != nil }
        return s
    }

    /// Every colour with every symbol has its icon in the app, and nothing else is there.
    @Test func homeIcons() throws {
        let catalogue = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../../App/Resources/Assets.xcassets")
        var wanted = Set<String>()
        for color in HomeManagement.accents {
            #expect(HomeManagement.nearestAccent(to: color.hue) == color.id)
            for symbol in HomeManagement.symbols {
                guard let name = AppBrand.homeIcon(hue: color.hue, symbol: symbol, hidden: false) else {
                    #expect(color.hue == nil && symbol == "home")
                    continue
                }
                wanted.insert(name)
                #expect(FileManager.default.fileExists(atPath: catalogue.appending(path: "\(name).appiconset/\(name).png").path), "\(name)")
            }
        }
        let there = try FileManager.default.contentsOfDirectory(atPath: catalogue.path).filter { $0.hasPrefix("Icon-") }
        // the house's own set from before it was the standard icon: phones that have it keep it
        wanted.insert("Icon-orange-home")
        #expect(AppBrand.homeScreenShows(nil, current: "Icon-orange-home") && AppBrand.homeScreenShows(nil, current: nil))
        #expect(!AppBrand.homeScreenShows(nil, current: "Icon-orange-pulse") && !AppBrand.homeScreenShows("Icon-blue-home", current: nil))
        #expect(wanted.count == 64 && Set(there.map { String($0.dropLast(".appiconset".count)) }) == wanted)
        // no symbol, an unknown one, and a colour from the web's former slider
        #expect(AppBrand.homeIcon(hue: nil, symbol: "home", hidden: true) == nil && AppBrand.homeIcon(hue: nil, symbol: nil, hidden: false) == nil)
        #expect(AppBrand.homeIcon(hue: 211, symbol: "nope", hidden: false) == "Icon-blue-home")
        #expect(AppBrand.homeIcon(hue: nil, symbol: "pulse", hidden: false) == "Icon-orange-pulse")
        #expect(HomeManagement.nearestAccent(to: 40) == "orange" && HomeManagement.nearestAccent(to: 359) == "red" && HomeManagement.nearestAccent(to: 200) == "blue")
    }

    private func managedHome(_ customization: JSONObject = [:]) async throws -> DemoHA {
        let ha = DemoHA(home: try DemoHome.load())
        var doc = SettingsWriteTests.globalDoc.object!
        var settings = doc["settings"]!.object!
        settings["customization"] = .object(customization)
        doc["settings"] = .object(settings)
        await ha.setSystemData(HomeSession.globalKey, .object(doc))
        return ha
    }

    private func hiddenRooms(_ s: HomeSession) -> [String] { s.settings.customization["hiddenRooms"]?.array?.compactMap(\.string) ?? [] }
    private func global(_ ha: DemoHA) async -> JSONValue? { await ha.systemValue(HomeSession.globalKey) }
    private func shared(_ ha: DemoHA) async -> JSONValue? { await global(ha)?["settings"] }
    private func own(_ ha: DemoHA) async -> JSONValue? { await ha.userValue(HomeSession.snapshotKey) }

    // MARK: rules

    @Test func sortingKeepsTheHiddenPlaces() {
        #expect(HomeManagement.order(["a", "h", "b", "c"], shown: ["c", "a", "b"]) == ["c", "h", "a", "b"])
        #expect(HomeManagement.order(["a", "b"], shown: ["b", "x", "b"]) == ["a", "b"]) // unknown and doubled ids move nothing
        #expect(HomeManagement.order(["a", "b", "c"], shown: []) == ["a", "b", "c"])
    }

    @Test func namesAreTrimmedAndEmptyOnesGo() {
        let before: JSONObject = ["light.a": .object(["name": "Alt", "icon": "mdi:x"]), "light.b": .object(["name": "B"])]
        #expect(HomeManagement.renaming("light.a", "  Neu ", in: before)["light.a"] == .object(["name": "Neu", "icon": "mdi:x"]))
        #expect(HomeManagement.renaming("light.a", " ", in: before)["light.a"] == .object(["icon": "mdi:x"]))
        #expect(HomeManagement.renaming("light.b", "", in: before)["light.b"] == nil)
        #expect(HomeManagement.renaming("light.c", "", in: before) == before)
        #expect(HomeManagement.homeName("  Haus Muster ") == "Haus Muster")
        #expect(HomeManagement.homeName("   ") == nil)
        #expect(HomeManagement.homeName(String(repeating: "x", count: 39) + "🏠🏠")?.utf16.count == 39) // never half an emoji
    }

    // MARK: writing

    @Test func roomsAndNamesWithoutManagement() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setUserData(HomeSession.snapshotKey, .object(["theme": "ocean", "customization": .object(["futureField": 7, "hiddenRooms": ["garage"]])]))
        let s = try await ready(ha)
        try await eventuallyMain("stored") { hiddenRooms(s) == ["garage"] }
        let shown = s.rooms.map(\.id).filter { $0 != "garage" }
        #expect(s.setRoomOrder(shown: Array(shown.reversed())))
        #expect(s.setRoomHidden("office", true))
        #expect(s.rename("light.living_room", " Sofa "))
        #expect(s.setAppName(" Zuhause "))
        #expect(s.setAppSymbol("star"))
        #expect(s.setAccent(211))
        await s.flushSettings()
        let doc = await own(ha), c = doc?["customization"]
        let order = c?["roomOrder"]?.array?.compactMap(\.string) ?? []
        #expect(order.filter { $0 != "garage" } == shown.reversed())
        #expect(order.firstIndex(of: "garage") == s.rooms.firstIndex { $0.id == "garage" }) // where it was
        #expect(c?["hiddenRooms"] == ["garage", "office"])
        #expect(c?["entityOverrides"]?["light.living_room"]?["name"] == "Sofa")
        #expect(c?["futureField"] == 7)
        #expect(doc?["appName"] == "Zuhause" && doc?["appIcon"] == "star" && doc?["appIconHidden"] == false && doc?["accentHue"] == 211)
        #expect(doc?["theme"] == "ocean")
        #expect(await global(ha) == nil)
        // and back
        #expect(s.setAppName("") && s.setAppSymbol(nil) && s.setAccent(nil) && s.rename("light.living_room", ""))
        await s.flushSettings()
        let after = await own(ha)
        #expect(after?["appName"] == nil && after?["accentHue"] == nil && after?["appIconHidden"] == true)
        #expect(after?["appIcon"] == "star") // hidden keeps the one chosen before
        // a choice is always written: the pulse line is not the same as no choice
        #expect(s.setAppSymbol("pulse"))
        await s.flushSettings()
        #expect(await own(ha)?["appIcon"] == "pulse" && s.settings.appIcon == "pulse")
        #expect(after?["customization"]?["entityOverrides"] == .object([:]))
        await s.stop()
    }

    @Test func aManagedWriteKeepsWhatAnotherAdminChanged() async throws {
        let ha = try await managedHome(["hiddenRooms": ["garage"], "entityOverrides": .object(["light.a": .object(["name": "A"])])])
        let s = try await ready(ha)
        try await eventuallyMain("managed") { s.managed && hiddenRooms(s) == ["garage"] }
        // another admin's change this app has not seen: written past the subscription's echo
        var other = await global(ha)!.object!
        other["rev"] = 9
        other["settings"] = .object(["theme": "ocean", "mode": "dark", "accentHue": 3, "customization": .object([
            "hiddenRooms": ["garage", "kitchen"], "entityOverrides": .object(["light.b": .object(["name": "B"])]), "new": 1])])
        await ha.setSystemValueSilently(HomeSession.globalKey, .object(other))
        #expect(s.rename("light.c", "C"))
        #expect(s.setRoomHidden("office", true))
        #expect(s.setAccent(135))
        await s.flushSettings()
        let doc = await global(ha), c = doc?["settings"]?["customization"]
        #expect(doc?["rev"] == 12 && doc?["updatedBy"]?["name"] == "Alice" && doc?["activatedBy"]?["name"] == "Admin")
        #expect(c?["entityOverrides"]?.object?.keys.sorted() == ["light.b", "light.c"])
        #expect(c?["hiddenRooms"] == ["garage", "kitchen", "office"])
        #expect(c?["new"] == 1)
        #expect(doc?["settings"]?["accentHue"] == 135)
        #expect(doc?["userDefaults"] == SettingsWriteTests.globalDoc["userDefaults"])
        #expect(await own(ha) == nil)
        await s.stop()
    }

    @Test func aRefusedWriteIsTakenBack() async throws {
        let ha = try await managedHome()
        let s = try await ready(ha)
        try await eventuallyMain("managed") { s.managed }
        await ha.refuseNextSystemWrites(1)
        #expect(s.setRoomHidden("office", true))
        #expect(hiddenRooms(s) == ["office"]) // at once
        await s.flushSettings()
        #expect(hiddenRooms(s).isEmpty)
        #expect(await global(ha)?["rev"] == 3)
        await s.stop()
    }

    @Test func otherUsersChangeNothing() async throws {
        let ha = try await managedHome()
        await ha.setAdmin(false)
        let s = try await ready(ha)
        try await eventuallyMain("managed") { s.managed }
        let before = await global(ha)
        #expect(!s.setRoomOrder(shown: ["kitchen"]) && !s.setRoomHidden("office", true) && !s.rename("light.a", "X"))
        #expect(!s.setAppName("X") && !s.setAppSymbol("star") && !s.setAccent(3))
        #expect(await s.activateManagement() == .failed)
        #expect(await !s.shareUserDefaults())
        #expect(await s.load(SettingsBackup.change(["accentHue": 3, "customization": .object([:])], current: s.settings)) == nil)
        await s.flushSettings()
        #expect(await global(ha) == before)
        await s.stop()
    }

    @Test func refusesWhatIsNoSymbolOrColour() async throws {
        let s = try await ready(DemoHA(home: try DemoHome.load()))
        #expect(!s.setAppSymbol("mdi:evil") && !s.setAccent(400) && !s.setAccent(.nan))
        #expect(HomeManagement.accent(of: nil) == "orange" && HomeManagement.accent(of: 211) == "blue" && HomeManagement.accent(of: 17) == nil)
        await s.stop()
    }

    // MARK: settings for everybody

    @Test func activatingTakesThisAdminsSettingsWithoutTokens() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setUserData(HomeSession.snapshotKey, .object([
            "theme": "ocean", "mode": "dark", "language": "de", "accentHue": 211,
            "customization": .object(["favorites": ["light.a"], "roomOrder": ["kitchen"], "scryptedUrl": "https://nvr.example"])]))
        let s = try session(ha)
        s.deviceSecrets = .init(sentinelOrigin: "https://nvr.example", sentinelToken: "secret-sentinel", musicOrigin: "https://ma.example", musicToken: "secret-music")
        await s.start()
        try await eventuallyMain("ready") { s.canSaveSettings && s.settings.favorites == ["light.a"] && !s.rooms.isEmpty }
        #expect(s.management == nil)
        #expect(s.setRoomHidden("office", true)) // just before: belongs to it
        #expect(await s.activateManagement() == .activated)
        let doc = await global(ha)
        #expect(doc?["v"] == 1 && doc?["rev"] == 1 && doc?["shareSecrets"] == false && doc?["activatedBy"]?["name"] == "Alice")
        #expect(doc?["settings"]?["accentHue"] == 211)
        #expect(doc?["settings"]?["customization"]?["hiddenRooms"] == ["office"])
        #expect(doc?["settings"]?["customization"]?["favorites"] == nil) // each user's own
        #expect(doc?["userDefaults"]?["favorites"] == ["light.a"])
        let text = String(decoding: try JSONEncoder().encode(doc!), as: UTF8.self)
        #expect(!text.contains("secret"))
        try await eventuallyMain("managed") { s.managed && s.management?.by == "Alice" && s.management?.since != nil }
        #expect(s.settings.favorites == ["light.a"])
        #expect(await s.activateManagement() == .exists)
        #expect(await global(ha)?["rev"] == 1)
        await s.stop()
    }

    /// Another admin was faster, and a document nobody can read: neither is ever replaced.
    @Test func activatingReplacesNothing() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        let s = try await ready(ha)
        await ha.setSystemValueSilently(HomeSession.globalKey, SettingsWriteTests.globalDoc)
        #expect(await s.activateManagement() == .exists)
        #expect(s.managed && s.settings.appName == "Haus")
        #expect(await global(ha) == SettingsWriteTests.globalDoc)
        await s.stop()

        let odd = DemoHA(home: try DemoHome.load())
        let t = try await ready(odd)
        await odd.setSystemValueSilently(HomeSession.globalKey, .object(["v": 99]))
        #expect(await t.activateManagement() == .failed)
        #expect(await global(odd) == .object(["v": 99]))
        await t.stop()
    }

    @Test func aRefusedActivationLeavesEverythingAsItWas() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        let s = try await ready(ha)
        await ha.refuseNextSystemWrites(1)
        #expect(await s.activateManagement() == .failed)
        #expect(!s.managed)
        #expect(await global(ha) == nil)
        await s.stop()
    }

    @Test func newUsersStartWithTheseFavourites() async throws {
        let ha = try await managedHome()
        await ha.setUserData(HomeSession.userKey, .object(["v": 1, "favorites": ["light.mine"], "language": "sv"]))
        let s = try await ready(ha)
        try await eventuallyMain("managed") { s.managed && s.settings.favorites == ["light.mine"] }
        #expect(await s.shareUserDefaults())
        #expect(await global(ha)?["userDefaults"]?["favorites"] == ["light.mine"])
        #expect(await global(ha)?["userDefaults"]?["language"] == "sv")
        await s.stop()
    }

    // MARK: backup

    private func file(_ s: HomeSession) throws -> JSONObject { try SettingsBackup.read(try SettingsBackup.file(s.settings)) }

    @Test func theFileHoldsNoTokenAndChangesNothing() async throws {
        let ha = try await managedHome(["roomOrder": ["kitchen"], "scryptedUrl": "https://nvr.example"])
        let s = try session(ha)
        s.deviceSecrets = .init(sentinelOrigin: "https://nvr.example", sentinelToken: "secret-sentinel", musicOrigin: "https://ma.example", musicToken: "secret-music")
        await s.start()
        try await eventuallyMain("managed") { s.managed && s.canSaveSettings && s.settings.appName == "Haus" }
        let data = try SettingsBackup.file(s.settings)
        #expect(!String(decoding: data, as: UTF8.self).contains("secret"))
        let read = try SettingsBackup.read(data)
        #expect(read["customization"]?["roomOrder"] == ["kitchen"] && read["appName"] == "Haus")
        let change = SettingsBackup.change(read, current: s.settings)
        #expect(change.isEmpty, "\(change)")
        #expect(SettingsBackup.differences(change, current: s.settings).isEmpty)
        await s.stop()
    }

    @Test func refusesWhatIsNoBackup() {
        func problem(_ text: String) -> SettingsBackup.Problem? {
            do { _ = try SettingsBackup.read(Data(text.utf8)); return nil } catch { return error }
        }
        let lists = #""roomOrder":[],"hiddenRooms":[],"hiddenEntities":[],"entityOverrides":{}"#
        #expect(problem("no") == .invalidJson)
        #expect(problem("[]") == .notObject)
        #expect(problem("{}") == .notObject) // the web would reset everything with it
        #expect(problem(#"{"customization":{\#(lists)}}"#) == nil)
        #expect(problem(#"{"theme":"nope","customization":{\#(lists)}}"#) == .invalidTheme)
        #expect(problem(#"{"theme":"dusk","customization":{\#(lists)}}"#) == nil)
        #expect(problem(#"{"mode":"x","customization":{\#(lists)}}"#) == .invalidMode)
        #expect(problem(#"{"accentHue":"x","customization":{\#(lists)}}"#) == .invalidAccentHue)
        #expect(problem(#"{"customization":{}}"#) == .invalidRoomOrder)
        #expect(problem(#"{"customization":{"roomOrder":[],"hiddenRooms":{}}}"#) == .invalidHiddenRooms)
        #expect(problem(#"{"customization":{"roomOrder":[],"hiddenRooms":[],"hiddenEntities":[1]}}"#) == .invalidHiddenEntities)
        #expect(problem(#"{"customization":{"roomOrder":[],"hiddenRooms":[],"hiddenEntities":[],"entityOverrides":[]}}"#) == .invalidEntityOverrides)
        #expect(problem(String(repeating: " ", count: 5_000_001)) == .unreadable)
        for p in SettingsBackup.Problem.allCases where p != .unreadable {
            #expect(Localizer(locale: .de).t("settings.backup.error.\(p.rawValue)") != "settings.backup.error.\(p.rawValue)")
        }
    }

    private static let backup: JSONObject = [
        "accentHue": 211, "appName": "Haus", "language": "sv",
        "customization": .object([
            "roomOrder": ["kitchen", "office"], "hiddenRooms": ["garage"], "hiddenEntities": ["light.x"],
            "entityOverrides": .object(["light.a": .object(["name": "A"])]), "favorites": ["light.a", "light.b"],
            "scryptedUrl": "https://other.example", "maServerUrl": "https://other.example", "hapulseUrl": "https://other.example",
            "scryptedToken": "from-file", "maToken": "from-file",
        ]),
    ]

    @Test func loadingForEverybodyAndBack() async throws {
        let ha = try await managedHome([
            "roomOrder": ["office", "kitchen"], "hiddenEntities": ["light.y", "light.z"], "scryptedUrl": "https://nvr.example",
            "hapulseUrl": "https://hapulse.example", "nvrCameraRooms": .object(["cam": "kitchen"])])
        await ha.setUserData(HomeSession.userKey, .object(["v": 1, "favorites": ["light.mine"], "language": "de"]))
        let s = try await ready(ha)
        try await eventuallyMain("managed") { s.managed && s.settings.favorites == ["light.mine"] }
        let before = await shared(ha), mine = await ha.userValue(HomeSession.userKey)
        let change = SettingsBackup.change(Self.backup, current: s.settings)
        let lines = SettingsBackup.differences(change, current: s.settings)
        #expect(lines.map(\.kind) == [.rooms, .hidden, .names, .color, .rest, .favorites])
        #expect(lines.first { $0.kind == .hidden }?.detail == .changed) // two before, two after
        #expect(lines.first { $0.kind == .names }?.detail == .count(0, 1))
        #expect(lines.first { $0.kind == .color }?.detail == .hue(210, 211))
        #expect(lines.first { $0.kind == .favorites }?.detail == .count(1, 2))

        let loaded = try #require(await s.load(change))
        let c = await shared(ha)?["customization"]
        #expect(c?["roomOrder"] == ["kitchen", "office"] && c?["hiddenRooms"] == ["garage"] && c?["hiddenEntities"] == ["light.x"])
        #expect(c?["scryptedUrl"] == "https://nvr.example" && c?["hapulseUrl"] == "https://hapulse.example")
        #expect(c?["maServerUrl"] == nil && c?["favorites"] == nil)
        #expect(c?["nvrCameraRooms"] == .object(["cam": "kitchen"])) // the file does not know it: it stays
        #expect(String(decoding: try JSONEncoder().encode(await global(ha)!), as: UTF8.self).contains("from-file") == false)
        #expect(await ha.userValue(HomeSession.userKey)?["favorites"] == ["light.a", "light.b"])
        #expect(await ha.userValue(HomeSession.userKey)?["language"] == "sv")

        // somebody hides another room, then it is taken back: that change stays
        #expect(s.setRoomHidden("office", true))
        await s.flushSettings()
        #expect(await s.undo(loaded))
        let after = await shared(ha)
        #expect(after?["customization"]?["hiddenRooms"] == ["garage", "office"])
        #expect(after?["customization"]?["roomOrder"] == before?["customization"]?["roomOrder"])
        #expect(after?["customization"]?["hiddenEntities"] == before?["customization"]?["hiddenEntities"])
        #expect(after?["accentHue"] == before?["accentHue"])
        #expect(await ha.userValue(HomeSession.userKey)?["favorites"] == mine?["favorites"])
        #expect(await ha.userValue(HomeSession.userKey)?["language"] == mine?["language"])
        await s.stop()
    }

    @Test func loadingWithoutManagementAndBack() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setUserData(HomeSession.snapshotKey, .object([
            "theme": "ocean", "language": "de", "customization": .object(["favorites": ["light.mine"], "hiddenRooms": ["office"], "futureField": 7])]))
        let s = try await ready(ha)
        try await eventuallyMain("stored") { s.settings.favorites == ["light.mine"] }
        let loaded = try #require(await s.load(SettingsBackup.change(Self.backup, current: s.settings)))
        var doc = await own(ha)
        #expect(doc?["customization"]?["favorites"] == ["light.a", "light.b"] && doc?["customization"]?["hiddenRooms"] == ["garage"])
        #expect(doc?["customization"]?["futureField"] == 7 && doc?["accentHue"] == 211 && doc?["language"] == "sv" && doc?["theme"] == "ocean")
        #expect(await s.undo(loaded))
        doc = await own(ha)
        #expect(doc?["customization"]?["favorites"] == ["light.mine"] && doc?["customization"]?["hiddenRooms"] == ["office"])
        #expect(doc?["accentHue"] == nil && doc?["language"] == "de")
        #expect(await global(ha) == nil)
        await s.stop()
    }

    /// Favourites set after the loading stay when it is taken back, with and without management.
    @Test func undoKeepsLaterFavourites() async throws {
        for managed in [true, false] {
            let ha = managed ? try await managedHome() : DemoHA(home: try DemoHome.load())
            let key = managed ? HomeSession.userKey : HomeSession.snapshotKey
            await ha.setUserData(key, managed ? .object(["v": 1, "favorites": ["light.mine"], "language": "de"])
                : .object(["language": "de", "customization": .object(["favorites": ["light.mine"]])]))
            let s = try await ready(ha)
            try await eventuallyMain("stored") { s.managed == managed && s.settings.favorites == ["light.mine"] }
            let loaded = try #require(await s.load(SettingsBackup.change(Self.backup, current: s.settings)))
            #expect(loaded.complete)
            s.toggleFavorite("light.new")
            await s.flushSettings()
            #expect(await s.undo(loaded))
            #expect(s.settings.favorites == ["light.a", "light.b", "light.new"])
            #expect(s.settings.language == "de") // untouched since: back
            await s.stop()
        }
    }

    /// Everybody's part arrived, the user's own did not: it can be taken back.
    @Test func aHalfLoadedBackupCanBeTakenBack() async throws {
        let ha = try await managedHome(["hiddenRooms": ["office"]])
        await ha.setUserData(HomeSession.userKey, .object(["v": 1, "favorites": ["light.mine"], "language": "de"]))
        let s = try await ready(ha)
        try await eventuallyMain("managed") { s.managed && s.settings.favorites == ["light.mine"] }
        await ha.refuseNextUserWrites(1)
        let loaded = try #require(await s.load(SettingsBackup.change(Self.backup, current: s.settings)))
        #expect(!loaded.complete)
        #expect(await shared(ha)?["accentHue"] == 211)
        #expect(s.settings.favorites == ["light.mine"])
        #expect(await s.undo(loaded))
        #expect(await shared(ha)?["accentHue"] == 210)
        #expect(await shared(ha)?["customization"]?["hiddenRooms"] == ["office"])
        #expect(await ha.userValue(HomeSession.userKey)?["favorites"] == ["light.mine"])
        await s.stop()
    }

    /// While the settings for everybody are switched on nothing else is taken: it would go into the old document.
    @Test func nothingIsLostWhileActivating() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        let s = try await ready(ha)
        // the demo answers faster than a test can look
        await ha.holdSystemReads()
        let run = Task { await s.activateManagement() }
        try await eventuallyMain("under way") { !s.canSaveSettings }
        #expect(!s.setRoomHidden("office", true) && !s.canEditLayout)
        await ha.releaseSystemReads()
        #expect(await run.value == .activated)
        #expect(s.setRoomHidden("office", true))
        await s.flushSettings()
        #expect(await shared(ha)?["customization"]?["hiddenRooms"] == ["office"])
        await s.stop()
    }

    @Test func aRefusedLoadSaysSo() async throws {
        let ha = try await managedHome()
        let s = try await ready(ha)
        try await eventuallyMain("managed") { s.managed }
        await ha.refuseNextSystemWrites(1)
        #expect(await s.load(SettingsBackup.change(["accentHue": 3, "customization": .object([:])], current: s.settings)) == nil)
        #expect(s.settings.accentHue == 210)
        await s.stop()
    }
}
