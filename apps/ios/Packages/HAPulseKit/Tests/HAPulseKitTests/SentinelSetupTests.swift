import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import HAPulseKit
@testable import SentinelKit

/// Keeps what it is given; refuses when told to.
private actor PickyStore: DeviceSecretStore {
    private(set) var stored: HomeSession.DeviceSecrets?
    private var refuse = false, unreadable = false
    struct Refused: Error {}
    init(_ s: HomeSession.DeviceSecrets? = nil) { stored = s }
    func setRefuse(_ v: Bool) { refuse = v }
    func setUnreadable(_ v: Bool) { unreadable = v }
    func load() throws -> HomeSession.DeviceSecrets? { if unreadable { throw Refused() }; return stored }
    func save(_ s: HomeSession.DeviceSecrets?) throws { if refuse { throw Refused() }; stored = s }
}

@MainActor
@Suite(.serialized)
struct SentinelSetupTests {
    private let nvr = "https://192.0.2.7:10443"

    private func managed(share: Bool = false, _ customization: JSONObject = ["uiStyle": "glas"], secrets: JSONObject? = nil) -> JSONValue {
        var d = SettingsWriteTests.globalDoc.object ?? [:]
        var set = d["settings"]?.object ?? [:]
        set["customization"] = .object(customization)
        d["settings"] = .object(set)
        d["shareSecrets"] = .bool(share)
        if let secrets { d["secrets"] = .object(secrets) }
        return .object(d)
    }

    private func start(_ ha: DemoHA, _ store: PickyStore) async throws -> HomeSession {
        let s = try SettingsWriteTests().session(ha)
        s.secretStore = store
        s.deviceSecrets = await store.stored ?? .init()
        await s.start()
        try await eventuallyMain("ready") { s.canSaveSettings && s.user != nil }
        return s
    }

    // MARK: saving

