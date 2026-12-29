import SwiftUI
import AVFoundation
import HAPulseKit
import HAPulseUI
import SentinelKit

/// The doorbells of the home and their state on this device (web `useDoorbells` and `doorbellStore`): found in Home
/// Assistant (`Doorbell.find`), minus the ones an admin switched off, plus Sentinel's cameras for the picture.
@MainActor
@Observable
final class DoorbellModel {
    let state: DoorbellState
    /// Sentinel's cameras (id and name), refreshed every 5 minutes while Sentinel is set up.
    private(set) var cameras: [(id: String, name: String)] = [] { didSet { foundOnce = nil } }
    /// those with a speaker to talk through
    private(set) var talkers: Set<String> = []
    /// The last answer of `found`: looking through a whole home costs milliseconds, and several views ask.
    @ObservationIgnored private var foundOnce: (inventory: Int, locale: Locale, list: [Doorbell.Found])?
    @ObservationIgnored private weak var foundIn: HomeSession?
    private var camerasKey = ""

    /// Screenshot scenes keep "seen" apart from the real one and start 30 h back, so the demo's rings count as missed.
    init(scene: Bool) {
        if scene, let d = UserDefaults(suiteName: "hp.scene.doorbell") {
            d.removePersistentDomain(forName: "hp.scene.doorbell")
            state = DoorbellState(defaults: d, now: Date().addingTimeInterval(-30 * 3600))
        } else {
            state = DoorbellState()
        }
    }

    func doorbells(_ session: HomeSession, locale: Locale) -> [Doorbell.Config] {
        Doorbell.resolve(found(session, locale: locale), settings: session.settings.customization["doorbells"])
    }

    /// All of them, also the ones an admin switched off (settings).
    func found(_ session: HomeSession, locale: Locale) -> [Doorbell.Found] {
        // the web keeps Home Assistant's order of the entities; the app has none and goes by entity id
        // read first, also when the answer is ready: a view that asks must learn of the next change
        let inventory = session.inventory, cameras = cameras
        if let f = foundOnce, foundIn === session, f.inventory == inventory, f.locale == locale { return f.list }
        let list = Doorbell.find(session.inventorySorted, session.registries, cameras: cameras, locale: locale)
        foundOnce = (inventory, locale, list)
        foundIn = session
        return list
    }

    func sentinel(_ session: HomeSession) -> SentinelClient? { NvrAccess.client(session) }

    func followCameras(_ client: SentinelClient) async {
        while !Task.isCancelled {
            if let list = try? await client.cameras() {
                let talk = Set(list.filter { $0.intercom == true }.map(\.id))
                if talk != talkers { talkers = talk }
                let key = list.map { "\($0.id)=\($0.name)" }.joined(separator: "|")
                if key != camerasKey {
                    camerasKey = key
                    cameras = list.map { ($0.id, $0.name) }
                }
            }
            try? await Task.sleep(for: .seconds(300))
        }
    }

    /// For the hints: the rings not seen on this device (web `useHints`).
    func missedForHints(_ doorbells: [Doorbell.Config]) -> (rings: [Int64], entityIds: [String])? {
        let missed = state.missed(doorbells)
        guard !missed.isEmpty else { return nil }
        var ids: [String] = []
        for m in missed where !ids.contains(m.doorbell.entityId) { ids.append(m.doorbell.entityId) }
        return (missed.map(\.at), ids)
    }
}

