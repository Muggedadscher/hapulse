import SwiftUI
import HAPulseKit
import SentinelKit
import HAPulseUI

/// The real app: start → sign-in → the frame on the connected (or demo) session. The decisions live in
/// `AppController` (HAPulseKit, tested on Linux; one for all windows, held by `HAPulseApp`); this file only renders
/// them.
struct AppRoot: View {
    let localizer: Localizer
    /// screenshot scene (`-hp-scene`); the frame scenes start straight in the demo home
    let scene: String?
    @Environment(AppController.self) private var app

    /// Scenes that show the frame on the demo home (`signin` and no scene start normally).
    static let demoScenes: Set<String> = ["demo", "shell", "rooms", "room", "settings", "sheet", "chip", "notifications", "more", "energy", "pool", "poolchip", "alarmchip", "weather", "climate", "blinds", "assistant", "devices", "automations", "security", "door", "scenes", "system", "nvr", "music", "start"]

    var body: some View {
        Group {
            switch app.phase {
            case .starting:
                waiting
            case .signedOut:
                SignInView(app: app, localizer: localizer)
            case .signedIn:
                if let session = app.session {
                    ShellRoot(scene: scene)
                        .environment(session)
                        // a new session (sign-in again, demo) starts with a fresh navigation
                        .id(ObjectIdentifier(session))
                } else {
                    // signing out: the session is closed, the sign-in page follows once Home Assistant was told
                    waiting
                }
            }
        }
        .task {
            await app.launchIfNeeded(demo: scene.map(Self.demoScenes.contains) ?? false)
        }
        // the next user on this device is not greeted with this one's name
        .onChange(of: app.phase) { _, phase in
            if phase == .signedOut { LastOverview.forget() }
        }
    }

    private var waiting: some View {
        BootLoading(label: localizer.t("onboarding.connecting"))
    }
}

/// The haptics of the session (`HomeSession.feel`), a view of its own so that nothing else reads `session.feedback`:
/// read in `ShellRoot`, every tap that is felt computed the whole window anew, and on the iPad a sheet that had just
/// opened was built a second time and forgot what was set in it (battery window, "Manuell": 12 of 20 early taps lost,
/// 29.12.2026).
private struct SessionHaptics: View {
    @Environment(HomeSession.self) private var session

