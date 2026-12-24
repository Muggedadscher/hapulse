import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Observation

/// What the app knows of the front-door controller beyond its entities: the node name of its actions, the fingers and
/// guests, the activity of the last days, whether this device has just opened, and an enrolment under way. One per
/// sign-in (`HomeSession.door`), so the row, the page and the hints say the same.
@MainActor
@Observable
public final class DoorStore {
    /// The node name of the controller's actions (`esphome.<stem>_tuer_oeffnen`); nil while unknown or when Home
    /// Assistant lists none: the door then opens with the lock, and the controller's own actions are left out.
    public internal(set) var stem: String?

    /// nil until the controller has answered.
    public internal(set) var list: Door.FingerList?
    /// The controller did not answer the last time (its reason is in the log); the list before it stays.
    public internal(set) var listFailed = false

    /// The activity's rows, newest first.
    public private(set) var activity: [Door.Activity] = []
    /// The lines come from the activity automation (names, wrong fingers); false = only openings and rings.
    public private(set) var fromAutomation = false
    public internal(set) var activityLoaded = false
    /// The last read of the activity failed; the rows before it stay.
    public internal(set) var activityFailed = false

    /// "Öffnen" on this device was carried out: the button says "Geöffnet" until the buzzer has stopped, 15 s at most.
    /// Home Assistant's answer only says the controller got it: a buzzer that does not start ends it after 3 s.
    public private(set) var openedAt: Date?
    @ObservationIgnored private var buzzed = false
    public static let openedMax: TimeInterval = 15
    public static let buzzWithin: TimeInterval = 3

    public struct Enrolling: Equatable, Sendable {
        /// as the controller stores them
        public var person: String
        public var finger: String
        /// Unix seconds, 0 = no end
        public var until: Int
        public var since: Date
        public var state = Door.Enroll()
        /// The controller itself said that it is over, or never began: nothing is left to call off there.
        public fileprivate(set) var over = false
        /// It has ended, how was not seen: what it counts as when the controller's list lacks the finger.
        public fileprivate(set) var unsure: Door.Enroll.Reason?
        fileprivate var unsureSince: Date?
        /// The answer to the start: still waiting, taken by the controller, or nobody knows (the sensor may wait all the same).
        fileprivate var answer = Answer.open
        fileprivate enum Answer: Sendable { case open, taken, lost }
        fileprivate var run: Int
    }

    public private(set) var enrolling: Enrolling?

    /// ESPHome's action names; read once per connection, and again while the controller's are missing.
    @ObservationIgnored fileprivate var names: [String]?
    @ObservationIgnored fileprivate var listRun = 0
    @ObservationIgnored fileprivate var enrollRun = 0
    /// An enrolment nobody follows any more that may still wait for a finger at the sensor (its start).
    @ObservationIgnored fileprivate var loose: Date?
    @ObservationIgnored fileprivate var raw: (lock: JSONValue, last: JSONValue, contact: JSONValue, button: [Int64])?

    public init() {}

    func connectionLost() {
        names = nil
        stem = nil
    }

    // MARK: opened here

    public func opened(buzzing: Bool = false, now: Date = .now) {
        openedAt = now
        buzzed = buzzing
    }

    /// The lock changed: the buzzer stopped, so "Geöffnet" is over.
    public func lockChanged(from old: HAEntity?, to new: HAEntity?) {
        if Door.lockState(new) == .buzzing { buzzed = true }
        else if Door.lockState(old) == .buzzing { openedAt = nil }
    }

    public func justOpened(now: Date) -> Bool {
        openedAt.map { now.timeIntervalSince($0) < (buzzed ? Self.openedMax : Self.buzzWithin) } ?? false
    }

    // MARK: activity

