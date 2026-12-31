import Foundation
import Testing
@testable import HAPulseKit
import HAPulsePush

/// A server that answers with what the test gives it and keeps what it was asked.
private actor FakeRest: HARest {
    struct Asked: Equatable { var line: String; var token: String; var body: JSONValue? }
    private(set) var asked: [Asked] = []
    private var answers: [(status: Int, body: String)]
    init(_ answers: [(status: Int, body: String)]) { self.answers = answers }

    func send(_ method: String, _ path: String, at base: URL, token: String, type: String?, body: Data?) async throws -> (status: Int, body: Data) {
        asked.append(.init(line: "\(method) \(base.appendingPathComponent(path).absoluteString)", token: token,
                           body: body.flatMap { try? JSONDecoder().decode(JSONValue.self, from: $0) }))
        guard !answers.isEmpty else { throw URLError(.cannotConnectToHost) }
        let a = answers.removeFirst()
        return (a.status, Data(a.body.utf8))
    }
}

/// A service whose saves the test can refuse.
private actor FakeService: PushService {
    var refuses = false
    private(set) var saves: [JSONObject] = []
    private var prefs = Push.Prefs()
    private(set) var messages: [Push.Message] = []
    func keep(_ m: [Push.Message]) { messages = m }
    var problem: Push.Problem?
    func refuse(_ on: Bool) { refuses = on }
    func fail(_ p: Push.Problem?) { problem = p }
    func live(device id: String, start token: String) async throws {}
    func live(device id: String, card: String, token: String) async throws {}
    func mine() async throws -> Push.Mine {
        if let problem { throw problem }
        return .init(prefs: prefs, devices: [], messages: messages)
    }
    func save(_ changes: JSONObject) async throws -> Push.Prefs {
        saves.append(changes)
        if refuses { throw Push.Problem.failed }
        prefs = Push.Prefs(.object(prefs.json.merging(changes) { $1 }))
        return prefs
    }
    func register(_ device: Push.Registration) async throws {}
    func forget(device id: String) async throws {}
    func test(device id: String) async throws -> Push.TestResult { .ok }
    func take(note id: String) async throws { if let problem { throw problem } }
    func read(messages ids: [String]) async throws {
        if let problem { throw problem }
        for i in messages.indices where ids.contains(messages[i].id) { messages[i].read = true }
    }
    func delete(message id: String) async throws {
        if let problem { throw problem }
        messages.removeAll { $0.id == id }
    }
    func quietRainToday() async throws { if let problem { throw problem } }
    func overview() async throws -> Push.Overview { throw problem ?? .failed }
}

@Suite struct PushNoteTests {
    @Test func readsWhatTheServiceSends() throws {
        // as `apps/push/src/payload.ts` writes it
        let hp: [String: Any] = ["v": 1, "kind": "ring", "id": "ring-1", "at": 1_798_300_000_000.0, "entityId": "binary_sensor.klingel", "cameraId": "7",
                                 "lockEntity": "lock.haustuer", "replyEntity": "select.klingel", "replies": ["Komme gleich", "Paket bitte abstellen"],
                                 "picture": "https://haus.example.org/push/api/picture/abc", "live": true, "noPicture": "Es klingelt."]
        let note = try #require(PushNote.read(["aps": ["alert": "x"], "hp": hp]))
        #expect(note.kind == .ring && note.replies?.count == 2 && note.date.timeIntervalSince1970 == 1_798_300_000)
        #expect(note.pictureURL()?.absoluteString == "https://haus.example.org/push/api/picture/abc")
        #expect(note.pictureURL(live: true)?.absoluteString == "https://haus.example.org/push/api/picture/abc/live")
        #expect(PushNote.read(note.userInfo) == note)
        #expect(PushAction.of(note) == [.open, .reply(0), .reply(1), .live])
        #expect(note.category == "ring")
    }

    @Test func foreignAndNewerNotesDoNotHarm() {
        #expect(PushNote.read([:]) == nil)
        #expect(PushNote.read(["hp": "x"]) == nil)
        #expect(PushNote.read(["hp": ["kind": "volcano", "id": "1", "at": 1]]) == nil)
        var n = PushNote(kind: .ring, id: "1", at: 0)
        for bad in ["file:///etc/passwd", "ftp://x/y", "https://", "", "abc"] {
            n.picture = bad
            #expect(n.pictureURL() == nil, "\(bad)")
        }
    }