/// Listens for rings on every page and answers them on this device (web `DoorbellWatcher`): records the ring, opens the
/// ring window and plays the chime. A ring is a state change of the doorbell's entity (`Doorbell.ringAt`). Also loads
/// the rings of the last days once and holds the ring window and the list of rings.
struct DoorbellHost: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(DeviceMode.self) private var device
    @State private var doorbell = DoorbellModel(scene: LaunchOptions.current.scene != nil)
    @State private var presenter = RingPresenter()
    @Environment(\.hpScene) private var scene

    func body(content: Content) -> some View {
        let doors = session.loaded ? doorbell.doorbells(session, locale: Locale(identifier: model.localizer.locale.rawValue)) : []
        let client = doorbell.sentinel(session)
        content
            .environment(doorbell)
            .background { watchers(doors) }
            .task(id: doors.map { "\($0.id)=\($0.entityId)" }.joined(separator: "|") + "|\(connected)") {
                guard connected, !doors.isEmpty else { return }
                await doorbell.state.loadHistory(session, doors)
            }
            .task(id: client?.base ?? "") {
                guard let client else { return }
                await doorbell.followCameras(client)
            }
            .background { WindowReader { presenter.window = $0 } }
            // above whatever is open: SwiftUI shows one sheet at a time, a ring must not wait for a closed detail
            .onChange(of: ringOpen(doors), initial: true) { _, open in
                presenter.onSwipedAway = closeByHand
                guard let open else { return presenter.hide() }
                presenter.show(DoorbellRingView(open: open, client: client, toCamera: toCamera)
                    // another door: a window of its own, with its own picture and colours
                    .id(open.ring.doorbellId)
                    .environment(model)
                    .environment(device)
                    .environment(session)
                    .environment(doorbell)
                    .environment(\.hpScene, scene)
                    .environment(\.hpLanguage, model.localizer.locale.rawValue))
            }
            .sheet(isPresented: historyBinding) {
                DoorbellHistoryView(doors: doors, client: client).environment(doorbell)
            }
    }

    /// One listener per doorbell: a ring records itself, opens the window and plays the chime.
    private func watchers(_ doors: [Doorbell.Config]) -> some View {
        ForEach(doors) { d in
            Color.clear.onChange(of: session.entities[d.entityId]) { old, new in
                guard let at = Doorbell.ringAt(previous: old, next: new, now: Doorbell.ms(Date())) else { return }
                let state = doorbell.state
                state.record(d.id, at: at)
                // answered from its notification before Home Assistant told of it: no gong any more
                guard state.open(d.id, at: at) else { return }
                // as loud as the admin set it for this kind of device (Settings → Klingel)
                DoorbellChime.play(gain: d.gongGain(wallDisplay: device.wallDisplay), wall: device.wallDisplay)
            }
        }
    }

    private func ringOpen(_ doors: [Doorbell.Config]) -> RingOpen? {
        guard let r = doorbell.state.ring, let door = doors.first(where: { $0.id == r.doorbellId }) else { return nil }
        return RingOpen(ring: r, door: door)
    }

    private var historyBinding: Binding<Bool> {
        let state = doorbell.state
        return Binding(get: { state.historyOpen }, set: { open in
            guard !open else { return }
            state.markSeen()
            state.historyOpen = false
        })
    }

    private var connected: Bool {
        if case .connected = session.status { true } else { false }
    }

    /// "Zur Kamera": the ring window closes and the camera's page opens, live, on top of what is in front.
    private func toCamera(_ camera: String) {
        closeByHand()
        nav.notificationsOpen = false
        nav.closeWindows()
        nav.leaveChipWindow { nav.openCamera(CameraMoment(camera: camera, place: "ring")) }
    }

    /// Swiped away: like "Schließen".
    private func closeByHand() {
        guard let r = doorbell.state.ring else { return }
        if !r.test { doorbell.state.markSeen(r.lastAt) }
        doorbell.state.close()
    }
}

/// Shows the ring window from the top of what this window presents (a detail, a settings sheet, …), as UIKit does for
/// an incoming call; swiped away counts as "Schließen".
@MainActor
final class RingPresenter: NSObject, UIAdaptivePresentationControllerDelegate {
    weak var window: UIWindow? {
        didSet {
            guard window != nil, waiting != nil else { return }
            // not inside UIKit's pass that moves the view into the window
            Task { @MainActor in
                guard let view = waiting else { return }
                waiting = nil
                show(view)
            }
        }
    }
    var onSwipedAway: () -> Void = {}
    private var host: UIHostingController<AnyView>?
    /// A ring that came before the window was known: shown once it is.
    private var waiting: AnyView?

    func show(_ view: some View) {
        if let host, host.presentingViewController != nil {
            host.rootView = AnyView(view)
            return
        }
        guard var top = window?.rootViewController else {
            waiting = AnyView(view)
            return
        }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        let vc = UIHostingController(rootView: AnyView(view))
        vc.overrideUserInterfaceStyle = .dark
        vc.modalPresentationStyle = top.traitCollection.horizontalSizeClass == .regular ? .formSheet : .pageSheet
        // iPad: the picture 644 wide, with the buttons of a call below
        vc.preferredContentSize = CGSize(width: 700, height: 796)
        vc.presentationController?.delegate = self
        host = vc
        top.present(vc, animated: true)
    }

