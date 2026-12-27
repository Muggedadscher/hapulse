import SwiftUI
import LocalAuthentication
import os
import HAPulseKit
import HAPulseUI

/// What locks and garage doors are asked to do, the same from their windows, the security page and the detail:
/// unlocking and opening always ask first, a wrong code or a refusal asks again. No answer (connection lost, too slow)
/// does not: the call may have been carried out, the state shows it. Unlocking, opening a lock and opening a garage
/// door then want Face ID (or the device's code) as well (Jannick, 22.12.2026); locking and closing do not.

struct LockRequest: Equatable {
    let service: Locks.Service
    /// one lock, or the locks of a card that "Alle verriegeln" locks. Unlocking and opening are always one lock: there
    /// is no "Alle entriegeln" (Jannick, 22.12.2026: a door opener looks like any lock and would buzz the door open).
    let entities: [HAEntity]
    /// The question in other words than the lock's own (the doorbell: "Öffnen", "Haustür öffnen?").
    var words: Words?
    /// After Home Assistant took the call (the doorbell's button then says "Geöffnet").
    var onDone: (@MainActor () -> Void)?
    /// The person has said so already ("Öffnen" in a notification): no question, Face ID comes at once. A lock with a
    /// code still asks for it, and so does a device that has nothing to ask with (no code set).
    var decided = false
    /// every request is a new one, also the same again
    private let id = UUID()

    struct Words: Equatable {
        let title: String
        let question: String
        let confirm: String
        /// asks in a half sheet of its own instead of the alert (the front door); a lock with a code keeps the alert
        /// with its field
        var sheet = false
    }

    init(service: Locks.Service, entities: [HAEntity], words: Words? = nil, onDone: (@MainActor () -> Void)? = nil) {
        self.service = service
        self.entities = entities
        self.words = words
        self.onDone = onDone
    }

    init(service: Locks.Service, entity: HAEntity, words: Words? = nil, onDone: (@MainActor () -> Void)? = nil) {
        self.init(service: service, entities: [entity], words: words, onDone: onDone)
    }

    static func == (a: LockRequest, b: LockRequest) -> Bool { a.id == b.id }
}

struct DoorRequest: Equatable {
    enum Action: String { case open = "open_cover", close = "close_cover", stop = "stop_cover" }
    let action: Action
    /// one door, or all of a card ("Alle öffnen"); only the ones that can act get the call
    let entities: [HAEntity]
    private let id = UUID()

    init(action: Action, entities: [HAEntity]) {
        self.action = action
        self.entities = entities
    }

    init(action: Action, entity: HAEntity) { self.init(action: action, entities: [entity]) }

    static func == (a: DoorRequest, b: DoorRequest) -> Bool { a.id == b.id }
}

/// Face ID (or the device's code) before a door opens. Only a device without a code has nothing to ask with: then the
/// question before it stays the only check, as in the web (also the simulator). Any other reason not to ask (locked
/// out, no biometry and no code to fall back on) refuses.
enum DeviceOwner {
    /// Why a door stayed shut, in the device log (`log stream --predicate 'subsystem == "HAPulse"'`): the app shows
    /// nothing then, and a test that waits for the door could not tell a refusal from a question that never came.
    private static let log = Logger(subsystem: "HAPulse", category: "DeviceOwner")

    @MainActor
    static func confirm(_ reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            let code = (error as? LAError)?.code
            log.notice("cannot ask: \(error?.code ?? 0, privacy: .public) \(error?.localizedDescription ?? "", privacy: .public)")
            return code == .passcodeNotSet
        }
        do {
            let ok = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            log.notice("answer: \(ok, privacy: .public)")
            return ok
        } catch {
            let e = error as NSError
            log.notice("refused: \(e.code, privacy: .public) \(e.localizedDescription, privacy: .public)")
            return false
        }
    }

    /// What `confirm` is going to ask with; nil = nothing (no code set).
    enum Method { case faceID, touchID, code }

    @MainActor
    static var method: Method? {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else { return nil }
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return .code }
        return switch context.biometryType {
        case .faceID: .faceID
        case .touchID: .touchID
        default: .code
        }
    }
}

extension View {
    /// Carries out the lock requests set in `request`, with the question and the code field they need.
    func lockRequests(_ request: Binding<LockRequest?>) -> some View { modifier(LockRequests(request: request)) }

    /// Carries out the garage door requests set in `request`: closing and stopping at once, opening after the question.
    func doorRequests(_ request: Binding<DoorRequest?>) -> some View { modifier(DoorRequests(request: request)) }
}

