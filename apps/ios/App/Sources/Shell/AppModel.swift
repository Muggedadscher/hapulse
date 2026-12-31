import SwiftUI
import HAPulseKit
import HAPulseUI

/// A page of the main navigation (`NAV_CONFIG` in apps/dashboard/src/app/AppLayout.tsx). Order, hidden pages and the
/// split into tab bar and "More" are the user's (`Navigation.layout`).
enum NavPage: String, CaseIterable, Identifiable, Hashable {
    case overview, rooms, nvr, pool, devices, automations, energy, security, music, scenes, assistant, system, settings

    var id: String { rawValue }
    var labelKey: String { "nav.\(rawValue)" }

    /// The SF Symbol in the tab bar, the sidebar and the "More" list: bars and menus carry Apple's symbols, the web's
    /// stay on what is the home's (devices, rooms, scenes). The system fills them where iOS does (the bar's tabs).
    var symbol: String {
        switch self {
        case .overview: "house"
        case .rooms: "square.grid.2x2"
        case .nvr: "video"
        case .pool: "water.waves"
        case .devices: "cpu"
        case .automations: "flowchart"
        case .energy: "bolt"
        case .security: "checkmark.shield"
        case .music: "music.note"
        case .scenes: "sparkles"
        case .assistant: "bubble.left.and.text.bubble.right"
        case .system: "desktopcomputer"
        case .settings: "gearshape"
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

/// What a page's stack can push: a page (from "More") or a room.
enum PageStep: Hashable {
    case page(NavPage)
    case room(String)
    case camera(CameraMoment)
    /// the front door's page, under "Sicherheit"
    case door
    /// what HAPulse is connected to, under the settings (admins)
    case connections
    /// a page of the settings on its own: on the phone from the list (the iPad shows it beside the list,
    /// `WindowNav.settingsPage`), and from another page, so back leads to where it was opened
    case settings(SettingsPageID)
}

extension PageStep {
    fileprivate var isSettings: Bool { if case .settings = self { true } else { false } }
}

/// A camera, live or at a moment of its recordings (ms; `event` = the event tapped, its trigger time).
struct CameraMoment: Hashable {
    let camera: String
    var at: Double?
    var event: Double?
    /// where it was tapped: a camera can stand on two pages of one stack (overview and room), the page grows out of
    /// the right one
    var place = ""
}

/// The windows the overview's weather line and cards open.
enum OverviewWindow: String, Identifiable {
    case weather, climate, blinds
    var id: String { rawValue }
}

/// Navigation of one window: chosen tab, pages pushed in "More", the open detail. Each window (iPad: several) has its
/// own, so choosing a tab in one does not change the other.
@MainActor
@Observable
final class WindowNav {
    var selection: String = NavPage.overview.rawValue
    /// The pages pushed in the "More" tab (compact width); rooms can be one of them, with a room on top.
    var morePath: [PageStep] = []
    /// The settings page beside the list on the iPad; nil: the first one, the account. The phone pushes it as a step, so it
    /// comes along when "Seiten" moves the settings themselves between "Mehr" and the tab bar.
    var settingsPage: SettingsPageID? {
        didSet {
            if settingsPage != .devices { deviceScope = nil }
            if settingsPage != .everyone { loadedSettings = nil }
        }
    }
    /// Which devices the settings' page "Geräte" shows: a room's, the hidden ones …; nil: the list to choose from. The phone
    /// pushes them, the iPad shows them in the same column.
    var deviceScope: DeviceList.Scope?
    /// The backup loaded on the page "Einstellungen für alle", which offers the way back until it is opened anew.
    var loadedSettings: LoadedSettings?
    /// How the connections are, for the settings' row and their page.
    let connections = ConnectionsStore()
    /// The room pages pushed in the "Rooms" tab.
    var roomsPath: [PageStep] = []
    /// The room pages pushed from the overview's room headings: back leads to the overview, like the web.
    var overviewPath: [PageStep] = []
    /// The overview's edit mode: kept here because on the phone the avatar's menu starts it.
    var overviewEditing = false
    /// The room whose page is in edit mode (as `overviewEditing`).
    var roomEditing: String?
    /// The room pages pushed on every other page that is a tab of its own (scenes, devices, …).
    var pagePaths: [NavPage: [PageStep]] = [:]
    /// The entity whose detail is open (inspector on iPad, sheet on iPhone).
    var detailID: String? {
        didSet { if detailID == nil { detailSource = nil } }
    }
    /// The tile the detail was opened from (`zoomID`): on the phone the sheet grows out of it. An entity can stand on a
    /// page twice (favourites and its room), so the place belongs to the id.
    private(set) var detailSource: String?

    /// Opens an entity's detail, out of the tile `source`. Out of a window of the overview (its thermostats, its blinds)
    /// that window closes first.
    func showDetail(_ id: String, from source: String? = nil) {
        leaveChipWindow { [self] in
            detailID = id
            detailSource = source
            // chosen on the page beside a battery's window: closing the detail must not bring that back
            if deviceWindow == nil { batteryWindow = nil }
        }
    }

    /// The device whose window is open (devices page), beside the page or as a sheet like the detail. The detail of one of
    /// its entities opens on top of it; closing that leads back to the window.
    var deviceWindow: DeviceModel? {
        didSet { if deviceWindow == nil { deviceWindowSource = nil } }
    }
    private(set) var deviceWindowSource: String?

    func showDeviceWindow(_ device: DeviceModel, from source: String? = nil) {
        detailID = nil
        batteryWindow = nil
        automationWindow = nil
        deviceWindow = device
        deviceWindowSource = source
    }

    /// The open window's device as it is now among `devices` (all of the home); with the device gone the window closes.
    /// One an admin just hid stays open, so hiding can be taken back.
    func followDevice(in devices: [DeviceModel], _ session: HomeSession, locale: Locale) {
        guard let open = deviceWindow else { return }
        var now = devices.first { $0.id == open.id }
        if now == nil, session.canEditLayout, let registries = session.registries {
            let entities = session.entities.entities
            now = Devices.device(open.id, registries, hidden: session.sentinelsCameras, locale: locale) { entities[$0] }
        }
        guard now != open else { return }
        // with its device gone the detail on top closes too, else it would open again as a sheet of its own
        if now == nil { detailID = nil }
        deviceWindow = now
    }

    /// The battery whose half year is open (system page): its sensor. Its device's window (`deviceWindow`) opens on top;
    /// closing that leads back.
    var batteryWindow: String? {
        didSet { if batteryWindow == nil { batteryWindowSource = nil } }
    }
    private(set) var batteryWindowSource: String?

    func showBattery(_ id: String, from source: String? = nil) {
        closeWindows()
        batteryWindow = id
        batteryWindowSource = source
    }

    /// Closes the detail and what lies under it.
    func closeWindows() {
        detailID = nil
        deviceWindow = nil
        batteryWindow = nil
        automationWindow = nil
    }

    /// What the automations page and its window show.
    let automations = AutomationsModel()
    /// The automation whose window is open (automations page), beside the page or as a sheet like a device's.
    var automationWindow: String? {
        didSet { if automationWindow == nil { automationWindowSource = nil } }
    }
    private(set) var automationWindowSource: String?

    /// Opens an automation's window; one that is no longer in Home Assistant (a run of today in the logbook) has none.
    func showAutomation(_ id: String, from source: String? = nil) {
        guard automations.item(id) != nil else { return }
        closeWindows()
        automationWindow = id
        automationWindowSource = source
    }

    /// Opens a room's page inside the stack in front, on the page that is open there, so back leads to it again. In
    /// "More" itself, without a page, it goes onto the rooms.
    func openRoom(_ id: String) {
        // another page closes what lies beside or over this one, as navigating does in the web
        closeWindows()
        if selection == moreTabID {
            let pages = morePath.filter { if case .page = $0 { true } else { false } }
            morePath = (pages.isEmpty ? [.page(.rooms)] : pages) + [.room(id)]
        } else {
            setPath([.room(id)], of: NavPage(rawValue: selection) ?? .overview)
        }
    }

    /// What is pushed on a page that is a tab.
    func setPath(_ steps: [PageStep], of page: NavPage) {
        switch page {
        case .overview: overviewPath = steps
        case .rooms: roomsPath = steps
        default: pagePaths[page] = steps
        }
    }

    func path(of page: NavPage) -> [PageStep] {
        switch page {
        case .overview: overviewPath
        case .rooms: roomsPath
        default: pagePaths[page] ?? []
        }
    }

    /// What lies on top of the page in front.
    private var frontStep: PageStep? {
        (selection == moreTabID ? morePath : path(of: NavPage(rawValue: selection) ?? .overview)).last
    }

    /// A camera's page is what is seen.
    var cameraInFront: Bool {
        if case .camera? = frontStep { return true }
        return false
    }

    /// The room whose page is what is seen.
    var roomInFront: String? {
        if case .room(let id)? = frontStep { return id }
        return nil
    }

    /// Opens a camera's page on top of what is in front (the cameras, the overview, a room, …), so back leads there
    /// again. A camera page that is open already is replaced.
    func openCamera(_ moment: CameraMoment) {
        func onTop(_ steps: [PageStep]) -> [PageStep] {
            steps.filter { if case .camera = $0 { false } else { true } } + [.camera(moment)]
        }
        if selection == moreTabID {
            morePath = onTop(morePath)
        } else {
            let page = NavPage(rawValue: selection) ?? .overview
            setPath(onTop(path(of: page)), of: page)
        }
    }

    /// Opens the front door's page on top of what is in front (the security page, the overview's hint), so back leads
    /// there again.
    func openDoor() { push(.door) }

    /// The connections, from a page that needs one (NVR): back leads there again.
    func openConnections() { push(.connections) }

    private func push(_ step: PageStep) {
        if selection == moreTabID {
            morePath = morePath.filter { $0 != step } + [step]
        } else {
            let page = NavPage(rawValue: selection) ?? .overview
            setPath(path(of: page).filter { $0 != step } + [step], of: page)
        }
    }

    /// Opens a page of the settings on top of what is in front (the front door's "Klingelton").
    func openSettings(_ page: SettingsPageID) {
        if selection == moreTabID {
            morePath.append(.settings(page))
        } else {
            let tab = NavPage(rawValue: selection) ?? .overview
            setPath(path(of: tab) + [.settings(page)], of: tab)
        }
    }

    /// Pushes a page of the settings on them (phone).
    func pushSettings(_ page: SettingsPageID) {
        deviceScope = nil
        loadedSettings = nil
        if selection == moreTabID {
            morePath = morePath.filter { !$0.isSettings } + [.settings(page)]
        } else {
            setPath(path(of: .settings).filter { !$0.isSettings } + [.settings(page)], of: .settings)
        }
    }

    /// The window became wide: a pushed settings page now stands beside the list.
    func settingsBeside() {
        let steps = path(of: .settings)
        guard case .settings(let page)? = steps.last(where: \.isSettings) else { return }
        settingsPage = page
        setPath(steps.filter { !$0.isSettings }, of: .settings)
    }

    /// The summary chip whose window is open (a sheet over the window).
    var chipWindow: SummaryChips.Chip?
    @ObservationIgnored private var afterChipWindow: (() -> Void)?

    /// The window of one of the overview's own cards that is open, a sheet like a chip's.
    var overviewWindow: OverviewWindow?
    /// What was tapped for the chip's or the overview's window (`hpWindowSource`): it grows out of it and shrinks there again.
    private(set) var windowSource: String?
    /// The avatar whose menu opened the notifications (iPhone).
    var notificationsSource: String?

    /// Opens a chip's window; `source` = what was tapped, nil = nothing on the screen (a notification, a start option).
    func show(_ chip: SummaryChips.Chip, from source: String? = nil) {
        windowSource = source
        chipWindow = chip
    }

    /// Opens the window of one of the overview's own cards.
    func show(_ window: OverviewWindow, from source: String? = nil) {
        windowSource = source
        overviewWindow = window
    }
    /// The window of the two-factor sign-in: the reminder, or its setup from the notice or the settings.
    var twoFactor: TwoFactorGuide.Start?
    /// The bin whose window is open on the overview: here, as turning the iPad builds the page anew.
    var openBin: OpenBin?
    /// The window with all bins, behind the card's title.
    var allBins = false
    /// The forecast, for the weather line and the weather window.
    let forecast = WeatherForecastStore()

    /// Runs `action` with no chip window and none of the overview's in the way: an open one closes first (two sheets at
    /// once clash).
    func leaveChipWindow(then action: @escaping () -> Void) {
        if chipWindow == nil, overviewWindow == nil {
            action()
        } else {
            afterChipWindow = action
            chipWindow = nil
            overviewWindow = nil
        }
    }

    /// The chip's or the overview's window has closed (`onDismiss`).
    func chipWindowClosed() {
        let action = afterChipWindow
        afterChipWindow = nil
        action?()
    }
    /// Home Assistant's notifications are open, from the avatar menu: a sheet over the window on the iPhone, a popover
    /// at the avatar on the iPad.
    var notificationsOpen = false {
        didSet {
            if !notificationsOpen {
                notificationsAnchor = nil
                notificationsMessage = nil
            }
        }
    }
    /// The message whose notification was tapped: the window goes to it.
    var notificationsMessage: String?
    /// The avatar the popover hangs at (iPad): every page has its own avatar, only the one tapped presents. Opened
    /// without a tap (start option), the first avatar that shows takes it.
    var notificationsAnchor: UUID?

    /// The window is in compact width (phone, narrow iPad window), set by `AppShell`.
    var compact = false

    /// A keyboard shortcut chose a page: what lies over the window closes, then the page opens.
    func go(to page: NavPage, more: [NavPage]) {
        notificationsOpen = false
        closeWindows()
        leaveChipWindow { self.open(page, compact: self.compact, more: more) }
    }

    /// Opens a page: as its tab where it is one, otherwise pushed in "More" (compact width; `more` = the pages
    /// behind "More").
    func open(_ page: NavPage, compact: Bool, more: [NavPage]) {
        if compact, more.contains(page) {
            selection = moreTabID
            morePath = [.page(page)]
        } else {
            selection = page.rawValue
        }
    }
}

/// The app's shared state: language and accent, the same in every window. The home's data are the session's
/// (`HomeSession` of `AppController`, in the environment of the frame). Light/dark and the language follow iOS
/// (Apple-like, Jannick 08.12.2026): the language is chosen per app in the iOS settings, which relaunch the app; a
/// start option (`-hp-scheme`, `-hp-locale`) fixes them for screenshots and tests.
@MainActor
@Observable
final class AppModel {
    /// Fixed by a start option (screenshots, tests), else nil: the system's light or dark. A screenshot scene's test
    /// switches it in the running app (`SchemeSwitch`).
    var scheme: ColorScheme?
    let localizer: Localizer
    /// The admin's accent hue (web setting `accentHue`, set in the web); nil = the default iOS orange.
    var accentHue: Double? {
        didSet { UserDefaults.standard.set(accentHue, forKey: "hp.accentHue") }
    }
    /// A start option fixes the accent (screenshots, tests): the settings from Home Assistant do not replace it.
    let fixedAccent: Bool
    /// The demo home answers with the scripted assistant (`-hp-assistant on`, screenshots and UI tests).
    let demoAssistant: Bool
    let demoService: DemoAssistant

    init(options: LaunchOptions) {
        fixedAccent = options.accentHue != nil
        demoAssistant = options.assistant != nil
        scheme = options.scheme
        // screenshot scenes (-hp-scene) use only the start options, so stored settings never change the pictures
        let stored = options.scene == nil ? UserDefaults.standard.object(forKey: "hp.accentHue") as? Double : nil
        accentHue = options.accentHue ?? stored
        // the device's languages, with the app's own choice from the iOS settings first (`Locale.preferredLanguages`
        // carries it); the language the user picked in the web is the web's
        localizer = Localizer(locale: options.localeGiven ? options.locale : Self.resolve("auto"))
        demoService = DemoAssistant(locale: localizer.locale)
    }

    static func resolve(_ pref: String) -> AppLocale {
        I18n.resolveLanguage(pref: pref, haLanguage: nil, deviceLanguages: Locale.preferredLanguages)
    }

    /// Takes the accent from the settings Home Assistant holds (the admin's or the user's snapshot). What is stored
    /// on the device is only the start value until then.
    func adopt(_ settings: SettingsState) {
        if !fixedAccent, accentHue != settings.accentHue { accentHue = settings.accentHue }
    }
}

/// A backup that was loaded, and when: how things were before.
struct LoadedSettings {
    let backup: HomeSession.LoadedBackup
    let before: Date
}
