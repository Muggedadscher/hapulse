import SwiftUI
import HAPulseKit
import HAPulseUI
import SentinelKit

/// What the front door needs on every page: the fingers and guests the controller has stored (the page and the
/// overview's hint "Gast abgelaufen"), and what the controller says while a finger is being enrolled. Without a
/// controller in the home it does nothing.
struct DoorHost: ViewModifier {
    @Environment(HomeSession.self) private var session

    func body(content: Content) -> some View {
        let c = session.doorController
        let lock = c.flatMap { session.entities[$0.lock] }
        let count = c?.fingerCount.flatMap { session.entities[$0]?.state } ?? ""
        let state = c.flatMap { session.entities[$0.enroll]?.state }
        let percent = c?.enrollProgress.flatMap { session.entities[$0]?.state }.flatMap(Double.init)
        content
            .onChange(of: lock) { old, new in session.door.lockChanged(from: old, to: new) }
            // again once it is back and when a finger came or went (also from another device)
            .task(id: "\(c?.deviceId ?? "")|\(connected)|\(Door.lockState(lock) == .offline)|\(count)") {
                guard c != nil, connected, Door.lockState(lock) != .offline, session.door.enrolling == nil else { return }
                await session.loadDoorFingers()
            }
            .onChange(of: Said(state: state, percent: percent)) { _, said in session.door.follow(said.state, percent: said.percent) }
            .onChange(of: session.door.enrolling?.state.step) { _, step in
                switch step {
                case .done: session.feel(.success)
                case .failed: session.feel(.failure)
                case nil, .start: break
                case .touch, .lift, .again: session.feel(.tick)
                }
            }
            .task(id: session.door.enrolling?.since) {
                while !Task.isCancelled, let e = session.door.enrolling, !e.state.ended {
                    await session.settleEnroll()
                    try? await Task.sleep(for: .seconds(1))
                }
            }
    }

    private struct Said: Equatable {
        let state: String?
        let percent: Double?
    }

    private var connected: Bool {
        if case .connected = session.status { true } else { false }
    }
}

/// The front door as its page and its row show it, read once per drawing.
@MainActor
struct DoorView {
    let controller: Door.Controller
    let name: String
    let lock: HAEntity?
    let contact: HAEntity?
    let view: Door.View
    let health: Door.Health

    init(_ c: Door.Controller, _ session: HomeSession) {
        controller = c
        name = session.settings.ownName(c.lock) ?? c.name
        lock = session.entities[c.lock]
        contact = session.doorContact(c)
        view = Door.view(lock, contact)
        health = Door.health(c.health.flatMap { session.entities[$0] })
    }

    var offline: Bool { view == .offline }

    /// Only a door that is locked can be opened (also one that stands open: its lock does not know).
    var canOpen: Bool { Door.lockState(lock) == .locked }

    var icon: String {
        switch view {
        case .buzzing: "lucide.lock-open"
        case .open: "lucide.door-open"
        case .offline: "lucide.wifi-off"
        case .locked, .unknown: "lucide.lock"
        }
    }

    var ink: GlasColor {
        switch view {
        case .locked: .greenInk
        case .buzzing: .redInk
        case .open, .offline, .unknown: .warnInk
        }
    }

    var soft: GlasColor {
        switch view {
        case .locked: .greenSoft
        case .buzzing: .redSoft
        case .open, .offline, .unknown: .warnSoft
        }
    }

    func state(_ l: Localizer) -> String { l.t("door.state.\(view.rawValue)") }

    /// "Öffnen" asks first, how long the buzzer runs depends on the door contact.
    func openRequest(_ l: Localizer) -> LockRequest? {
        guard let lock, canOpen else { return nil }
        let key = Door.buzzTime(contact) == Door.buzzContactSeconds ? "door.openQuestionContact" : "door.openQuestion"
        return LockRequest(service: Doorbell.openCall(lock), entity: lock,
                           words: .init(title: l.t("doorbell.openDoor"), question: l.t(key, ["name": .text(name)]), confirm: l.t("doorbell.openDoor"),
                                        sheet: true))
    }

    /// The doorbell of this door: the one whose lock it is, else the only one.
    static func doorbell(_ c: Door.Controller, _ doors: [Doorbell.Config]) -> Doorbell.Config? {
        doors.first { $0.lockEntity == c.lock } ?? (doors.count == 1 ? doors[0] : nil)
    }
}

// MARK: - The row on "Sicherheit"