    @Test func buttonsFitWhatIsThere() {
        func note(_ k: PushNote.Kind, _ change: (inout PushNote) -> Void = { _ in }) -> PushNote {
            var n = PushNote(kind: k, id: "1", at: 0)
            change(&n)
            return n
        }
        #expect(PushAction.of(note(.ring)).isEmpty)
        #expect(PushAction.of(note(.ring) { $0.replies = ["a"] }).isEmpty) // nothing to send it to
        #expect(PushAction.of(note(.leak)) == [.take])
        #expect(PushAction.of(note(.leak) { $0.areaId = "bad" }) == [.take, .show])
        #expect(PushAction.of(note(.leak) { $0.areaId = "bad"; $0.done = true }).isEmpty)
        #expect(PushAction.of(note(.ring) { $0.lockEntity = "lock.x"; $0.cameraId = "1"; $0.done = true }) == [.live])
        #expect(PushAction.of(note(.rain)) == [.show, .notToday])
        for a in [PushAction.open, .live, .reply(0), .reply(1), .take, .show, .notToday] { #expect(PushAction(id: a.id) == a) }
        // a button carries its words: they are said, also when the doorbell's replies have changed since
        var ring = note(.ring) { $0.replyEntity = "select.x"; $0.replies = ["Neu", "Paket, bitte. Danke"] }
        #expect(PushAction.reply(1).buttonID(ring) == "reply.1.Paket, bitte. Danke" && PushAction.open.buttonID(ring) == "open")
        #expect(PushAction.reply(5).buttonID(ring) == "reply.5" && PushAction(id: "reply.1.Paket, bitte. Danke") == .reply(1))
        #expect(PushAction.pressed("reply.1.Paket, bitte. Danke", &ring) == .reply(0) && ring.replies == ["Paket, bitte. Danke"])
        ring.replies = ["Neu"]
        #expect(PushAction.pressed("reply.0.Alt", &ring) == .reply(0) && ring.replies == ["Alt"])
        ring.replies = ["Neu"]
        #expect(PushAction.pressed("reply.0", &ring) == .reply(0) && PushAction.pressed("open", &ring) == .open && ring.replies == ["Neu"])
        #expect(PushAction(id: "reply.x") == nil && PushAction(id: "com.apple.UNNotificationDefaultActionIdentifier") == nil)
    }
}

@Suite struct PushHTTPTests {
    private let base = PushHTTP.base(origin: "https://haus.example.org")!
    private func http(_ answers: [(status: Int, body: String)]) -> (PushHTTP, FakeRest) {
        let rest = FakeRest(answers)
        return (PushHTTP(base: base, rest: rest) { "token-1" }, rest)
    }

