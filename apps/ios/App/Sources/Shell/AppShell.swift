import SwiftUI
import HAPulseKit
import HAPulseUI

/// The frame of the app (stage 2) as Apple intends it: a `TabView` in the style `sidebarAdaptable` (tab bar on the
/// phone, sidebar on the iPad), one `NavigationStack` per page, the entity detail as an inspector (a sheet on the
/// phone). The system draws the Liquid Glass of tab bar and sidebar; the tab bar shrinks while scrolling down.
struct AppShell: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// Compact (phone, narrow iPad window): the tab bar pages and, with more than five pages, "More", like the web. Regular: all pages in the
    /// sidebar, in the web's groups when the window is wider than tall, without them in portrait (the bar at the top
    /// then shows the pages, not the groups). (Hiding tabs with `defaultVisibility` does not hold in compact width: the system then builds its own
    /// English "More" list.)
    /// A large iPhone across is regular too; only the camera's page turns there, and it must not be built anew.
    private var compact: Bool { sizeClass == .compact || UIDevice.current.userInterfaceIdiom == .phone }
    /// The window is taller than wide (iPad in portrait): regular width shows the pages without groups.
    @State private var portrait = false
    /// what the window is; `portrait` follows once no camera's page is in front
    @State private var tall: Bool?
    @Namespace private var windows

    var body: some View {
        @Bindable var nav = nav
        let l = model.localizer
        let layout = session.nav
        TabView(selection: $nav.selection) {
            if compact {
                ForEach(layout.tabs) { page in pageTab(page, l) }
            } else if portrait {
                // iPad in portrait: the pages themselves in the bar at the top, one tap away (Jannick 08.12.2026;
                // with sections the bar showed only the three groups)
                ForEach(layout.visible) { page in pageTab(page, l) }
            } else {
                // the sidebar in the web's groups "Zuhause", "Bereiche", "System" (GlasNavGroups)
                ForEach(Navigation.groups(layout.visible.map(\.rawValue), hidden: [])) { group in
                    TabSection(l.t(group.kind.titleKey)) {
                        ForEach(group.ids.compactMap(NavPage.init(rawValue:))) { page in
                            pageTab(page, l)
                        }
                    }
                }
            }
            if compact, !layout.more.isEmpty {
                Tab(value: moreTabID) {
                    MoreStack()
                } label: {
                    Label(l.t("nav.more"), systemImage: "ellipsis")
                }
                .accessibilityIdentifier("hp.tab.more")
            }
        }
        // iPad: turned, the tabs are built anew. SwiftUI kept the first one ("Übersicht") across the two shapes above, and with it
        // the bar and the margins of the old one: its title lay under the tabs in portrait, its content under the sidebar in
        // landscape. The other tabs were built anew already. The phone keeps its tabs (always the same value).
        .id(!compact && portrait)
        // another page closes the detail, as navigating does in the web
        .onChange(of: nav.selection) { nav.closeWindows() }
        .onChange(of: compact, initial: true) { nav.compact = compact }
        .onChange(of: compact) { _, isCompact in
            // keep the page when the width class changes (iPad split view)
            if isCompact, let page = NavPage(rawValue: nav.selection) {
                nav.open(page, compact: true, more: layout.more)
                // and what is on top of it
                if nav.selection == moreTabID {
                    nav.morePath += nav.path(of: page)
                    nav.setPath([], of: page)
                }
            } else if !isCompact, nav.selection == moreTabID {
                // a room on top of the page comes along
                if case .page(let page)? = nav.morePath.first {
                    nav.selection = page.rawValue
                    nav.setPath(Array(nav.morePath.dropFirst()), of: page)
                } else {
                    nav.selection = NavPage.overview.rawValue
                }
                nav.morePath = []
            }
            if !isCompact { nav.settingsBeside() }
        }
        // the page was hidden or moved (settings changed elsewhere): stay on something that exists
        .onChange(of: layout.visible) { _, visible in
            if let page = NavPage(rawValue: nav.selection) {
                if !visible.contains(page) { nav.selection = (visible.first ?? .overview).rawValue }
                else if compact, layout.more.contains(page) {
                    // a tab until now: under "Mehr" with what is on top of it
                    let steps = nav.path(of: page)
                    nav.selection = moreTabID
                    nav.morePath = [.page(page)] + steps
                    nav.setPath([], of: page)
                }
            } else if nav.selection == moreTabID {
                if case .page(let page)? = nav.morePath.first, !layout.more.contains(page) {
                    let steps = Array(nav.morePath.dropFirst())
                    nav.morePath = []
                    if visible.contains(page) {
                        // it got a place in the bar: stay on it
                        nav.setPath(steps, of: page)
                        nav.selection = page.rawValue
                    }
                }
                if layout.more.isEmpty, nav.selection == moreTabID { nav.selection = (visible.first ?? .overview).rawValue }
            }
        }
        // Portrait or landscape from the UIWindow, not from SwiftUI's size: the on-screen keyboard shrinks the whole
        // SwiftUI content (an iPad Pro 13" in portrait keeps 1032 × 1031 of 1376 pt, even behind `ignoresSafeArea`),
        // that read as landscape, the bar was built anew in groups and the page with the focused text field left the
        // window (no typing in any field). The window's bounds change when the iPad turns or its window is resized.
        .background {
            WindowPortraitReader { isPortrait in
                let first = tall == nil
                tall = isPortrait
                turned(first: first)
            }
        }
        .onChange(of: nav.cameraInFront) { turned() }
        .environment(\.tabsInBar, !compact && portrait)
        .tabViewStyle(.sidebarAdaptable)
        // the header gets the session by hand: built anew when the window turns, it did not inherit it (crash)
        .tabViewSidebarHeader { AppMark().environment(session) }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tint(AccentStyle(.tabInk))
        // the chips and hints (overview) and the avatar menu open their windows once per window, not once per page
        .sheet(item: $nav.chipWindow, onDismiss: nav.chipWindowClosed) { chip in
            ChipWindowSheet(chip: chip) { nav.chipWindow = nil }.hpFeedback().hpWindowTarget(nav.windowSource)
        }
        .sheet(item: $nav.overviewWindow, onDismiss: nav.chipWindowClosed) { window in
            Group {
                switch window {
                case .weather: WeatherWindow { nav.overviewWindow = nil }
                case .climate: ClimateWindow { nav.overviewWindow = nil }
                case .blinds: BlindsWindow { nav.overviewWindow = nil }
                }
            }
            .hpFeedback()
            .hpWindowTarget(nav.windowSource)
        }
        // a page of its own, one step at a time (Jannick, 31.12.2026)
        .fullScreenCover(item: $nav.twoFactor) { TwoFactorGuide(start: $0) }
        // iPhone only: on the iPad the avatar presents them as a popover (Apple-like, like a menu at its button)
        .sheet(isPresented: Binding(get: { compact && nav.notificationsOpen }, set: { nav.notificationsOpen = $0 })) {
            NotificationsSheet().hpWindowTarget(nav.notificationsSource)
        }
        // for every sheet above and on the pages
        .environment(\.hpWideWindow, sizeClass == .regular)
        .environment(\.hpWindowZoom, windows)
    }

    /// Turning the iPad builds the bar anew and with it the pages: a camera would start again somewhere else, so it waits
    /// until that page (which hides the bar) is closed.
    private func turned(first: Bool = false) {
        guard let tall, tall != portrait, first || !nav.cameraInFront else { return }
        // the new bar has new avatars: an open notifications popover would stay at the old avatar's place (half off the
        // screen, iOS 27.2), so it closes; a tap on the avatar opens it again
        if !compact { nav.notificationsOpen = false }
        portrait = tall
    }

    private func pageTab(_ page: NavPage, _ l: Localizer) -> some TabContent<String> {
        Tab(value: page.rawValue) {
            PageStack(page: page)
        } label: {
            Label(l.t(page.labelKey), systemImage: page.symbol)
        }
        .accessibilityIdentifier("hp.tab.\(page.rawValue)")
    }
}

