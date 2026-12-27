import SwiftUI
import UIKit
import HAPulseKit

/// Reminds of the two-factor sign-in (Jannick, 2026-12-27: skippable, at most once a day; web `TwoFactorWatcher`). It asks
/// on the overview only and never over another window, so it is not in the way of a ringing doorbell or an open device;
/// never on a Wand-Display, where nobody signs in.
struct TwoFactorHost: ViewModifier {
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(DeviceMode.self) private var device
    @Environment(\.scenePhase) private var scenePhase
    @State private var window = WindowBox()

    private final class WindowBox { weak var window: UIWindow? }

    /// Screenshot scenes have a day of their own, empty at every start; `-hp-mfa asked`: today's reminder is over.
    private static let reminder: TwoFactorReminder? = {
        let options = LaunchOptions.current
        guard options.scene != nil else { return TwoFactorReminder() }
        guard options.twoFactor == "off", let d = UserDefaults(suiteName: "hp.scene.twofactor") else { return nil }
        d.removePersistentDomain(forName: "hp.scene.twofactor")
        return TwoFactorReminder(defaults: d)
    }()

    func body(content: Content) -> some View {
        content
            .background { WindowReader { window.window = $0 } }
            .task(id: active) { if active { await remind() } }
    }

    private var active: Bool {
        session.user?.twoFactor == .off && scenePhase == .active && !device.wallDisplay
            && nav.selection == NavPage.overview.rawValue && nav.overviewPath.isEmpty && !nav.overviewEditing
    }

    private var free: Bool {
        nav.twoFactor == nil && nav.detailID == nil && nav.deviceWindow == nil && window.window?.rootViewController?.presentedViewController == nil
    }

    private func remind() async {
        guard let reminder = Self.reminder else { return }
        // the overview is there before the question comes
        var pause = Duration.milliseconds(1200)
        while !Task.isCancelled, reminder.due(session.user) {
            do { try await Task.sleep(for: pause) } catch { return }
            pause = .seconds(3)
            guard free else { continue }
            // set up on another device meanwhile? Without an answer there is nothing to set up either
            guard (try? await session.twoFactor.refresh()) != nil else {
                pause = .seconds(30)
                continue
            }
            // asked again after the wait: another window of the app can have reminded, or something opened here
            guard !Task.isCancelled, free, let user = session.user, reminder.due(user) else { continue }
            reminder.asked(user)
            nav.twoFactor = .ask
        }
    }
}