    @Test func asksAndReads() async throws {
        let (service, rest) = http([
            (200, #"{"prefs":{"ring":true,"ringSound":"off","person":true},"devices":[{"id":"a","name":"iPad von Lena","model":"ipad","user":"Lena","state":"denied","seenAt":5}],"messages":[{"id":"m2","from":"Lena","text":"Zwei\nZeilen","at":7,"read":false},{"id":"","text":"x"},{"id":"m1"}],"state":{"home":"connected"}}"#),
            (200, #"{"prefs":{"rain":false}}"#), (204, ""), (200, #"{"ok":false,"reason":"lost"}"#), (200, #"{"ok":true}"#), (204, ""), (204, ""), (204, ""), (204, ""), (204, ""),
            (200, #"{"state":{"home":"off"},"key":{"production":false,"sandbox":true},"last":{"at":9,"kind":"ring"},"problem":null,"devices":[]}"#)])
        let mine = try await service.mine()
        #expect(mine.prefs.ringSound == .off && mine.prefs.person && mine.prefs.waste)
        #expect(mine.devices == [.init(id: "a", name: "iPad von Lena", pad: true, user: "Lena", state: .denied, seenAt: 5)])
        #expect(mine.messages == [.init(id: "m2", from: "Lena", text: "Zwei\nZeilen", at: 7, read: false)])
        #expect(try await service.save(["rain": false]).rain == false)
        try await service.forget(device: "a")
        #expect(try await service.test(device: "a") == .lost)
        #expect(try await service.test(device: "a") == .ok)
        try await service.take(note: "leak-1")
        try await service.live(device: "a", start: "ab12")
        try await service.live(device: "a", card: "oven-1", token: "")
        try await service.read(messages: ["m2"])
        try await service.delete(message: "m2")
        let o = try await service.overview()
        #expect(!o.homeConnected && o.hasKey && o.lastAt == 9 && !o.problem)
        let asked = await rest.asked
        #expect(asked.map(\.line) == ["GET", "PUT", "DELETE", "POST", "POST", "POST", "PUT", "PUT", "PUT", "DELETE", "GET"].enumerated().map { i, m in
            "\(m) https://haus.example.org/push/api/\(["me", "prefs", "device", "test", "test", "action", "live", "live", "message", "message", "admin"][i])"
        })
        #expect(asked.allSatisfy { $0.token == "token-1" })
        #expect(asked[2].body == ["id": "a"] && asked[5].body == ["action": "take", "note": "leak-1"] && asked[0].body == nil)
        #expect(asked[6].body == ["id": "a", "start": "ab12"] && asked[7].body == ["id": "a", "card": "oven-1", "token": ""])
        #expect(asked[8].body == ["read": ["m2"]] && asked[9].body == ["id": "m2"])
    }

    @Test func tellsApartWhatWentWrong() async {
        func problem(_ status: Int, _ body: String) async -> Push.Problem? {
            let (service, _) = http([(status, body)])
            do { _ = try await service.mine(); return nil } catch { return error as? Push.Problem }
        }
        #expect(await problem(200, "<!doctype html><html></html>") == .absent) // HAPulse's own page
        #expect(await problem(404, "<html>nginx</html>") == .absent)
        #expect(await problem(405, "") == .absent)
        #expect(await problem(404, #"{"error":"unknown_device"}"#) == .failed)
        #expect(await problem(404, #"{"error":"over"}"#) == .over)
        #expect(await problem(401, #"{"error":"unauthorized"}"#) == .signedOut)
        #expect(await problem(502, "<html>bad gateway</html>") == .failed)
        #expect(await problem(200, "{}") == .failed)
        let (offline, _) = http([])
        await #expect(throws: Push.Problem.failed) { try await offline.mine() }
        let signedOut = PushHTTP(base: base, rest: FakeRest([])) { throw HAError("signed_out", "x") }
        await #expect(throws: Push.Problem.signedOut) { try await signedOut.mine() }
    }

    @Test func theAddress() {
        #expect(HAPulseOrigin.find(override: "", fromSettings: "https://haus.example.org/x") == "https://haus.example.org")
        #expect(HAPulseOrigin.find(override: nil, fromSettings: "http://192.0.2.5:8080", httpAllowed: false) == nil)
        #expect(HAPulseOrigin.find(override: "http://192.0.2.5:8080", fromSettings: nil, httpAllowed: false) == "http://192.0.2.5:8080")
        #expect(base.absoluteString == "https://haus.example.org/push/api/")
    }
}

@MainActor
@Suite struct PushStoreTests {
    @Test func aSwitchMovesAtOnceAndGoesBackWhenRefused() async {
        let service = FakeService(), store = PushStore()
        #expect(store.change(service) { $0.rain = false } == nil) // nothing known yet
        await store.load(service)
        #expect(store.phase == .ready && store.prefs.rain)
        let first = store.change(service) { $0.rain = false }
        #expect(!store.prefs.rain)
        await first?.value
        #expect(!store.prefs.rain && !store.saveFailed)
        await service.refuse(true)
        let second = store.change(service) { $0.waste = false }
        #expect(!store.prefs.waste)
        await second?.value
        #expect(store.prefs.waste && !store.prefs.rain && store.saveFailed)
        await service.refuse(false)
        // two quick ones, each only with its own change
        store.change(service) { $0.ring = false }
        await store.change(service) { $0.person = true }?.value
        #expect(!store.prefs.ring && store.prefs.person && !store.saveFailed)
        #expect(await service.saves.suffix(2) == [["ring": false], ["person": true]])
        #expect(store.change(service) { _ in } == nil)
    }

    @Test func absentIsNotFailed() async {
        let service = FakeService(), store = PushStore()
        await service.fail(.failed)
        await store.load(service)
        #expect(store.phase == .failed)
        await service.fail(.absent)
        await store.load(service)
        #expect(store.phase == .absent)
        await service.fail(nil)
        await store.load(service)
        #expect(store.phase == .ready)
        await service.fail(.failed) // what is on screen stays
        await store.load(service)
        #expect(store.phase == .ready)
        await store.load(nil)
        #expect(store.phase == .absent)
        store.reset()
        #expect(store.phase == .unknown)
    }
}

@MainActor
@Suite struct PushMessagesTests {
    private func message(_ id: String, _ at: Double, read: Bool = false) -> Push.Message { .init(id: id, from: "Lena", text: id, at: at, read: read) }

    @Test func readAndDeletedAtOnceAndBackWhenRefused() async {
        let service = FakeService(), store = PushStore()
        await service.keep([message("c", 3), message("b", 2), message("a", 1, read: true)])
        await store.load(service, owner: "lena")
        #expect(store.messages.map(\.id) == ["c", "b", "a"])
        let first = store.markRead(service, ["c", "a", "x"]) // "b" was not on screen
        #expect(store.messages.map(\.read) == [true, false, true])
        await first?.value
        #expect(await service.messages.map(\.read) == [true, false, true])
        #expect(store.markRead(service, ["c", "a"]) == nil)
        await service.fail(.failed)
        await store.markRead(service, ["b"])?.value
        #expect(store.messages.map(\.read) == [true, false, true])
        #expect(await !store.delete(service, "b"))
        #expect(store.messages.map(\.id) == ["c", "b", "a"]) // at its old place
        await service.fail(nil)
        #expect(await store.delete(service, "b"))
        #expect(store.messages.map(\.id) == ["c", "a"])
        #expect(await service.messages.map(\.id) == ["c", "a"])
        #expect(await !store.delete(service, "b"))
    }

    @Test func anAnswerOnItsWayBringsNothingBack() async {
        let service = FakeService(), store = PushStore()
        let all = [message("b", 2), message("a", 1)]
        await service.keep(all)
        await store.load(service, owner: "lena")
        await store.delete(service, "a")
        await store.markRead(service, ["b"])?.value
        await service.keep(all) // what the service answered a moment ago
        await store.load(service, owner: "lena")
        #expect(store.messages == [message("b", 2, read: true)])
    }

    @Test func anotherPersonSeesNothingOfThem() async {
        let service = FakeService(), store = PushStore()
        await service.keep([message("a", 1)])
        await store.load(service, owner: "lena")
        #expect(store.messages.count == 1 && store.owner == "lena")
        await service.fail(.failed) // what is on screen stays
        await store.load(service, owner: "lena")
        #expect(store.messages.count == 1)
        await store.load(service, owner: "paul")
        #expect(store.messages.isEmpty && store.owner == "paul" && store.phase == .failed)
    }

    @Test func theDemoHasSome() async throws {
        let service = DemoPush(locale: .de)
        let before = try await service.mine().messages
        #expect(before.count == 4 && before.map(\.read) == [false, true, true, true] && before.map(\.at) == before.map(\.at).sorted(by: >))
        try await service.read(messages: [before[0].id])
        try await service.delete(message: before[1].id)
        #expect(try await service.mine().messages.map(\.read) == [true, true, true])
    }
}

@Suite struct PushRegistrationTests {
    private func registration(_ id: String = "device-0001") -> Push.Registration {
        .init(id: id, token: "abcd", sandbox: true, name: "iPhone von Lena", pad: false, permission: .allowed, critical: false, locale: "de-DE",
              origin: "https://haus.example.org")
    }

    @Test func onlyWhenSomethingChangedOrADayPassed() throws {
        let suite = "push-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let r = PushRegistration(defaults: defaults)
        let now = Date(timeIntervalSince1970: 1_798_300_000)
        var me = registration(r.deviceID)
        #expect(r.deviceID == me.id && me.id.count == 36)
        #expect(r.isDue(me, user: "1", now: now))
        r.noteTold(me, user: "1", now: now)
        #expect(r.origin == "https://haus.example.org")
        #expect(!r.isDue(me, user: "1", now: now.addingTimeInterval(3600)))
        #expect(r.isDue(me, user: "1", now: now.addingTimeInterval(86_400)))
        #expect(r.isDue(me, user: "1", now: now.addingTimeInterval(-60))) // the clock was set back
        #expect(r.isDue(me, user: "2", now: now))
        me.permission = .denied
        #expect(r.isDue(me, user: "1", now: now))
        let ring = PushNote(kind: .ring, id: "", at: 0)
        #expect(r.ring == nil && !r.noteRing(nil) && r.noteRing(ring) && !r.noteRing(ring) && r.ring == ring)
        r.forget()
        #expect(r.ring == nil)
        #expect(r.origin == nil && r.isDue(registration(r.deviceID), user: "1", now: now) && r.deviceID == me.id)
    }

    @Test func whichOfApplesServers() {
        func profile(_ entitlement: String) -> Data {
            // a signed file: the list stands between other bytes
            Data([0x30, 0x82, 0xFF, 0x00]) + Data("""
            <?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0"><dict><key>Entitlements</key><dict>\(entitlement)</dict></dict></plist>
            """.utf8) + Data([0xFF, 0xA0, 0x82])
        }
        #expect(PushRegistration.isSandbox(profile: profile("<key>aps-environment</key><string>development</string>")))
        #expect(!PushRegistration.isSandbox(profile: profile("<key>aps-environment</key><string>production</string>")))
        #expect(!PushRegistration.isSandbox(profile: profile("")))
        #expect(!PushRegistration.isSandbox(profile: Data("broken".utf8)))
        #expect(!PushRegistration.isSandbox(profile: nil)) // from the App Store
    }
}

@Suite struct PushRouteTests {
    private let now = Date(timeIntervalSince1970: 1_798_300_000)
    private func note(_ k: PushNote.Kind, ago: Double = 20, _ change: (inout PushNote) -> Void = { _ in }) -> PushNote {
        var n = PushNote(kind: k, id: "n", at: (now.timeIntervalSince1970 - ago) * 1000)
        change(&n)
        return n
    }

    @Test func ring() {
        let full: (inout PushNote) -> Void = { $0.entityId = "binary_sensor.k"; $0.cameraId = "7"; $0.lockEntity = "lock.h" }
        let at = Int64(note(.ring).at)
        #expect(PushRoute.of(note(.ring, full), now: now) == .ring(doorbell: "binary_sensor.k", at: at, open: false))
        #expect(PushRoute.of(note(.ring, full), .open, now: now) == .ring(doorbell: "binary_sensor.k", at: at, open: true))
        #expect(PushRoute.of(note(.ring, full), .live, now: now) == .camera("7", at: nil, event: nil))
        // an hour later: the recording, and "Öffnen" does not go straight to Face ID any more
        let old = note(.ring, ago: 3600, full)
        #expect(PushRoute.of(old, now: now) == .camera("7", at: old.at - 10_000, event: nil))
        #expect(PushRoute.of(old, .open, now: now) == .ring(doorbell: "binary_sensor.k", at: Int64(old.at), open: false))
        #expect(PushRoute.of(note(.ring, ago: 3600) { $0.entityId = "binary_sensor.k" }, now: now) == .rings)
        // somebody has opened already
        #expect(PushRoute.of(note(.ring) { full(&$0); $0.done = true }, now: now) == .camera("7", at: Double(at) - 10_000, event: nil))
    }

    @Test func others() {
        #expect(PushRoute.of(note(.leak) { $0.areaId = "bad" }, now: now) == .room("bad"))
        #expect(PushRoute.of(note(.smoke), now: now) == .security)
        #expect(PushRoute.of(note(.alarm) { $0.areaId = "bad" }, now: now) == .security)
        #expect(PushRoute.of(note(.rain), .show, now: now) == .windows)
        #expect(PushRoute.of(note(.waste), now: now) == .overview)
        #expect(PushRoute.of(note(.fault) { $0.entityId = "binary_sensor.f" }, now: now) == .detail("binary_sensor.f"))
        #expect(PushRoute.of(note(.person), now: now) == nil && PushRoute.of(note(.test), now: now) == nil)
        #expect(PushRoute.of(note(.message), now: now) == .message("n") && PushAction.of(note(.message)).isEmpty)
    }

    @Test func buttonsWithoutTheApp() async {
        let home = URL(string: "https://ha.example.org")!
        let ring = note(.ring) { $0.replyEntity = "select.k"; $0.replies = ["Komme gleich", "Paket"] }
        let rest = FakeRest([(200, "[]"), (400, "{}")])
        let buttons = PushButtons(rest: rest)
        #expect(await buttons.perform(.reply(1), ring, home: home, token: "t", service: nil))
        #expect(await rest.asked == [.init(line: "POST https://ha.example.org/api/services/select/select_option", token: "t",
                                           body: ["entity_id": "select.k", "option": "Paket"])])
        #expect(await !buttons.perform(.reply(0), ring, home: home, token: "t", service: nil)) // refused
        #expect(await !buttons.perform(.reply(0), ring, home: home, token: "t", service: nil)) // no answer
        #expect(await !buttons.perform(.reply(2), ring, home: home, token: "t", service: nil)) // no such reply, nothing sent
        #expect(await rest.asked.count == 3)
        let garage = FakeRest([(200, "[]"), (500, "")])
        #expect(await PushButtons(rest: garage).close("cover.garage", home: home, token: "t"))
        #expect(await garage.asked == [.init(line: "POST https://ha.example.org/api/services/cover/close_cover", token: "t", body: ["entity_id": "cover.garage"])])
        #expect(await !PushButtons(rest: garage).close("cover.garage", home: home, token: "t"))
        #expect(await !PushButtons(rest: garage).close("lock.front", home: home, token: "t")) // only covers
        #expect(await garage.asked.count == 2)
        let service = FakeService()
        #expect(await buttons.perform(.take, note(.leak), home: home, token: "t", service: service))
        await service.fail(.over) // dry again meanwhile: nothing to do any more
        #expect(await buttons.perform(.take, note(.leak), home: home, token: "t", service: service))
        await service.fail(.failed)
        #expect(await !buttons.perform(.take, note(.leak), home: home, token: "t", service: service))
        #expect(await !buttons.perform(.notToday, note(.rain), home: home, token: "t", service: service))
        #expect(await !buttons.perform(.notToday, note(.rain), home: home, token: "t", service: nil))
    }
}

@Suite struct PushWordsTests {
    private let de = Localizer(locale: .de)

