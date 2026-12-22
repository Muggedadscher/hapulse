import Foundation
import Testing
@testable import HAPulseKit

/// The doorbell rules against the web's core (`Fixtures/doorbell.json`).
@Suite struct DoorbellTests {
    let g: JSONValue

    init() throws { g = try Golden.load("doorbell", as: JSONValue.self) }

    private static func entity(_ v: JSONValue?) -> HAEntity? {
        guard let v, v != .null else { return nil }
        return SecurityTests.entity(v)
    }

    @Test func findsTheDoorbells() throws {
        let homes = try #require(g["homes"]?.array)
        #expect(homes.count == 120)
        for (i, h) in homes.enumerated() {
            let entities = (h["entities"]?.array ?? []).compactMap { Self.entity($0) }
            let r = h["registries"] ?? .null
            let registries = r == .null ? nil : Registries(areas: r["areas"] ?? .array([]), devices: r["devices"] ?? .array([]), entities: r["entities"] ?? .array([]))
            let cameras = (h["cameras"]?.array ?? []).map { (id: $0["id"]?.string ?? "", name: $0["name"]?.string ?? "") }
            let got = Doorbell.find(entities, registries, cameras: cameras, locale: Locale(identifier: "en-US"))
            let want = h["found"]?.array ?? []
            #expect(got.count == want.count, "home \(i)")
            for (a, b) in zip(got, want) {
                #expect(a.entityId == b["entityId"]?.string && a.name == b["name"]?.string, "home \(i): \(a)")
                #expect(a.area == b["area"]?.string && a.cameraId == b["cameraId"]?.string, "home \(i): \(a)")
                #expect(a.quickReplyEntity == b["quickReplyEntity"]?.string, "home \(i): \(a)")
            }
            for q in h["quick"]?.array ?? [] {
                let e = entities.first { $0.entityId == q["id"]?.string }
                #expect(Doorbell.quickReplyOptions(e) == (q["options"]?.array ?? []).compactMap(\.string), "home \(i)")
            }
        }
    }

    @Test func ringsLive() throws {
        let now = Doorbell.ms(ISO8601.parse("2026-06-15T09:41:00Z")!)
        for (i, c) in try #require(g["live"]?.array).enumerated() {
            let at = Doorbell.ringAt(previous: Self.entity(c["prev"]), next: Self.entity(c["next"]), now: now)
            #expect(at == c["at"]?.number.map { Int64($0) }, "case \(i): \(c["prev"]?["state"] ?? .null) → \(c["next"]?["state"] ?? .null)")
        }
    }

    @Test func ringsFromTheHistory() throws {
        for (i, c) in try #require(g["history"]?.array).enumerated() {
            let rings = Doorbell.rings(c["entityId"]?.string ?? "", history: c["rows"])
            #expect(rings == (c["rings"]?.array ?? []).compactMap { $0.number.map { Int64($0) } }, "case \(i)")
            let seen = Int64(c["seenAt"]?.number ?? -1)
            #expect(Doorbell.missed(rings, seenAt: seen) == (c["missed"]?.array ?? []).compactMap { $0.number.map { Int64($0) } }, "case \(i)")
        }
    }

    @Test func openOrUnlock() throws {
        for c in try #require(g["locks"]?.array) {
            let a = c["attributes"] ?? .null
            let lock = a == .null ? nil : HAEntity(entityId: "lock.door", state: "locked", attributes: a.object ?? [:], context: [:], lastChangedMs: 0, lastUpdatedMs: 0)
            #expect(Doorbell.openService(lock) == c["service"]?.string, "\(a)")
        }
    }
}

/// The doorbell's state on this device and the demo doorbell.
@MainActor @Suite struct DoorbellStateTests {
    private func defaults() -> UserDefaults {
        let d = UserDefaults(suiteName: "doorbell-\(UUID().uuidString)")!
        return d
    }

    private let door = Doorbell.Config(id: "binary_sensor.k", name: "Klingel", area: nil, entityId: "binary_sensor.k", cameraId: nil,
                                       quickReplyEntity: nil, lockEntity: nil, autoCloseSec: 120)

    @Test func missedAndSeen() {
        let d = defaults()
        let s = DoorbellState(defaults: d, now: Date(timeIntervalSince1970: 1000))
        #expect(s.seenAt == 1_000_000)
        s.setRings(door.id, [900_000, 1_100_000, 1_110_000, 1_200_000])
        #expect(s.rings[door.id] == [900_000, 1_100_000, 1_200_000]) // 10 s apart is one ring
        #expect(s.missed([door]).map(\.at) == [1_200_000, 1_100_000])
        // the ring being shown is not missed, a test ring hides nothing
        s.open(door.id, at: 1_200_000)
        #expect(s.missed([door]).map(\.at) == [1_100_000])
        s.open(door.id, at: 1_230_000)
        #expect(s.ring?.count == 2 && s.ring?.at == 1_200_000 && s.ring?.lastAt == 1_230_000)
        s.close()
        s.open(door.id, at: 1_300_000, test: true)
        #expect(s.missed([door]).map(\.at) == [1_200_000, 1_100_000])
        s.close()
        s.markSeen(1_150_000)
        #expect(s.missed([door]).map(\.at) == [1_200_000])
        s.markSeen(1_000_000) // never back
        #expect(s.seenAt == 1_150_000)
        // kept on the device
        #expect(DoorbellState(defaults: d).seenAt == 1_150_000)
        // a live ring before the history answer stays
        let t = DoorbellState(defaults: defaults(), now: Date(timeIntervalSince1970: 0))
        t.record(door.id, at: 5_000_000)
        t.setRings(door.id, [1_000_000])
        #expect(t.rings[door.id] == [1_000_000, 5_000_000])
    }