private struct LockRequests: ViewModifier {
    @Binding var request: LockRequest?
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    /// The last request; kept while the alert closes, so its title and buttons stay.
    @State private var pending: LockRequest?
    @State private var asking = false
    /// The same question in a half sheet (`Words.sheet`).
    @State private var sheet: SheetQuestion?
    @State private var code = ""

    private struct SheetQuestion: Identifiable {
        let id = UUID()
        let request: LockRequest
        let words: LockRequest.Words
    }

    func body(content: Content) -> some View {
        let l = model.localizer
        content
            .onChange(of: request) { _, new in
                guard let new else { return }
                request = nil
                guard !new.entities.isEmpty else { return }
                let settled = new.decided && !new.entities.contains(where: Locks.needsCode) && DeviceOwner.method != nil
                if Locks.needsDialog(new.service, new.entities), !settled { ask(new) } else { run(new, code: "") }
            }
            .alert(pending.map { $0.words?.title ?? l.t($0.service != .lock ? "security.locks.unlock" : "security.locks.lock") } ?? "",
                   isPresented: $asking, presenting: pending) { r in
                if r.entities.contains(where: Locks.needsCode) {
                    SecureField(l.t("security.locks.codePlaceholder"), text: $code)
                        .keyboardType(r.entities.filter(Locks.needsCode).allSatisfy(Locks.codeIsNumeric) ? .numberPad : .default)
                }
                Button(l.t("security.locks.cancel"), role: .cancel) {}
                // opening asks and looks like unlocking (web `LockConfirm`)
                Button(r.words?.confirm ?? l.t(r.service != .lock ? "security.locks.unlock" : "security.locks.lock"),
                       role: r.service != .lock ? .destructive : nil) { run(r, code: code) }
                    .disabled(r.entities.contains(where: Locks.needsCode) && code.isEmpty)
            } message: { r in
                Text(question(r, l))
            }
            .sheet(item: $sheet) { q in
                QuestionSheet(title: q.words.title, question: q.words.question, confirm: q.words.confirm, asksOwner: true) { run(q.request, code: "") }
            }
    }

    private func question(_ r: LockRequest, _ l: Localizer) -> String {
        if let own = r.words?.question { return own }
        let unlock = r.service != .lock
        if unlock || r.entities.count == 1 {
            // unlocking is always one lock (see `LockRequest.entities`)
            return l.t(unlock ? "security.locks.confirmUnlockOne" : "security.locks.confirmLockOne", ["name": .text(session.name(of: r.entities[0]))])
        }
        return l.t("security.locks.confirmLockAll", ["count": .number(Double(r.entities.count))])
    }

    private func ask(_ r: LockRequest) {
        if let words = r.words, words.sheet, !r.entities.contains(where: Locks.needsCode) {
            sheet = SheetQuestion(request: r, words: words)
            return
        }
        code = ""
        pending = r
        asking = true
    }

    /// Sends the call to every lock (the code to those that need one); the locks that are refused (wrong code, Home
    /// Assistant error) → the question again for them alone, with an empty field. Unlocking and opening want Face ID
    /// first; after it only the locks that still need the call get it (the question may have stood open a while).
    private func run(_ r: LockRequest, code: String) {
        let session = session
        let reason = question(r, model.localizer)
        Task { @MainActor in
            if r.service != .lock, !(await DeviceOwner.confirm(reason)) {
                session.feel(.failure)
                return
            }
            let locks = r.entities.filter { Locks.stillNeeds(session.entities[$0.entityId], r.service) }
            // gone while the question stood open: nothing is sent, and nothing was opened
            if locks.isEmpty, r.entities.contains(where: { !Locks.reachable(session.entities[$0.entityId]) }) {
                session.feel(.failure)
                session.notify("toast.notConnected")
                return
            }
            guard !locks.isEmpty else {
                // all there already (the doorbell's door counts as done)
                session.feel(.success)
                r.onDone?()
                return
            }
            // every lock at once like the web (`Promise.allSettled`); a refusal shows its notice (`HomeSession.call`)
            // one task per lock, all started before the first is awaited (a task group here trips the region-based
            // isolation checker of Xcode 27.2: "pattern … does not understand", 22.12.2026)
            let calls = locks.map { e in
                let own = Locks.needsCode(e) ? code : nil
                return (e, Task { @MainActor () -> Error? in
                    do {
                        try await session.callLock(r.service, e, code: own)
                        return nil
                    } catch { return error }
                })
            }
            var failed: [(HAEntity, Error)] = []
            for (e, call) in calls { if let error = await call.value { failed.append((e, error)) } }
            if failed.isEmpty {
                session.feel(.success)
                r.onDone?()
                return
            }
            session.feel(.failure)
            let refused = failed.filter { HAError.refused($0.1) }.map(\.0)
            if !refused.isEmpty, Locks.needsDialog(r.service, refused) {
                // a quick refusal can land while the alert still closes; wait for that first. A question that is
                // open by then is for another lock and stays
                try? await Task.sleep(for: .milliseconds(400))
                if !asking, sheet == nil { ask(LockRequest(service: r.service, entities: refused, words: r.words, onDone: r.onDone)) }
            }
        }
    }
}

