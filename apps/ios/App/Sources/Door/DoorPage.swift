import SwiftUI
import HAPulseKit
import HAPulseUI
import SentinelKit

/// The windows of the front door's page.
enum DoorWindow: Identifiable, Hashable {
    case activity
    /// a person of the house (`person.<id>`), a guest by name, a new guest
    case person(String), guest(String), addGuest
    case tech

    var id: Self { self }
    var zoomID: String { "door.\(self)" }
}

/// The front door (web `pages/Door.tsx`, under "Sicherheit"): the camera at the door, whether it is locked, "Öffnen",
/// what happened, whose fingers open it, the guests, the light at the door and, for admins, the technical side. Parts
/// appear only when Home Assistant has what they show: no camera without Sentinel, no "Tür" without a door contact.
struct DoorPage: View {
    @Environment(AppController.self) private var app
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(DoorbellModel.self) private var doorbell
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var phase
    @State private var request: LockRequest?
    @State private var window: DoorWindow?
    @State private var width: CGFloat = 0

    var body: some View {
        let l = model.localizer
        let c = session.doorController
        let name = c.map { DoorView($0, session).name }
        Group {
            // the controller is found by the registries
            if let c { page(DoorView(c, session), l) } else if session.loaded, session.registryFetches > 0 { none(l) } else { PageScroll { PagePlaceholder(.door, columns: columns) } }
        }
        .onChange(of: c == nil ? nil : camera != nil, initial: true) { _, there in
            if let there { LastOverview.keep(doorCamera: there) }
        }
        .hpArrives(c == nil)
        .remembersPage("door", complete: c != nil && session.loaded)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // its name from the last time while it waits
        .pageTitle(name ?? (session.loaded && session.registryFetches > 0 ? nil : PageMemory.title("door", demo: app.isDemo)) ?? l.t("door.title"), pushed: true)
        .onChange(of: name, initial: true) { _, name in
            if let name { PageMemory.keep(title: name, of: "door", demo: app.isDemo) }
        }
        .lockRequests($request)
        // a window belongs to this page: another tab in front closes it
        .onChange(of: nav.selection) { window = nil }
        .task(id: "\(phase == .active)|\(window != nil)") { if phase == .active { await session.refreshDoorFingers() } }
        .sheet(item: $window, onDismiss: { Task { await session.closeEnroll() } }) { w in
            // an answer that comes late closes its own window, not the one opened after it
            DoorWindowView(window: w, camera: camera) { if window == w { window = nil } }
                .hpZoomTarget(w.zoomID)
                // also when the page is taken away under it
                .onDisappear { Task { await session.closeEnroll() } }
                .hpFeedback()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.door")
    }

    private func none(_ l: Localizer) -> some View {
        PageScroll {
            ChipWindowEmpty(icon: "lucide.door-closed", title: l.t("door.none.title"), text: l.t("door.none.desc"))
                .accessibilityIdentifier("hp.door.none")
        }
    }

    private func page(_ v: DoorView, _ l: Localizer) -> some View {
        PageScroll {
            DoorHero(door: v, camera: camera, wide: columns > 1, request: $request)
            switch columns {
            case 1:
                activity(v)
                fingers
                guests
                light(v)
                admin(v)
            case 2:
                HStack(alignment: .top, spacing: 20) {
                    column { activity(v); light(v) }
                    column { fingers; guests; admin(v) }
                }
            default:
                HStack(alignment: .top, spacing: 20) {
                    column { activity(v) }
                    column { fingers; guests }
                    column { light(v); admin(v) }
                }
            }
        }
        .modifier(DoorActivityLoader(door: v.controller, rings: rings))
    }

    private func column<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 20) { content() }.frame(maxWidth: .infinity, alignment: .topLeading)
    }

    /// One on the phone and with the accessibility text sizes; on the iPad two in portrait, three beside the sidebar in
    /// landscape (13": 1032 and about 1090 points).
    private var columns: Int {
        guard sizeClass == .regular, !typeSize.isAccessibilitySize else { return 1 }
        return width > 1040 ? 3 : width >= 640 ? 2 : 1
    }

    private func activity(_ v: DoorView) -> some View {
        DoorActivityCard(name: v.name, camera: camera) { window = .activity }
    }

    private var fingers: some View { DoorFingersCard { window = .person($0) } }

    private var guests: some View { DoorGuestsCard(onGuest: { window = .guest($0) }, onAdd: { window = .addGuest }) }

    private func light(_ v: DoorView) -> some View { DoorLightCard(door: v.controller) }

    @ViewBuilder private func admin(_ v: DoorView) -> some View {
        if session.isAdmin { DoorAdminCard(door: v, hasBell: bell != nil) { window = .tech } }
    }

    // MARK: the doorbell at this door

    private var bell: Doorbell.Config? {
        session.doorController.flatMap {
            DoorView.doorbell($0, doorbell.doorbells(session, locale: Locale(identifier: model.localizer.locale.rawValue)))
        }
    }

    private var camera: DoorCamera? {
        guard let client = NvrAccess.client(session), let id = bell?.cameraId else { return nil }
        return DoorCamera(client: client, id: id, talks: doorbell.talkers.contains(id))
    }

    /// The rings of the doorbell; nil = the door has none, the controller's button counts.
    private var rings: [Int64]? { bell.map { doorbell.state.rings[$0.id] ?? [] } }
}