    @Test func settingsAndResolve() {
        let found = [Doorbell.Found(entityId: "binary_sensor.a", name: "A", area: nil, cameraId: nil, quickReplyEntity: nil),
                     Doorbell.Found(entityId: "event.b", name: "B", area: nil, cameraId: "cam", quickReplyEntity: "select.q")]
        let raw: JSONValue = .array([
            .object(["entityId": "binary_sensor.a", "enabled": false]),
            .object(["entityId": "event.b", "lockEntity": "lock.door"]),
            .object(["entityId": "event.b", "enabled": false]), // doubled: the first wins
            .object(["entityId": "sensor.x"]), "junk",
        ])
        let r = Doorbell.resolve(found, settings: raw)
        #expect(r.map(\.id) == ["event.b"] && r.first?.lockEntity == "lock.door" && r.first?.autoCloseSec == 120)
        #expect(Doorbell.resolve(found, settings: .object(["entityId": "event.b"])).count == 2)
        #expect(Doorbell.resolve(found, settings: .array([.object(["entityId": "event.b", "lockEntity": "switch.x"])])).last?.lockEntity == nil)

        // the gong per kind of device (web `doorbellGain`): without an entry everywhere at full volume
        #expect(r.first?.gongGain(wallDisplay: false) == 1 && r.first?.gongGain(wallDisplay: true) == 1)
        let quiet = Doorbell.resolve(found, settings: .array([.object(["entityId": "event.b", "otherSound": false, "wallVolume": 50])])).last
        #expect(quiet?.gongGain(wallDisplay: false) == 0 && quiet?.gongGain(wallDisplay: true) == 0.25)
        let wallOff = Doorbell.resolve(found, settings: .array([.object(["entityId": "event.b", "wallSound": false, "wallVolume": "x"])])).last
        #expect(wallOff?.wallVolume == 100 && wallOff?.gongGain(wallDisplay: true) == 0 && wallOff?.gongGain(wallDisplay: false) == 1)
        #expect(Doorbell.settings(.array([.object(["entityId": "event.b", "wallVolume": 140.6])])).first?.wallVolume == 100)
    }

    /// "Öffnen": `lock.open` only where the lock opens the door itself, and it always asks, like unlocking.
    @Test func openingAsks() {
        func lock(_ features: JSONValue?) -> HAEntity {
            var attrs: JSONObject = [:]
            if let features { attrs["supported_features"] = features }
            return SecurityTests.entity(.object(["entity_id": "lock.a", "state": "locked", "attributes": .object(attrs)]))
        }
        #expect(Doorbell.openCall(lock(1)) == .open)
        #expect(Doorbell.openCall(lock(0)) == .unlock)
        #expect(Doorbell.openCall(nil) == .unlock)
        #expect(Doorbell.openService(lock(3)) == "open")
        #expect(Locks.needsDialog(.open, [lock(1)]))
        #expect(Locks.needsDialog(.unlock, [lock(0)]))
        #expect(!Locks.needsDialog(.lock, [lock(0)]))
    }

    @Test func theDemoDoorbell() async throws {
        var o = HAClient.Options()
        o.pingInterval = .seconds(3600)
        let ha = DemoHA(home: try DemoHome.load().withDoorbell())
        let s = HomeSession(client: try HAClient(baseURL: URL(string: "https://demo.invalid")!, transport: ha, token: { DemoHA.token }, options: o))
        await s.start()
        // names and the quick-reply select come from the device registry, which can answer after the states
        try await eventuallyMain("loaded") { s.loaded && s.registries != nil }
        let entities = s.entities.entities.keys.sorted().compactMap { s.entities.entities[$0] }
        let found = Doorbell.find(entities, s.registries, cameras: [])
        #expect(found.map(\.entityId) == [DemoHome.doorbellEntity] && found.first?.name == "Klingel Haustür")
        let state = DoorbellState(defaults: defaults(), now: Date().addingTimeInterval(-30 * 3600))
        // the demo's quick replies and, from its stored settings, the front door's lock
        #expect(found.first?.quickReplyEntity == DemoHome.doorbellReplies)
        #expect(Doorbell.quickReplyOptions(s.entities.entities[DemoHome.doorbellReplies]) == ["Komme gleich", "Bitte vor die Tür stellen"])
        // the defaults already hold an empty list: wait for the stored one
        try await eventuallyMain("settings") { !(s.settings.customization["doorbells"]?.array ?? []).isEmpty }
        let doors = Doorbell.resolve(found, settings: s.settings.customization["doorbells"])
        #expect(doors.first?.lockEntity == DemoHome.doorbellLock)
        await state.loadHistory(s, doors)
        #expect(state.rings[DemoHome.doorbellEntity]?.count == 2)
        #expect(state.missed(doors).count == 2)
        let before = s.entities.entities[DemoHome.doorbellEntity]
        Task { await ha.ring(DemoHome.doorbellEntity) }
        try await eventuallyMain("rings") { s.entities.entities[DemoHome.doorbellEntity]?.state == "on" }
        let now = Doorbell.ms(Date())
        #expect(Doorbell.ringAt(previous: before, next: s.entities.entities[DemoHome.doorbellEntity], now: now) != nil)
        try await eventuallyMain("off again", timeout: .seconds(6)) { s.entities.entities[DemoHome.doorbellEntity]?.state == "off" }
        await s.stop()
    }
}
