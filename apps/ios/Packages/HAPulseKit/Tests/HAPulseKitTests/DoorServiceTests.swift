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
        let (s, ha) = try await Self.start(pace: 0.2)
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

    /// Follows the enrolment as the app's window does, until it ends. It looks now and then, so a busy machine misses
    /// a step that stands only for a moment (every step in order: `Fixtures/door.json`).
    static func follow(_ s: HomeSession) async throws -> [Door.Enroll.Step] {
        var seen: [Door.Enroll.Step] = []
        try await eventuallyMainAsync("end") {
            await s.settleEnroll()
            if let next = s.door.follow(s.entities[DemoDoor.ID.enroll]?.state, percent: s.entities[DemoDoor.ID.progress].flatMap { Double($0.state) }),
               seen.last != next.step { seen.append(next.step) }
            return s.door.enrolling?.state.ended == true
        }
        return seen
    }

    @Test func enrolling() async throws {
        let (s, ha) = try await Self.start(pace: 0.1)
        await s.startEnroll(person: "Neighbour", finger: Door.stored(.middle, .left), until: 1_800_000_000)
        let seen = try await Self.follow(s)
        var rest = [Door.Enroll.Step.touch, .lift, .again, .lift, .done][...]
        let inOrder = seen.allSatisfy { step in
            rest = rest.drop { $0 != step }
            return rest.popFirst() != nil
        }
        #expect(inOrder, "\(seen)")
        #expect(s.door.enrolling?.state.step == .done)
        #expect(s.door.enrolling?.state.progress == 1)
        await s.closeEnroll()
        #expect(s.door.enrolling == nil)
        let guest = try #require(s.door.list?.persons.last)
        #expect(guest.name == "Neighbour" && guest.until == 1_800_000_000_000 && guest.fingers.map(\.name) == ["Mittelfinger links"])
        // it had ended: nothing was called off
        #expect(await !Self.services(ha).contains("esphome.garden_gate_anlernen_abbrechen"))
        await s.stop()
    }

    @Test func aSecondTryAfterAFailedOne() async throws {
        let (s, _) = try await Self.start(.mismatch, pace: 0.1)
        await s.startEnroll(person: "person.bob", finger: "Kleiner Finger links", until: 0)
        _ = try await Self.follow(s)
        #expect(s.door.enrolling?.state.reason == .mismatch)
        await s.startEnroll(person: "person.bob", finger: "Kleiner Finger links", until: 0)
        _ = try await Self.follow(s)
        #expect(s.door.enrolling?.state.step == .done)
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
        await s.closeEnroll()
        #expect(await Self.services(ha).contains("esphome.garden_gate_anlernen_abbrechen"))
        await ha.refuse("esphome.garden_gate_finger_anlernen", saying: "Failed to execute the action call x: Diesen Finger gibt es bei dieser Person schon")
        await s.startEnroll(person: "person.bob", finger: "Kleiner Finger links", until: 0)
        #expect(s.door.enrolling?.state.reason == .failed && s.door.enrolling?.over == true)
        await s.stop()
    }

    /// Home Assistant's error says the same code for "the controller said no" and "I cannot reach it".
    @Test func whatAnErrorSays() {
        func error(_ text: String, _ code: String = "home_assistant_error") -> HAError { HAError(code, "Failed to execute the action call x: \(text)") }
        #expect(Door.refused(error("Alle Fächer belegt, bitte zuerst einen Finger löschen")) && Door.refused(error("Action not found", "not_found")))
        for e in [error("Not connected"), HAError.timeout, .notConnected] { #expect(!Door.refused(e)) }
        #expect(Door.nothingToCancel(error("Es wird gerade kein Finger angelernt")))
        for e in [error("Es wird gerade ein Finger angelernt"), error("Not connected"), .timeout] { #expect(!Door.nothingToCancel(e)) }
    }

    @Test func aStartThatMayHaveGotLostIsCalledOff() async throws {
        let (s, ha) = try await Self.start(pace: 100)
        await ha.refuse("esphome.garden_gate_finger_anlernen")
        await s.startEnroll(person: "person.bob", finger: "x", until: 0)
        // the sensor may wait all the same; the end of another device's finger is not taken for this one
        #expect(s.door.enrolling?.state.step == .start)
        s.door.follow("auflegen", percent: 0)
        s.door.follow("fertig", percent: 100)
        #expect(s.door.enrolling?.state.step == .touch)
        await s.settleEnroll()
        #expect(s.door.enrolling?.state.reason == .failed && s.door.enrolling?.over == false)
        // Home Assistant cannot reach the controller at first: tried again
        await ha.refuse("esphome.garden_gate_anlernen_abbrechen")
        await s.closeEnroll()
        #expect(await Self.services(ha).filter { $0.hasSuffix("_anlernen_abbrechen") }.count == 2)
        await s.stop()
    }

    @Test func theListIsReadAgainButNotWhileEnrolling() async throws {
        let (s, ha) = try await Self.start(pace: 100)
        func reads() async -> Int { await Self.services(ha).filter { $0.hasSuffix("_finger_liste") }.count }
        await s.refreshDoorFingers()
        #expect(await reads() == 1 && s.door.list != nil)
        await s.startEnroll(person: "person.bob", finger: "x", until: 0)
        await s.refreshDoorFingers()
        #expect(await reads() == 1)
        await s.stop()
    }

    @Test func enrollingEndsWithoutAWordFromTheController() async throws {
        let (s, ha) = try await Self.start(pace: 100)
        let since = Date()
        await s.startEnroll(person: "person.bob", finger: "x", until: 0, now: since)
        s.door.checkEnrollTime(now: since.addingTimeInterval(64))
        #expect(s.door.enrolling?.state.ended == false)
        #expect(s.door.enrolling?.unsure == nil)
        // the list has no such finger: the time is over
        await s.settleEnroll(now: since.addingTimeInterval(66))
        #expect(s.door.enrolling?.state.reason == .timeout && s.door.enrolling?.over == true)
        _ = ha
        await s.stop()
    }

    /// The phone was locked on the way to the door: the end went by unseen, the controller's list tells.
    @Test func anUnseenEndIsReadFromTheList() async throws {
        let (s, _) = try await Self.start(pace: 0.02)
        await s.startEnroll(person: "person.bob", finger: "Kleiner Finger links", until: 0)
        s.door.follow("auflegen", percent: 0)
        try await eventuallyMain("stored") { s.entities[DemoDoor.ID.count]?.state == "8" }
        s.door.follow("bereit", percent: 0)
        #expect(s.door.enrolling?.state.ended == false)
        await s.settleEnroll()
        #expect(s.door.enrolling?.state.step == .done)
        // not even the first step was seen
        await s.startEnroll(person: "person.bob", finger: "Kleiner Finger rechts", until: 0)
        try await eventuallyMain("stored") { s.entities[DemoDoor.ID.count]?.state == "9" }
        await s.settleEnroll(now: .now.addingTimeInterval(2))
        #expect(s.door.enrolling?.state.step == .start)
        await s.settleEnroll(now: .now.addingTimeInterval(6))
        #expect(s.door.enrolling?.state.step == .done)
        await s.stop()
    }

    @Test func anUnseenEndNobodyCanTellIsNoFailureOfTheSensor() async throws {
        let (s, ha) = try await Self.start(pace: 0.02)
        await s.startEnroll(person: "person.bob", finger: "Kleiner Finger links", until: 0)
        s.door.follow("auflegen", percent: 0)
        s.door.follow("bereit", percent: 0)
        await ha.refuse("esphome.garden_gate_finger_liste", times: 2)
        await s.settleEnroll()
        #expect(s.door.enrolling?.state.ended == false)
        await s.settleEnroll(now: .now.addingTimeInterval(11))
        #expect(s.door.enrolling?.state.reason == .offline)
        await s.stop()
    }

    /// Off and on again (another app, a dead spot), then the window closes: the sensor must not go on waiting.
    @Test func callsOffAfterAReconnect() async throws {
        let (s, ha) = try await Self.start(.waiting, pace: 0.1)
        await s.startEnroll(person: "person.bob", finger: "Kleiner Finger links", until: 0)
        await s.client.stop()
        try await eventuallyMain("offline") { s.door.stem == nil }
        let closing = Task { await s.closeEnroll() }
        try await eventuallyMain("closed") { s.door.enrolling == nil }
        await s.client.start()
        await closing.value
        #expect(await Self.services(ha).last { $0 != "esphome.garden_gate_finger_liste" } == "esphome.garden_gate_anlernen_abbrechen")
        await s.stop()
    }

    /// The controller was gone for a moment: that end is only a guess, so it is called off too, also before a retry.
    @Test func callsOffAnEndItOnlyGuessed() async throws {
        let (s, ha) = try await Self.start(.waiting, pace: 0.1)
        await s.startEnroll(person: "person.bob", finger: "Kleiner Finger links", until: 0)
        s.door.follow("auflegen", percent: 0)
        s.door.follow("unavailable", percent: nil)
        #expect(s.door.enrolling?.state.reason == .offline)
        await s.startEnroll(person: "person.bob", finger: "Kleiner Finger links", until: 0)
        #expect(await Self.services(ha) == ["finger_anlernen", "anlernen_abbrechen", "finger_anlernen"].map { "esphome.garden_gate_\($0)" })
        #expect(s.door.enrolling?.state.ended == false)
        await s.stop()
    }

    @Test func opensOnlyALockedDoorOnce() async throws {
        let (s, ha) = try await Self.start(pace: 100)
        let lock = try #require(s.entities[DemoDoor.ID.lock])
        #expect(Doorbell.openCall(lock) == .open)
        try await s.callLock(.open, lock)
        try await eventuallyMain("buzzing") { s.entities[DemoDoor.ID.lock]?.state == "unlocked" }
        try await s.callLock(.open, lock)
        #expect(await Self.services(ha) == ["esphome.garden_gate_tuer_oeffnen"])
        await s.stop()
        let (gone, other) = try await Self.start(.offline)
        await #expect(throws: HAError.notConnected) { try await gone.callLock(.open, try #require(gone.entities[DemoDoor.ID.lock])) }
        #expect(await Self.services(other).isEmpty && !gone.door.justOpened(now: .now))
        await gone.stop()
    }

    @Test func openedEndsWhenNothingBuzzes() {
        let store = DoorStore(), t = Date()
        store.opened(now: t)
        #expect(store.justOpened(now: t.addingTimeInterval(2)) && !store.justOpened(now: t.addingTimeInterval(4)))
        store.opened(buzzing: true, now: t)
        #expect(store.justOpened(now: t.addingTimeInterval(4)) && !store.justOpened(now: t.addingTimeInterval(16)))
    }

    @Test func activity() async throws {
        let (s, _) = try await Self.start()
        let c = try #require(s.doorController)
        await s.loadDoorActivity(c, buttonRings: true)
        s.door.buildActivity(rings: nil)
        #expect(s.door.activityLoaded && s.door.fromAutomation)
        #expect(s.door.activity.map(\.kind) == [.erkannt, .geoeffnet, .ring, .ring, .erkannt, .unbekannt, .erkannt, .doorOpen, .erkannt, .geoeffnet, .ring, .geoeffnet])
        let alice = [Door.stored(.thumb, .right), Door.stored(.index, .right)]
        let uses = alice.map { n in
            s.door.use(of: Door.StoredFinger(name: n, slot: 0, enrolledAt: (Date.now.timeIntervalSince1970 - 9 * 86_400) * 1000, print: true),
                       person: "Alice", fingers: alice)
        }
        if case .at = uses[0] {} else { Issue.record("Alice's thumb: \(String(describing: uses[0]))") }
        #expect(uses[1] == .notYet)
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