    @Test func anAdminSavesTheAddressForAllAndTheTokenHere() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setSystemData(HomeSession.globalKey, managed(["uiStyle": "glas", "futureField": 7]))
        let store = PickyStore(.init(musicOrigin: "https://music.example", musicToken: "m"))
        let s = try await start(ha, store)
        #expect(s.managed && s.canSetUpSentinel && !s.sharesTokens)
        #expect(await s.saveSentinel(address: nvr, token: "tok"))
        let doc = await ha.systemValue(HomeSession.globalKey)
        #expect(doc?["settings"]?["customization"]?["scryptedUrl"]?.string == nvr)
        #expect(doc?["settings"]?["customization"]?["futureField"] == 7 && doc?["rev"] == 4)
        #expect(doc?["secrets"] == nil && !String(describing: doc).contains("tok\"")) // the token goes nowhere else
        #expect(await store.stored == .init(sentinelOrigin: nvr, sentinelToken: "tok", musicOrigin: "https://music.example", musicToken: "m"))
        #expect(s.settings.sentinelURL == nvr && s.settings.sentinelToken == "tok")
        // a new token only: nothing to write for the others
        #expect(await s.saveSentinel(address: nvr, token: "tok2"))
        #expect(await ha.systemValue(HomeSession.globalKey)?["rev"] == 4)
        #expect(s.settings.sentinelToken == "tok2")
        await s.stop()
    }

    @Test func aSharedTokenIsSharedAgain() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setSystemData(HomeSession.globalKey, managed(share: true, ["scryptedUrl": .string(nvr)], secrets: ["scryptedToken": "old", "maToken": "m"]))
        let s = try await start(ha, PickyStore())
        #expect(s.sharesTokens)
        #expect(await s.saveSentinel(address: nvr, token: "new"))
        let doc = await ha.systemValue(HomeSession.globalKey)
        #expect(doc?["secrets"] == ["scryptedToken": "new", "maToken": "m"] && doc?["rev"] == 4)
        #expect(await s.saveSentinel(address: nvr, token: "new"))
        #expect(await ha.systemValue(HomeSession.globalKey)?["rev"] == 4) // stored like that already
        await s.stop()
    }

    @Test func whoIsNoAdminMayNot() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setAdmin(false)
        await ha.setSystemData(HomeSession.globalKey, managed())
        let store = PickyStore()
        let s = try await start(ha, store)
        #expect(!s.canSetUpSentinel)
        #expect(await !s.saveSentinel(address: nvr, token: "tok"))
        #expect(await !s.saveCameraRooms(["33": "hof"]))
        #expect(await store.stored == nil)
        #expect(await ha.systemValue(HomeSession.globalKey)?["rev"] == 3)
        await s.stop()
    }

    @Test func aRefusedWriteLeavesEverythingAsItWas() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setSystemData(HomeSession.globalKey, managed(["scryptedUrl": "https://old.example"]))
        let before = HomeSession.DeviceSecrets(sentinelOrigin: "https://old.example", sentinelToken: "old")
        let store = PickyStore(before)
        let s = try await start(ha, store)
        await ha.refuseNextSystemWrites(1)
        #expect(await !s.saveSentinel(address: nvr, token: "tok"))
        #expect(await store.stored == before)
        #expect(s.deviceSecrets == before && s.settings.sentinelURL == "https://old.example" && s.settings.sentinelToken == "old")
        // the Keychain says no: nothing is written at all
        await store.setRefuse(true)
        #expect(await !s.saveSentinel(address: nvr, token: "tok"))
        await store.setRefuse(false)
        await store.setUnreadable(true)
        #expect(await !s.saveSentinel(address: nvr, token: "tok"))
        #expect(await ha.systemValue(HomeSession.globalKey)?["rev"] == 3)
        await s.stop()
    }

    @Test func unusableInputIsNotStored() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        let store = PickyStore()
        let s = try await start(ha, store)
        #expect(await !s.saveSentinel(address: nvr, token: ""))
        #expect(await !s.saveSentinel(address: "", token: "tok"))
        #expect(await !s.saveSentinel(address: nvr + "/?token=x", token: "tok"))
        #expect(await store.stored == nil)
        #expect(await ha.userValue(HomeSession.snapshotKey) == nil)
        await s.stop()
    }

    @Test func withoutManagementTheOwnSnapshotGetsTheAddress() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setAdmin(false) // everybody for themselves
        await ha.setUserData(HomeSession.snapshotKey, .object(["theme": "ocean", "mode": "dark", "language": "auto", "appIconHidden": false,
                                                               "customization": .object(["favorites": ["light.a"]])]))
        let s = try await start(ha, PickyStore())
        try await eventuallyMain("read") { s.settings.favorites == ["light.a"] }
        async let saved = s.saveSentinel(address: nvr, token: "tok")
        async let rooms = s.saveCameraRooms(["33": .some("hof")])
        s.toggleFavorite("light.b") // in between: nothing of either gets lost
        #expect(await saved)
        #expect(await rooms)
        await s.flushSettings()
        let c = await ha.userValue(HomeSession.snapshotKey)?["customization"]
        #expect(c?["scryptedUrl"]?.string == nvr && c?["favorites"] == ["light.a", "light.b"] && c?["nvrCameraRooms"] == ["33": "hof"])
        #expect(c?["scryptedToken"] == nil)
        #expect(s.settings.sentinelToken == "tok")
        await s.stop()
    }

    @Test func roomsAreLaidOverWhatIsStoredNow() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setSystemData(HomeSession.globalKey, managed(["nvrCameraRooms": .object(["33": "hof", "gone": "attic"])]))
        let s = try await start(ha, PickyStore())
        let changes: [String: String?] = ["33": nil, "40": "tor"]
        #expect(await s.saveCameraRooms(changes))
        #expect(await ha.systemValue(HomeSession.globalKey)?["settings"]?["customization"]?["nvrCameraRooms"] == ["33": .null, "40": "tor", "gone": "attic"])
        #expect(SentinelRooms.assigned(s.settings.customization) == ["33": nil, "40": "tor", "gone": "attic"])
        #expect(await s.saveCameraRooms([:]))
        #expect(await ha.systemValue(HomeSession.globalKey)?["rev"] == 4)
        await s.stop()
    }

    @Test func signingOutTakesTheTokensAlong() async throws {
        let store = PickyStore(.init(sentinelOrigin: nvr, sentinelToken: "tok"))
        var o = HAClient.Options()
        o.retryDelays = [.milliseconds(10)]
        o.pingInterval = .seconds(3600)
        let tokens = MemoryTokenStore()
        try await tokens.save(HATokens(hassURL: URL(string: "https://ha.example:8123")!, clientID: "", accessToken: "good", refreshToken: nil, expires: .distantFuture))
        let app = AppController(auth: HAAuth(http: FakeTokenServer(), store: tokens), secrets: store, transport: FakeHA(), clientOptions: o)
        await app.launch()
        try await eventuallyMain("signed in") { app.session != nil }
        #expect(app.session?.deviceSecrets.sentinelToken == "tok")
        await app.signOut()
        #expect(await store.stored == nil)
    }

    // MARK: the window

    private func form(_ http: FakeSentinel, address: String? = nil, token: String = "") -> SentinelSetupForm {
        SentinelSetupForm(address: address ?? nvr, token: token, http: http)
    }
    private static let stats = #"{"cameras":4,"recording":1,"eventsToday":4,"segments":9,"bytes":1,"earliest":null,"retentionDays":14,"diskFree":100,"diskTotal":200,"minFreeBytes":10}"#

    @Test func testWithAToken() async {
        let http = FakeSentinel(), l = Localizer(locale: .de), f = form(http)
        #expect(!f.complete)
        f.address = nvr + "/endpoint/@local/sentinel-nvr/public/?token=pasted"
        #expect(f.token == "pasted" && f.complete)
        await http.set("api/stats", 200, Self.stats)
        await f.test()
        #expect(f.probe == .ok(cameras: 4) && f.verdict(l) == "4 Kameras" && f.problem(l) == nil)
        f.token = "other"
        #expect(f.probe == .idle)
        await http.set("api/stats", 401, "{}")
        await f.test()
        #expect(f.verdict(l) == "Abgelehnt" && f.problem(l) == l.t("nvr.error.unauthorized"))
        await http.set("api/stats", 500, "{}")
        await f.test()
        #expect(f.verdict(l) == "Fehlgeschlagen" && f.problem(l)?.contains("500") == true)
        let none = form(FakeSentinel(), token: "t")
        await none.test()
        #expect(none.verdict(l) == "Keine Antwort" && none.problem(l) == l.t("glas.nvr.unreachableApp"))
    }

    @Test func anAccountBringsTheTokenOnce() async {
        let http = FakeSentinel(), l = Localizer(locale: .de), f = form(http, address: nvr + "/nvr/endpoint/x")
        f.mode = .login
        f.user = " admin "
        #expect(!f.complete)
        f.password = "pw"
        await http.set("api/token-exchange", 401, "{}")
        await f.test()
        #expect(f.problem(l) == l.t("glas.nvr.setup.loginFailed"))
        await http.set("api/token-exchange", 200, #"{"token":"fetched"}"#)
        await http.set("api/stats", 200, Self.stats)
        await f.test()
        #expect(f.probe == .ok(cameras: 4))
        var got: (String, String)?
        #expect(await f.save { got = ($0, $1); return true } == .saved)
        #expect(got?.0 == nvr + "/nvr/endpoint/@local/sentinel-nvr/public/" && got?.1 == "fetched")
        #expect(f.password.isEmpty)
        let asked = await http.requests.filter { $0.url?.path.hasSuffix("token-exchange") == true }
        #expect(asked.count == 2) // refused, then fetched; saving did not ask again
        #expect(asked.allSatisfy { $0.url?.absoluteString.contains("pw") == false })
    }

    @Test func savingSaysWhatWentWrong() async {
        let http = FakeSentinel(), f = form(http)
        f.mode = .login
        f.user = "a"
        f.password = "b"
        await http.set("api/token-exchange", 403, "{}")
        #expect(await f.save { _, _ in Issue.record("nothing to store"); return true } == .refused)
        #expect(f.probe == .failed(status: 403, step: .login))
        f.mode = .token
        f.token = "t"
        #expect(await f.save { _, _ in false } == .notSaved)
        #expect(!f.busy && f.complete)
    }

    // MARK: rooms

    @Test func roomDraft() {
        let areas = [(id: "hof", name: "Hof"), (id: "tor", name: "Tor")]
        func cam(_ id: String, _ name: String) -> SentinelCamera { SentinelCamera(id: id, name: name, recording: true, online: true, stalled: false, eventsToday: 0) }
        var d = SentinelRoomDraft(stored: ["1": "hof", "2": "attic", "3": nil], areas: areas)
        #expect(d.room("1") == "hof" && d.room("2") == nil && d.room("3") == nil && d.changes.isEmpty)
        let cams = [cam("1", "Kamera Tor"), cam("2", "Attic"), cam("3", "Kamera Tor"), cam("4", "Xyz")]
        let found = d.suggest(cams)
        #expect(found)
        #expect(d.changes == ["3": "tor"]) // an explicit choice stays, an unknown room too
        let again = d.suggest(cams)
        #expect(!again)
        d.choose(nil, for: "3")
        #expect(d.changes.isEmpty)
        d.choose(nil, for: "1")
        #expect(d.changes == ["1": nil] && d.room("1") == nil)
    }
}
