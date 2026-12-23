import Foundation
import Testing
@testable import HAPulseKit

/// The app and the front-door controller, against the demo home's controller.
@MainActor
@Suite(.serialized) struct DoorServiceTests {
    static func start(_ scene: DemoDoor.Scene = .on, pace: Double = 0.02) async throws -> (HomeSession, DemoHA) {
        var home = try DemoHome.load().withDoor(scene, locale: .en)
        home.door?.pace = pace
        let ha = DemoHA(home: home)
        let s = HomeSession(client: try HAClient(baseURL: URL(string: "https://demo.invalid")!, transport: ha, token: { DemoHA.token }))
        await s.start()
        // the shared settings (which contact, who may save) come a moment after the entities
        try await eventuallyMain("connected") {
            guard let c = s.doorController else { return false }
            return s.entities[DemoDoor.ID.lock] != nil && s.user != nil && s.canSaveSettings && (scene == .bare || s.doorContact(c) != nil)
        }
        return (s, ha)
    }

    static func services(_ ha: DemoHA) async -> [String] {
        await ha.calls.map { "\($0["domain"]?.string ?? "").\($0["service"]?.string ?? "")" }
    }

    @Test func opensWithTheControllersActionAndTheName() async throws {
        let (s, ha) = try await Self.start()
        let lock = try #require(s.entities[DemoDoor.ID.lock])
        #expect(s.isDoorOpener(lock.entityId) && !s.isDoorOpener("lock.front_door"))
        #expect(!s.door.justOpened(now: .now))
        try await s.callLock(.unlock, lock)
        #expect(await Self.services(ha) == ["esphome.garden_gate_tuer_oeffnen"])
        #expect(await ha.calls.first?["service_data"]?["quelle"]?.string == "Alice (HAPulse)")
        #expect(s.door.justOpened(now: .now))
        // the buzzer runs until the door opens, then the contact tells
        try await eventuallyMain("open") { s.doorController.flatMap { s.doorContact($0) }?.state == "on" }
        try await eventuallyMain("locked again") { s.entities[DemoDoor.ID.lock]?.state == "locked" }
        // locking it is a lock's own call, and another lock keeps Home Assistant's actions
        try await s.callLock(.unlock, try #require(s.entities["lock.front_door"]))
        #expect(await Self.services(ha).last == "lock.unlock")
        await s.stop()
    }

    @Test func opensWithTheLockWithoutTheControllersActions() async throws {
        let plain = DemoHA(home: try DemoHome.load())
        let s = HomeSession(client: try HAClient(baseURL: URL(string: "https://demo.invalid")!, transport: plain, token: { DemoHA.token }))
        await s.start()
        try await eventuallyMain("connected") { s.entities["lock.front_door"] != nil }
        // a controller whose actions Home Assistant does not list (yet)
        try await s.openDoor(Door.Controller(deviceId: "x", name: "X", lock: "lock.front_door", enroll: "sensor.x", lastOpened: "sensor.y"))
        #expect(await Self.services(plain) == ["lock.unlock"])
        #expect(s.door.stem == nil)
        await s.stop()
    }

    @Test func aRefusedOpeningIsNotShownAsOpened() async throws {
        let (s, ha) = try await Self.start()
        await ha.refuse("esphome.garden_gate_tuer_oeffnen")
        await #expect(throws: HAError.self) { try await s.callLock(.open, try #require(s.entities[DemoDoor.ID.lock])) }
        // and it is not tried a second way
        #expect(await Self.services(ha) == ["esphome.garden_gate_tuer_oeffnen"])
        #expect(!s.door.justOpened(now: .now))
        await s.stop()
    }

    @Test func fingersAndGuests() async throws {
        let (s, _) = try await Self.start()
        await s.loadDoorFingers()
        let list = try #require(s.door.list)
        #expect(list.used == 7 && list.slots == 200)
        let persons = s.entities.entities.values.filter { $0.entityId.hasPrefix("person.") }
        let people = Door.residents(list, persons: persons, hidden: [], user: s.user)
        #expect(people.map(\.id) == ["person.alice", "person.bob"] && people.map(\.fingers.count) == [2, 3])
        #expect(s.expiredDoorGuests(now: .now) == ["Painter Weber"])

        try await s.renameDoorFinger("person.bob", "Zeigefinger links", to: "Pflaster")
        #expect(s.door.list?.persons[1].fingers.map(\.name).last == "Pflaster")
        await #expect(throws: HAError.self) { try await s.renameDoorFinger("person.bob", "Pflaster", to: "Daumen rechts") }
        try await s.deleteDoorFinger("person.bob", "Pflaster")
        #expect(s.door.list?.used == 6)
        try await s.setDoorGuestEnd("Painter Weber", 0)
        #expect(s.expiredDoorGuests(now: .now) == [])
        try await s.renameDoorGuest("Painter Weber", to: "Weber")
        try await s.deleteDoorGuest("Weber")
        #expect(s.door.list?.persons.map(\.name) == ["person.alice", "person.bob", "Grandma Ruth"])
        await s.stop()
    }

    /// Follows the enrolment as the app's window does, until it ends.
    static func follow(_ s: HomeSession) async throws -> [Door.Enroll.Step] {
        var seen: [Door.Enroll.Step] = []
        try await eventuallyMain("end") {
            if let next = s.door.follow(s.entities[DemoDoor.ID.enroll]?.state, percent: s.entities[DemoDoor.ID.progress].flatMap { Double($0.state) }),
               seen.last != next.step { seen.append(next.step) }
            return s.door.enrolling?.state.ended == true
        }
        return seen
    }

    @Test func enrolling() async throws {
        let (s, ha) = try await Self.start(pace: 0.1)
        await s.startEnroll(person: "Neighbour", finger: Door.stored(.middle, .left), until: 1_800_000_000)
        #expect(try await Self.follow(s) == [.touch, .lift, .again, .lift, .done])
        #expect(s.door.enrolling?.state.progress == 1)
        await s.closeEnroll()
        #expect(s.door.enrolling == nil)
        let guest = try #require(s.door.list?.persons.last)
        #expect(guest.name == "Neighbour" && guest.until == 1_800_000_000_000 && guest.fingers.map(\.name) == ["Mittelfinger links"])
        // it had ended: nothing was called off
        #expect(await !Self.services(ha).contains("esphome.garden_gate_anlernen_abbrechen"))
        await s.stop()
    }

    @Test func enrollingCalledOffFailedAndRefused() async throws {
        let (s, ha) = try await Self.start(.mismatch, pace: 0.1)
        await s.startEnroll(person: "person.bob", finger: "Kleiner Finger links", until: 0)
        _ = try await Self.follow(s)
        #expect(s.door.enrolling?.state.reason == .mismatch)
        // again: the result of the first one still stands and does not count
        await s.startEnroll(person: "person.bob", finger: "Kleiner Finger links", until: 0)
        #expect(s.door.enrolling?.state.step == .start)
        try await eventuallyMain("waiting") { s.entities[DemoDoor.ID.enroll]?.state == "auflegen" }
        await s.closeEnroll()
        #expect(await Self.services(ha).contains("esphome.garden_gate_anlernen_abbrechen"))
        await ha.refuse("esphome.garden_gate_finger_anlernen")
        await s.startEnroll(person: "person.bob", finger: "Kleiner Finger links", until: 0)
        #expect(s.door.enrolling?.state.reason == .failed)
        await s.stop()
    }

    @Test func enrollingEndsWithoutAWordFromTheController() async throws {
        let (s, ha) = try await Self.start(pace: 100)
        let since = Date()
        await s.startEnroll(person: "person.bob", finger: "x", until: 0, now: since)
        s.door.checkEnrollTime(now: since.addingTimeInterval(64))
        #expect(s.door.enrolling?.state.ended == false)
        s.door.checkEnrollTime(now: since.addingTimeInterval(66))
        #expect(s.door.enrolling?.state.reason == .timeout)
        _ = ha
        await s.stop()
    }

    @Test func activity() async throws {
        let (s, _) = try await Self.start()
        let c = try #require(s.doorController)
        await s.loadDoorActivity(c, buttonRings: true)
        s.door.buildActivity(rings: nil)
        #expect(s.door.activityLoaded && s.door.fromAutomation)
        #expect(s.door.activity.map(\.kind) == [.erkannt, .geoeffnet, .ring, .ring, .erkannt, .unbekannt, .erkannt, .doorOpen, .erkannt, .geoeffnet, .ring])
        #expect(s.door.activity.first { $0.kind == .ring }?.openedBy == "Alice")
        // opening adds a row, once
        try await s.openDoor(c)
        await s.loadDoorActivity(c, buttonRings: false)
        s.door.buildActivity(rings: [])
        #expect(s.door.activity.filter { $0.kind == .ring }.isEmpty)
        #expect(s.door.activity.prefix(2).map(\.person) == ["Alice (HAPulse)", "Bob"])
        await s.stop()
    }

    @Test func contactIsChosenByAnAdmin() async throws {
        let (s, _) = try await Self.start(.bare)
        let c = try #require(s.doorController)
        #expect(s.doorContact(c) == nil)
        #expect(s.doorContactChoices().contains { $0.entityId == DemoDoor.ID.contact })
        #expect(await s.saveDoorContact(c.deviceId, DemoDoor.ID.contact))
        try await eventuallyMain("chosen") { s.doorContact(c)?.entityId == DemoDoor.ID.contact }
        #expect(s.doorContactBattery(DemoDoor.ID.contact) == 82)
        #expect(await s.saveDoorContact(c.deviceId, nil))
        try await eventuallyMain("none") { s.doorContact(c) == nil }
        await s.loadDoorStem(c)
        #expect(s.doorLogAutomation == nil)
        await s.stop()
    }

    @Test func offline() async throws {
        let (s, _) = try await Self.start(.offline)
        let c = try #require(s.doorController)
        #expect(Door.view(s.entities[c.lock], s.doorContact(c)) == .offline)
        await s.loadDoorFingers()
        #expect(s.door.listFailed && s.door.list == nil)
        await s.stop()
    }
}
