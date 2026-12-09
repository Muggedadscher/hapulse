import SwiftUI
import HAPulseKit
import HAPulseUI

/// The keyboard shortcuts of the app (iPad with a keyboard; hold ⌘ or pull the menu bar down to see them): ⌘1…⌘9 the
/// pages in the user's order, as in the sidebar, ⌘R loads anew, ⌘, opens the settings. (Esc and ⌘. close the open
/// detail or window: the close button of `HPDetailHeader`.) They act on the window in front: each has its own navigation (`WindowNav`), handed over
/// by `ShellRoot`; before the sign-in there is none and the menus are empty.
struct PageCommands: Commands {
    let localizer: Localizer
    @FocusedValue(WindowNav.self) private var nav
    @FocusedValue(HomeSession.self) private var session

    var body: some Commands {
        CommandMenu(localizer.t("nav.mainNavigation")) {
            if let nav, let session {
                ForEach(Array(session.nav.visible.prefix(9).enumerated()), id: \.element) { i, page in
                    Button(localizer.t(page.labelKey)) { nav.go(to: page, more: session.nav.more) }
                        .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
                }
                Divider()
                Button(localizer.t("app.reload")) { Task { await session.refresh() } }
                    .keyboardShortcut("r", modifiers: .command)
            }
        }
        CommandGroup(replacing: .appSettings) {
            if let nav, let session {
                Button(localizer.t("nav.settings")) { nav.go(to: .settings, more: session.nav.more) }
                    .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}