    /// Puts the rows together again: what Home Assistant told last, with the doorbell's rings (nil = the door has no
    /// doorbell of its own, the controller's button counts).
    public func buildActivity(rings: [Int64]?, now: Date = .now) {
        guard let raw else { return }
        let since = now.timeIntervalSince1970 * 1000 - Double(Door.activityDays) * 86_400_000
        let built = Door.activity(lockRows: raw.lock, rings: (rings ?? raw.button).map(Double.init), lastOpenedRows: raw.last,
                                  contactRows: raw.contact, since: since)
        let rows = Door.grouped(built.items)
        if rows != activity { activity = rows }
        fromAutomation = built.fromAutomation
    }

    /// What stands in place of the rows while there are none.
    public var activityNote: String { !activityLoaded ? "door.loading" : activityFailed ? "door.activityUnreadable" : "door.activityEmpty" }

    // MARK: enrolling

    fileprivate func begin(_ person: String, _ finger: String, _ until: Int, now: Date) -> Int {
        enrollRun += 1
        leaveLoose()
        enrolling = Enrolling(person: person, finger: finger, until: until, since: now, run: enrollRun)
        return enrollRun
    }

    fileprivate func end(_ run: Int, _ reason: Door.Enroll.Reason, over: Bool) {
        guard enrolling?.run == run, let e = enrolling?.state, !e.ended else { return }
        enrolling?.state = Door.Enroll(.failed, reason, e.progress)
        enrolling?.over = over
    }

    fileprivate func stored(_ run: Int) {
        guard enrolling?.run == run, enrolling?.state.ended == false else { return }
        enrolling?.state = Door.Enroll(.done, nil, 1)
        enrolling?.over = true
    }

    fileprivate func answered(_ run: Int, _ answer: Enrolling.Answer) { if enrolling?.run == run { enrolling?.answer = answer } }

    fileprivate func wonder(_ reason: Door.Enroll.Reason, now: Date) {
        guard enrolling?.unsure == nil else { return }
        enrolling?.unsure = reason
        enrolling?.unsureSince = now
    }

    /// "Anlernen" or its progress changed. Returns the state when it became another one. An end nobody saw stays open
    /// until the controller's list tells (`HomeSession.settleEnroll`).
    @discardableResult
    public func follow(_ state: String?, percent: Double?, now: Date = .now) -> Door.Enroll? {
        guard let e = enrolling?.state else { return nil }
        // it still runs: nothing to wonder about
        if ["auflegen", "abheben", "nochmal_auflegen"].contains(state) { enrolling?.unsure = nil }
        let next = e.next(state, percent: percent)
        guard next != e else { return nil }
        // an end nobody saw; or the controller never said it took this one: the steps may be those of another device's finger
        if next.reason == .unseen || (next.step == .done && enrolling?.answer != .taken) {
            wonder(.failed, now: now)
            return nil
        }
        enrolling?.state = next
        enrolling?.over = next.ended && next.reason != .offline
        return next
    }

    /// No word from the controller long after its own limit: it is over, the list tells how.
    public func checkEnrollTime(now: Date) {
        guard let e = enrolling, !e.state.ended, now.timeIntervalSince(e.since) > Double(Door.enrollSeconds) + 5 else { return }
        wonder(.timeout, now: now)
    }

    fileprivate func clearEnroll() {
        leaveLoose()
        enrolling = nil
    }

    private func leaveLoose() { if let e = enrolling, !e.over { loose = e.since } }
}

extension HomeSession {
    /// The controller of the row on "Sicherheit" and its page.
    public var doorController: Door.Controller? { doorControllers.first }

    public func doorContact(_ c: Door.Controller) -> HAEntity? {
        Door.contact(of: c, chosen: settings.customization["doorContacts"]).flatMap { entities[$0] }
    }

    /// The current names of Home Assistant's persons: the controller stores residents by id.
    public var personNames: [String: String] {
        var out: [String: String] = [:]
        for (id, e) in entities.entities where id.hasPrefix("person.") { out[id] = e.friendlyName ?? "" }
        return out
    }

    /// The names of guests whose time is over, for the hints.
    public func expiredDoorGuests(now: Date) -> [String] {
        guard doorController != nil else { return [] }
        return Door.guests(door.list, now: now.timeIntervalSince1970 * 1000).filter(\.expired).map(\.name)
    }