    func hide() {
        waiting = nil
        guard let host else { return }
        self.host = nil
        host.presentingViewController?.dismiss(animated: true)
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        host = nil
        onSwipedAway()
    }
}

/// Hands on the view's window (ring presenter, `TwoFactorHost`). Only a window, never its loss: when the iPad builds its tabs anew the old
/// probe can leave after the new one has come, and no ring found a window any more. (The presenter holds it weakly.)
struct WindowReader: UIViewRepresentable {
    let found: (UIWindow) -> Void
    func makeUIView(context: Context) -> Probe { Probe(found: found) }
    func updateUIView(_ uiView: Probe, context: Context) {}

    final class Probe: UIView {
        let found: (UIWindow) -> Void
        init(found: @escaping (UIWindow) -> Void) {
            self.found = found
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }
        required init?(coder: NSCoder) { nil }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { found(window) }
        }
    }
}

struct RingOpen: Identifiable, Equatable {
    let ring: DoorbellState.Ring
    let door: Doorbell.Config
    /// one window per door and first ring; more rings count up the open one
    var id: String { "\(ring.doorbellId)-\(ring.at)" }
}

/// The ring window, built like an incoming call (web `DoorbellSheet`): the doorbell's name and "Es klingelt · 10:08",
/// the door's picture (Sentinel's still every 2 s, live on a tap, at once on a Wand-Display; without Sentinel a bell), a
/// round "Schließen". Always dark, the background glows in the picture's colours. It closes by itself `autoCloseSec`
/// after the last ring or touch; closed that way without a touch the ring stays missed.
struct DoorbellRingView: View {
    let open: RingOpen
    let client: SentinelClient?
    let toCamera: (String) -> Void
    @Environment(AppModel.self) private var model
    @Environment(DeviceMode.self) private var device
    @Environment(DoorbellModel.self) private var doorbell
    @Environment(HomeSession.self) private var session
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// the picture small, for the glow behind everything
    @State private var glow: UIImage?
    @State private var touched: Date?
    @State private var seen = false
    /// the quick reply Home Assistant took, shown as "Abgespielt: …"
    @State private var sent: String?
    @State private var repliesOpen = false
    @State private var live = LiveCamera()
    /// when "Sprechen" last came to nothing
    @State private var talkFailed: Date?
    @Environment(\.dynamicTypeSize) private var typeSize
    /// the window's, for the row of buttons (inside a form sheet the size class says nothing)
    @State private var width: CGFloat = 0
    @State private var lockRequest: LockRequest?
    /// The round call buttons grow with the text size, as the phone's call screen does.
    @ScaledMetric(relativeTo: .title2) private var callSymbol: CGFloat = 26
    @ScaledMetric(relativeTo: .title2) private var callCircle: CGFloat = 72
    /// "Öffnen" done here: the button says "Geöffnet" until the lock has left "locked" and come back (a buzzer reports
    /// unlocked for a moment), or 15 s pass without it ever leaving "locked"
    @State private var opened: Opened?

    struct Opened: Equatable {
        let at: Date
        var left: Bool
    }

