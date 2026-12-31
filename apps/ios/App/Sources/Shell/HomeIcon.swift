import HAPulseKit
import OSLog
import SwiftUI
import UIKit

/// The app's icon on the Home Screen follows "Name und Farbe" (Jannick, 27.12.2026). iOS says each change in a short
/// message of its own, which no app can leave out, so the icon waits until the choice has rested. A change made by an
/// admin elsewhere arrives the next time the app is in front.
struct HomeIconSync: ViewModifier {
    @Environment(HomeSession.self) private var session
    @Environment(AppController.self) private var app
    @Environment(\.scenePhase) private var phase

    private struct Wish: Equatable {
        var icon: String?
        /// false while the settings of Home Assistant are not known or the app is not in front
        var known: Bool
    }

    private var wish: Wish {
        let s = session.settings
        // the demo home's choice is nobody's; a UI test asks for it with `-hp-icon follow`
        let real = app.isDemo ? LaunchOptions.current.iconFollows : session.hasStoredSettings
        return Wish(icon: AppBrand.homeIcon(hue: s.accentHue, symbol: s.appIcon, hidden: s.appIconHidden),
                    known: real && session.ready && phase == .active)
    }

    func body(content: Content) -> some View {
        content.task(id: wish) {
            guard wish.known, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            await HomeIcon.show(wish.icon)
        }
    }
}

@MainActor
private enum HomeIcon {
    private static let log = Logger(subsystem: "HAPulse", category: "HomeIcon")
    /// one at a time, also with several windows on the iPad
    private static var changing = false

    /// `name` = an icon set of the asset catalogue, nil = the standard icon. A failure is tried again when the app comes
    /// to the front the next time.
    static func show(_ name: String?) async {
        let app = UIApplication.shared
        guard !changing, app.supportsAlternateIcons, !AppBrand.homeScreenShows(name, current: app.alternateIconName), app.applicationState == .active else { return }
        changing = true
        defer { changing = false }
        do {
            try await app.setAlternateIconName(name)
            log.info("icon is now \(name ?? "the standard one", privacy: .public)")
        } catch {
            log.error("icon \(name ?? "standard", privacy: .public) refused: \(error, privacy: .public)")
        }
    }
}
