import Foundation
import Testing
@testable import HAPulseKit

@MainActor
@Suite(.serialized)
struct SettingsWriteTests {
    func session(_ ha: any HATransport, token: String = DemoHA.token) throws -> HomeSession {
        var o = HAClient.Options()
        o.pingInterval = .seconds(3600)
        let client = try HAClient(baseURL: URL(string: "https://demo.invalid")!, transport: ha, token: { token }, options: o)
        return HomeSession(client: client)
    }

    static let globalDoc: JSONValue = {
        let ref: JSONValue = .object(["id": "a", "name": "Admin"])
        return .object([
            "v": 1, "rev": 3, "activatedAt": "x", "updatedAt": "y", "activatedBy": ref, "updatedBy": ref,
            "settings": .object(["theme": "ocean", "mode": "dark", "accentHue": 210, "appName": "Haus", "appIcon": .null,
                                 "appIconHidden": false, "customization": .object(["uiStyle": "glas"])]),
            "userDefaults": .object(["favorites": ["light.default"], "language": "de"]),
            "shareSecrets": false,
        ])
    }()

    @Test func withoutManagementTheSnapshotIsWritten() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        let s = try session(ha)
        s.deviceSecrets = .init(sentinelOrigin: "https://nvr.example", sentinelToken: "secret")
        await ha.setUserData(HomeSession.snapshotKey, .object([
            "theme": "ocean", "mode": "dark", "language": "auto", "appIconHidden": false,
            "customization": .object(["favorites": ["light.a"], "roomOrder": ["kitchen"], "futureField": 7]),
        ]))
        await s.start()
        try await eventuallyMain("ready") { s.canSaveSettings && s.settings.favorites == ["light.a"] }
        #expect(s.canChangeAccent)
        s.toggleFavorite("scene.movie")
        #expect(s.settings.favorites == ["light.a", "scene.movie"]) // at once, before Home Assistant answers
        s.updateUser(.init(language: "sv", accentHue: .some(120)))
        s.toggleFavorite("light.a")
        await s.flushSettings()
        let stored = await ha.userValue(HomeSession.snapshotKey)
        #expect(stored?["customization"]?["favorites"] == ["scene.movie"])
        #expect(stored?["customization"]?["roomOrder"] == ["kitchen"])
        #expect(stored?["customization"]?["futureField"] == 7) // what the app does not know stays
        #expect(stored?["language"] == "sv")
        #expect(stored?["accentHue"] == 120)
        #expect(stored?["theme"] == "ocean")
        // the echo of the own write changes nothing
        try await eventuallyMain("settled") { s.settings.favorites == ["scene.movie"] && s.settings.language == "sv" }
        s.updateUser(.init(accentHue: .some(nil)))
        await s.flushSettings()
        #expect(await ha.userValue(HomeSession.snapshotKey)?["accentHue"] == nil)
        await s.stop()
    }

    /// The demo with an admin's settings for everybody (`-hp-managed`): everybody keeps favourites of their own.
    @Test func theManagedDemoKeepsOwnFavourites() async throws {
        let ha = DemoHA(home: try DemoHome.load(), managed: true)
        let s = try session(ha)
        await s.start()
        try await eventuallyMain("managed") { s.managed && s.canSaveSettings }
        s.toggleFavorite("light.a")
        await s.flushSettings()
        #expect(s.settings.favorites == ["light.a"])
        #expect(await ha.userValue("hapulse:user-settings")?["favorites"] == ["light.a"])
        s.toggleFavorite("light.a")
        await s.flushSettings()
        #expect(s.settings.favorites == [])
        await s.stop()
    }

    @Test func aUserWithoutSnapshotGetsOneWithoutTokens() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        let s = try session(ha)
        s.deviceSecrets = .init(sentinelOrigin: "https://nvr.example", sentinelToken: "secret")
        await s.start()
        try await eventuallyMain("ready") { s.canSaveSettings }
        s.toggleFavorite("light.x")
        await s.flushSettings()
        let stored = await ha.userValue(HomeSession.snapshotKey)
        #expect(stored?["customization"]?["favorites"] == ["light.x"])
        #expect(stored?["customization"]?["scryptedToken"] == nil)
        #expect(stored?["customization"]?["maToken"] == nil)
        try await eventuallyMain("kept") { s.settings.favorites == ["light.x"] && s.settings.sentinelToken == "secret" }
        await s.stop()
    }

    @Test func withManagementOnlyTheOwnDocumentIsWritten() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        let s = try session(ha)
        await ha.setSystemData(HomeSession.globalKey, Self.globalDoc)
        await ha.setUserData(HomeSession.userKey, .object(["v": 1, "language": "de", "favorites": ["light.own"],
                                                           "detailHistoryRange": "7d", "futureField": "keep"]))
        await s.start()
        try await eventuallyMain("managed") { s.canSaveSettings && s.managed && s.settings.favorites == ["light.own"] }
        #expect(!s.canChangeAccent)
        s.toggleFavorite("scene.movie")
        s.updateUser(.init(language: "en", accentHue: .some(10))) // the accent is the admin's: ignored
        await s.flushSettings()
        let own = await ha.userValue(HomeSession.userKey)
        #expect(own?["favorites"] == ["light.own", "scene.movie"])
        #expect(own?["language"] == "en")
        #expect(own?["detailHistoryRange"] == "7d")
        #expect(own?["futureField"] == "keep")
        #expect(own?["accentHue"] == nil)
        #expect(await ha.userValue(HomeSession.snapshotKey) == nil) // the old snapshot is not touched
        #expect(s.settings.accentHue == 210)
        await s.stop()
    }

    @Test func firstOwnDocumentStartsFromTheAdminsDefaults() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        let s = try session(ha)
        await ha.setSystemData(HomeSession.globalKey, Self.globalDoc)
        await ha.setUserData(HomeSession.snapshotKey, .object([
            "theme": "ocean", "mode": "dark", "language": "fr", "userName": "Jo",
            "customization": .object(["favorites": ["light.old"], "detailHistoryRange": "30d"]),
        ]))
        await s.start()
        try await eventuallyMain("managed") { s.canSaveSettings && s.managed }
        #expect(s.settings.favorites == ["light.default"])
        s.toggleFavorite("light.new")
        await s.flushSettings()
        let own = await ha.userValue(HomeSession.userKey)
        #expect(own?["v"] == 1)
        #expect(own?["favorites"] == ["light.default", "light.new"])
        #expect(own?["language"] == "de")
        #expect(own?["userName"] == "Jo")
        #expect(own?["detailHistoryRange"] == "30d")
        #expect(SettingsRules.isValidUserPayload(own))
        await s.stop()
    }

    /// The echo of an earlier write must not bring back the older list while later writes are on their way.
    @Test func quickChangesAreAllKept() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        let s = try session(ha)
        await s.start()
        try await eventuallyMain("ready") { s.canSaveSettings }
        #expect(!s.hasStoredSettings)
        for id in ["light.x", "light.y"] { s.toggleFavorite(id) }
        for _ in 0..<20 { // let echoes of the first writes come in between
            await Task.yield()
            #expect(s.settings.favorites.starts(with: ["light.x", "light.y"]))
        }
        s.toggleFavorite("light.z")
        await s.flushSettings()
        #expect(await ha.userValue(HomeSession.snapshotKey)?["customization"]?["favorites"] == ["light.x", "light.y", "light.z"])
        try await eventuallyMain("settled") { s.settings.favorites == ["light.x", "light.y", "light.z"] && s.hasStoredSettings }
        // a change from elsewhere (the web) arrives once the own writes are through
        await ha.setUserData(HomeSession.snapshotKey, .object(["theme": "ocean", "mode": "dark", "language": "en",
                                                              "customization": .object(["favorites": ["light.web"]])]))
        try await eventuallyMain("remote") { s.settings.favorites == ["light.web"] }
        await s.stop()
    }

    @Test func nothingIsWrittenBeforeTheDocumentsAreRead() async throws {
        let ha = FakeHA() // refuses the settings subscriptions
        var o = HAClient.Options()
        o.pingInterval = .seconds(3600)
        let s = HomeSession(client: try HAClient(baseURL: URL(string: "https://ha.example")!, transport: ha, token: { "good" }, options: o))
        await s.start()
        try await eventuallyMain("connected") { if case .connected = s.status { true } else { false } }
        #expect(!s.canSaveSettings)
        #expect(!s.updateUser(.init(favorites: ["light.x"])))
        #expect(s.settings.favorites.isEmpty)
        #expect(await ha.received.allSatisfy { $0["type"]?.string != "frontend/set_user_data" })
        await s.stop()
    }
}