    @Test func whatThePageOffers() {
        func e(_ id: String, _ kind: String? = nil) -> HAEntity {
            HAEntity(entityId: id, state: "off", attributes: kind.map { ["device_class": .string($0)] } ?? [:], context: [:], lastChangedMs: 0, lastUpdatedMs: 0)
        }
        #expect(PushOffers.dangers([e("binary_sensor.a", "moisture"), e("alarm_control_panel.x"), e("binary_sensor.b", "smoke"), e("sensor.c", "gas")])
            == [.smoke, .leak, .alarm])
        #expect(PushOffers.dangers([e("binary_sensor.a", "carbon_monoxide")]) == [.gas])
        #expect(PushOffers.dangers([e("binary_sensor.a", "door")]).isEmpty)
        #expect(PushOffers.hasRain([e("weather.home"), e("binary_sensor.w", "window")]))
        #expect(!PushOffers.hasRain([e("weather.home"), e("binary_sensor.w", "door")]))
        #expect(PushText.dangers([.smoke, .leak, .alarm], de) == "Rauch, Wasser und Alarm")
        #expect(PushText.person(["Pool"], de) == "Pool, nur wenn niemand zu Hause ist")
        #expect(PushText.person(["A", "B", "C"], de) == "Nur wenn niemand zu Hause ist")
        #expect(PushText.deviceName(pad: false, person: "Lena Muster", de) == "iPhone von Lena")
        #expect(PushText.deviceName(pad: true, person: nil, de) == "iPad")
        #expect(PushText.deviceName(pad: true, person: "Lena", Localizer(locale: .en)) == "Lena’s iPad")
    }