/// One page with its own navigation stack.
struct PageStack: View {
    let page: NavPage
    @Environment(WindowNav.self) private var nav
    @Environment(\.tabsInBar) private var tabsInBar
    @Namespace private var zoom

    var body: some View {
        @Bindable var nav = nav
        Group {
            switch page {
            case .overview: NavigationStack(path: $nav.overviewPath) { PageContent(page: page).pageSteps() }
            case .rooms: NavigationStack(path: $nav.roomsPath) { PageContent(page: page).pageSteps() }
            default:
                NavigationStack(path: Binding(get: { nav.pagePaths[page] ?? [] }, set: { nav.pagePaths[page] = $0 })) {
                    PageContent(page: page).pageSteps()
                }
            }
        }
        .detailInspector(active: nav.selection == page.rawValue)
        .environment(\.hpZoom, zoom)
        // the overview's sky goes on above the container, behind the tabs
        .background {
            if page == .overview, tabsInBar, nav.overviewPath.isEmpty {
                TimelineView(.everyMinute) { SkyGround(part: DayPart(max($0.date, Date.now))) }
            }
        }
        // the page colour up to the top edge: the inspector's container starts below the iPad's bar at the top, and
        // the tab's own background (white) showed there as a band
        .background(.glas(.bg), ignoresSafeAreaEdges: .all)
    }
}