    // MARK: actions

    /// The node name of the controller's actions (`DoorStore.stem`), read from Home Assistant when it is not known yet.
    @discardableResult
    public func loadDoorStem(_ c: Door.Controller, timeout: Duration = .seconds(10)) async -> String? {
        if door.names == nil {
            do {
                let all = try await client.command(["type": "get_services"], timeout: timeout)
                door.names = (all["esphome"]?.object ?? [:]).keys.sorted()
            } catch {
                Self.doorLog.error("get_services failed: \(error)")
                return nil
            }
        }
        let stem = Door.serviceStem(name: c.name, services: door.names ?? [], controllers: doorControllers.count)
        // Home Assistant still starting, or the controller not connected yet: ask again next time
        if stem == nil { door.names = nil }
        if c.deviceId == doorController?.deviceId, door.stem != stem { door.stem = stem }
        return stem
    }

    private static let doorLog = Log("door")

    /// The name this account opens with: the person linked to it, else the account's name, plus "(HAPulse)".
    var doorSource: String {
        guard let user else { return Door.openSource("") }
        let person = entities.entities.values.filter { $0.entityId.hasPrefix("person.") && $0.attributes["user_id"]?.string == user.id }
            .min { $0.entityId < $1.entityId }?.friendlyName
        return Door.openSource(person.flatMap { $0.isEmpty ? nil : $0 } ?? user.name)
    }

    /// Is this lock the opener of a front-door controller?
    public func isDoorOpener(_ lockId: String) -> Bool { doorControllers.contains { $0.lock == lockId } }

    /// Carries out a lock's service (after the question and Face ID, `lockRequests`). A door controller's opener opens
    /// through the controller's own action, so the activity says who; every other lock gets Home Assistant's action.
    public func callLock(_ service: Locks.Service, _ lock: HAEntity, code: String? = nil) async throws {
        if service != .lock, let c = doorControllers.first(where: { $0.lock == lock.entityId }) {
            try await openDoor(c)
            return
        }
        try await call("lock", service.rawValue, data: code.map { ["code": .string($0)] }, target: ["entity_id": .string(lock.entityId)])
    }

    /// Opens the door: with the controller's action and the opener's name when its actions are known, else with the
    /// lock like the ring window does. Only a door that is locked gets the call: one whose buzzer runs is being opened
    /// already, and one that cannot be reached is not opened later.
    func openDoor(_ c: Door.Controller) async throws {
        let stem = await loadDoorStem(c, timeout: .seconds(5))
        switch Door.lockState(entities[c.lock]) {
        case .buzzing: return
        case .offline, .unknown:
            notify("toast.notConnected")
            throw HAError.notConnected
        case .locked: break
        }
        do {
            if let stem {
                try await call("esphome", "\(stem)_tuer_oeffnen", data: ["quelle": .string(doorSource)], timeout: .seconds(10))
            } else {
                try await call("lock", Doorbell.openService(entities[c.lock]), target: ["entity_id": .string(c.lock)], timeout: .seconds(10))
            }
        } catch let e as HAError where e == .timeout {
            // a dead line is closed, so what is still waiting in it does not open the door later
            _ = await client.checkConnection()
            throw e
        }
        if c.deviceId == doorController?.deviceId { door.opened(buzzing: Door.lockState(entities[c.lock]) == .buzzing) }
    }

    private func doorAction(_ name: String, _ data: [String: JSONValue] = [:]) async throws {
        guard let c = doorController else { throw HAError("no_controller", "No door controller") }
        let known = door.stem
        let found = known == nil ? await loadDoorStem(c) : known
        guard let stem = found else {
            notify("toast.notConnected")
            throw HAError.notConnected
        }
        try await call("esphome", "\(stem)_\(name)", data: data)
    }

    public func resetDoorLockout() async throws { try await doorAction("sperre_aufheben") }