@Suite struct GlassAndAvatarTests {
    @Test func strengthInEffect() {
        #expect(GlasStrength.effective(.tinted, reduceTransparency: false, systemReduce: false, contrastMore: false) == .tinted)
        #expect(GlasStrength.effective(.clear, reduceTransparency: true, systemReduce: false, contrastMore: false) == .opaque)
        #expect(GlasStrength.effective(.clear, reduceTransparency: false, systemReduce: true, contrastMore: false) == .opaque)
        #expect(GlasStrength.effective(.tinted, reduceTransparency: false, systemReduce: false, contrastMore: true) == .opaque)
        // an unknown stored value counts as clear
        var s = SettingsState()
        var c = s.customization
        c["glassStrength"] = "frosted"
        s.raw["customization"] = .object(c)
        #expect(s.glassStrength == .clear)
    }

    @Test func glassGoesIntoTheSnapshotOnly() {
        var snap: JSONObject = ["language": "de", "customization": ["favorites": ["light.a"], "glassStrength": "clear"]]
        SettingsWrite.apply(.init(glassStrength: .tinted, reduceTransparency: true), toSnapshot: &snap)
        #expect(snap["customization"]?.object?["glassStrength"] == "tinted")
        #expect(snap["customization"]?.object?["reduceTransparency"] == true)
        #expect(snap["customization"]?.object?["favorites"] == ["light.a"])
        var user: JSONObject = ["v": 1, "language": "de"]
        SettingsWrite.apply(.init(glassStrength: .tinted), toUser: &user)
        #expect(user == ["v": 1, "language": "de"])
    }

