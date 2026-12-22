import SwiftUI
import HAPulseKit
import HAPulseUI

/// What locks and garage doors are asked to do, the same from their windows and from the detail: unlocking and opening
/// always ask first, a wrong code or a refusal asks again. No answer (connection lost, too slow) does not: the call may
/// have been carried out, the state shows it.

struct LockRequest: Equatable {
    let service: Locks.Service
    let entity: HAEntity
    /// The question in other words than the lock's own (the doorbell: "Öffnen", "Haustür öffnen?").
    var words: Words?
    /// After Home Assistant took the call (the doorbell's button then says "Geöffnet").
    var onDone: (@MainActor () -> Void)?
    /// every request is a new one, also the same again
    private let id = UUID()

    struct Words: Equatable {
        let title: String
        let question: String
        let confirm: String
    }

    init(service: Locks.Service, entity: HAEntity, words: Words? = nil, onDone: (@MainActor () -> Void)? = nil) {
        self.service = service
        self.entity = entity
        self.words = words
        self.onDone = onDone
    }

    static func == (a: LockRequest, b: LockRequest) -> Bool { a.id == b.id }
}

struct DoorRequest: Equatable {
    enum Action: String { case open = "open_cover", close = "close_cover", stop = "stop_cover" }
    let action: Action
    let entity: HAEntity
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
    @State private var code = ""

    func body(content: Content) -> some View {
        let l = model.localizer
        content
            .onChange(of: request) { _, new in
                guard let new else { return }
                request = nil
                if Locks.needsDialog(new.service, [new.entity]) { ask(new) } else { run(new, code: "") }
            }
            .alert(pending.map { $0.words?.title ?? l.t($0.service != .lock ? "security.locks.unlock" : "security.locks.lock") } ?? "",
                   isPresented: $asking, presenting: pending) { r in
                if Locks.needsCode(r.entity) {
                    SecureField(l.t("security.locks.codePlaceholder"), text: $code)
                        .keyboardType(Locks.codeIsNumeric(r.entity) ? .numberPad : .default)
                }
                Button(l.t("security.locks.cancel"), role: .cancel) {}
                // opening asks and looks like unlocking (web `LockConfirm`)
                Button(r.words?.confirm ?? l.t(r.service != .lock ? "security.locks.unlock" : "security.locks.lock"),
                       role: r.service != .lock ? .destructive : nil) { run(r, code: code) }
                    .disabled(Locks.needsCode(r.entity) && code.isEmpty)
            } message: { r in
                Text(r.words?.question ?? l.t(r.service != .lock ? "security.locks.confirmUnlockOne" : "security.locks.confirmLockOne",
                                              ["name": .text(session.name(of: r.entity))]))
            }
    }

    private func ask(_ r: LockRequest) {
        code = ""
        pending = r
        asking = true
    }

    /// Sends the call; refused (wrong code, Home Assistant error) → the question again with an empty field.
    private func run(_ r: LockRequest, code: String) {
        let session = session
        let data: [String: JSONValue]? = Locks.needsCode(r.entity) ? ["code": .string(code)] : nil
        Task { @MainActor in
            // a refusal shows its notice (`HomeSession.call`)
            do {
                try await session.call("lock", r.service.rawValue, data: data, target: ["entity_id": .string(r.entity.entityId)])
                session.feel(.success)
                r.onDone?()
            } catch {
                // a quick refusal can land while the alert still closes; wait for that first. A question that is
                // open by then is for another lock and stays
                if HAError.refused(error), Locks.needsDialog(r.service, [r.entity]) {
                    try? await Task.sleep(for: .milliseconds(400))
                    if !asking { ask(r) }
                }
            }
        }
    }
}

private struct DoorRequests: ViewModifier {
    @Binding var request: DoorRequest?
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    /// The door to open; kept while the alert closes.
    @State private var pending: HAEntity?
    @State private var asking = false

    func body(content: Content) -> some View {
        let l = model.localizer
        content
            .onChange(of: request) { _, new in
                guard let new else { return }
                request = nil
                if new.action == .open { ask(new.entity) } else { send(new) }
            }
            .alert(l.t("garage.open"), isPresented: $asking, presenting: pending) { door in
                Button(l.t("garage.cancel"), role: .cancel) {}
                Button(l.t("garage.open"), role: .destructive) { send(DoorRequest(action: .open, entity: door)) }
            } message: { door in
                Text(l.t("garage.confirmOpenOne", ["name": .text(session.name(of: door))]))
            }
    }

    private func ask(_ door: HAEntity) {
        pending = door
        asking = true
    }

    /// Sends a cover service to one door; a refused opening asks again once the alert has closed.
    private func send(_ r: DoorRequest) {
        let session = session
        // the question may have stood open for a while: a door that moves by now must not get another impulse
        if r.action == .open, let now = session.entities[r.entity.entityId], !Garage.canAct(now, .open) {
            session.feel(.failure)
            return
        }
        Task { @MainActor in
            do {
                try await session.call("cover", r.action.rawValue, target: ["entity_id": .string(r.entity.entityId)])
                session.feel(.success)
            } catch {
                if r.action == .open, HAError.refused(error) {
                    try? await Task.sleep(for: .milliseconds(400))
                    if !asking { ask(r.entity) }
                }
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