    /// The controller previews every new brightness for 5 s itself.
    public func setDoorBrightness(_ c: Door.Controller, _ value: Double) {
        guard let id = c.brightness else { return }
        send("number", "set_value", data: ["value": .number(value)], target: ["entity_id": .string(id)])
    }

    public func restartDoor(_ c: Door.Controller) async throws {
        guard let id = c.restart else { return }
        try await call("button", "press", target: ["entity_id": .string(id)])
    }

    // MARK: fingers and guests

    /// Reads them again when the page or one of its windows opens: a name or an end changed on another device shows in
    /// no entity. Not while a finger is enrolled (the enrolment reads the list itself when it needs it).
    public func refreshDoorFingers() async {
        guard case .connected = status, let c = doorController, door.enrolling == nil, Door.lockState(entities[c.lock]) != .offline else { return }
        await loadDoorFingers()
    }

    /// Reads the fingers and guests from the controller (at most 50 fingers per answer).
    public func loadDoorFingers() async {
        guard let c = doorController else { return }
        door.listRun += 1
        let run = door.listRun
        let known = door.stem
        let found = known == nil ? await loadDoorStem(c) : known
        guard let stem = found else {
            if run == door.listRun { door.listFailed = true }
            return
        }
        do {
            var parts: [Door.FingerList] = []
            var count = 1, n = 1
            // 200 slots are 4 answers; more would be a mistake
            while n <= min(count, 12) {
                let raw = try await client.callService("esphome", "\(stem)_finger_liste", data: ["teil": .number(Double(n))], returnResponse: true)
                guard let part = Self.fingerPart(raw) else { throw HAError.protocolError }
                parts.append(part.list)
                count = part.parts
                n += 1
            }
            // a newer read is under way: its answer counts
            guard run == door.listRun else { return }
            let list = Door.merge(parts)
            if door.list != list { door.list = list }
            door.listFailed = false
        } catch {
            guard run == door.listRun else { return }
            Self.doorLog.error("finger list failed: \(error)")
            door.listFailed = true
        }
    }

    /// The answer is `response` of the call's result; one level deeper when Home Assistant names the device.
    nonisolated static func fingerPart(_ raw: JSONValue) -> (list: Door.FingerList, part: Int, parts: Int)? {
        let r = raw["response"]
        if let p = Door.part(r) ?? Door.part(raw) { return p }
        for v in (r?.object ?? [:]).sorted(by: { $0.key < $1.key }).map(\.value) { if let p = Door.part(v) { return p } }
        return nil
    }

    private func changeFingers(_ name: String, _ data: [String: JSONValue]) async throws {
        do {
            try await working {
                try await doorAction(name, data)
                await loadDoorFingers()
            }
        } catch {
            // without an answer nobody knows whether it was carried out: the list shows it
            await loadDoorFingers()
            throw error
        }
    }

    public func renameDoorFinger(_ person: String, _ finger: String, to new: String) async throws {
        try await changeFingers("finger_umbenennen", ["person": .string(person), "finger": .string(finger), "neu": .string(new)])
    }

    public func deleteDoorFinger(_ person: String, _ finger: String) async throws {
        try await changeFingers("finger_loeschen", ["person": .string(person), "finger": .string(finger)])
    }

    public func renameDoorGuest(_ name: String, to new: String) async throws {
        try await changeFingers("person_umbenennen", ["person": .string(name), "neu": .string(new)])
    }

    /// `until`: Unix seconds, 0 = no end.
    public func setDoorGuestEnd(_ name: String, _ until: Int) async throws {
        try await changeFingers("person_ablauf", ["person": .string(name), "bis": .number(Double(until))])
    }

    public func deleteDoorGuest(_ name: String) async throws {
        try await changeFingers("person_loeschen", ["person": .string(name)])
    }

