import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import HAPulseKit
@testable import SentinelKit

/// Saving the Sentinel connection when something goes wrong or comes in between (the findings of the independent
/// review of 22.12.2026).

/// DemoHA behind a line that can hold, refuse, or lose the answer of single command types.
private actor Line: HATransport {
    let inner: DemoHA
    enum Do { case hold, refuse, loseAnswer }
    private var rules: [String: [Do]] = [:]
    private var gates: [CheckedContinuation<Void, Never>] = []
    private(set) var held = 0
    private(set) var seen: [String] = []
    init(_ d: DemoHA) { inner = d }
    func next(_ type: String, _ d: Do...) { rules[type, default: []] += d }
    func release() { let g = gates; gates = []; held = 0; for c in g { c.resume() } }
    func releaseFirst() { guard !gates.isEmpty else { return }; held -= 1; gates.removeFirst().resume() }
    nonisolated func open(_ url: URL, headers: [String: String]) async throws -> any HASocket { Sock(inner: try await inner.open(url, headers: headers), line: self) }
    func holds(_ text: String) -> Bool {
        guard let type = try? HAClient.decode(text)["type"]?.string, let next = rules[type]?.first else { return false }
        return next == .hold
    }
    func filter(_ text: String) async -> String {
        guard let m = try? HAClient.decode(text), let t = m["type"]?.string else { return text }
        seen.append(t)
        guard var r = rules[t], !r.isEmpty else { return text }
        let d = r.removeFirst()
        rules[t] = r
        switch d {
        case .hold:
            held += 1
            await withCheckedContinuation { gates.append($0) }
            return text
        case .refuse:
            var o = m.object!
            o["type"] = "refused/unknown"
            return try! HAClient.encode(o)
        case .loseAnswer:
            var o = m.object!
            o["id"] = 987_654
            return try! HAClient.encode(o)
        }
    }
    struct Sock: HASocket {
        let inner: any HASocket
        let line: Line
        /// A held message keeps nobody else waiting: it stands for an answer that takes long, not for a blocked line.
        func send(_ text: String) async throws {
            if await line.holds(text) {
                Task { try? await inner.send(await line.filter(text)) }
            } else {
                try await inner.send(await line.filter(text))
            }
        }
        func receive() async throws -> String { try await inner.receive() }
        func close() async { await inner.close() }
    }
}

private actor Store: DeviceSecretStore {
    private(set) var stored: HomeSession.DeviceSecrets?
    init(_ s: HomeSession.DeviceSecrets? = nil) { stored = s }
    func load() -> HomeSession.DeviceSecrets? { stored }
    func save(_ s: HomeSession.DeviceSecrets?) { stored = s }
}

@MainActor
@Suite(.serialized)
struct SentinelSaveTests {
    private let old = "https://old.example", a = "https://a.example", b = "https://b.example"
    private func managed(share: Bool = false, _ c: JSONObject, secrets: JSONObject? = nil, rev: Double = 3) -> JSONValue {
        var d = SettingsWriteTests.globalDoc.object ?? [:]
        var set = d["settings"]?.object ?? [:]
        set["customization"] = .object(c)
        d["settings"] = .object(set)
        d["shareSecrets"] = .bool(share)
        d["rev"] = .number(rev)
        if let secrets { d["secrets"] = .object(secrets) }
        return .object(d)
    }
    private func snap(_ c: JSONObject) -> JSONValue { .object(["theme": "ocean", "mode": "dark", "language": "de", "customization": .object(c)]) }
    private func start(_ line: any HATransport, _ store: Store) async throws -> HomeSession {
        let s = try SettingsWriteTests().session(line)
        s.secretStore = store
        s.deviceSecrets = await store.stored ?? .init()
        await s.start()
        try await eventuallyMain("ready") { s.canSaveSettings && s.user != nil }
        return s
    }
    private func signedIn() async throws -> MemoryTokenStore {
        let t = MemoryTokenStore()
        try await t.save(HATokens(hassURL: URL(string: "https://ha.example:8123")!, clientID: "", accessToken: DemoHA.token, refreshToken: nil, expires: .distantFuture))
        return t
    }
    private func opts() -> HAClient.Options {
        var o = HAClient.Options()
        o.retryDelays = [.milliseconds(10)]
        o.pingInterval = .seconds(3600)
        return o
    }

