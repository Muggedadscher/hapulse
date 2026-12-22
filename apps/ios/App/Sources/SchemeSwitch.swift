import CoreFoundation
import SwiftUI
import UIKit

/// Screenshot scenes only (`-hp-scene`): the UI test switches light/dark in the running app with a Darwin notification
/// instead of starting the app a second time for the dark picture. Halves the starts of `testScenes` (each about 6 s).
/// The names are the test's (`ScreenshotTests.switchScheme`).
enum SchemeSwitch {
    static let dark = "de.schleerag.hapulse.test.scheme.dark"
    static let light = "de.schleerag.hapulse.test.scheme.light"

    @MainActor private static weak var model: AppModel?

    @MainActor static func listen(_ model: AppModel) {
        self.model = model
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        for name in [dark, light] {
            CFNotificationCenterAddObserver(center, nil, { _, _, name, _, _ in
                let toDark = (name?.rawValue as String?) == SchemeSwitch.dark
                Task { @MainActor in SchemeSwitch.apply(dark: toDark) }
            }, name as CFString, nil, .deliverImmediately)
        }
    }

    /// `preferredColorScheme` at the root does not reach a sheet that is already open (22.12.2026: the dark picture of
    /// `sheet`, `chip` and `notifications` kept a white sheet), so the windows and everything they present get the
    /// style directly, as a fresh start in dark would give them.
    @MainActor private static func apply(dark: Bool) {
        model?.scheme = dark ? .dark : .light
        let style: UIUserInterfaceStyle = dark ? .dark : .light
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                window.overrideUserInterfaceStyle = style
                var shown = window.rootViewController?.presentedViewController
                while let controller = shown {
                    controller.overrideUserInterfaceStyle = style
                    shown = controller.presentedViewController
                }
            }
        }
    }
}
