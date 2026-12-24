import SwiftUI
import HAPulseKit
import HAPulseUI

/// How bright the name plate and the bell button are in the dark; while the slider moves they light up at the door.
struct DoorLightCard: View {
    let door: Door.Controller
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer
        if let e = door.brightness.flatMap({ session.entities[$0] }), let value = Double(e.state) {
            let low = e.attributes["min"]?.number ?? 10, high = e.attributes["max"]?.number ?? 100
            VStack(alignment: .leading, spacing: 6) {
                HPCardHead(l.t("door.light"), icon: "lucide.lightbulb")
                HPCard {
                    SettledSlider(title: l.t("door.lightDark"), reported: value, range: low...max(high, low + 1), tint: HPTone.neutral.fill,
                                  id: "hp.door.light.slider", text: { l.number($0, maxDecimals: 0) + "\u{00A0}%" },
                                  send: { session.setDoorBrightness(door, $0) }, step: e.attributes["step"]?.number ?? 5,
                                  row: .init(icon: "lucide.moon", low: "lucide.sun-dim", high: "lucide.sun"))
                }
                PoolNote(l.t("door.lightFoot"))
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hp.door.light")
        }
    }
}

/// What only admins see: whether the technical side is in order, and the way to it.
struct DoorAdminCard: View {
    let door: DoorView
    /// a doorbell rings at this door
    let hasBell: Bool
    let onTech: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(WindowNav.self) private var nav

    var body: some View {
        let l = model.localizer
        let state: (String, HPTone?) = door.offline ? ("door.state.offline", .yellow) : door.health.ok ? ("door.tech.ok", nil) : ("door.tech.fault", .yellow)
        VStack(alignment: .leading, spacing: 6) {
            HPCardHead(l.t("door.admin"), icon: "lucide.shield-check")
            HPListGroup(separatorInset: hasBell ? 50 : 16, surface: .card) {
                if hasBell {
                    Button { nav.openSettings(.doorbell) } label: {
                        PoolRow(icon: "lucide.music", title: l.t("door.bellSound"), chevron: true)
                    }
                    .buttonStyle(.plain)
                    .hpPointer(.row)
                    .accessibilityIdentifier("hp.door.bellSound")
                }
                Button(action: onTech) {
                    PoolRow(icon: "lucide.cpu", title: l.t("door.tech"), value: l.t(state.0), valueTone: state.1, chevron: true)
                }
                .buttonStyle(.plain)
                .hpPointer(.row)
                .hpZoomSource(DoorWindow.tech.zoomID)
                .accessibilityIdentifier("hp.door.tech")
            }
            PoolNote(l.t("door.adminFoot"))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.door.admin")
    }
}

/// The technical side of the door (admins): what answers, which door contact counts, the activity with names, the
/// firmware, and the restart.
struct DoorTechWindow: View {
    let onClose: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @State private var asks = false
    @State private var restarting = false
    /// setting up the activity automation
    @State private var setting = false
    @State private var problem: HomeSession.DoorLogProblem?
    @State private var height: CGFloat = 0
    @State private var pulled = false

    var body: some View {
        let l = model.localizer
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let c = session.doorController {
                        let v = DoorView(c, session)
                        parts(v, l)
                        restart(v, l)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height + $0.contentInsets.top } action: { _, new in
                if new > 0, abs(new - height) > 1 { height = new }
            }
            .navigationTitle(l.t("door.tech"))
            .modifier(DoorWindowFrame(onClose: onClose))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hp.door.techWindow")
        }
        .environment(\.poolInWindow, true)
        .hpWindowHeight(height > 0 ? height : nil, pulled: $pulled)
        .hpSheetSurface()
        .sheet(isPresented: $asks) {
            QuestionSheet(title: l.t("door.tech.restart"), question: l.t("door.tech.restartQuestion"), confirm: l.t("door.tech.restartAction")) { restartNow() }
                .hpFeedback()
        }
    }

    private func parts(_ v: DoorView, _ l: Localizer) -> some View {
        let locked = Door.lockout(v.controller.lockout.flatMap { session.entities[$0] }, until: nil).locked
        let firmware = v.controller.firmware?.split(separator: " ").first.map(String.init)
        return VStack(alignment: .leading, spacing: 6) {
            HPListGroup(separatorInset: 50) {
                PoolRow(icon: "lucide.cpu", title: l.t("door.tech.controller"), value: l.t(v.offline ? "door.state.offline" : "door.tech.connected"),
                        valueTone: v.offline ? .yellow : nil)
                if !v.offline {
                    PoolRow(icon: "lucide.fingerprint-pattern", title: l.t("door.finger"),
                            value: l.t(v.health.sensor ? "door.tech.noAnswer" : locked ? "door.locked" : "door.ready"),
                            valueTone: v.health.sensor || locked ? .yellow : nil)
                    if v.health.button {
                        PoolRow(icon: "lucide.bell", title: l.t("door.tech.button"), value: l.t("door.tech.buttonStuck"), valueTone: .yellow)
                    }
                    if v.health.buzzer {
                        PoolRow(icon: "lucide.zap", title: l.t("door.buzzer"), value: l.t("door.tech.buzzerCut"), valueTone: .yellow)
                    }
                }
                contact(v, l)
                log(l)
                if let firmware { PoolRow(icon: "lucide.package", title: l.t("door.tech.firmware"), value: firmware) }
            }
            if let problem {
                Text(l.t(problem == .denied ? "door.tech.logDenied" : "door.tech.logFailed")).hpText(.footnote).foregroundStyle(.glas(.warnInk))
                    .padding(.horizontal, 16)
                    .padding(.top, 2)
            }
            PoolNote(l.t("door.tech.contactFoot"))
        }
    }

