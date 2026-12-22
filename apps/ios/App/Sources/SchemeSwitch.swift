import CoreFoundation
import SwiftUI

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
                Task { @MainActor in SchemeSwitch.model?.scheme = toDark ? .dark : .light }
            }, name as CFString, nil, .deliverImmediately)
        }
    }
}
