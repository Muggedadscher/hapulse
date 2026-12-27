import Foundation
import Testing
@testable import HAPulseKit

private actor Store: DeviceSecretStore {
    private(set) var stored: HomeSession.DeviceSecrets?
    var locked = false
    init(_ s: HomeSession.DeviceSecrets? = nil) { stored = s }
    func lock() { locked = true }
    func load() -> HomeSession.DeviceSecrets? { stored }
    func save(_ s: HomeSession.DeviceSecrets?) throws {
        if locked { throw HAError("locked", "locked") }
        stored = s
    }
}

/// The page "Verbindungen": what it says, whom it asks, and sharing the tokens with everybody.
@MainActor
@Suite(.serialized)
struct ConnectionsTests {
    typealias C = Connections
    private let allOn: [C.Part: C.State] = [.home: .on(.home(version: "2026.12.1")), .cameras: .on(.cameras(1)),
                                            .music: .on(.music(version: "2.11.1", own: false)), .assistant: .on(.assistant(ownAddress: false)),
                                            .push: .on(.push(devices: 2))]

    @Test func whatTheHeadSays() throws {
        let l = Localizer(locale: .de)
        func head(_ change: [C.Part: C.State], shared: Bool = true) -> [String] {
            let h = C.head(allOn.merging(change) { $1 }, shared: shared, l)
            return [h.title, h.note]
        }
        #expect(head([:]) == ["Alles verbunden", "Für alle im Haus, auf jedem Gerät"])
        #expect(head([:], shared: false) == ["Alles verbunden", "Auf diesem Gerät"])
        #expect(head([.cameras: .missing]) == ["Kameras fehlen noch", "Der Rest läuft von selbst."])
        #expect(head([.music: .failed]) == ["Musik nicht erreichbar", "4 von 5 verbunden"])
        #expect(head([.cameras: .missing, .music: .failed]) == ["Noch nicht alles verbunden", "3 von 5 verbunden"])
        #expect(head([.music: .checking, .cameras: .missing])[0] == "Verbinde …")
        #expect(head([.home: .failed, .music: .checking]) == ["Home Assistant nicht erreichbar", "Wird wiederverbunden…"])
        // a home without music and assistant misses nothing
        #expect(head([.music: .absent, .assistant: .absent, .push: .absent])[0] == "Alles verbunden")
    }