/// The front door on the security page (web `DoorRow`): its state, "Öffnen", and the way to its own page.
struct DoorRowCard: View {
    let door: Door.Controller
    @Binding var request: LockRequest?
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let l = model.localizer
        let v = DoorView(door, session)
        TimelineView(.periodic(from: .now, by: session.door.openedAt == nil ? 60 : 1)) { context in
            let mine = session.door.justOpened(now: max(context.date, .now))
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            HPListGroup(surface: .card) {
                layout {
                    Button { nav.openDoor() } label: { words(v, l) }
                        .buttonStyle(.plain)
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityIdentifier("hp.securityPage.door.page")
                    HStack(spacing: 8) {
                        openButton(v, opened: mine || v.view == .buzzing, l)
                        Button { nav.openDoor() } label: {
                            HPIcon("lucide.chevron-right", size: 17, strokeWidth: 2).foregroundStyle(.glas(.label3))
                                .frame(minWidth: 24, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        // the row beside it says it already
                        .accessibilityHidden(true)
                    }
                }
                .padding(.vertical, 10)
                .padding(.leading, 14)
                .padding(.trailing, 12)
                .hpPointer(.row)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.securityPage.door")
    }

    private func words(_ v: DoorView, _ l: Localizer) -> some View {
        HStack(spacing: 12) {
            HPIcon(v.icon, size: 18, strokeWidth: 1.75)
                .foregroundStyle(.glas(v.ink))
                .frame(width: 40, height: 40)
                .background(.glas(v.soft), in: Circle())
                .hpSymbolFade(v.icon)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(v.name).hpText(.body, weight: .semibold).foregroundStyle(.glas(.label)).lineLimit(2)
                Text(v.state(l)).hpText(.footnote, weight: v.view == .locked ? nil : .semibold)
                    .foregroundStyle(.glas(v.view == .locked ? .label2 : v.ink))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
    }

    private func openButton(_ v: DoorView, opened: Bool, _ l: Localizer) -> some View {
        Button { request = v.openRequest(l) } label: {
            HStack(spacing: 6) {
                HPIcon(opened ? "lucide.check" : "lucide.lock-open", size: 15, strokeWidth: opened ? 2.6 : 2)
                    .foregroundStyle(.glas(opened ? .greenInk : .label))
                Text(l.t(opened ? "doorbell.opened" : "doorbell.openDoor")).hpText(.subhead, weight: .semibold)
                    .foregroundStyle(.glas(.label))
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 40)
            .background(.glas(.fill), in: Capsule())
        }
        .buttonStyle(HPPressButtonStyle())
        .fixedSize()
        .disabled(!v.canOpen || opened)
        .opacity(v.canOpen || opened || v.view == .buzzing ? 1 : 0.4)
        .accessibilityLabel(Text(verbatim: "\(l.t(opened ? "doorbell.opened" : "doorbell.openDoor")), \(v.name)"))
        .accessibilityIdentifier("hp.securityPage.door.open")
    }
}

// MARK: - Shared parts

/// A person's initial or a coloured symbol before a row.
struct DoorLead: View {
    let kind: DoorText.Row.Lead
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 36

    init(_ kind: DoorText.Row.Lead) { self.kind = kind }

    var body: some View {
        Group {
            switch kind {
            case .person(let name): Text(verbatim: Self.initial(name)).hpText(.subhead, weight: .semibold)
            case .ring: HPIcon("lucide.bell", size: 18)
            case .wrongFinger: HPIcon("lucide.fingerprint-pattern", size: 18)
            case .lockout: HPIcon("lucide.shield-alert", size: 18)
            case .app: HPIcon("lucide.house", size: 18)
            case .door: HPIcon("lucide.door-open", size: 18)
            }
        }
        .foregroundStyle(tone?.ink ?? AnyShapeStyle(.glas(.label2)))
        .frame(width: min(size, 56), height: min(size, 56))
        .background(tone?.soft ?? AnyShapeStyle(.glas(.fill)), in: Circle())
        .accessibilityHidden(true)
    }

    private var tone: HPTone? {
        switch kind {
        case .ring: .orange
        case .wrongFinger, .lockout: .yellow
        case .person, .app, .door: nil
        }
    }

    static func initial(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).first.map { String($0).uppercased() } ?? "?"
    }
}

/// A row with two lines, a lead before it and a chevron where it leads somewhere.
struct DoorListRow<Lead: View>: View {
    let title: String
    var sub: String?
    var subInk: GlasColor = .label2
    var chevron = true
    @ViewBuilder let lead: Lead

    var body: some View {
        HStack(spacing: 12) {
            lead
            VStack(alignment: .leading, spacing: 0) {
                Text(title).hpText(.body).foregroundStyle(.glas(.label))
                if let sub { Text(sub).hpText(.footnote).foregroundStyle(.glas(subInk)) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if chevron { HPIcon("lucide.chevron-right", size: 17, strokeWidth: 2).foregroundStyle(.glas(.label3)) }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 58)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// "+ Finger hinzufügen", the last row of a list.
struct DoorAddRow: View {
    let title: String
    var icon = "lucide.plus"

    var body: some View {
        HStack(spacing: 12) {
            HPIcon(icon, size: 22, strokeWidth: 1.75).foregroundStyle(.glas(.label2)).frame(width: 36)
            Text(title).hpText(.body).foregroundStyle(.accentPart(.accentInk)).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }
}

/// The wide button of the page and its windows.
struct DoorButton: View {
    enum Look { case main, quiet, done }
    let title: String
    var icon: String?
    var look = Look.main
    var busy = false
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if busy {
                    ProgressView().tint(look == .main ? AnyShapeStyle(.accentPart(.onProminent)) : AnyShapeStyle(.glas(.label2)))
                } else if let icon {
                    HPIcon(icon, size: 18, strokeWidth: look == .done ? 2.6 : 2.2)
                        .foregroundStyle(look == .done ? AnyShapeStyle(.glas(.greenInk)) : ink)
                }
                Text(title).hpText(.headline).multilineTextAlignment(.center)
            }
            .foregroundStyle(ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(look == .main ? AnyShapeStyle(.accentPart(.prominent)) : AnyShapeStyle(.glas(.fill)), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(HPPressButtonStyle())
        .opacity(enabled || busy || look == .done ? 1 : 0.4)
    }

    private var ink: AnyShapeStyle { look == .main ? AnyShapeStyle(.accentPart(.onProminent)) : AnyShapeStyle(.glas(.label)) }
}

/// A group of a window: its word above, its explanation below.
struct DoorGroup<Content: View>: View {
    var title: String?
    var foot: String?
    var inset: CGFloat = 16
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label2))
                    .padding(.horizontal, 16)
                    .accessibilityAddTraits(.isHeader)
            }
            HPListGroup(separatorInset: inset) { content }
            if let foot { PoolNote(foot) }
        }
    }
}