private struct DoorRequests: ViewModifier {
    @Binding var request: DoorRequest?
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    /// The doors to open; kept while the alert closes.
    @State private var pending: [HAEntity]?
    @State private var asking = false

    func body(content: Content) -> some View {
        let l = model.localizer
        content
            .onChange(of: request) { _, new in
                guard let new else { return }
                request = nil
                switch new.action {
                case .stop: send(new)
                case .open, .close:
                    // only the doors that can act right now (web `garageTargets`)
                    let targets = Garage.targets(new.entities, new.action == .open ? .open : .close)
                    guard !targets.isEmpty else { return }
                    if new.action == .open { ask(targets) } else { send(DoorRequest(action: .close, entities: targets)) }
                }
            }
            .alert(l.t("garage.open"), isPresented: $asking, presenting: pending) { doors in
                Button(l.t("garage.cancel"), role: .cancel) {}
                Button(l.t("garage.open"), role: .destructive) { send(DoorRequest(action: .open, entities: doors)) }
            } message: { doors in
                Text(question(doors, l))
            }
    }

    private func question(_ doors: [HAEntity], _ l: Localizer) -> String {
        doors.count == 1 ? l.t("garage.confirmOpenOne", ["name": .text(session.name(of: doors[0]))])
            : l.t("garage.confirmOpenAll", ["count": .number(Double(doors.count))])
    }

    private func ask(_ doors: [HAEntity]) {
        pending = doors
        asking = true
    }

    /// Sends a cover service to the doors; opening wants Face ID first, and a refused opening asks again once the
    /// alert has closed.
    private func send(_ r: DoorRequest) {
        let session = session
        let reason = question(r.entities, model.localizer)
        Task { @MainActor in
            var doors = r.entities
            if r.action == .open {
                guard await DeviceOwner.confirm(reason) else {
                    session.feel(.failure)
                    return
                }
                // the question may have stood open for a while: a door that moves by now must not get another impulse
                doors = doors.filter { session.entities[$0.entityId].map { Garage.canAct($0, .open) } ?? false }
                guard !doors.isEmpty else {
                    session.feel(.failure)
                    return
                }
            }
            // one task per door, all started first (see the locks above for why not a task group)
            let calls = doors.map { door in
                (door, Task { @MainActor () -> Error? in
                    do {
                        try await session.call("cover", r.action.rawValue, target: ["entity_id": .string(door.entityId)])
                        return nil
                    } catch { return error }
                })
            }
            var failed: [(HAEntity, Error)] = []
            for (door, call) in calls { if let error = await call.value { failed.append((door, error)) } }
            if failed.isEmpty {
                session.feel(.success)
                return
            }
            session.feel(.failure)
            // only the refused doors are asked about again: the others have their impulse already
            let refused = failed.filter { HAError.refused($0.1) }.map(\.0)
            if r.action == .open, !refused.isEmpty {
                try? await Task.sleep(for: .milliseconds(400))
                if !asking { ask(refused) }
            }
        }
    }
}

/// Stop (only while it moves and when it can), Close, Open of a garage door or gate; only what it can do now is
/// enabled.
struct DoorButtons: View {
    let door: HAEntity
    @Binding var request: DoorRequest?
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer
        let name = session.name(of: door)
        HPActionRow {
            if Garage.canStop(door) {
                button("lucide.square", l.t("garage.stop"), name, .stop, iconSize: 13)
            }
            button("lucide.arrow-down", l.t("garage.close"), name, .close).disabled(!Garage.canAct(door, .close))
            button("lucide.arrow-up", l.t("garage.open"), name, .open).disabled(!Garage.canAct(door, .open))
        }
    }

    private func button(_ icon: String, _ title: String, _ name: String, _ action: DoorRequest.Action, iconSize: CGFloat = 15) -> some View {
        HPActionButton(title, icon: icon, iconSize: iconSize, label: "\(title): \(name)") {
            request = DoorRequest(action: action, entity: door)
        }
    }
}