    @Test func theRows() throws {
        let l = Localizer(locale: .de)
        #expect(C.Part.allCases.map { C.note(allOn[$0]!, l) }
            == ["Home Assistant 2026.12.1", "Sentinel · 1 Kamera", "Automatisch über Home Assistant", "Automatisch gefunden", "2 Geräte"])
        #expect(C.note(.on(.cameras(2)), l) == "Sentinel · 2 Kameras")
        #expect(C.note(.on(.music(version: nil, own: true)), l) == "Eigener Server")
        #expect([C.State.missing, .failed].map { C.note($0, l) } == ["Nicht eingerichtet", "Nicht erreichbar"])
        #expect(C.summary(allOn, l) == "Alle aktiv")
        #expect(C.summary(allOn.merging([.cameras: .missing]) { $1 }, l) == "4 von 5 verbunden")
        #expect(C.summary(allOn.merging([.cameras: .checking]) { $1 }, l) == "")
        #expect(C.summary([:], l) == "")
        #expect(C.shown([.music: .absent, .home: .failed, .assistant: .missing]) == [.home, .assistant])
        for locale in AppLocale.allCases { // every text in every language
            let l = Localizer(locale: locale)
            for part in C.Part.allCases {
                #expect(!part.title(l).contains("."))
                for state in [C.State.missing, .failed] where part != .home || state == .failed {
                    #expect(!C.head(allOn.merging([part: state]) { $1 }, shared: true, l).title.hasPrefix("connections."), "\(locale) \(part)")
                }
            }
        }
    }

    @Test func whatIsThere() {
        #expect(C.music(.none, players: false) == .absent)
        #expect(C.music(.none, players: true) == .missing)
        #expect(C.music(.failed, players: false) == .failed)
        #expect(C.assistant(nil, ownAddress: true) == .on(.assistant(ownAddress: true)))
        #expect(C.assistant(.unavailable, ownAddress: false) == .absent)
        #expect(C.assistant(.unavailable, ownAddress: true) == .failed)
        #expect(C.assistant(.offline, ownAddress: false) == .failed)
        func push(key: Bool) -> Push.Overview { .init(homeConnected: true, keyProduction: false, keySandbox: key, lastAt: nil, problem: false, devices: []) }
        #expect(C.push(.success(push(key: true))) == .on(.push(devices: 0)))
        #expect(C.push(.success(push(key: false))) == .missing)
        #expect(C.push(.failure(Push.Problem.absent)) == .absent)
        #expect(C.push(.failure(Push.Problem.failed)) == .failed)
    }

    @Test func aSlowOneHoldsUpNobody() async throws {
        let store = ConnectionsStore(), gate = Mailbox()
        let first = Task { await store.check([.home: { .on(.home(version: "1")) }, .music: { _ = await gate.take(); return .failed }]) }
        try await eventuallyMain("home") { store.states[.home] == .on(.home(version: "1")) }
        #expect(store.states[.music] == .checking)
        // a newer round counts, the late answer of the old one does not
        await store.check([.home: { .on(.home(version: "2")) }, .music: { .missing }])
        await gate.put("late")
        await first.value
        #expect(store.states == [.home: .on(.home(version: "2")), .music: .missing])
    }

    @Test func howMusicIsReached() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        let s = try SettingsWriteTests().session(ha)
        await s.start()
        try await eventuallyMain("ready") { s.canSaveSettings }
        #expect(await s.musicLink() == .on(version: "2.11.1", own: false))
        await s.stop()

        let none = DemoHA(home: try DemoHome.load())
        await none.setMusicApps([])
        let t = try SettingsWriteTests().session(none)
        await t.start()
        try await eventuallyMain("ready") { t.canSaveSettings }
        #expect(await t.musicLink() == .none)
        // added a moment later: found at the next look, not after ten minutes
        await none.setMusicApps([(slug: MusicApp.official, state: "started", path: DemoHA.musicPath)])
        #expect(await t.musicLink() == .on(version: "2.11.1", own: false))
        await t.stop()

        // also when the queue was the first to notice
        let late = DemoHA(home: try DemoHome.load())
        await late.setMusicApps([])
        let u = try SettingsWriteTests().session(late)
        await u.start()
        try await eventuallyMain("ready") { u.canSaveSettings }
        #expect(await u.musicFirstEditable("q") == nil)
        await late.setMusicApps([(slug: MusicApp.official, state: "started", path: DemoHA.musicPath)])
        #expect(await u.musicLink() == .on(version: "2.11.1", own: false))
        await u.stop()
    }

    // MARK: sharing

    private let cams = "https://nvr.example", music = "http://192.0.2.9:8095"
    private func document(share: Bool, secrets: JSONObject? = nil, urls: JSONObject? = nil) -> JSONValue {
        var d = SettingsWriteTests.globalDoc.object ?? [:]
        var set = d["settings"]?.object ?? [:]
        set["customization"] = .object(urls ?? ["scryptedUrl": .string(cams), "maServerUrl": .string(music)])
        d["settings"] = .object(set)
        d["shareSecrets"] = .bool(share)
        d["secrets"] = secrets.map(JSONValue.object)
        return .object(d)
    }
    private func start(_ ha: DemoHA, _ store: Store) async throws -> HomeSession {
        let s = try SettingsWriteTests().session(ha)
        s.secretStore = store
        s.deviceSecrets = await store.stored ?? .init()
        await s.start()
        try await eventuallyMain("ready") { s.canSaveSettings && s.user != nil }
        return s
    }

    @Test func sharedWithEverybody() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setSystemData(HomeSession.globalKey, document(share: false))
        let store = Store(.init(sentinelOrigin: cams, sentinelToken: "cam", musicOrigin: music, musicToken: "ma"))
        let s = try await start(ha, store)
        #expect(s.canShareTokens && !s.sharesTokens)
        #expect(await s.setSharesTokens(true) == .saved)
        #expect(s.sharesTokens)
        let doc = await ha.systemValue(HomeSession.globalKey)
        #expect(doc?["secrets"] == .object(["scryptedToken": "cam", "maToken": "ma"]))
        #expect(doc?["settings"]?["customization"]?["scryptedUrl"] == .string(cams))
        #expect(await s.setSharesTokens(true) == .saved) // nothing to do
        #expect(await ha.systemValue(HomeSession.globalKey)?["rev"] == doc?["rev"])
        await s.stop()
    }

    /// the demo home the UI test runs in
    @Test func theManagedDemo() async throws {
        let s = try await start(DemoHA(home: try DemoHome.load(), managed: true), Store())
        #expect(s.canShareTokens)
        let before = s.sharesTokens
        #expect(await s.setSharesTokens(!before) == .saved)
        #expect(s.sharesTokens != before)
        #expect(await s.setSharesTokens(before) == .saved)
        await s.stop()
    }

    // the tokens came from another admin: when the sharing ends this device must not lose them
    @Test func theEndLeavesThemHere() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setSystemData(HomeSession.globalKey, document(share: true, secrets: ["scryptedToken": "cam", "maToken": "ma"]))
        let store = Store()
        let s = try await start(ha, store)
        #expect(await s.setSharesTokens(false) == .saved)
        let doc = await ha.systemValue(HomeSession.globalKey)
        #expect(doc?["shareSecrets"] == false && doc?["secrets"] == nil)
        #expect(await store.stored == .init(sentinelOrigin: cams, sentinelToken: "cam", musicOrigin: music, musicToken: "ma"))
        #expect(s.settings.sentinelToken == "cam" && s.settings.customization["maToken"] == "ma")
        await s.stop()
    }

    @Test func aLockedKeychainEndsNothing() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setSystemData(HomeSession.globalKey, document(share: true, secrets: ["scryptedToken": "cam"]))
        let store = Store()
        let s = try await start(ha, store)
        await store.lock()
        #expect(await s.setSharesTokens(false) == .failed)
        #expect(s.sharesTokens && s.settings.sentinelToken == "cam")
        #expect(await ha.systemValue(HomeSession.globalKey)?["secrets"] != nil)
        await s.stop()
    }

    // another admin has the token only in the browser: sharing without it would delete it there
    @Test func whatIsNotHereIsNotShared() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setSystemData(HomeSession.globalKey, document(share: false))
        let s = try await start(ha, Store(.init(sentinelOrigin: cams, sentinelToken: "cam")))
        #expect(await s.setSharesTokens(true) == .missing(.music))
        #expect(await ha.systemValue(HomeSession.globalKey) == document(share: false))
        #expect(await s.saveMusic(address: music, token: "ma"))
        #expect(await s.setSharesTokens(true) == .saved)
        await s.stop()
    }

    // the write waits for its turn while another admin moves Sentinel to another address: "cam" is not for that one
    @Test func noTokenForAnotherServer() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setSystemData(HomeSession.globalKey, document(share: false, urls: ["scryptedUrl": .string(cams)]))
        let s = try await start(ha, Store(.init(sentinelOrigin: cams, sentinelToken: "cam")))
        let moved = document(share: false, urls: ["scryptedUrl": "https://other.example"])
        await ha.setSystemData(HomeSession.globalKey, moved, quiet: true)
        #expect(await s.setSharesTokens(true) == .missing(.cameras))
        #expect(await ha.systemValue(HomeSession.globalKey) == moved)
        await s.stop()
    }

    // another admin has renewed the token a moment ago: it must not go with the sharing, and the Keychain stays as it was
    @Test func aNewerTokenIsNotDropped() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setSystemData(HomeSession.globalKey, document(share: true, secrets: ["scryptedToken": "cam"]))
        let store = Store(.init(sentinelOrigin: cams, sentinelToken: "own"))
        let s = try await start(ha, store)
        #expect(s.settings.sentinelToken == "cam")
        let renewed = document(share: true, secrets: ["scryptedToken": "new"])
        await ha.setSystemData(HomeSession.globalKey, renewed, quiet: true)
        #expect(await s.setSharesTokens(false) == .failed)
        #expect(await ha.systemValue(HomeSession.globalKey) == renewed)
        #expect(await store.stored == .init(sentinelOrigin: cams, sentinelToken: "own"))
        await s.stop()
    }

    @Test func onlyUnderManagement() async throws {
        let s = try await start(DemoHA(home: try DemoHome.load()), Store())
        #expect(!s.canShareTokens)
        #expect(await s.setSharesTokens(true) == .failed)
        await s.stop()
    }
}