    @Test func twoRepliesFit() {
        let options = ["Komme gleich", "Paket", "Moment"]
        #expect(PushText.replies(options, off: []).map(\.on) == [true, true, false])
        #expect(PushText.replies(options, off: ["Komme gleich"]).map(\.on) == [false, true, true])
        var off = PushText.setReply("Moment", on: true, options: options, off: ["alt"])
        #expect(PushText.replies(options, off: off).map(\.on) == [true, false, true] && off == ["alt", "Paket"])
        off = PushText.setReply("Komme gleich", on: false, options: options, off: off)
        #expect(PushText.replies(options, off: off).map(\.on) == [false, false, true])
    }

    @Test func theLargeView() {
        let start = Date(timeIntervalSince1970: 1_798_300_800) // 27.12.2026, 16:00 UTC
        var leak = PushNote(kind: .leak, id: "1", at: start.timeIntervalSince1970 * 1000)
        #expect(PushWords.since(leak, now: start.addingTimeInterval(40.4), de) == "Seit 40 Sekunden nass")
        #expect(PushWords.since(leak, now: start.addingTimeInterval(119), de) == "Seit 1 Minute nass")
        #expect(PushWords.since(leak, now: start.addingTimeInterval(7300), de) == "Seit 2 Stunden nass")
        #expect(PushWords.since(leak, now: start.addingTimeInterval(-3), de) == "Seit 1 Sekunde nass")
        #expect(PushWords.dry(leak, de) == nil)
        leak.dry = ["Küche", "Neues Bad"]
        #expect(PushWords.dry(leak, de) == "Küche und Neues Bad trocken")
        var rain = PushNote(kind: .rain, id: "1", at: leak.at)
        #expect(PushWords.rain(rain, now: start, de).isEmpty)
        rain.rainFrom = leak.at
        rain.rain = [0, 1, 4, 2]
        let bars = PushWords.rain(rain, now: start.addingTimeInterval(600), de, timeZone: TimeZone(identifier: "Europe/Berlin")!)
        #expect(bars.map(\.height) == [0, 0.25, 1, 0.5])
        #expect(bars.map(\.label) == ["Jetzt", nil, nil, "20 Uhr"])
        rain.rain = [0.5]
        #expect(PushWords.rain(rain, now: start, de).first?.height == 0.25) // a drizzle stays small
    }