    /// Starts enrolling: the controller then waits for the finger, `DoorStore.follow` goes along with its states.
    public func startEnroll(person: String, finger: String, until: Int, now: Date = .now) async {
        let run = door.begin(person, finger, until, now: now)
        // one that was left behind would refuse this one
        await callOffLooseEnroll(tries: 1)
        // its own round trip, so nothing is sent for a window that has been closed meanwhile
        if door.stem == nil, let c = doorController { await loadDoorStem(c) }
        guard door.enrolling?.run == run else { return }
        do {
            try await doorAction("finger_anlernen", ["person": .string(person), "finger": .string(finger), "bis": .number(Double(until))])
            door.answered(run, .taken)
        } catch {
            // refused with a reason (the notice shows it); else the start may have come through: the states and the list tell
            if Door.refused(error) { door.end(run, .failed, over: true) }
            else if (error as? HAError) == .notConnected { door.end(run, .offline, over: false) }
            else { door.answered(run, .lost) }
        }
    }

    /// Once a second while a finger is enrolled: when the end was not seen (the phone was locked on the way to the
    /// door), the controller's list tells whether the finger was stored.
    public func settleEnroll(now: Date = .now) async {
        door.checkEnrollTime(now: now)
        // sent a while ago, and still not one of its steps: all of it went by unseen, or it never came through
        if let e = door.enrolling, e.state.step == .start, e.answer != .open, now.timeIntervalSince(e.since) > 5 { door.wonder(.failed, now: now) }
        guard let e = door.enrolling, !e.state.ended, let guess = e.unsure else { return }
        await loadDoorFingers()
        // its steps came in meanwhile
        guard door.enrolling?.run == e.run, door.enrolling?.unsure == guess else { return }
        if !door.listFailed, let list = door.list {
            let there = list.persons.contains { p in Door.sameName(p.name, e.person) && p.fingers.contains { Door.sameName($0.name, e.finger) } }
            // a start that may have got lost may as well still wait there: it is called off to be sure
            if there { door.stored(e.run) } else { door.end(e.run, guess, over: door.enrolling?.answer == .taken) }
        } else if let since = e.unsureSince, now.timeIntervalSince(since) > 10 {
            // nobody knows: neither stored nor failed
            door.end(e.run, .offline, over: false)
        }
    }

