import Foundation
import Testing
@testable import HAPulseKit

/// A small Music Assistant server as 2.11.1 answers.
private actor FakeMusic: HATransport {
    private var boxes: [Int: Mailbox] = [:]
    private(set) var opened: [URL] = []
    var open: Int { boxes.count }
    private(set) var cookies: [String?] = []
    private(set) var asked: [JSONValue] = []
    var token = "good", greets = true, reachable = true, notReady = false
    /// commands that get no answer
    var mute: Set<String> = []
    /// answers by command, instead of `null`
    var answers: [String: [JSONObject]] = [:]

    func set(greets: Bool? = nil, reachable: Bool? = nil, notReady: Bool? = nil, mute: Set<String>? = nil) {
        if let notReady { self.notReady = notReady }
        if let greets { self.greets = greets }
        if let reachable { self.reachable = reachable }
        if let mute { self.mute = mute }
    }
    func answer(_ command: String, _ parts: JSONObject...) { answers[command] = parts }
    func drop() async {
        for b in boxes.values { await b.put(nil) }
        boxes = [:]
    }
    /// The line dies, but its end has not arrived yet: only the next question finds out.
    func cut() {
        unnoticed += Array(boxes.values)
        boxes = [:]
    }
    private var unnoticed: [Mailbox] = []
    func commands() -> [String] { asked.compactMap { $0["command"]?.string } }

    nonisolated func open(_ url: URL, headers: [String: String]) async throws -> any HASocket { try await connect(url, headers) }
    private func connect(_ url: URL, _ headers: [String: String]) async throws -> any HASocket {
        opened.append(url)
        cookies.append(headers["Cookie"])
        guard reachable else { throw HAError("unreachable", "no") }
        let box = Mailbox(), n = opened.count
        boxes[n] = box
        if greets { await box.put(#"{"server_id":"x","server_version":"2.11.1","schema_version":28}"#) }
        if notReady { await box.put(#"{"message_id":"connection","error_code":503,"details":"Setup required"}"#) }
        return Sock(server: self, box: box, n: n)
    }

    fileprivate func receive(_ text: String, _ n: Int) async throws {
        guard let box = boxes[n] else { throw HAError("closed", "closed") }
        let m = try HAClient.decode(text), command = m["command"]?.string ?? ""
        asked.append(m)
        if mute.contains(command) { return }
        var all: [JSONObject]
        if command == "auth" {
            all = [m["args"]?["token"]?.string == token ? ["result": .object(["authenticated": true])] : ["error_code": 23, "details": "Invalid token"]]
        } else {
            all = answers[command] ?? [["result": .null]]
        }
        for i in all.indices {
            all[i]["message_id"] = m["message_id"]
            await box.put(try HAClient.encode(all[i]))
        }
    }
    fileprivate func close(_ n: Int) async { await boxes.removeValue(forKey: n)?.put(nil) }

    struct Sock: HASocket {
        let server: FakeMusic
        let box: Mailbox
        let n: Int
        func send(_ text: String) async throws { try await server.receive(text, n) }
        func receive() async throws -> String {
            guard let s = await box.take() else { throw HAError("closed", "closed") }
            return s
        }
        func close() async { await server.close(n) }
    }
}

// one after the other: started together with everything else they wait a minute for a free thread
@Suite(.serialized) struct MusicServerTests {
    private func server(_ f: FakeMusic, token: String = "good", timeout: Duration = .seconds(5)) throws -> MusicServer {
        try #require(MusicServer(address: "music.example:8095", token: token, transport: f, timeout: timeout))
    }

    @Test func addresses() {
        #expect(MusicServer.base(" music.example:8095/ ") == "http://music.example:8095")
        #expect(MusicServer.base("https://music.example/ma/") == "https://music.example/ma")
        #expect(MusicServer.base("ws://192.0.2.9:8095") == "http://192.0.2.9:8095")
        #expect(MusicServer.base("WSS://music.example") == "https://music.example")
        for bad in ["", "  ", "http://", "ftp://music.example", "http://a:b@music.example", "http://music.example/?token=x"] {
            #expect(MusicServer.base(bad) == nil, "\(bad)")
        }
    }

    @Test func opensOnceAndSignsIn() async throws {
        let f = FakeMusic(), s = try server(f)
        async let a: Void = s.check()
        async let b: Void = s.check()
        _ = try await (a, b)
        #expect(await f.opened.map(\.absoluteString) == ["ws://music.example:8095/ws"])
        #expect(await f.commands() == ["auth", "player_queues/all", "player_queues/all"])
        await s.close()
    }

    @Test func refusals() async throws {
        let f = FakeMusic()
        let wrong = try server(f, token: "bad")
        await #expect(throws: MusicServer.Failure.tokenRefused) { try await wrong.check() }
        #expect(await f.opened.count == 1) // a refused token is not tried twice
        let s = try server(f)
        await f.answer("player_queues/move_item", ["error_code": 12, "details": "locked"])
        await #expect(throws: MusicServer.Failure.refused(12)) { try await s.move("q", "i", by: 1) }
        try await s.remove("q", "i") // the line goes on
        #expect(await f.opened.count == 2)
        await s.close()
    }

    @Test func noLine() async throws {
        let f = FakeMusic(), s = try server(f, timeout: .seconds(1))
        await f.set(reachable: false)
        await #expect(throws: MusicServer.Failure.unreachable) { try await s.check() }
        await f.set(greets: false, reachable: true)
        await #expect(throws: MusicServer.Failure.unreachable) { try await s.check() } // something else answers there
        await f.set(greets: true)
        try await s.check()
        await s.close()
        await f.set(notReady: true)
        await #expect(throws: MusicServer.Failure.refused(503)) { try await s.check() }
    }

    /// Away from home the server does not answer: going to the background must not wait for it, and nothing is sent later.
    @Test func closedWhileOpening() async throws {
        let f = FakeMusic(), s = try server(f, timeout: .seconds(20))
        await f.set(greets: false)
        let waiting = Task { try await s.check() }
        try await eventually("open") { await f.opened.count == 1 }
        let start = ContinuousClock.now
        await s.close()
        await #expect(throws: MusicServer.Failure.unreachable) { try await waiting.value }
        #expect(ContinuousClock.now - start < .seconds(5))
        #expect(await f.opened.count == 1)
        #expect(await f.commands().isEmpty)
    }

    /// Signed out while a question waits: it is not asked again over a new line.
    @Test func closedWhileAsking() async throws {
        let f = FakeMusic(), s = try server(f)
        try await s.check()
        await f.set(mute: ["player_queues/get"])
        let waiting = Task { try await s.firstEditable("q") }
        try await eventually("asked") { await f.commands().contains("player_queues/get") }
        await s.close()
        await #expect(throws: MusicServer.Failure.unreachable) { try await waiting.value }
        #expect(await f.opened.count == 1)
    }

    @Test func aDeadLine() async throws {
        let f = FakeMusic(), s = try server(f, timeout: .seconds(1))
        try await s.check()
        await f.drop()
        try await s.check()
        #expect(await f.opened.count == 2)
        // a change is not sent twice: nobody knows whether it was done
        await f.set(mute: ["player_queues/delete_item"])
        await #expect(throws: MusicServer.Failure.noAnswer) { try await s.remove("q", "i") }
        #expect(await f.commands().filter { $0 == "player_queues/delete_item" }.count == 1)
        // nor is that silent line used any longer
        try await s.check()
        #expect(await f.opened.count == 3)
        await s.close()
    }

    /// The question that finds a line dead is asked again over a new one, not over the dead line a second time.
    @Test func aLineThatDiedUnnoticed() async throws {
        let f = FakeMusic(), s = try server(f)
        try await s.check()
        await f.cut()
        try await s.check()
        #expect(await f.opened.count == 2)
        await s.close()
    }

    @Test func aLineThatBreaksWhileWaiting() async throws {
        let f = FakeMusic(), s = try server(f)
        await f.set(mute: ["player_queues/delete_item"])
        let waiting = Task { try await s.remove("q", "i") }
        try await eventually("asked") { await f.commands().contains("player_queues/delete_item") }
        await f.drop()
        await #expect(throws: MusicServer.Failure.unreachable) { try await waiting.value }
        #expect(await f.commands().filter { $0 == "player_queues/delete_item" }.count == 1)
        await s.close()
    }

    /// Through Home Assistant the server knows who asks: no token is sent, and every line asks for its own session.
    @Test func throughHomeAssistant() async throws {
        let f = FakeMusic(), sessions = Counter()
        let s = MusicServer(transport: f, timeout: .seconds(5)) {
            .init(url: URL(string: "wss://home.example/api/hassio_ingress/x/ws")!, headers: ["Cookie": "ingress_session=s\(await sessions.next())"])
        }
        try await s.check()
        await f.drop()
        try await s.check()
        #expect(await f.commands() == ["player_queues/all", "player_queues/all"])
        #expect(await f.cookies == ["ingress_session=s1", "ingress_session=s2"])
        // a user Home Assistant does not name
        await f.answer("player_queues/get", ["error_code": 20, "details": "Authentication required"])
        await #expect(throws: MusicServer.Failure.refused(20)) { try await s.firstEditable("q") }
        await s.close()
        let none = MusicServer(transport: f) { throw HAError.timeout }
        await #expect(throws: MusicServer.Failure.unreachable) { try await none.check() }
        #expect(await f.opened.count == 2)
    }

    private actor Counter {
        private var n = 0
        func next() -> Int { n += 1; return n }
    }

    /// Nobody asks any more: the line closes, and the next question opens a new one.
    @Test func restsWhenNobodyAsks() async throws {
        let f = FakeMusic()
        let s = MusicServer(transport: f, timeout: .seconds(5), idle: .milliseconds(200)) { .init(url: URL(string: "wss://home.example/ws")!) }
        try await s.check()
        try await eventually("closed") { await f.open == 0 }
        try await s.remove("q", "i")
        #expect(await f.opened.count == 2)
        #expect(await f.commands() == ["player_queues/all", "player_queues/delete_item"])
        await s.close()
    }

    /// Given up while Home Assistant is still asked for the way: no socket opens afterwards.
    @Test func closedWhileAskingForTheWay() async throws {
        let f = FakeMusic(), gate = Mailbox(), asked = Mailbox()
        let s = MusicServer(transport: f, timeout: .seconds(5)) {
            await asked.put("")
            _ = await gate.take()
            return .init(url: URL(string: "wss://home.example/ws")!)
        }
        let waiting = Task { try await s.check() }
        _ = await asked.take()
        await s.close()
        await gate.put("")
        await #expect(throws: MusicServer.Failure.unreachable) { try await waiting.value }
        #expect(await f.opened.isEmpty)
    }

    @Test func whatIsSent() async throws {
        let f = FakeMusic(), s = try server(f)
        try await s.move("q", "i", by: -2)
        try await s.move("q", "i", by: 0)
        try await s.remove("q", "i")
        let sent = await f.asked.dropFirst()
        #expect(sent.map { $0["args"] } == [.object(["queue_id": "q", "queue_item_id": "i", "pos_shift": -2]),
                                            .object(["queue_id": "q", "item_id_or_index": "i"])])
        await s.close()
    }

    @Test func whatCanBeChanged() async throws {
        let f = FakeMusic(), s = try server(f)
        for (answer, first) in [(["last_locked_index": 3, "current_index": 2], 4), (["last_locked_index": .null, "current_index": 2], 0),
                                (["current_index": 2, "index_in_buffer": 3], 4), (["current_index": 2], 3), ([:], 0)] as [(JSONObject, Int)] {
            await f.answer("player_queues/get", ["result": .object(answer)])
            #expect(try await s.firstEditable("q") == first, "\(answer)")
        }
        await f.answer("player_queues/get", ["result": .null]) // it does not know the queue
        #expect(try await s.firstEditable("q") == nil)
        await s.close()
    }

    @Test func titlesInParts() async throws {
        let f = FakeMusic(), s = try server(f)
        func row(_ n: Int, _ extra: JSONObject = [:]) -> JSONValue {
            .object(extra.merging(["queue_item_id": .string("i\(n)"), "name": .string("T\(n)"), "duration": 60]) { a, _ in a })
        }
        await f.answer("player_queues/items",
                       ["partial": true, "result": .array([row(1, ["image": .object(["path": "https://img.example/1", "remotely_accessible": true])])])],
                       ["result": .array([row(2, ["image": .object(["path": "/local/2", "remotely_accessible": false])]), .object(["name": "without id"])])])
        let t = try await s.titles("q", limit: 50, offset: 0)
        #expect(t.map(\.queueItemId) == ["i1", "i2"])
        #expect(t.map(\.image) == ["https://img.example/1", nil])
        await s.close()
    }

    @Test func theList() throws {
        func titles() -> [MusicAssistant.QueueItem] {
            ["a", "b", "c", "d"].compactMap { MusicServer.title(.object(["queue_item_id": .string($0), "name": .string($0)])) }
        }
        let e = MusicQueueEdit(start: 3, firstEditable: 4) // "a" is lined up next
        var t = titles()
        #expect(t.enumerated().map { e.allows($0, $1) } == [false, true, true, true])
        let down = try #require(e.move(&t, from: 1, to: 4))
        #expect(down == ("b", 2) && t.map(\.name) == ["a", "c", "d", "b"])
        t = titles()
        let up = try #require(e.move(&t, from: 3, to: 0)) // not before the held one
        #expect(up == ("d", -2) && t.map(\.name) == ["a", "d", "b", "c"])
        #expect(e.move(&t, from: 1, to: 2) == nil && e.move(&t, from: 0, to: 3) == nil && e.move(&t, from: 9, to: 0) == nil)
        #expect(e.remove(&t, at: 0) == nil && e.remove(&t, at: 1) == "d" && t.map(\.name) == ["a", "b", "c"])
        let none = MusicQueueEdit(start: 3, firstEditable: nil)
        #expect(!none.allows(3, t[2]) && none.remove(&t, at: 2) == nil)
        #expect(MusicQueueEdit(start: 3, firstEditable: 0).allows(0, t[0]))
    }
}

@MainActor
@Suite(.serialized)
struct MusicConnectionTests {
    private let old = "http://old.example:8095", new = "http://new.example:8095"

    private actor Store: DeviceSecretStore {
        var stored: HomeSession.DeviceSecrets?
        var broken = false
        init(_ s: HomeSession.DeviceSecrets?) { stored = s }
        func setBroken() { broken = true }
        func load() throws -> HomeSession.DeviceSecrets? {
            if broken { throw HAError("keychain", "locked") }
            return stored
        }
        func save(_ s: HomeSession.DeviceSecrets?) { stored = s }
    }

    private func managed(share: Bool, _ c: JSONObject, secrets: JSONObject = [:]) -> JSONValue {
        var d = SettingsWriteTests.globalDoc.object ?? [:]
        var set = d["settings"]?.object ?? [:]
        set["customization"] = .object(c)
        d["settings"] = .object(set)
        d["shareSecrets"] = .bool(share)
        d["secrets"] = .object(secrets)
        return .object(d)
    }

    private func start(_ ha: DemoHA, _ store: Store) async throws -> HomeSession {
        let s = try SettingsWriteTests().session(ha)
        s.secretStore = store
        s.deviceSecrets = try await store.load() ?? .init()
        await s.start()
        try await eventuallyMain("ready") { s.canSaveSettings && s.user != nil }
        return s
    }

    @Test func savedOnThisDevice() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setSystemData(HomeSession.globalKey, managed(share: false, ["maServerUrl": .string(old)]))
        let store = Store(.init(sentinelOrigin: "https://nvr.example", sentinelToken: "nvr", musicOrigin: old, musicToken: "o"))
        let s = try await start(ha, store)
        try await eventuallyMain("old one") { s.hasOwnMusicServer }
        #expect(await s.saveMusic(address: "new.example:8095/", token: "n"))
        #expect(s.settings.customization["maServerUrl"]?.string == new && s.settings.customization["maToken"]?.string == "n")
        #expect(await store.stored == .init(sentinelOrigin: "https://nvr.example", sentinelToken: "nvr", musicOrigin: new, musicToken: "n"))
        let doc = try #require(await ha.systemValue(HomeSession.globalKey))
        #expect(doc["settings"]?["customization"]?["maServerUrl"]?.string == new)
        #expect(!(try HAClient.encode(doc.object!)).contains("\"n\"")) // the token stays here
        #expect(await s.removeMusic())
        #expect(!s.hasOwnMusicServer)
        #expect(await store.stored == .init(sentinelOrigin: "https://nvr.example", sentinelToken: "nvr"))
        #expect(await ha.systemValue(HomeSession.globalKey)?["settings"]?["customization"]?["maServerUrl"] == .null)
        await s.stop()
    }

    @Test func sharedByTheAdmin() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setSystemData(HomeSession.globalKey, managed(share: true, [:], secrets: ["scryptedToken": "nvr"]))
        let s = try await start(ha, Store(nil))
        #expect(await s.saveMusic(address: new, token: "n"))
        #expect(await ha.systemValue(HomeSession.globalKey)?["secrets"] == .object(["scryptedToken": "nvr", "maToken": "n"]))
        #expect(s.hasOwnMusicServer)
        #expect(await s.removeMusic())
        #expect(await ha.systemValue(HomeSession.globalKey)?["secrets"] == .object(["scryptedToken": "nvr", "maToken": .null]))
        #expect(!s.hasOwnMusicServer)
        await s.stop()
    }

    @Test func withoutManagement() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        let store = Store(nil)
        let s = try await start(ha, store)
        #expect(await s.saveMusic(address: new, token: "n"))
        #expect(s.hasOwnMusicServer)
        let c = await ha.userValue(HomeSession.snapshotKey)?["customization"]
        #expect(c?["maServerUrl"]?.string == new && c?["maToken"] == nil)
        #expect(await s.removeMusic())
        #expect(!s.hasOwnMusicServer)
        await s.stop()
    }

    @Test func aLockedKeychainSavesNothing() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        let store = Store(nil)
        let s = try await start(ha, store)
        await store.setBroken()
        #expect(await !s.saveMusic(address: new, token: "n"))
        #expect(await !s.saveMusic(address: "ftp://x", token: "n"))
        #expect(await !s.saveMusic(address: new, token: ""))
        #expect(!s.hasOwnMusicServer)
        #expect(await ha.userValue(HomeSession.snapshotKey)?["customization"]?["maServerUrl"]?.string == nil)
        await s.stop()
    }

    @Test func theSameServerWithoutAScheme() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setSystemData(HomeSession.globalKey, managed(share: false, [:]))
        let s = try await start(ha, Store(nil))
        #expect(await s.saveMusic(address: new, token: "n"))
        // an admin types it in the web as people do
        await ha.setSystemData(HomeSession.globalKey, managed(share: false, ["maServerUrl": "new.example:8095"]))
        try await eventuallyMain("read") { s.settings.customization["maServerUrl"]?.string == "new.example:8095" }
        #expect(s.hasOwnMusicServer)
        await ha.setSystemData(HomeSession.globalKey, managed(share: false, ["maServerUrl": "https://new.example:8095"]))
        try await eventuallyMain("another server") { !s.hasOwnMusicServer }
        await s.stop()
    }

    @Test func aLockedKeychainRemovesNothing() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        let store = Store(nil)
        let s = try await start(ha, store)
        #expect(await s.saveMusic(address: new, token: "n"))
        await store.setBroken()
        #expect(await !s.removeMusic())
        #expect(s.hasOwnMusicServer)
        await s.stop()
    }

    @Test func theForm() async throws {
        let f = FakeMusic(), form = MusicSetupForm()
        let server = { MusicServer(address: $0, token: $1, transport: f, timeout: .seconds(5)) }
        #expect(!form.complete)
        form.address = "music.example:8095"
        form.token = " bad "
        #expect(form.complete)
        await form.test(server)
        #expect(form.probe == .failed(.tokenRefused))
        form.token = " good "
        #expect(form.probe == .idle) // the answer was for another token
        await form.test(server)
        #expect(form.probe == .ok)
        var saved: [String] = []
        #expect(await form.save { saved = [$0, $1]; return true })
        #expect(saved == ["music.example:8095", "good"])
        await f.set(reachable: false)
        await form.test(server)
        #expect(form.probe == .failed(.unreachable))
    }

    @Test func theUsualAddress() {
        func at(_ s: String) -> String { MusicSetupForm.suggestion(homeAssistant: URL(string: s)) }
        #expect(at("http://192.168.1.10:8123") == "http://192.168.1.10:8095")
        #expect(at("http://homeassistant.local:8123") == "http://homeassistant.local:8095")
        #expect(at("https://172.20.0.4") == "http://172.20.0.4:8095")
        for away in ["https://home.example", "http://172.32.0.4", "http://8.8.8.8"] { #expect(at(away) == "", "\(away)") }
        #expect(MusicSetupForm.suggestion(homeAssistant: nil) == "")
    }

    @Test func nothingAfterSignOut() async throws {
        let s = try HomeSession.demo(.de)
        await s.start()
        try await eventuallyMain("loaded") { s.loaded && s.registries != nil }
        await s.close()
        #expect(await s.musicFirstEditable("media_player.bedroom_speaker") == nil)
    }

    /// The whole way against the demo's server.
    @Test func theDemoQueueCanBeChanged() async throws {
        let s = try HomeSession.demo(.de)
        await s.start()
        try await eventuallyMain("loaded") { s.loaded && s.registries != nil }
        #expect(!s.hasOwnMusicServer) // nothing is set up
        let player = "media_player.bedroom_speaker"
        let q = try #require(try await s.musicQueue(player, titles: 50, offset: 3))
        let id = try #require(q.queueId)
        var titles = try #require(q.items)
        let first = try #require(await s.musicFirstEditable(id))
        #expect(first >= 3)
        let edit = MusicQueueEdit(start: 3, firstEditable: first)
        let moved = try #require(edit.move(&titles, from: first - 3, to: 5))
        await s.musicMove(id, moved.item, by: moved.by)
        let gone = try #require(edit.remove(&titles, at: 6))
        await s.musicRemove(id, gone)
        let after = try #require(try await s.musicQueue(player, titles: 50, offset: 3)?.items)
        #expect(after.map(\.queueItemId) == titles.map(\.queueItemId))
        #expect(s.notices.isEmpty)
        // the title that plays cannot be removed
        let playing = try #require(q.current?.queueItemId)
        await s.musicRemove(id, playing)
        #expect(s.notices.map(\.key) == ["glas.music.queue.locked"])
        await s.stop()
    }

    /// Which app of Home Assistant is taken, and that nothing but Home Assistant itself is ever addressed.
    @Test func theAppThatRuns() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        let s = try await start(ha, Store(nil))
        let good = DemoHA.musicPath, beta = "d5369777_music_assistant_beta"
        for (apps, path) in [
            ([(MusicApp.official, "started", good)], good),
            ([(MusicApp.official, "stopped", good), (beta, "started", "/api/hassio_ingress/beta/")], "/api/hassio_ingress/beta/"),
            ([("a0d7b954_ssh", "started", good)], nil),
            ([(MusicApp.official, "started", "//evil.example/")], nil),
            ([(MusicApp.official, "started", "/api/hassio_ingress/../x/")], nil),
            ([], nil),
        ] as [([(String, String, String)], String?)] {
            await ha.setMusicApps(apps.map { (slug: $0.0, state: $0.1, path: $0.2) })
            let door = try? await MusicApp(s.client).door()
            #expect(door?.url.absoluteString == path.map { "wss://demo.invalid\($0)ws" }, "\(apps)")
            #expect(door?.token == nil && door?.headers == path.map { _ in ["Cookie": "ingress_session=" + DemoHA.token] }, "\(apps)")
        }
        #expect(await s.musicFirstEditable("media_player.bedroom_speaker") == nil) // the list is only read then
        #expect(s.notices.isEmpty)
        // none is remembered for a while, a found one is not
        let app = MusicApp(s.client)
        await #expect(throws: MusicServer.Failure.absent) { try await app.door() }
        await ha.setMusicApps([(slug: MusicApp.official, state: "started", path: good)])
        await #expect(throws: MusicServer.Failure.absent) { try await app.door() }
        await s.stop()
    }

    /// A server of one's own goes first, and the way through Home Assistant is back once it is removed.
    @Test func theOwnServerFirst() async throws {
        let s = try await start(DemoHA(home: try DemoHome.load()), Store(nil))
        let id = "media_player.bedroom_speaker"
        try await eventuallyMain("states") { s.loaded }
        #expect(await s.musicFirstEditable(id) != nil)
        #expect(await s.saveMusic(address: new, token: "n"))
        #expect(await s.musicFirstEditable(id) == nil) // the demo has no such server
        #expect(await s.removeMusic())
        #expect(await s.musicFirstEditable(id) != nil)
        await s.stop()
    }
}