    var body: some View {
        Color.clear
            .sensoryFeedback(trigger: session.feedback) { _, new in
                switch new?.kind {
                case .tap: .impact(weight: .light)
                case .tick: .selection
                case .stop: .impact(flexibility: .rigid)
                case .success: .success
                case .failure: .error
                case nil: nil
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The frame of one window on the session, with this window's own navigation. A screenshot scene puts it on its
/// page once the entities are in.
struct ShellRoot: View {
    let scene: String?
    @Environment(HomeSession.self) private var session
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceTransparency) private var systemReduce
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var nav = WindowNav()
    /// Sentinel's figures, for every page of this window that shows cameras
    @State private var sentinel = SentinelOverviewStore()
    @State private var sceneApplied = false

    var body: some View {
        AppShell()
            // where a tapped notification leads; it needs the doorbells, so it lies inside
            .modifier(PushHost())
            // rings answered on every page: the ring window, the chime, the list of rings
            .modifier(DoorbellHost())
            // the front door's fingers and what an enrolment at the door says, on every page
            .modifier(DoorHost())
            // once a day the way to a second factor, for whoever signs in with the password alone
            .modifier(TwoFactorHost())
            .modifier(HomeIconSync())
            // on the phone above the tab bar
            .hpFeedback(bottomInset: sizeClass == .compact ? 64 : 12)
            .environment(nav)
            .environment(sentinel)
            // for the keyboard shortcuts (`PageCommands`)
            .focusedSceneValue(nav)
            .focusedSceneValue(session)
            // here and not in the feedback layer: that one sits on the window and on every sheet, it would tap twice
            .background { SessionHaptics() }
            .environment(\.hpScene, LaunchOptions.current.scene != nil)
            // the glass follows iOS only (Apple-like, Jannick 08.12.2026): clear, solid when this device asks for
            // reduced transparency or more contrast; the web's glass strength and "reduce transparency" are the web's
            .environment(\.glasStrength, GlasStrength.effective(.clear, reduceTransparency: false,
                                                                systemReduce: systemReduce, contrastMore: contrast == .increased))
            .onChange(of: session.loaded, initial: true) { _, loaded in
                guard loaded || LaunchOptions.current.startWait != nil, !sceneApplied else { return }
                sceneApplied = true
                applyScene()
            }
            .onChange(of: session.rooms.isEmpty) { _, empty in
                if !empty, sceneApplied { pushSceneRoom() }
            }
            // the accent as Home Assistant holds it; a user with nothing stored there keeps the device's
            .onChange(of: session.hasStoredSettings ? session.settings : nil, initial: true) { _, settings in
                if let settings { model.adopt(settings) }
            }
            // Home Assistant's words for states in the UI language, once connected (the demo has them too)
            .task(id: "\(model.localizer.locale.rawValue)|\(session.loaded)") {
                guard session.loaded else { return }
                await session.loadStateTranslations(language: model.localizer.locale.rawValue)
            }
    }

    /// Scene "room": the first room (in the user's order) with a light on. The rooms come with the registries, which
    /// may arrive after the first entities; then this runs again when they are there.
    private func pushSceneRoom() {
        guard scene == "room", nav.roomsPath.isEmpty else { return }
        let rooms = Rooms.ordered(session.rooms, roomOrder: session.settings.strings("roomOrder"),
                                  hiddenRooms: session.settings.strings("hiddenRooms"),
                                  locale: Locale(identifier: model.localizer.locale.rawValue))
        if let room = rooms.first(where: { $0.id == LaunchOptions.current.room })
            ?? rooms.first(where: { r in (r.domains["light"] ?? []).contains { session.entities[$0]?.state == "on" } }) ?? rooms.first {
            nav.openRoom(room.id)
            if let id = LaunchOptions.current.detail {
                // the change of page closes an open detail (`AppShell`): open it once the page is there
                Task {
                    try? await Task.sleep(for: .seconds(1))
                    nav.showDetail(id)
                }
            }
        }
    }

    /// Puts the frame on the page a screenshot scene asks for.
    private func applyScene() {
        switch scene {
        case "rooms": nav.open(.rooms, compact: sizeClass == .compact, more: session.nav.more)
        case "room":
            nav.open(.rooms, compact: sizeClass == .compact, more: session.nav.more)
            // a room opened before the home has answered
            if !session.loaded, let id = LaunchOptions.current.room { nav.openRoom(id) }
            pushSceneRoom()
        case "settings": nav.open(.settings, compact: sizeClass == .compact, more: session.nav.more)
        case "energy": nav.open(.energy, compact: sizeClass == .compact, more: session.nav.more)
        case "pool": nav.open(.pool, compact: sizeClass == .compact, more: session.nav.more)
        case "devices": nav.open(.devices, compact: sizeClass == .compact, more: session.nav.more)
        case "automations": nav.open(.automations, compact: sizeClass == .compact, more: session.nav.more)
        case "assistant": nav.open(.assistant, compact: sizeClass == .compact, more: session.nav.more)
        case "security": nav.open(.security, compact: sizeClass == .compact, more: session.nav.more)
        case "door":
            nav.open(.security, compact: sizeClass == .compact, more: session.nav.more)
            nav.openDoor()
        case "music": nav.open(.music, compact: sizeClass == .compact, more: session.nav.more)
        case "scenes": nav.open(.scenes, compact: sizeClass == .compact, more: session.nav.more)
        case "system": nav.open(.system, compact: sizeClass == .compact, more: session.nav.more)
        case "nvr": nav.open(.nvr, compact: sizeClass == .compact, more: session.nav.more)
        case "sheet": nav.detailID = LaunchOptions.current.detail ?? ShellDevice.list(session).first { $0.isOn }?.id
        case "chip": nav.show(.lights)
        case "poolchip": nav.show(.pool)
        case "alarmchip": nav.show(.alarm)
        case "weather", "climate", "blinds": if let w = OverviewWindow(rawValue: scene ?? "") { nav.show(w) }
        case "notifications": nav.notificationsOpen = true
        case "more": if sizeClass == .compact, !session.nav.more.isEmpty { nav.selection = moreTabID }
        default: break
        }
    }
}