    @Test func buttons() {
        var ring = PushNote(kind: .ring, id: "1", at: 0)
        ring.replies = ["Komme gleich", "Paket bitte abstellen"]
        #expect([PushAction.open, .reply(0), .reply(1), .live].map { PushWords.action($0, ring, de) } == ["Öffnen", "Komme gleich", "Paket bitte abstellen", "Live ansehen"])
        #expect([PushAction.reply(0), .reply(1)].map { PushWords.symbol($0, ring) } == ["text.bubble", "shippingbox"])
        var leak = PushNote(kind: .leak, id: "1", at: 0)
        #expect(PushWords.action(.show, leak, de) == "Raum ansehen")
        leak.room = "Waschküche"
        #expect(PushWords.action(.show, leak, de) == "Waschküche ansehen")
    }

    /// Every text of the pages in every language.
    @Test func allLanguages() {
        for locale in AppLocale.allCases {
            let l = Localizer(locale: locale)
            #expect(l.t("notify.demo.smoke", ["room": "X"]).contains("X") && l.t("notify.device.name", ["device": "iPhone", "name": "X"]).contains("iPhone"))
            for s in ["active", "denied", "unasked", "lost"] { #expect(!l.t("notify.device.\(s)").hasPrefix("notify."), "\(locale) \(s)") }
            for s in ["sent", "denied", "lost", "key", "apple", "failed"] { #expect(!l.t("notify.test.\(s)").hasPrefix("notify."), "\(locale) \(s)") }
            for s in Push.Sound.allCases { #expect(!l.t("notify.ring.sound.\(s.rawValue)").hasPrefix("notify.")) }
        }
    }
}

@MainActor
@Suite struct PushDemoTests {
    @Test func samplesFromTheDemoHome() async throws {
        var home = PushSample.Home()
        #expect(PushSample.kinds.allSatisfy { PushSample.make($0, home, now: Date(), Localizer(locale: .de)) == nil })
        home.doorbell = .init(id: "b", name: "Klingel Haustür", entityId: "binary_sensor.b", cameraId: "1", quickReplyEntity: "select.b", lockEntity: "lock.f", autoCloseSec: 120)
        home.replies = ["Komme gleich", "Paket", "Moment"]
        home.dangers = [.leak: ("binary_sensor.w", "Wassersensor Bad", "bathroom", "Bad")]
        home.dry = ["Küche"]
        home.windows = ["Bad", "Büro"]
        home.bin = "Papiertonne"
        let l = Localizer(locale: .de), now = Date()
        let ring = try #require(PushSample.make(.ring, home, now: now, l))
        #expect(ring.title == "Klingel Haustür" && ring.body == "Es klingelt." && ring.level == .timeSensitive)
        #expect(PushAction.of(ring.note) == [.open, .reply(0), .reply(1), .live])
        let leak = try #require(PushSample.make(.leak, home, now: now, l))
        #expect(leak.title == "Wasser: Bad" && leak.body == "Wassersensor Bad meldet Nässe." && leak.note.dry == ["Küche"] && leak.level == .critical)
        #expect(PushSample.make(.rain, home, now: now, l)?.title.hasSuffix("2 Fenster offen") == true)
        #expect(PushSample.make(.waste, home, now: now, l)?.body == "Wird morgen abgeholt.")
        #expect(PushSample.make(.smoke, home, now: now, l) == nil)
        #expect(PushSample.isSample(leak.note) && !PushSample.isSample(PushNote(kind: .leak, id: "leak-4711", at: 0)))
        let taken = PushSample.settled(leak.note, title: leak.title, by: "Alice", now: now, l)
        #expect(taken.body == "Alice kümmert sich darum." && taken.note.id == leak.note.id && PushAction.of(taken.note).isEmpty)
        let opened = PushSample.settled(ring.note, title: ring.title, by: "Alice", now: now, l)
        #expect(opened.body.hasPrefix("Alice hat geöffnet, ") && PushAction.of(opened.note) == [.live] && opened.level == .passive)
    }

    @Test func aTappedNotificationOpensTheRingWindow() throws {
        let d = try #require(UserDefaults(suiteName: "push.ring.test"))
        defer { d.removePersistentDomain(forName: "push.ring.test") }
        let state = DoorbellState(defaults: d)
        state.answer("b", at: 100_000, open: true)
        #expect(state.ring?.at == 100_000 && state.answer?.open == true)
        // Home Assistant tells of the same ring a moment later: no second gong, no "2×"
        #expect(!state.open("b", at: 100_300) && state.ring?.count == 1)
        #expect(state.takeAnswer()?.open == true && state.takeAnswer() == nil)
        // the visitor rings again, then the older notification is tapped
        #expect(state.open("b", at: 109_000) && state.ring?.count == 2)
        state.answer("b", at: 100_000, open: false)
        #expect(state.ring?.count == 2 && state.ring?.lastAt == 109_000 && state.answer?.open == false)
        state.close()
        #expect(state.ring == nil && state.answer == nil)
    }

    @Test func theDemoHomeCanShowThemAll() async throws {
        let session = try HomeSession.demo(.de, doorbell: true, sensors: true)
        await session.start()
        for _ in 0..<200 where !session.loaded || session.rooms.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        let l = Localizer(locale: .de), now = Date()
        let bell = Doorbell.resolve(Doorbell.find(session.inventorySorted, session.registries, cameras: [], locale: Locale(identifier: "de")), settings: nil).first
        let home = PushSample.Home(entities: session.inventorySorted, rooms: session.rooms, doorbell: bell, cameras: [("c", "Einfahrt")],
                                   bin: Waste.bins(session.visibleSorted, now: now).first?.name, name: { $0.friendlyName ?? $0.entityId })
        for kind in PushSample.kinds { #expect(PushSample.make(kind, home, now: now, l) != nil, "\(kind)") }
        #expect(home.replies.count == 2 && home.dry.count == 1 && !home.windows.isEmpty)
        #expect(home.dangers[.leak]?.room != nil && home.dangers[.leak]?.room != home.dry.first)
        #expect(Set(PushOffers.dangers(session.inventorySorted)) == [.smoke, .leak, .alarm] && PushOffers.hasRain(session.inventorySorted) && PushOffers.hasLive(session.inventorySorted, session.registries))
        await session.stop()
    }

    @Test func theDemoHomeHasSensorsAndAService() async throws {
        let home = try DemoHome.load().localized(.de).withSensors(locale: .de)
        #expect(home.entities["binary_sensor.demo_moisture_bathroom"]?["attributes"]?["friendly_name"]?.string?.hasPrefix("Wassersensor ") == true)
        let service = DemoPush()
        try await service.register(.init(id: "me", token: "", sandbox: true, name: "iPhone von Alice", pad: false, permission: .allowed, critical: false, locale: "de", origin: ""))
        #expect(try await service.save(["rain": false]).rain == false)
        #expect(try await service.mine().devices.map(\.id) == ["me"])
        #expect(try await service.overview().devices.count == 2)
        #expect(try await service.test(device: "me") == .ok)
        try await service.forget(device: "me")
        #expect(try await service.test(device: "me") == .lost)
    }
}