    @Test func avatarOfTheUser() {
        func person(_ id: String, _ attrs: [String: JSONValue]) -> HAEntity {
            HAEntity(entityId: id, state: "home", attributes: attrs, context: [:], lastChangedMs: 0, lastUpdatedMs: 0)
        }
        let user = HAUser(id: "u1", name: "Jannick", isAdmin: true, isOwner: true)
        let base = URL(string: "https://ha.example:8123/")
        let entities = [
            "person.other": person("person.other", ["user_id": "u2", "entity_picture": "/api/image/serve/x/512x512"]),
            "person.jannick": person("person.jannick", ["user_id": "u1", "friendly_name": "J", "entity_picture": "/api/image/serve/abc/512x512?token=t"]),
        ]
        let a = UserAvatar.make(user: user, entities: entities, base: base)
        #expect(a.name == "Jannick" && a.initial == "J")
        #expect(a.picture?.absoluteString == "https://ha.example:8123/api/image/serve/abc/512x512?token=t")
        // absolute pictures pass through; no address (demo) = no relative picture
        #expect(UserAvatar.pictureURL("https://cdn.example/p.png", base: nil)?.absoluteString == "https://cdn.example/p.png")
        #expect(UserAvatar.make(user: user, entities: entities, base: nil).picture == nil)
        // a user without a name takes the person's
        let nameless = UserAvatar.make(user: HAUser(id: "u1", name: "", isAdmin: false, isOwner: false), entities: entities, base: base)
        #expect(nameless.name == "J")
        #expect(UserAvatar.make(user: HAUser(id: "u9", name: "", isAdmin: false, isOwner: false), entities: [:], base: base).initial == "?")
    }
}