    var body: some View {
        let l = model.localizer
        let ring = open.ring
        let time = Date(timeIntervalSince1970: Double(ring.lastAt) / 1000)
            .formatted(Date.FormatStyle(locale: Locale(identifier: l.locale.rawValue)).hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits))
        let status = ring.count > 1
            ? l.t("doorbell.ringCount", ["n": .text(l.number(Double(ring.count), maxDecimals: 0)), "time": .text(time)])
            : l.t("doorbell.ringAt", ["time": .text(time)])
        VStack(spacing: 20) {
            VStack(spacing: 4) {
                Text(verbatim: open.door.name).hpText(.title1).foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 7) {
                    if !ring.test { HPIcon("lucide.bell-ring", size: 16, strokeWidth: 2).hpSwing(ringing).accessibilityHidden(true) }
                    Text(verbatim: ring.test ? l.t("doorbell.testNote") : status).hpText(.subhead)
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(.white.opacity(0.7))
            }
            .padding(.top, 28)
            .layoutPriority(2)
            // all the room the words and buttons leave: a doorbell's camera can be upright
            picture(l).layoutPriority(1)
            if let sent {
                Text(l.t("doorbell.replySent", ["text": .text(sent)])).hpText(.subhead).foregroundStyle(.white.opacity(0.85))
                    .accessibilityIdentifier("hp.doorbell.sent")
                    .layoutPriority(2)
            }
            if talkFailed != nil {
                Text(l.t("nvr.talk.failed")).hpText(.subhead).foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .transition(.opacity)
                    .accessibilityIdentifier("hp.doorbell.talkFailed")
                    .layoutPriority(2)
            }
            Spacer(minLength: 0)
            buttons(l)
                .padding(.bottom, 24)
                .layoutPriority(2)
        }
        .padding(.horizontal, sizeClass == .regular ? 28 : 20)
        // the picture says who rings: beyond this size the words would push it away
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background { DoorGlow(image: glow) }
        .environment(\.colorScheme, .dark)
        .contentShape(Rectangle())
        // any touch inside counts as seen and keeps the window open
        .simultaneousGesture(TapGesture().onEnded { touch() })
        .task(id: "\(ring.lastAt)|\(touched?.timeIntervalSince1970 ?? 0)|\(live.talking)") {
            // nobody is cut off while talking
            guard open.door.autoCloseSec > 0, !live.talking else { return }
            let from = max(Double(ring.lastAt) / 1000, touched?.timeIntervalSince1970 ?? 0)
            let left = from + Double(open.door.autoCloseSec) - Date().timeIntervalSince1970
            try? await Task.sleep(for: .seconds(max(0, left)))
            guard !Task.isCancelled else { return }
            if seen, !ring.test { doorbell.state.markSeen(ring.lastAt) }
            doorbell.state.close()
        }
        // the time to close counts from the end of the talk
        .onChange(of: live.talking) { touch() }
        .task(id: talkFailed) {
            guard talkFailed != nil else { return }
            try? await Task.sleep(for: Notices.visible)
            if !Task.isCancelled { talkFailed = nil }
        }
        .hpAnimation(HPMotion.smooth, value: talkFailed)
        // "Geöffnet" ends when the lock has left "locked" and come back, or after 15 s without it leaving
        .onChange(of: lockState) { _, state in
            guard var o = opened else { return }
            if state != "locked" {
                if !o.left { o.left = true; opened = o }
            } else if o.left {
                opened = nil
            }
        }
        .task(id: opened) {
            guard let o = opened, !o.left else { return }
            try? await Task.sleep(for: .seconds(max(0, o.at.addingTimeInterval(15).timeIntervalSinceNow)))
            guard !Task.isCancelled, opened == o else { return }
            opened = nil
        }
        // a new window starts without a sent message and not opened
        .onChange(of: open.ring.at) {
            sent = nil
            repliesOpen = false
            opened = nil
            seen = false
        }
        .lockRequests($lockRequest)
        // from a notification: it was seen, and after its "Öffnen" Face ID comes at once. The lock may still be on its way
        // from Home Assistant.
        .onChange(of: "\(doorbell.state.answer?.id.uuidString ?? "")|\(lockState)|\(connected)", initial: true) {
            guard let answer = doorbell.state.answer else { return }
            if (touched ?? .distantPast).timeIntervalSinceNow < -1 { touch() }
            guard answer.open, open.door.lockEntity != nil else {
                _ = doorbell.state.takeAnswer()
                return
            }
            guard connected, ["locked", "unlocked", "open"].contains(lockState) else { return }
            _ = doorbell.state.takeAnswer()
            pressOpen(l, decided: true)
        }
        // the window covers the app: a refused reply or opening shows its notice here
        .hpFeedback()
        // a container: the identifier would otherwise land on every child
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.doorbell.ring")
    }

    /// The bell swings from the ring until someone touches the window.
    private var ringing: Bool { !open.ring.test && (touched?.timeIntervalSince1970 ?? 0) < Double(open.ring.lastAt) / 1000 }

    private var connected: Bool { if case .connected = session.status { true } else { false } }
    private var lock: HAEntity? { open.door.lockEntity.flatMap { session.entities[$0] } }
    private var lockState: String { lock?.state ?? "unavailable" }
    private var replyOptions: [String] {
        Doorbell.quickReplyOptions(open.door.quickReplyEntity.flatMap { session.entities[$0] })
    }

    /// Antworten (with quick replies), Sprechen (with a speaker at the door), Öffnen (with a lock), Schließen: like a call.
    /// Four of them share the iPhone's width evenly, there two by two in very large text.
    @ViewBuilder private func buttons(_ l: Localizer) -> some View {
        let count = 1 + (replyOptions.isEmpty ? 0 : 1) + (talks ? 1 : 0) + (open.door.lockEntity == nil ? 0 : 1)
        if count == 4 {
            let large = typeSize.isAccessibilitySize, columns = large && narrow ? 2 : 4
            let circle = min(callCircle * 68 / 72, columns == 4 ? 76 : 88)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4, alignment: .top), count: columns), spacing: 16) {
                callButtons(l, circle, columns == 2 ? 160 : narrow ? 88 : 140)
            }
            .frame(maxWidth: large ? 600 : 460)
            // four beside each other on an iPhone: "Antworten" has no room for more
            .dynamicTypeSize(...(columns == 4 && narrow ? DynamicTypeSize.xLarge : .accessibility1))
        } else {
            let circle = min(callCircle, narrow ? 88 : 100)
            HStack(alignment: .top, spacing: 28) { callButtons(l, circle, max(96, circle + 24)) }
        }
    }

    private var narrow: Bool { width < 500 }

    @ViewBuilder private func callButtons(_ l: Localizer, _ circle: CGFloat, _ width: CGFloat) -> some View {
        let moving = ["locking", "unlocking", "opening"].contains(lockState)
        let usable = lock != nil && ["locked", "unlocked", "open"].contains(lockState)
        let lockLabel = opened != nil ? l.t("doorbell.opened") : moving ? l.t("doorbell.lockBusy")
            : !usable ? l.t("doorbell.lockUnavailable") : l.t("doorbell.openDoor")
        if !replyOptions.isEmpty {
            callButton(l.t("doorbell.reply"), symbol: "text.bubble", id: "hp.doorbell.reply", circle, width) {
                touch()
                repliesOpen = true
            }
            // a popover at the button on the iPad, a half sheet on the iPhone; no `arrowEdge`: iOS keeps to a named one
            // even without room there, and this button sits low in the window
            .popover(isPresented: $repliesOpen) {
                replies(l)
                    .dynamicTypeSize(typeSize) // a list scrolls: the full size again
                    .frame(idealWidth: 360, idealHeight: CGFloat(replyOptions.count) * 52 + 150)
                    .hpFeedback()
            }
        }
        if talks, let client, let camera = open.door.cameraId {
            // one tap: live, its sound and the microphone
            TalkButton(look: .call(circle: circle, symbol: min(callSymbol, 38), width: width), id: "hp.doorbell.talk", video: live.video,
                       begin: { live.start(client, camera) },
                       onFail: {
                           talkFailed = Date()
                           session.feel(.failure)
                       },
                       onTouch: {
                           touch()
                           talkFailed = nil
                       })
        }
        if open.door.lockEntity != nil {
            callButton(lockLabel, symbol: opened != nil ? "checkmark" : "lock.open", tone: .green, id: "hp.doorbell.open",
                       disabled: opened == nil && (!usable || Locks.busy(lockState)), circle, width) { pressOpen(l) }
        }
        callButton(l.t("doorbell.close"), symbol: "xmark", id: "hp.doorbell.close", circle, width) { close() }
    }

    private var talks: Bool { client != nil && open.door.cameraId.map(doorbell.talkers.contains) ?? false }

    private func callButton(_ title: String, symbol: String, tone: Color? = nil, id: String, disabled: Bool = false,
                            _ circle: CGFloat, _ width: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: min(callSymbol, 38), weight: .medium))
                    .frame(width: circle, height: circle)
                    .background(tone ?? .white.opacity(0.18), in: Circle())
                CallWord(title, width)
            }
            .foregroundStyle(.white)
            .opacity(disabled ? 0.45 : 1)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .hpPointer(.row)
        .accessibilityIdentifier(id)
    }

    /// "Öffnen" always asks first ("Haustür öffnen?"), except where it was already pressed in the notification: then Face ID
    /// is the question (`LockRequest.decided`). `lock.open` where the lock opens the door itself, else
    /// `lock.unlock`. Locking stays on the security page: the ring window only opens.
    private func pressOpen(_ l: Localizer, decided: Bool = false) {
        guard let lock, ["locked", "unlocked", "open"].contains(lock.state), !Locks.busy(lock.state) else { return }
        touch()
        let name = session.name(of: lock)
        var request = LockRequest(service: Doorbell.openCall(lock), entity: lock,
                                  words: .init(title: l.t("doorbell.openDoor"), question: l.t("doorbell.openQuestion", ["name": .text(name)]),
                                               confirm: l.t("doorbell.openDoor")),
                                  // Home Assistant often reports the new state before the answer: a lock already out of
                                  // "locked" has left it (the web's effect runs on both)
                                  onDone: {
                                      opened = Opened(at: Date(), left: lockState != "locked")
                                      PushCenter.shared.openedInDemo(session)
                                  })
        request.decided = decided
        lockRequest = request
    }

    /// The quick replies; one tap plays it at the door (`select.select_option`) and closes the list.
    private func replies(_ l: Localizer) -> some View {
        NavigationStack {
            List {
                Section {
                    ForEach(replyOptions, id: \.self) { option in
                        Button {
                            send(option)
                            repliesOpen = false
                        } label: {
                            HStack {
                                Text(verbatim: option).foregroundStyle(Color.primary)
                                Spacer()
                                if sent == option {
                                    Image(systemName: "checkmark").foregroundStyle(.tint)
                                        .accessibilityLabel(l.t("doorbell.replyPlayed"))
                                }
                            }
                        }
                        .accessibilityIdentifier("hp.doorbell.replyOption")
                    }
                } footer: {
                    Text(l.t("doorbell.replyHint"))
                }
            }
            .navigationTitle(l.t("doorbell.reply"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    // × as in every iOS 27 sheet, not a "Schließen" capsule
                    Button(role: .close) { repliesOpen = false }
                        .accessibilityLabel(l.t("common.close"))
                }
            }
        }
        .presentationDetents([.medium, .large])
        // dark like the ring window: its environment does not reach the sheet's own window
        .preferredColorScheme(.dark)
    }

    private func send(_ option: String) {
        guard let id = open.door.quickReplyEntity else { return }
        touch()
        Task { @MainActor in
            // a refusal shows its notice (`HomeSession.call`)
            if (try? await session.call("select", "select_option", data: ["option": .string(option)],
                                         target: ["entity_id": .string(id)])) != nil {
                sent = option
            }
        }
    }

    @ViewBuilder
    private func picture(_ l: Localizer) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        if let client, let camera = open.door.cameraId {
            LivePicture(client: client, camera: camera, place: .ring, startsLive: device.wallDisplay, onStill: take, onTouch: touch, shared: live)
                .clipShape(shape)
                .overlay(alignment: .topTrailing) { cameraButton(camera, l).padding(12) }
        } else {
            ZStack {
                Color.white.opacity(0.08)
                HPIcon("lucide.bell-ring", size: 56, strokeWidth: 1.5).foregroundStyle(.white.opacity(0.8)).hpSwing(ringing)
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(shape)
            .accessibilityHidden(true)
        }
    }

    /// A new still, for the glow: a few pixels are enough under the blur.
    private func take(_ still: UIImage) {
        Task { @MainActor in
            let size = CGSize(width: 64, height: 64 * still.size.height / max(1, still.size.width))
            let small = await still.byPreparingThumbnail(ofSize: size)
            glow = small ?? still
        }
    }

    private func cameraButton(_ camera: String, _ l: Localizer) -> some View {
        Button { toCamera(camera) } label: {
            HPIcon("lucide.video", size: 20).hpSymbolsFixed()
                .foregroundStyle(.glas(.onMedia))
                .frame(width: 44, height: 44)
                .hpGlass(.clear, in: Circle(), interactive: true)
        }
        .buttonStyle(HPPressButtonStyle(pointer: .circle))
        .accessibilityLabel(l.t("doorbell.toCamera"))
        .accessibilityIdentifier("hp.doorbell.camera")
    }

    private func touch() {
        if !open.ring.test { seen = true }
        touched = Date()
    }

    private func close() {
        if !open.ring.test { doorbell.state.markSeen(open.ring.lastAt) }
        doorbell.state.close()
    }
}