extension View {
    /// The entity detail as an inspector beside the page's navigation stack (a sheet on the phone). Only the visible
    /// tab presents it: tabs stay loaded, and two presentations of one detail would clash. Checked on the iPad: on the
    /// `TabView` the sidebar was pushed off screen in landscape; inside the stack the large title disappeared.
    func detailInspector(active: Bool) -> some View {
        modifier(DetailInspector(active: active))
    }
}

/// iPad: with the tab bar at the top the inspector's container already starts below it (portrait). As soon as its
/// navigation stack shows a pushed page, or a root page beside the open detail, iOS (27.2) gives the container's content
/// the tab bar's row a second time as safe area, and the navigation bar moved 44 pt down under an empty band. This takes
/// away what the content has more at the top than the container itself. In landscape with the sidebar closed the
/// container starts at the status bar, behind the tab bar: there that row is needed and stays (without it the title
/// lay behind the tabs). From a page's second visit on the container starts at the status bar in portrait too; iOS then
/// gives the row itself but not the small space it leaves above the navigation bar on a first visit, so that space is
/// measured once and added there (every page stood 10 pt higher from its second visit on, the overview always).
private struct InspectorTopInset: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Corrector { Corrector() }
    func updateUIViewController(_ corrector: Corrector, context: Context) {}

    final class Corrector: UIViewController {
        /// The space iOS leaves above the navigation bar while nothing insets the page, as measured there.
        private static var gap: CGFloat = 0

        override func viewDidLoad() {
            super.viewDidLoad()
            view.isUserInteractionEnabled = false
        }

        override func viewSafeAreaInsetsDidChange() {
            super.viewSafeAreaInsetsDidChange()
            correct()
        }

        override func viewIsAppearing(_ animated: Bool) {
            super.viewIsAppearing(animated)
            correct()
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            correct()
        }

        private func correct() {
            guard let host = parent, let container = host.parent as? UISplitViewController,
                  let top = container.view, let window = top.window else { return }
            let y = top.convert(top.bounds, to: nil).minY
            let row = window.safeAreaInsets.top + 20 // a page starting below this has the tab bar's row above it
            if y > row {
                // more than once: an inset never falls below 0, so a correction that became too large shows only in steps
                for _ in 0..<3 {
                    let surplus = host.view.safeAreaInsets.top - host.additionalSafeAreaInsets.top - top.safeAreaInsets.top
                    guard abs(host.additionalSafeAreaInsets.top + surplus) > 0.5 else { break }
                    host.additionalSafeAreaInsets.top = -surplus
                }
            } else {
                // from the second visit on the container starts at the status bar and iOS insets the page by the tab bar's row
                // itself, but without its space above the navigation bar: every page stood 10 pt higher than on the first visit
                let own = host.view.safeAreaInsets.top - host.additionalSafeAreaInsets.top
                let extra = y + own > row ? Self.gap : 0
                if host.additionalSafeAreaInsets.top != extra { host.additionalSafeAreaInsets.top = extra }
            }
            if host.view.safeAreaInsets.top == 0, let bar = Self.bar(in: host.view) {
                let space = bar.convert(bar.bounds, to: nil).minY - y
                if space > 0, space < 20 { Self.gap = space }
            }
        }

        private static func bar(in view: UIView) -> UINavigationBar? {
            if let bar = view as? UINavigationBar { return bar }
            for sub in view.subviews { if let bar = bar(in: sub) { return bar } }
            return nil
        }
    }
}