/// The camera at the door.
struct DoorCamera {
    let client: SentinelClient
    let id: String
    /// it has a speaker to talk through
    var talks = false
}

/// Reads the activity when the page opens and again after everything that writes a line: shortly after, and once more
/// because Home Assistant's logbook is a few seconds behind.
private struct DoorActivityLoader: ViewModifier {
    let door: Door.Controller
    let rings: [Int64]?
    @Environment(HomeSession.self) private var session

    func body(content: Content) -> some View {
        content
            .task(id: key) {
                guard connected else { return }
                if session.door.activityLoaded { try? await Task.sleep(for: .milliseconds(1500)) }
                guard !Task.isCancelled else { return }
                await load()
                try? await Task.sleep(for: .milliseconds(5500))
                guard !Task.isCancelled else { return }
                await load()
            }
            .onChange(of: rings, initial: true) { _, new in session.door.buildActivity(rings: new) }
    }

    private func load() async {
        await session.loadDoorActivity(door, buttonRings: rings == nil)
        guard !Task.isCancelled else { return }
        session.door.buildActivity(rings: rings)
    }

    private var key: String {
        let ids: [String?] = [door.lock, door.lastOpened, door.lockout, door.button, session.doorContact(door)?.entityId, session.doorLogAutomation?.entityId]
        let states = ids.map { id -> String in
            guard let id else { return "-" }
            let e = session.entities[id]
            return "\(id)=\(e?.state ?? "")@\(e?.lastChangedMs ?? 0)"
        }
        return (states + ["\(connected)", "\(rings == nil)"]).joined(separator: "|")
    }

    private var connected: Bool {
        if case .connected = session.status { true } else { false }
    }
}

// MARK: - The head

/// The picture of the door, whether it is locked and who opened last, the door contact and the finger sensor, "Öffnen".
private struct DoorHero: View {
    let door: DoorView
    let camera: DoorCamera?
    let wide: Bool
    @Binding var request: LockRequest?
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var releasing = false
    /// beside the picture a button does not run across the whole card
    private static let buttonWidth: CGFloat = 360