/// What lies behind the ring window: the door's picture, strongly blurred and darkened, so the window glows in its
/// colours and follows them slowly; the next picture fades in over the last, which stays below. Plain black without a
/// picture and with "Reduce Transparency".
private struct DoorGlow: View {
    let image: UIImage?
    @State private var last: UIImage?
    @State private var now: UIImage?
    @State private var count = 0
    @Environment(\.accessibilityReduceTransparency) private var plain

    var body: some View {
        Color.black
            .overlay {
                if !plain {
                    ZStack {
                        if let last { Image(uiImage: last).resizable().scaledToFill() }
                        if let now {
                            Image(uiImage: now).resizable().scaledToFill()
                                .id(count)
                                .transition(.asymmetric(insertion: .opacity, removal: .identity))
                        }
                    }
                    .blur(radius: 60, opaque: true)
                    .overlay(Color.black.opacity(0.62))
                }
            }
            .clipped()
            .ignoresSafeArea()
            .accessibilityHidden(true)
            .onChange(of: image.map(ObjectIdentifier.init), initial: true) {
                last = image == nil ? nil : now
                withAnimation(.easeInOut(duration: 0.9)) {
                    now = image
                    count += 1
                }
            }
    }
}

/// "Es hat geklingelt" (web `DoorbellHistoryModal`): every ring of the last days and of this session, newest first, by
/// day, each with Sentinel's picture of that moment. Rings not seen on this device say so; closing counts all as seen.
/// A row opens the recording of that moment on the camera's page.
struct DoorbellHistoryView: View {
    let doors: [Doorbell.Config]
    let client: SentinelClient?
    @Environment(AppModel.self) private var model
    @Environment(DoorbellModel.self) private var doorbell
    @Environment(WindowNav.self) private var nav
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let l = model.localizer
        let locale = Locale(identifier: l.locale.rawValue)
        let rings = doorbell.state.all(doors)
        let days = Dictionary(grouping: rings) { Calendar.current.startOfDay(for: Self.date($0.at)) }
        NavigationStack {
            List {
                if rings.isEmpty {
                    ContentUnavailableView(l.t("doorbell.historyEmpty"), systemImage: "bell")
                }
                ForEach(days.keys.sorted(by: >), id: \.self) { day in
                    Section {
                        ForEach(days[day] ?? [], id: \.at) { r in
                            row(r.at, r.doorbell, l, locale)
                        }
                    } header: {
                        Text(verbatim: day.formatted(Date.FormatStyle(locale: locale).weekday(.wide).day().month(.wide)))
                    }
                }
            }
            .navigationTitle(l.t("doorbell.historyTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                        .accessibilityIdentifier("hp.doorbell.history.close")
                }
            }
        }
        // a container: the identifier would otherwise land on every child
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.doorbell.history")
    }

    private static func date(_ ms: Int64) -> Date { Date(timeIntervalSince1970: Double(ms) / 1000) }

    @ViewBuilder
    private func row(_ at: Int64, _ door: Doorbell.Config, _ l: Localizer, _ locale: Locale) -> some View {
        if client != nil, let camera = door.cameraId {
            let time = Self.date(at).formatted(Date.FormatStyle(locale: locale).hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits))
            Button {
                dismiss()
                // 10 s before the ring, like the web: the visitor walks up
                nav.openCamera(CameraMoment(camera: camera, at: Double(at) - 10_000, place: "ring"))
            } label: {
                HStack(spacing: 8) {
                    line(at, door, l, locale)
                    Spacer(minLength: 0)
                    HPIcon("lucide.chevron-right", size: 16, strokeWidth: 2).foregroundStyle(.glas(.label3)).accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .tint(.primary)
            .accessibilityLabel(l.t("doorbell.historyOpenAria", ["name": .text(door.name), "time": .text(time)]))
            .accessibilityIdentifier("hp.doorbell.history.open")
        } else {
            line(at, door, l, locale)
        }
    }

    private func line(_ at: Int64, _ door: Doorbell.Config, _ l: Localizer, _ locale: Locale) -> some View {
        // closing the list marks them seen, so this holds while it is open
        let missed = at > doorbell.state.seenAt
        return HStack(spacing: 12) {
            RingThumb(client: client, camera: door.cameraId, at: at)
            VStack(alignment: .leading, spacing: 2) {
                // web: hour and minute with two digits each
                Text(verbatim: Self.date(at).formatted(Date.FormatStyle(locale: locale).hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits)))
                    .hpText(.headline).monospacedDigit()
                Text(verbatim: missed ? l.t("doorbell.historyMissed", ["name": .text(door.name)]) : door.name)
                    .hpText(.subhead).foregroundStyle(.glas(missed ? .warnInk : .label2))
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The picture of a ring: Sentinel's recorded frame 2 s after it (the visitor stands at the door), else a bell
/// (web `RingThumb`). Without a ring the camera's picture of now.
struct RingThumb: View {
    let client: SentinelClient?
    let camera: String?
    let at: Int64?
    var size = CGSize(width: 64, height: 40)
    var radius: CGFloat = 8
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Rectangle().fill(.glas(.fill))
            if let image { Image(uiImage: image).resizable().scaledToFill() } else { bell }
        }
        .task(id: "\(camera ?? "")|\(at ?? 0)") {
            guard let client, let camera else { return }
            image = if let at { await Self.load(client, camera, at) } else {
                await NvrPictures.load(client.snapshotURL(camera: camera, bust: Date.now.timeIntervalSince1970 * 1000, width: 320), client)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .accessibilityHidden(true)
    }

    static func load(_ client: SentinelClient, _ camera: String, _ at: Int64) async -> UIImage? {
        await NvrPictures.load(client.url("api/frame?camera=\(SentinelURL.encodeComponent(camera))&ts=\(at + 2000)&w=160"), client)
    }

    private var bell: some View {
        HPIcon("lucide.bell-ring", size: 18, strokeWidth: 1.75).foregroundStyle(.glas(.label2))
    }
}

/// The two-tone "ding-dong" of the web (`chime.ts`): E5 then C5, each a soft bell with a quiet octave. Made once as a
/// buffer, played through the ambient audio session (quiet when the phone is set to silent, other sound keeps on).
@MainActor
enum DoorbellChime {
    private static var engine: AVAudioEngine?
    private static var player: AVAudioPlayerNode?
    private static var buffer: AVAudioPCMBuffer?
    /// The audio session plays although the device is muted because of the last gong, not because of a camera.
    private static var loud = false

    /// `gain` 0–1 scales the whole gong; 0 plays nothing (web `playChime`).
    /// `wall`: a Wand-Display rings even when the iPad is muted, it is the house's bell. Silent in screenshots and UI
    /// tests: the simulator plays through the Mac's speakers (22.12.2026).
    static func play(gain: Double = 1, wall: Bool = false) {
        guard gain > 0, LaunchOptions.current.scene == nil else { return }
        do {
            // a camera is being listened to: its sound goes on as it is
            let audio = AVAudioSession.sharedInstance()
            // someone is talking to the door: a second press does not ring into the talk
            guard audio.category != .playAndRecord else { return }
            if audio.category != .playback || loud {
                try audio.setCategory(wall ? .playback : .ambient, options: wall ? .mixWithOthers : [])
                loud = wall
            }
            try audio.setActive(true)
            if engine == nil {
                let e = AVAudioEngine(), p = AVAudioPlayerNode()
                let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
                e.attach(p)
                e.connect(p, to: e.mainMixerNode, format: format)
                try e.start()
                engine = e; player = p; buffer = makeBuffer(format)
            }
            guard let engine, let player, let buffer else { return }
            if !engine.isRunning { try engine.start() }
            player.volume = Float(min(1, gain))
            player.scheduleBuffer(buffer, at: nil, options: .interrupts)
            player.play()
        } catch {
            // no sound is no reason to miss the window
        }
    }

    private static func makeBuffer(_ format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let rate = format.sampleRate, length = AVAudioFrameCount(rate * 2.3)
        guard let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: length), let out = b.floatChannelData?[0] else { return nil }
        b.frameLength = length
        for i in 0..<Int(length) { out[i] = 0 }
        // like Web Audio's exponential ramps: 0.0001 → peak in 20 ms, → 0.0001 at the end
        func tone(_ freq: Double, start: Double, dur: Double, peak: Double, decay: Double) {
            let s0 = Int(start * rate), n = Int((dur + 0.05) * rate)
            for k in 0..<n where s0 + k < Int(length) {
                let t = Double(k) / rate
                let g = t < 0.02 ? 0.0001 * pow(peak / 0.0001, t / 0.02)
                    : t < decay ? peak * pow(0.0001 / peak, (t - 0.02) / (decay - 0.02)) : 0
                out[s0 + k] += Float(g * sin(2 * .pi * freq * t))
            }
        }
        for (freq, start, dur) in [(659.25, 0.02, 1.1), (523.25, 0.57, 1.6)] {
            tone(freq, start: start, dur: dur, peak: 0.5, decay: dur)
            tone(freq * 2, start: start, dur: dur, peak: 0.12, decay: dur * 0.6)
        }
        return b
    }
}