struct DetailInspector: ViewModifier {
    let active: Bool
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(\.horizontalSizeClass) private var sizeClass

    func body(content: Content) -> some View {
        // only the visible tab looks the device up; an id without a device (entity gone) presents nothing
        let device = active ? session.device(nav.detailID) : nil
        let window = active ? nav.deviceWindow : nil
        let battery = active ? nav.batteryWindow.flatMap { session.entities[$0] == nil ? nil : $0 } : nil
        let automation = active ? nav.automations.item(nav.automationWindow) : nil
        let compact = sizeClass == .compact
        content
            .background { InspectorTopInset().accessibilityHidden(true) }
            .inspector(isPresented: Binding(get: { (device != nil || window != nil || battery != nil || automation != nil) && !compact },
                                             set: { if !$0 { nav.closeWindows() } })) {
                if let device {
                    DeviceDetail(device: device)
                        // another device starts anew: a value just sent belongs to the one it was sent to
                        .id(device.id)
                        .inspectorColumnWidth(min: 320, ideal: 380, max: 440)
                } else if let window {
                    DeviceWindow(device: window)
                        .id(window.id)
                        .inspectorColumnWidth(min: 320, ideal: 380, max: 440)
                } else if let battery {
                    BatteryTrendWindow(id: battery)
                        .id(battery)
                        .inspectorColumnWidth(min: 320, ideal: 380, max: 440)
                } else if let automation {
                    AutomationWindow(item: automation)
                        .id(automation.id)
                        .inspectorColumnWidth(min: 320, ideal: 380, max: 440)
                }
            }
            // on the phone a sheet of its own, not the inspector's: only this one grows out of its tile (the
            // inspector ignored the zoom, iOS 27.2). It lies over the window and shows the notices itself
            // (`item`: the sheet keeps its content and its tile while it closes)
            .sheet(item: Binding(get: { compact && window == nil && battery == nil ? device.map { OpenDetail(device: $0, source: nav.detailSource) } : nil },
                                 set: { if $0 == nil { nav.detailID = nil } })) { open in
                DeviceDetail(device: open.device)
                    .hpFeedback()
                    .presentationDetents([.medium, .large])
                    .hpSheetSurface()
                    .hpZoomTarget(open.source)
            }
            // a device's window on the phone; it presents the detail of its entities itself, on top
            .sheet(item: Binding(get: { compact && battery == nil ? window.map { OpenWindow(device: $0, source: nav.deviceWindowSource) } : nil },
                                 set: { if $0 == nil { nav.closeWindows() } })) { open in
                DeviceWindow(device: open.device, presentsDetail: true)
                    .hpFeedback()
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                    .hpSheetSurface()
                    .hpZoomTarget(open.source)
            }
            // a battery's half year on the phone; it presents its device's window itself, on top
            .sheet(item: Binding(get: { compact ? battery.map { OpenBatteryTrend(id: $0, source: nav.batteryWindowSource) } : nil },
                                 set: { if $0 == nil { nav.closeWindows() } })) { open in
                BatteryTrendWindow(id: open.id, presentsDevice: true)
                    .hpFeedback()
                    // a little more than the half: with it the way to the device is in sight
                    .presentationDetents([.fraction(0.64), .large])
                    .presentationDragIndicator(.visible)
                    .hpSheetSurface()
                    .hpZoomTarget(open.source)
            }
            // an automation's window on the phone
            .sheet(item: Binding(get: { compact ? automation.map { OpenAutomation(item: $0, source: nav.automationWindowSource) } : nil },
                                 set: { if $0 == nil { nav.automationWindow = nil } })) { open in
                AutomationWindow(item: open.item)
                    .hpFeedback()
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
                    .hpSheetSurface()
                    .hpZoomTarget(open.source)
            }
        // the entity went away: forget it, so it does not open again by itself when it comes back
        .onChange(of: active && nav.detailID != nil && device == nil) { _, gone in
            if gone { nav.detailID = nil }
        }
        .onChange(of: active && nav.batteryWindow != nil && battery == nil) { _, gone in
            if gone { nav.batteryWindow = nil }
        }
    }