    // sign-out while the save waits for Home Assistant
    @Test func signOutDuringSave() async throws {
        let ha = DemoHA(home: try DemoHome.load()), line = Line(ha)
        await ha.setSystemData(HomeSession.globalKey, managed(["scryptedUrl": .string(old)]))
        let store = Store(.init(sentinelOrigin: old, sentinelToken: "oldtok"))
        let app = AppController(auth: HAAuth(http: FakeTokenServer(), store: try await signedIn()), secrets: store, transport: line, clientOptions: opts())
        await app.launch()
        let s = try #require(app.session)
        try await eventuallyMain("ready") { s.canSaveSettings && s.user != nil }
        await line.next("frontend/set_system_data", .hold)
        let save = Task { await s.saveSentinel(address: a, token: "newtok") }
        try await eventuallyMainAsync("held") { await line.held == 1 }
        await app.signOut()
        let ok = await save.value
        await line.release()
        #expect(app.phase == .signedOut)
        let left = await store.stored
        #expect(left == nil, "after sign-out (saved=\(ok)) Keychain still holds \(String(describing: left))")
    }

    // the form finishes after sign-out: token-only save on the closed session
    @Test func saveAfterSignOut() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setSystemData(HomeSession.globalKey, managed(["scryptedUrl": .string(old)]))
        let store = Store(.init(sentinelOrigin: old, sentinelToken: "oldtok"))
        let app = AppController(auth: HAAuth(http: FakeTokenServer(), store: try await signedIn()), secrets: store, transport: ha, clientOptions: opts())
        await app.launch()
        let s = try #require(app.session)
        try await eventuallyMain("ready") { s.canSaveSettings && s.user != nil }
        await app.signOut()
        let ok = await s.saveSentinel(address: old, token: "newtok")
        #expect(!ok)
        #expect(await store.stored == nil)
    }

    // background in the middle
    @Test func backgroundDuringSave() async throws {
        let ha = DemoHA(home: try DemoHome.load()), line = Line(ha)
        await ha.setSystemData(HomeSession.globalKey, managed(["scryptedUrl": .string(old)]))
        let store = Store(.init(sentinelOrigin: old, sentinelToken: "oldtok"))
        let app = AppController(auth: HAAuth(http: FakeTokenServer(), store: try await signedIn()), secrets: store, transport: line, clientOptions: opts())
        await app.launch()
        let s = try #require(app.session)
        try await eventuallyMain("ready") { s.canSaveSettings && s.user != nil }
        await line.next("frontend/set_system_data", .loseAnswer) // sent and carried out, the answer is still on its way
        let save = Task { await s.saveSentinel(address: a, token: "newtok") }
        try await eventuallyMainAsync("written") { await ha.systemValue(HomeSession.globalKey)?["rev"] == 4 }
        #expect(s.running > 0, "pause() does not know of the save")
        let t0 = ContinuousClock.now
        await app.pause(limit: .seconds(1))
        let waited = ContinuousClock.now - t0
        #expect(waited > .milliseconds(500), "the connection was cut after \(waited)")
        #expect(await !save.value) // nobody knows
        await app.resume()
        // it was carried out: the token for it is here, and in the Keychain
        try await eventuallyMain("address") { s.settings.sentinelURL == a }
        #expect(s.settings.sentinelToken == "newtok", "token now: '\(s.settings.sentinelToken)'")
        #expect(await store.stored == .init(sentinelOrigin: old, sentinelToken: "oldtok", spare: .init(origin: a, token: "newtok")))
        // the address may have come before the pause; saving again needs the new connection
        try await eventuallyMainAsync("connected again") { if case .connected = await s.client.status { true } else { false } }
        #expect(await s.saveSentinel(address: a, token: "newtok"))
        #expect(await store.stored == .init(sentinelOrigin: a, sentinelToken: "newtok"))
        await s.stop()
    }

    // two saves at once (two iPad windows)
    @Test func twoSavesAtOnceFirstFails() async throws {
        let ha = DemoHA(home: try DemoHome.load()), line = Line(ha)
        await ha.setSystemData(HomeSession.globalKey, managed(["scryptedUrl": .string(old)]))
        let store = Store(.init(sentinelOrigin: old, sentinelToken: "oldtok"))
        let s = try await start(line, store)
        await line.next("frontend/set_system_data", .hold)
        await ha.refuseNextSystemWrites(1)
        let one = Task { await s.saveSentinel(address: a, token: "tokA") }
        try await eventuallyMainAsync("held") { await line.held == 1 }
        let two = Task { await s.saveSentinel(address: b, token: "tokB") }
        try await Task.sleep(for: .milliseconds(50))
        await line.release()
        #expect(await !one.value)
        #expect(await two.value)
        #expect(s.settings.sentinelURL == b && s.settings.sentinelToken == "tokB")
        let kc = await store.stored
        #expect(kc?.sentinelToken == "tokB", "keychain: \(String(describing: kc))")
        await s.stop()
    }
    @Test func twoSavesAtOnceBothFail() async throws {
        let ha = DemoHA(home: try DemoHome.load()), line = Line(ha)
        await ha.setSystemData(HomeSession.globalKey, managed(["scryptedUrl": .string(old)]))
        let store = Store(.init(sentinelOrigin: old, sentinelToken: "oldtok"))
        let s = try await start(line, store)
        await line.next("frontend/set_system_data", .hold)
        await ha.refuseNextSystemWrites(2)
        let one = Task { await s.saveSentinel(address: a, token: "tokA") }
        try await eventuallyMainAsync("held") { await line.held == 1 }
        let two = Task { await s.saveSentinel(address: b, token: "tokB") }
        try await Task.sleep(for: .milliseconds(50))
        await line.release()
        #expect(await !one.value)
        #expect(await !two.value)
        let kc = await store.stored
        #expect(kc?.sentinelToken == "oldtok", "keychain: \(String(describing: kc))")
        await s.stop()
    }

    // refused sign-in, then somebody else / another server
    @Test func refusedSignInLeavesTheTokenForTheNext() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        let store = Store(.init(sentinelOrigin: old, sentinelToken: "house1"))
        let tokens = MemoryTokenStore()
        // a stored long-lived token that Home Assistant refuses (deleted user)
        try await tokens.save(HATokens(hassURL: URL(string: "https://house1.example")!, clientID: "", accessToken: "revoked", refreshToken: nil, expires: .distantFuture))
        let app = AppController(auth: HAAuth(http: FakeTokenServer(), store: tokens), secrets: store, transport: ha, clientOptions: opts())
        await app.launch()
        try await eventuallyMain("refused") { app.phase == .signedOut }
        await ha.setAdmin(false)
        await app.signInWithToken(address: "https://house2.example", token: DemoHA.token)
        let s = try #require(app.session)
        try await eventuallyMain("ready") { s.canSaveSettings && s.user != nil }
        #expect(SentinelClient.from(settings: s.settings.customization) == nil, "house 2 opens \(s.settings.sentinelURL) with '\(s.settings.sentinelToken)'")
        s.toggleFavorite("light.x")
        await s.flushSettings()
        let u = await ha.userValue(HomeSession.snapshotKey)?["customization"]?["scryptedUrl"]?.string
        #expect(u != old, "house 1's address was written into the new user's settings")
        await s.stop()
    }

    // shared token equal to the own one, address moved by another admin
    @Test func sharedTokenAtANewAddress() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setSystemData(HomeSession.globalKey, managed(share: true, ["scryptedUrl": .string(old)], secrets: ["scryptedToken": "t0"]))
        let s = try await start(ha, Store())
        #expect(await s.saveSentinel(address: a, token: "T"))
        // the web moves the same Sentinel behind a proxy: new address, same shared token
        await ha.setSystemData(HomeSession.globalKey, managed(share: true, ["scryptedUrl": .string(b)], secrets: ["scryptedToken": "T"], rev: 9))
        try await eventuallyMain("moved") { s.settings.sentinelURL == b }
        #expect(s.settings.sentinelToken == "T", "shared token dropped: '\(s.settings.sentinelToken)'")
        await s.stop()
    }

    // snapshot: a failed save rides along with a later write
    @Test func failedSaveRidesAlong() async throws {
        let ha = DemoHA(home: try DemoHome.load()), line = Line(ha)
        await ha.setUserData(HomeSession.snapshotKey, snap(["scryptedUrl": .string(old), "favorites": ["light.a"]]))
        let store = Store(.init(sentinelOrigin: old, sentinelToken: "oldtok"))
        let s = try await start(line, store)
        try await eventuallyMain("read") { s.settings.favorites == ["light.a"] }
        await line.next("frontend/set_user_data", .hold)
        s.toggleFavorite("light.b")
        try await eventuallyMainAsync("held") { await line.held == 1 }
        await line.next("frontend/set_user_data", .refuse)
        let save = Task { await s.saveSentinel(address: a, token: "newtok") }
        // its write waits behind the held one (not a fixed 50 ms: on a busy runner the save came after the next favourite)
        try await eventuallyMain("save queued") { s.pendingWrites(HomeSession.snapshotKey) == 2 }
        #expect(s.settings.sentinelURL == old && s.settings.sentinelToken == "oldtok") // shown once it is saved
        s.toggleFavorite("light.c")
        await line.release()
        #expect(await !save.value)
        await s.flushSettings()
        let u = await ha.userValue(HomeSession.snapshotKey)?["customization"]?["scryptedUrl"]?.string
        #expect(u == old, "HA: \(u ?? "nil"), app: \(s.settings.sentinelURL)")
        await s.stop()
    }

    // snapshot: another device's change while the save waits
    @Test func anotherDevicesChangeIsOverwritten() async throws {
        let ha = DemoHA(home: try DemoHome.load()), line = Line(ha)
        await ha.setUserData(HomeSession.snapshotKey, snap(["favorites": ["light.a"], "roomOrder": ["kitchen"]]))
        let s = try await start(line, Store())
        try await eventuallyMain("read") { s.settings.favorites == ["light.a"] }
        // after a break (background) the web changed something; the app comes back and the form saves at once
        await s.stop()
        await ha.setUserData(HomeSession.snapshotKey, snap(["favorites": ["light.a"], "roomOrder": ["bath", "kitchen"]]))
        await line.next("frontend/subscribe_user_data", .hold, .hold)
        await s.start()
        try await eventuallyMain("connected") { if case .connected = s.status { true } else { false } }
        #expect(s.canSetUpSentinel)
        #expect(await s.saveSentinel(address: a, token: "t"))
        await line.release()
        let r = await ha.userValue(HomeSession.snapshotKey)?["customization"]?["roomOrder"]
        #expect(r == ["bath", "kitchen"], "\(String(describing: r))")
        await s.stop()
    }

    // an old snapshot that still carries a token
    @Test func oldTokenInTheSnapshotWins() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setUserData(HomeSession.snapshotKey, snap(["scryptedUrl": .string(old), "scryptedToken": "legacy"]))
        let s = try await start(ha, Store())
        try await eventuallyMain("read") { s.settings.sentinelToken == "legacy" }
        #expect(await s.saveSentinel(address: a, token: "new"))
        #expect(s.settings.sentinelURL == a && s.settings.sentinelToken == "new", "\(s.settings.sentinelURL) gets '\(s.settings.sentinelToken)'")
        await s.stop()
    }

    // no document, the device already knows the address
    @Test func addressNeverReachesTheSettings() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        let s = try await start(ha, Store(.init(sentinelOrigin: a, sentinelToken: "t")))
        #expect(await s.saveSentinel(address: a, token: "t2"))
        #expect(await ha.userValue(HomeSession.snapshotKey)?["customization"]?["scryptedUrl"]?.string == a)
        await s.stop()
    }

    // a failed first write leaves "stored settings" behind
    @Test func failedFirstWriteInventsASnapshot() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        let s = try await start(ha, Store())
        #expect(!s.hasStoredSettings)
        await s.stop()
        #expect(await !s.saveSentinel(address: a, token: "t"))
        #expect(!s.hasStoredSettings)
    }

    // between the shared document and the token
    @Test func gapWithoutAToken() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setSystemEchoFirst(true)
        await ha.setSystemData(HomeSession.globalKey, managed(["scryptedUrl": .string(old)]))
        let s = try await start(ha, Store(.init(sentinelOrigin: old, sentinelToken: "oldtok")))
        var seen: [String] = []
        let w = Task { @MainActor in
            while !Task.isCancelled {
                let now = s.settings.sentinelURL + "|" + s.settings.sentinelToken
                if seen.last != now { seen.append(now) }
                await Task.yield()
            }
        }
        #expect(await s.saveSentinel(address: a, token: "newtok"))
        try await Task.sleep(for: .milliseconds(50))
        w.cancel()
        #expect(!seen.contains(a + "|"), "\(seen)")
        await s.stop()
    }

    // the second save needs no write and overtakes the first; both say "saved"
    @Test func tokenOnlySaveOvertakes() async throws {
        let ha = DemoHA(home: try DemoHome.load()), line = Line(ha)
        await ha.setSystemData(HomeSession.globalKey, managed(["scryptedUrl": .string(old)]))
        let store = Store(.init(sentinelOrigin: old, sentinelToken: "oldtok"))
        let s = try await start(line, store)
        await line.next("frontend/set_system_data", .hold)
        let one = Task { await s.saveSentinel(address: a, token: "tokA") }
        try await eventuallyMainAsync("held") { await line.held == 1 }
        let two = Task { await s.saveSentinel(address: old, token: "rotated") }
        try await Task.sleep(for: .milliseconds(50))
        await line.release()
        #expect(await one.value)
        #expect(await two.value)
        let kc = await store.stored, doc = await ha.systemValue(HomeSession.globalKey)?["settings"]?["customization"]?["scryptedUrl"]?.string
        #expect(kc?.sentinelOrigin == doc, "document \(doc ?? "nil"), keychain \(String(describing: kc))")
        await s.stop()
    }

    // two room saves at once, both refused: the first one stays on the screen and goes out with the next favourite
    @Test func twoRoomSavesBothFail() async throws {
        let ha = DemoHA(home: try DemoHome.load()), line = Line(ha)
        await ha.setUserData(HomeSession.snapshotKey, snap(["favorites": ["light.a"]]))
        let s = try await start(line, Store())
        try await eventuallyMain("read") { s.settings.favorites == ["light.a"] }
        await line.next("frontend/set_user_data", .refuse, .refuse)
        async let x = s.saveCameraRooms(["1": .some("hof")])
        async let y = s.saveCameraRooms(["2": .some("tor")])
        #expect(await !x)
        #expect(await !y)
        let shown = SentinelRooms.assigned(s.settings.customization)
        #expect(shown.isEmpty, "\(shown)")
        await s.stop()
    }

    // form: fields change while an account signs in for saving
    @Test func formSaysNothing() async throws {
        let http = SlowSentinel()
        let f = SentinelSetupForm(address: a, http: http)
        f.mode = .login; f.user = "u"; f.password = "p"
        let r = Task { await f.save { _, _ in true } }
        try await eventuallyMainAsync("asked") { await http.waiting }
        f.address = b
        await http.go()
        let out = await r.value
        #expect(out == .dropped && f.probe == .idle)
    }
}

private actor SlowSentinel: SentinelHTTP {
    private var c: CheckedContinuation<Void, Never>?
    var waiting: Bool { c != nil }
    func go() { c?.resume(); c = nil }
    func send(_ request: URLRequest) async throws -> (status: Int, contentType: String?, body: Data) {
        await withCheckedContinuation { c = $0 }
        return (200, "application/json", Data(#"{"token":"x"}"#.utf8))
    }
}
