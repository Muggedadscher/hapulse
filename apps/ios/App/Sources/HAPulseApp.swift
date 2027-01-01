import SwiftUI
import HAPulseKit
import HAPulseUI

@main
struct HAPulseApp: App {
    private let options = LaunchOptions.current
    @UIApplicationDelegateAdaptor(Orientation.Delegate.self) private var delegate
    @State private var model: AppModel
    /// One sign-in and one connection for the whole app; every window (iPad) shows the same session.
    @State private var app: AppController
    /// "Wand-Display" and what else belongs to this device alone, the same in every window.
    @State private var device: DeviceMode
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let options = LaunchOptions.current
        let model = AppModel(options: options)
        _model = State(initialValue: model)
        if options.scene != nil {
            SchemeSwitch.listen(model)
            // a screenshot scene starts with the list, whatever an earlier test chose (`DevicesPage`)
            UserDefaults.standard.removeObject(forKey: DevicesPage.tilesKey)
        }
        _device = State(initialValue: Self.device(options))
        // screenshot scenes never read or write the real sign-in in the Keychain
        let store: any HATokenStore = options.scene == nil ? KeychainTokenStore() : MemoryTokenStore()
        let secrets: any DeviceSecretStore = options.scene == nil ? KeychainSecretStore() : MemorySecretStore()
        let app = AppController(auth: HAAuth(store: store), secrets: secrets, transport: URLSessionHATransport(),
                                                  mayReach: Self.mayReach(options), findHomes: Self.findHomes(options),
                                                  makeDemo: { try HomeSession.demo(model.localizer.locale, doorbell: options.doorbell != nil || options.scene == nil,
                                                                                    ringAfter: options.doorbell == "ring" ? 3 : nil,
                                                                                    keepsRinging: options.doorbell == "stuck",
                                                                                    airFilter: options.airFilter != nil,
                                                                                    overview: options.overview, alarm: options.alarm,
                                                                                    system: options.system, unavailable: options.unavailable, states: options.states,
                                                                                    cameraRooms: options.nvr == "busy" ? ["2": "garage"] : [:],
                                                                                    door: options.door.flatMap(DemoDoor.Scene.init(rawValue:)) ?? (options.scene == nil ? DemoDoor.Scene.on : nil),
                                                                                    managed: options.managed,
                                                                                    heating: options.heating.flatMap(DemoHA.HeatingScene.init(rawValue:)) ?? (options.scene == nil ? nil : .skipped),
                                                                                    sensors: options.sensors || options.scene == nil,
                                                                                    twoFactor: options.twoFactor.map { $0 == "on" },
                                                                                    energyWait: options.energyWait, startWait: options.startWait) })
        _app = State(initialValue: app)
        // a tapped notification can start the app: its answer comes before the first window
        PushCenter.shared.start(app, model.localizer)
    }

    var body: some Scene {
        WindowGroup {
            RootView(options: options)
                .environment(model)
                .environment(app)
                .environment(device)
                // a Wand-Display stays on while the app is open
                .onChange(of: device.wallDisplay, initial: true) { _, on in UIApplication.shared.isIdleTimerDisabled = on }
                .preferredColorScheme(model.scheme)
                .environment(\.glasAccentHue, model.accentHue)
                .environment(\.hpLanguage, model.localizer.locale.rawValue)
                // a tap on a card of the Lock Screen
                .onOpenURL { PushCenter.shared.opened($0) }
        }
        .commands { PageCommands(localizer: model.localizer) }
        // the app's phase (all windows), not one window's: a window in the background must not cut the connection
        // of the visible one
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background: pause()
            case .active: Task { await app.resume() }
            default: break
            }
        }
    }

    /// iOS's question for the local network, before the sign-in page. A screenshot scene asks nothing.
    private static func mayReach(_ options: LaunchOptions) -> @MainActor (URL) async -> Bool {
        guard options.scene == nil else {
            let allowed = !options.networkDenied
            return { _ in allowed }
        }
        let gate = LocalNetworkGate(attempt: { await LocalNetworkGate.connect($0) },
                                    active: { UIApplication.shared.applicationState == .active })
        return { await gate.mayReach($0) }
    }

    /// The homes on the HAPulse server. A screenshot scene asks nobody.
    private static func findHomes(_ options: LaunchOptions) -> @Sendable () async -> [SignInHome] {
        guard options.scene != nil else { return { await SignInHomes.load() } }
        let home = SignInHome(name: "Zuhause", url: "https://ha.example.org")
        switch options.homes {
        case "one": return { [home] }
        case "many": return { [home, SignInHome(name: "Ferienwohnung der Großeltern am Bodensee", url: "https://ha2.example.org")] }
        case "slow": return { try? await Task.sleep(for: .seconds(60)); return [] }
        default: return { [] }
        }
    }

    /// Only an iPad can be a Wand-Display. A screenshot scene has its own store, empty at every start, and `-hp-wall on`.
    private static func device(_ options: LaunchOptions) -> DeviceMode {
        guard options.scene != nil, let d = UserDefaults(suiteName: "hp.scene.device") else {
            let mode = DeviceMode()
            if UIDevice.current.userInterfaceIdiom != .pad { mode.wallDisplay = false }
            return mode
        }
        d.removePersistentDomain(forName: "hp.scene.device")
        let mode = DeviceMode(defaults: d)
        mode.wallDisplay = options.wall
        return mode
    }

    /// iOS gives a few seconds in the background for calls still under way (a save in several steps, a garage door).
    private func pause() {
        let work = BackgroundWork("Home Assistant")
        Task {
            await app.pause()
            work.end()
        }
    }
}

/// Some more seconds after the app was left.
@MainActor
final class BackgroundWork {
    private var id = UIBackgroundTaskIdentifier.invalid

    init(_ name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