    // MARK: door contact

    @ViewBuilder private func contact(_ v: DoorView, _ l: Localizer) -> some View {
        let choices = session.doorContactChoices(locale: Locale(identifier: l.locale.rawValue))
        if v.contact != nil || !choices.isEmpty {
            let own = v.contact?.entityId
            Menu {
                Picker(l.t("door.tech.contact"), selection: Binding(get: { own ?? "" }, set: { choose(v.controller, $0) })) {
                    Text(l.t("door.tech.contactNone")).tag("")
                    ForEach(choices, id: \.entityId) { e in
                        Text(session.settings.ownName(e.entityId) ?? e.friendlyName ?? e.entityId).tag(e.entityId)
                    }
                }
            } label: {
                PoolRow(icon: "lucide.door-closed", title: l.t("door.tech.contact"), value: contactValue(v, l),
                        valueTone: v.contact != nil && Door.contactState(v.contact) == .offline ? .yellow : nil, chevron: true)
            }
            .buttonStyle(.plain)
            .hpPointer(.row)
            .accessibilityIdentifier("hp.door.tech.contact")
        }
    }

    private func contactValue(_ v: DoorView, _ l: Localizer) -> String {
        guard let e = v.contact else { return l.t("door.tech.contactChoose") }
        if Door.contactState(e) == .offline { return l.t("door.state.offline") }
        if let b = session.doorContactBattery(e.entityId) {
            return l.t("door.tech.contactBattery", ["percent": .text(l.number(b, maxDecimals: 0) + "\u{00A0}%")])
        }
        return l.t("door.tech.connected")
    }

    private func choose(_ c: Door.Controller, _ id: String) {
        Task { session.feel(await session.saveDoorContact(c.deviceId, id.isEmpty ? nil : id) ? .success : .failure) }
    }

    // MARK: activity with names

    @ViewBuilder private func log(_ l: Localizer) -> some View {
        // without the controller's node name nobody knows which events are its own
        if session.door.stem != nil {
            let on = session.doorLogAutomation?.state == "on"
            if on {
                PoolRow(icon: "lucide.history", title: l.t("door.tech.log"), value: l.t("door.tech.logOn"))
            } else {
                HStack(spacing: 12) {
                    HPIcon("lucide.history", size: 22, strokeWidth: 1.75).foregroundStyle(.glas(.label2))
                    Text(l.t("door.tech.log")).hpText(.body).foregroundStyle(.glas(.label)).frame(maxWidth: .infinity, alignment: .leading)
                    if setting {
                        ProgressView()
                    } else {
                        Button { setUp() } label: {
                            Text(l.t("door.tech.logSetUp")).hpText(.body, weight: .semibold).foregroundStyle(.accentPart(.accentInk))
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("hp.door.tech.log")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
                .frame(minHeight: 52)
            }
        }
    }

    private func setUp() {
        guard !setting else { return }
        setting = true
        problem = nil
        Task {
            defer { setting = false }
            do {
                try await session.setUpDoorLog()
                session.feel(.success)
            } catch {
                problem = error as? HomeSession.DoorLogProblem ?? .failed
                session.feel(.failure)
            }
        }
    }

    // MARK: restart

    @ViewBuilder private func restart(_ v: DoorView, _ l: Localizer) -> some View {
        if v.controller.restart != nil, !v.offline {
            DoorGroup(foot: l.t("door.tech.foot")) {
                Button { asks = true } label: {
                    HStack(spacing: 12) {
                        HPIcon("lucide.rotate-ccw", size: 22, strokeWidth: 1.75)
                        Text(l.t("door.tech.restart")).hpText(.body).frame(maxWidth: .infinity, alignment: .leading)
                        if restarting { ProgressView() }
                    }
                    .foregroundStyle(.glas(.redInk))
                    .padding(.horizontal, 16)
                    .frame(minHeight: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hpPointer(.row)
                .disabled(restarting)
                .accessibilityIdentifier("hp.door.tech.restart")
            }
        }
    }

    private func restartNow() {
        guard !restarting, let c = session.doorController else { return }
        restarting = true
        Task {
            defer { restarting = false }
            do {
                try await session.restartDoor(c)
                session.feel(.success)
            } catch {
                // its notice stands over the window
                session.feel(.failure)
            }
        }
    }
}

/// The window the page has open.
struct DoorWindowView: View {
    let window: DoorWindow
    let camera: DoorCamera?
    let onClose: () -> Void
    @Environment(HomeSession.self) private var session

    var body: some View {
        switch window {
        case .activity:
            DoorActivityWindow(name: session.doorController.map { DoorView($0, session).name } ?? "", camera: camera, onClose: onClose)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .hpSheetSurface()
        case .person(let id): DoorPeopleWindow(subject: .resident(id), onClose: onClose)
        case .guest(let name): DoorPeopleWindow(subject: .guest(name), onClose: onClose)
        case .addGuest: DoorPeopleWindow(subject: .new, onClose: onClose)
        case .tech: DoorTechWindow(onClose: onClose)
        }
    }
}