    /// Ends an enrolment at the sensor that nobody follows any more: else the next finger there would be stored for
    /// this person. Tried again until the controller has called it off, says that none runs, or its own limit is over.
    private func callOffLooseEnroll(tries: Int = .max) async {
        var n = 0
        while let since = door.loose {
            guard Date.now.timeIntervalSince(since) < Double(Door.enrollSeconds) + 5 else {
                door.loose = nil
                return
            }
            n += 1
            do {
                try await working {
                    if door.stem == nil, let c = doorController { await loadDoorStem(c) }
                    guard let stem = door.stem else { throw HAError.notConnected }
                    _ = try await client.callService("esphome", "\(stem)_anlernen_abbrechen", timeout: .seconds(5))
                }
                if door.loose == since { door.loose = nil }
                return
            } catch {
                // it ended this very moment. Any other error, also one of Home Assistant's, does not say that it is over
                if Door.nothingToCancel(error) {
                    if door.loose == since { door.loose = nil }
                    return
                }
                Self.doorLog.error("calling off the enrolment failed: \(error)")
            }
            guard n < tries, !closed else { return }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    /// The window of an enrolment closes: one that still runs is called off at the sensor too, then the list is read.
    public func closeEnroll() async {
        guard door.enrolling != nil else { return }
        door.clearEnroll()
        await callOffLooseEnroll()
        await loadDoorFingers()
    }

    // MARK: activity

    /// Reads the activity of the last days from Home Assistant's logbook; `buttonRings`: also the controller's button
    /// (the door has no doorbell of its own). What cannot be read leaves the rows before it.
    public func loadDoorActivity(_ c: Door.Controller, buttonRings: Bool, now: Date = .now) async {
        let start = now.addingTimeInterval(-Double(Door.activityDays) * 86_400)
        let contact = Door.contact(of: c, chosen: settings.customization["doorContacts"])
        do {
            async let lock = rawLogbook(c.lock, start: start, end: now)
            async let last = rawLogbook(c.lastOpened, start: start, end: now)
            async let door = contact == nil ? JSONValue.null : rawLogbook(contact!, start: start, end: now)
            async let button = buttonRings && c.button != nil ? rawHistory(c.button!, start: start) : nil
            let rows = (lock: try await lock, last: try await last, contact: try await door,
                        button: try await button.map { Doorbell.rings(c.button!, history: $0) } ?? [])
            guard !Task.isCancelled else { return }
            self.door.raw = rows
            self.door.activityFailed = false
        } catch {
            guard !Task.isCancelled else { return }
            Self.doorLog.error("activity failed: \(error)")
            self.door.activityFailed = true
        }
        self.door.activityLoaded = true
    }

    /// The logbook's rows of one entity as Home Assistant sends them (`when`, `state`, `message`).
    private func rawLogbook(_ id: String, start: Date, end: Date) async throws -> JSONValue {
        try await client.command([
            "type": "logbook/get_events", "start_time": .string(ISO8601.string(start)), "end_time": .string(ISO8601.string(end)),
            "entity_ids": .array([.string(id)]),
        ])
    }

    /// The automation that writes the activity, if Home Assistant has it (`attributes.id` is its config id).
    public var doorLogAutomation: HAEntity? {
        guard let stem = door.stem else { return nil }
        let id = Door.logAutomationId(stem)
        return entities.entities.values.first { $0.entityId.hasPrefix("automation.") && $0.attributes["id"]?.string == id }
    }

    public enum DoorLogProblem: Error, Equatable, Sendable { case denied, failed }

    /// "Einrichten" (admins): writes the activity automation through Home Assistant's REST API, or switches it on again
    /// when it is there but off. Home Assistant reloads its automations itself; the entity then shows up.
    public func setUpDoorLog() async throws {
        guard let c = doorController, let stem = door.stem else { throw DoorLogProblem.failed }
        if let e = doorLogAutomation {
            if e.state != "on" { try await call("automation", "turn_on", target: ["entity_id": .string(e.entityId)]) }
            return
        }
        let status: Int
        do {
            status = try await working {
                try await Self.postConfig(client.baseURL.appendingPathComponent("api/config/automation/config/\(Door.logAutomationId(stem))"),
                                          token: await client.accessToken(), Door.logAutomation(c, stem: stem))
            }
        } catch {
            Self.doorLog.error("activity automation not written: \(error)")
            throw DoorLogProblem.failed
        }
        if status == 401 || status == 403 { throw DoorLogProblem.denied }
        guard (200..<300).contains(status) else { throw DoorLogProblem.failed }
    }

    /// The token goes to Home Assistant's own address only: a redirect is not followed.
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) { completionHandler(nil) }
    }

    private nonisolated static func postConfig(_ url: URL, token: String, _ body: JSONValue) async throws -> Int {
        var r = URLRequest(url: url)
        r.httpMethod = "POST"
        r.timeoutInterval = 20
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONEncoder().encode(body)
        let session = URLSession(configuration: .ephemeral, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (_, response) = try await session.data(for: r)
        return (response as? HTTPURLResponse)?.statusCode ?? 0
    }

    // MARK: door contact

    /// The contact's battery in percent, from the sensor of the same device; nil without one.
    public func doorContactBattery(_ contactId: String) -> Double? {
        guard let r = registries, let device = r.entities.first(where: { $0.entityId == contactId })?.deviceId else { return nil }
        return r.entities.lazy.filter { $0.deviceId == device && $0.entityId.hasPrefix("sensor.") }
            .compactMap { self.entities[$0.entityId] }
            .first { $0.attributes["device_class"]?.string == "battery" }.flatMap { Double($0.state) }
    }

    /// What an admin can choose as the door contact, by name.
    public func doorContactChoices(locale: Locale = .current) -> [HAEntity] {
        entities.entities.values.filter(Door.isContact)
            .sorted { JSCompare.locale($0.friendlyName ?? $0.entityId, $1.friendlyName ?? $1.entityId, locale) == .orderedAscending }
    }
}
