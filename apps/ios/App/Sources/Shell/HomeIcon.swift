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
            guard wish.known else { return }
            // the first pause lets the choice rest; the others are for a moment in which iOS cannot change it (the change
            // before is still being said, the app is not quite in front). A new choice ends the row.
            for pause in [2, 2, 4, 8] {
                guard (try? await Task.sleep(for: .seconds(pause))) != nil else { return }
                if await HomeIcon.show(wish.icon) { return }
            }
        }
    }
}

@MainActor
private enum HomeIcon {
    private static let log = Logger(subsystem: "HAPulse", category: "HomeIcon")
    /// one at a time, also with several windows on the iPad
    private static var changing = false

    /// `name` = an icon set of the asset catalogue, nil = the standard icon. False = not now, worth another try;
    /// after the last one it waits until the app comes to the front the next time. An icon that is already there is never set
    /// again, so iOS says each change once.
    static func show(_ name: String?) async -> Bool {
        let app = UIApplication.shared
        guard app.supportsAlternateIcons else { return true }
        guard !changing, app.applicationState == .active else {
            log.info("icon \(name ?? "standard", privacy: .public) has to wait")
            return false
        }
        if AppBrand.homeScreenShows(name, current: app.alternateIconName) { return true }
        changing = true
        defer { changing = false }
        do {
            try await app.setAlternateIconName(name)
            log.info("icon is now \(name ?? "the standard one", privacy: .public)")
            return true
        } catch {
            log.error("icon \(name ?? "standard", privacy: .public) refused: \(error, privacy: .public)")
            return false
        }
    }
}