    /// The same for a device's window.
    private struct OpenWindow: Identifiable {
        let device: DeviceModel
        let source: String?
        var id: String { device.id }
    }

    private struct OpenBatteryTrend: Identifiable {
        let id: String
        let source: String?
    }

    /// The same for an automation's window.
    private struct OpenAutomation: Identifiable {
        let item: AutomationItem
        let source: String?
        var id: String { item.id }
    }

    /// The device of the open sheet and the tile it grew out of.
    private struct OpenDetail: Identifiable {
        let device: ShellDevice
        let source: String?
        var id: String { device.id }
    }
}

/// The content of a page; pages of later stages are placeholders until then.
struct PageContent: View {
    let page: NavPage
    /// Opened from the "More" list, with a back button.
    var pushed = false
    @Environment(AppModel.self) private var model

    var body: some View {
        let l = model.localizer
        Group {
            switch page {
            // the overview sets its own title (the home's name)
            case .overview: OverviewPage(pushed: pushed)
            case .rooms: RoomsPage().pageTitle(l.t(page.labelKey), pushed: pushed)
            case .settings: SettingsPage().pageTitle(l.t(page.labelKey), pushed: pushed)
            case .energy: EnergyPageView().pageTitle(l.t(page.labelKey), pushed: pushed)
            case .automations: AutomationsPage().pageTitle(l.t(page.labelKey), pushed: pushed)
            case .devices: DevicesPage().pageTitle(l.t(page.labelKey), pushed: pushed)
            case .security: SecurityPageView().pageTitle(l.t(page.labelKey), pushed: pushed)
            case .scenes: ScenesPageView().pageTitle(l.t(page.labelKey), pushed: pushed)
            case .system: SystemPageView().pageTitle(l.t(page.labelKey), pushed: pushed)
            case .assistant: AssistantPage().pageTitle(l.t(page.labelKey), pushed: pushed)
            case .music: MusicPageView().pageTitle(l.t(page.labelKey), pushed: pushed)
            case .nvr: NvrOverviewPage().pageTitle(l.t(page.labelKey), pushed: pushed)
            case .pool: PoolPageView().pageTitle(l.t(page.labelKey), pushed: pushed)
            default: PlaceholderPage(page: page).pageTitle(l.t(page.labelKey), pushed: pushed)
            }
        }
        .hpPageToolbar()
    }
}