    var body: some View {
        let l = model.localizer
        // by the second while the buzzer runs or this device has just opened
        let running = door.view == .buzzing || session.door.openedAt != nil
        Group {
            if let camera, wide {
                DoorSplit(fraction: DoorSplit.picture) {
                    LivePicture(client: camera.client, camera: camera.id, place: .door(fills: true), talks: camera.talks)
                    words(l, running).padding(20)
                }
            } else {
                VStack(spacing: 0) {
                    if let camera { LivePicture(client: camera.client, camera: camera.id, place: .door(fills: false), talks: camera.talks) }
                    words(l, running).padding(16)
                }
            }
        }
        .background(.glas(.card), in: shape)
        .clipShape(shape)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.door.hero")
        .measuredHead()
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 26, style: .continuous) }

    private func words(_ l: Localizer, _ running: Bool) -> some View {
        TimelineView(.periodic(from: .now, by: running ? 1 : 30)) { context in
            let now = max(context.date, Date.now)
            VStack(alignment: .leading, spacing: 14) {
                head(l, now: now)
                cells(l, now: now)
                buttons(l, now: now)
            }
        }
    }

    // MARK: state

    private func left(_ now: Date) -> Int {
        Door.buzzLeft(door.lock, now: Doorbell.ms(now), total: Door.buzzTime(door.contact))
    }

    private func head(_ l: Localizer, now: Date) -> some View {
        let total = Door.buzzTime(door.contact), left = left(now)
        return HStack(spacing: 12) {
            HPIcon(door.icon, size: 28, strokeWidth: 1.75)
                .hpSymbolFade(door.icon)
                .foregroundStyle(.glas(door.ink))
                .hpSymbolFrame(60)
                .background(.glas(door.soft), in: Circle())
                .overlay {
                    if door.view == .buzzing {
                        Circle().trim(from: 0, to: left > 0 ? Double(left) / Double(total) : 1)
                            .stroke(.glas(.redInk), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .padding(-3)
                            .hpAnimation(.linear(duration: 1), value: left)
                            .transition(.opacity)
                    }
                }
                .hpAnimation(HPMotion.smooth, value: door.view)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                if let kicker = kicker(l, now: now) {
                    Text(verbatim: kicker).hpText(.footnote).foregroundStyle(.glas(.label2)).lineLimit(2)
                } else if !session.door.activityLoaded {
                    Text(verbatim: l.t("door.lastOpenedAt", ["time": .text("08:08")])).hpText(.footnote).valueToCome(true)
                }
                Text(door.state(l)).hpText(.title2).foregroundStyle(.glas(door.ink))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .contentTransition(.opacity)
                    .hpAnimation(HPMotion.smooth, value: door.view)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hp.door.state")
    }

    private func kicker(_ l: Localizer, now: Date) -> String? {
        let mine = session.door.openedAt.map { at in
            door.lock.map { abs(at.timeIntervalSince($0.lastChanged)) < Door.openedNear } ?? false
        } ?? false
        return DoorText(l).kicker(door.view, lock: door.lock, contact: door.contact, lastOpened: session.entities[door.controller.lastOpened],
                                  newest: session.door.activity.first { $0.kind.opened }, mine: mine, names: session.personNames, now: now)
    }

    private var lockout: (locked: Bool, until: Int64?) {
        Door.lockout(door.controller.lockout.flatMap { session.entities[$0] }, until: door.controller.lockoutUntil.flatMap { session.entities[$0] })
    }

    private func cells(_ l: Localizer, now: Date) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 16))
        let contact = Door.contactState(door.contact)
        return layout {
            if let contact {
                cell(contact == .open ? "lucide.door-open" : "lucide.door-closed", l.t("door.contact"),
                     l.t(contact == .open ? "door.contactOpen" : contact == .closed ? "door.contactClosed" : "door.state.offline"),
                     contact == .closed ? .label : .warnInk)
                if !typeSize.isAccessibilitySize {
                    Rectangle().fill(.glas(.sep)).frame(width: 0.5).padding(.vertical, 2).accessibilityHidden(true)
                }
            }
            if door.view == .buzzing {
                let left = left(now)
                cell("lucide.clock", l.t("door.buzzer"), left > 0 ? l.t("door.buzzLeft", ["s": .number(Double(left))]) : l.t("door.buzzOn"), .label)
            } else {
                let gone = door.offline || door.health.sensor, locked = lockout.locked
                cell("lucide.fingerprint-pattern", l.t("door.finger"), l.t(gone ? "door.state.offline" : locked ? "door.locked" : "door.ready"),
                     gone || locked ? .warnInk : .label)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func cell(_ icon: String, _ title: String, _ value: String, _ ink: GlasColor) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                HPIcon(icon, size: 15).accessibilityHidden(true)
                Text(title).hpText(.footnote, weight: .semibold)
            }
            .foregroundStyle(.glas(.label2))
            Text(value).hpText(.headline).monospacedDigit().foregroundStyle(.glas(ink)).hpCounting(value)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: buttons

    @ViewBuilder private func buttons(_ l: Localizer, now: Date) -> some View {
        let opened = !door.offline && (door.view == .buzzing || session.door.justOpened(now: now))
        VStack(alignment: .leading, spacing: 8) {
            Group {
                if opened {
                    DoorButton(title: l.t("doorbell.opened"), icon: "lucide.check", look: .done) {}.disabled(true)
                } else {
                    DoorButton(title: l.t("doorbell.openDoor"), icon: "lucide.lock-open") { request = door.openRequest(l) }
                        .disabled(!door.canOpen)
                }
            }
            .frame(maxWidth: wide ? Self.buttonWidth : .infinity)
            .accessibilityIdentifier("hp.door.open")
            if door.offline {
                PoolNote(l.t("door.offlineNote")).padding(.horizontal, -12)
            } else if lockout.locked {
                if session.door.stem != nil {
                    DoorButton(title: l.t("door.resetLockout"), look: .quiet, busy: releasing) { release() }
                        .disabled(releasing)
                        .frame(maxWidth: wide ? Self.buttonWidth : .infinity)
                        .accessibilityIdentifier("hp.door.release")
                }
                PoolNote(lockoutNote(l)).padding(.horizontal, -12)
            }
        }
        .hpAnimation(HPMotion.smooth, value: opened)
    }

    private func lockoutNote(_ l: Localizer) -> String {
        guard let until = lockout.until else { return l.t("door.lockoutNoteNow") }
        return l.t("door.lockoutNote", ["time": .text(DoorText(l).time(Date(timeIntervalSince1970: Double(until) / 1000)))])
    }

    private func release() {
        releasing = true
        Task {
            defer { releasing = false }
            do {
                try await session.resetDoorLockout()
                session.feel(.success)
            } catch {
                // its notice says why
                session.feel(.failure)
            }
        }
    }
}

extension Door {
    /// This device's opening and the lock's change belong together within this many seconds.
    static let openedNear: TimeInterval = 5
}

/// The picture on the left, the words on the right and as high as they need, at least a camera's shape.
struct DoorSplit: Layout {
    /// The picture's share of the width.
    static let picture: CGFloat = 0.46
    let fraction: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 800, left = (width * fraction).rounded()
        let words = subviews.last?.sizeThatFits(ProposedViewSize(width: width - left, height: nil)).height ?? 0
        return CGSize(width: width, height: max(words, min(left * 0.62, 340)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let left = (bounds.width * fraction).rounded()
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: left, height: bounds.height))
        // the words stand in the middle beside the picture
        subviews[1].place(at: CGPoint(x: bounds.minX + left, y: bounds.midY), anchor: .leading,
                          proposal: ProposedViewSize(width: bounds.width - left, height: nil))
    }
}
