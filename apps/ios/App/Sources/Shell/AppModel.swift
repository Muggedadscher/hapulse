import SwiftUI
import HAPulseKit
import HAPulseUI

/// A page of the main navigation (`NAV_CONFIG` in apps/dashboard/src/app/AppLayout.tsx). Order, hidden pages and the
/// split into tab bar and "More" are the user's (`Navigation.layout`).
enum NavPage: String, CaseIterable, Identifiable, Hashable {
    case overview, rooms, nvr, pool, devices, automations, energy, security, music, scenes, system, settings

    var id: String { rawValue }
    var labelKey: String { "nav.\(rawValue)" }

    var icon: String {
        switch self {
        case .overview: "lucide.house"
        case .rooms: "lucide.layout-grid"
        case .nvr: "lucide.cctv"
        case .pool: "lucide.waves-horizontal"
        case .devices: "lucide.cpu"
        case .automations: "lucide.workflow"
        case .energy: "lucide.activity"
        case .security: "lucide.shield-check"
        case .music: "lucide.music"
        case .scenes: "lucide.sparkles"
        case .system: "lucide.monitor"
        case .settings: "lucide.settings"
        }
    }
}

extension HomeSession {
    /// The pages in the user's order, without the hidden ones (settings `navOrder`, `hiddenNav`).
    var nav: (visible: [NavPage], tabs: [NavPage], more: [NavPage]) {
        let n = Navigation.layout(navOrder: settings.strings("navOrder"), hiddenNav: settings.strings("hiddenNav"))
        let pages: ([String]) -> [NavPage] = { $0.compactMap(NavPage.init(rawValue:)) }
        return (pages(n.visible), pages(n.tabs), pages(n.more))
    }
}

/// The tab of the phone's "More" page; it is not a page of its own in the sidebar.
let moreTabID = "more"

/// Light, dark or follow the system (setting `settings.appearance.mode`).
enum AppearanceMode: String, CaseIterable, Hashable {
    case auto, light, dark

    var scheme: ColorScheme? {
        switch self {
        case .auto: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// Navigation of one window: chosen tab, pages pushed in "More", the open detail. Each window (iPad: several) has its
/// own, so choosing a tab in one does not change the other.
@MainActor
@Observable
final class WindowNav {
    var selection: String = NavPage.overview.rawValue
    /// The pages pushed in the "More" tab (compact width).
    var morePath: [NavPage] = []
    /// The room pages pushed in the "Rooms" tab (area ids).
    var roomsPath: [String] = []
    /// The entity whose detail is open (inspector on iPad, sheet on iPhone).
    var detailID: String?
    /// The summary chip whose window is open (a sheet over the window; the chips are on every page).
    var chipWindow: SummaryChips.Chip?
    /// Home Assistant's notifications are open (a sheet over the window, from the avatar menu).
    var notificationsOpen = false

    /// Opens a page: as its tab where it is one, otherwise pushed in "More" (compact width; `more` = the pages
    /// behind "More").
    func open(_ page: NavPage, compact: Bool, more: [NavPage]) {
        if compact, more.contains(page) {
            selection = moreTabID
            morePath = [page]
        } else {
            selection = page.rawValue
        }
    }
}

/// The app's shared state: appearance, language and accent, the same in every window. The home's data are the
/// session's (`HomeSession` of `AppController`, in the environment of the frame).
@MainActor
@Observable
final class AppModel {
    var appearance: AppearanceMode {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: "hp.appearance") }
    }
    /// "auto" or an `AppLocale` raw value.
    var languagePref: String {
        didSet {
            UserDefaults.standard.set(languagePref, forKey: "hp.language")
            localizer = Localizer(locale: Self.resolve(languagePref))
        }
    }
    private(set) var localizer: Localizer
    /// The admin's accent hue (web setting `accentHue`); nil = the default iOS orange.
    var accentHue: Double? {
        didSet { UserDefaults.standard.set(accentHue, forKey: "hp.accentHue") }
    }
    /// Start options that fix language or accent (screenshots, tests): the settings from Home Assistant do not
    /// replace them.
    private let fixedLanguage: Bool
    let fixedAccent: Bool

    init(options: LaunchOptions) {
        fixedLanguage = options.localeGiven
        fixedAccent = options.accentHue != nil
        let storedAppearance = UserDefaults.standard.string(forKey: "hp.appearance").flatMap(AppearanceMode.init(rawValue:)) ?? .auto
        appearance = options.scheme.map { $0 == .dark ? .dark : .light } ?? storedAppearance
        // screenshot scenes (-hp-scene) use only the start options, so stored settings never change the pictures
        let stored = options.scene == nil ? UserDefaults.standard.object(forKey: "hp.accentHue") as? Double : nil
        accentHue = options.accentHue ?? stored
        let storedLanguage = UserDefaults.standard.string(forKey: "hp.language") ?? "auto"
        if options.localeGiven {
            languagePref = options.locale.rawValue
            localizer = Localizer(locale: options.locale)
        } else {
            languagePref = storedLanguage
            localizer = Localizer(locale: Self.resolve(storedLanguage))
        }
    }

    static func resolve(_ pref: String) -> AppLocale {
        I18n.resolveLanguage(pref: pref, haLanguage: nil, deviceLanguages: Locale.preferredLanguages)
    }

    /// Takes language and accent from the settings Home Assistant holds (the user's own language, the accent of
    /// the admin or of the user's snapshot). What is stored on the device is only the start value until then.
    func adopt(_ settings: SettingsState) {
        if !fixedLanguage, languagePref != settings.language { languagePref = settings.language }
        if !fixedAccent, accentHue != settings.accentHue { accentHue = settings.accentHue }
    }
}