extension View {
    /// What a stack pushes (`PageStep`), at its root. A room grows out of what opened it.
    func pageSteps() -> some View {
        navigationDestination(for: PageStep.self) { step in
            switch step {
            case .page(let page): PageContent(page: page, pushed: true)
            case .room(let id): RoomPage(roomId: id).hpZoomTarget(zoomRoom(id))
            case .camera(let moment): NvrCameraPage(moment: moment).hpZoomTarget(moment.zoomID)
            case .door: DoorPage()
            case .settings(let page): PushedSettingsPage(page: page)
            case .connections: ConnectionsPage()
            }
        }
    }
}

/// The "More" tab's stack. A page that is no tab in compact width (selected from a link or a start option) opens
/// pushed onto it.
struct MoreStack: View {
    @Environment(WindowNav.self) private var nav
    @Namespace private var zoom

    var body: some View {
        @Bindable var nav = nav
        NavigationStack(path: $nav.morePath) { MorePage().pageSteps() }
            .detailInspector(active: nav.selection == moreTabID)
            .environment(\.hpZoom, zoom)
    }
}

/// The phone's "More" page: the pages that do not fit the tab bar, as an inset grouped list in the
/// groups of the iPad sidebar (web: more sheet, one list).
struct MorePage: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer
        // the list of iOS (press state, chevron), not a rebuilt one
        PageList {
            let groups = Navigation.groups(session.nav.more.map(\.rawValue), hidden: [])
            ForEach(groups) { group in
                Section {
                    ForEach(group.ids.compactMap(NavPage.init(rawValue:))) { page in
                        NavigationLink(value: PageStep.page(page)) {
                            HPListRow(l.t(page.labelKey), symbol: page.symbol, minHeight: 52)
                        }
                        .pageListRow()
                    }
                } header: {
                    Text(l.t(group.kind.titleKey))
                } footer: {
                    if group == groups.last { MoreFoot() }
                }
            }
        }
        .accessibilityIdentifier("hp.scene.more")
        .pageTitle(l.t("nav.more"))
        .hpPageToolbar()
    }
}

/// Reports whether the window is taller than wide, read from the `UIWindow`'s bounds (the keyboard leaves them alone).
/// It sits behind the tab view, so it is laid out again whenever the window turns or is resized.
struct WindowPortraitReader: UIViewRepresentable {
    let changed: @MainActor (Bool) -> Void
    func makeUIView(context: Context) -> Probe { Probe(changed: changed) }
    func updateUIView(_ uiView: Probe, context: Context) { uiView.changed = changed }

    final class Probe: UIView {
        var changed: @MainActor (Bool) -> Void
        private var last: Bool?
        init(changed: @escaping @MainActor (Bool) -> Void) {
            self.changed = changed
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }
        required init?(coder: NSCoder) { nil }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            report()
        }
        override func layoutSubviews() {
            super.layoutSubviews()
            report()
        }
        private func report() {
            guard let size = window?.bounds.size, size.width > 0, size.height > 0 else { return }
            let isPortrait = size.height > size.width
            guard isPortrait != last else { return }
            last = isPortrait
            // not inside UIKit's layout pass, which SwiftUI may be running
            let changed = changed
            Task { @MainActor in changed(isPortrait) }
        }
    }
}

extension View {
    /// A page's large title, in the bar's row beside the avatar (App Store, Fitness), so no row is left for the avatar
    /// alone and it keeps one place on every page. A pushed page has the back button in that row and its title
    /// small in the middle, as the pages below a list in iOS do.
    func pageTitle(_ title: String, pushed: Bool = false) -> some View { modifier(PageTitle(title: title, pushed: pushed)) }
}

private struct PageTitle: ViewModifier {
    let title: String
    let pushed: Bool

    func body(content: Content) -> some View {
        content.navigationTitle(title)
            .toolbarTitleDisplayMode(pushed ? .inline : .inlineLarge)
    }
}
