import SwiftUI
import HAPulseKit
import SentinelKit
import HAPulseUI

/// A scrolling page on `bg`, the full width, at the same edge as the large title (16 on the phone, 20 on the iPad).
struct PageScroll<Content: View>: View {
    let content: Content
    /// a list page (settings) keeps Apple's reading width on the iPad, centred, instead of stretching its rows
    let readableWidth: CGFloat?
    /// the tint of daylight over the page's top (overview); it does not scroll and does not move
    let sky: DayPart?
    @Environment(\.horizontalSizeClass) private var sizeClass

    init(readableWidth: CGFloat? = nil, sky: DayPart? = nil, @ViewBuilder content: () -> Content) {
        self.content = content()
        self.readableWidth = readableWidth
        self.sky = sky
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) { content }
                .frame(maxWidth: readableWidth ?? .infinity, alignment: .leading)
                .padding(.horizontal, sizeClass == .compact ? 16 : 20)
                .padding(.top, 8)
                .padding(.bottom, 32)
                .frame(maxWidth: .infinity, alignment: readableWidth == nil ? .leading : .center)
        }
        // the page colour as the navigation container's background, so the bars above and below lie on the same
        // colour and iOS draws its soft scroll edge there (a background on the scroll view hid it)
        .modifier(PageGround(sky: sky))
    }
}

extension SearchFieldPlacement {
    /// A long page's search: on the phone always there under the title, on the iPad in the bar's row. With the
    /// accessibility text sizes iOS makes the field several rows high, and staying there it covered the list: it
    /// leaves with the scrolling then and comes back by pulling the page down, as on the settings page.
    static func page(_ sizeClass: UserInterfaceSizeClass?, _ typeSize: DynamicTypeSize) -> SearchFieldPlacement {
        guard sizeClass == .compact else { return .toolbar }
        return .navigationBarDrawer(displayMode: typeSize.isAccessibilitySize ? .automatic : .always)
    }
}

private struct PageGround: ViewModifier {
    let sky: DayPart?

    func body(content: Content) -> some View {
        if let sky {
            content.containerBackground(for: .navigation) { SkyGround(part: sky) }
        } else {
            content.containerBackground(.glas(.bg), for: .navigation)
        }
    }
}

/// The page colour with the daylight over the window's top 440 pt. Measured from the window, not from the view: on the iPad
/// in portrait the page's container starts below the tabs, and the strip above it is the tab's own background
/// (`PageStack`), so both draw their part of the same sky.
struct SkyGround: View {
    let part: DayPart
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let colors = part.sky(dark: scheme == .dark)
        GeometryReader { geo in
            ZStack(alignment: .top) {
                Rectangle().fill(.glas(.bg))
                LinearGradient(stops: [.init(color: Color(colors.top), location: 0), .init(color: Color(colors.middle), location: 0.4),
                                       .init(color: Color(GlasColor.bg.value(dark: scheme == .dark)), location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 440)
                    .offset(y: -geo.frame(in: .global).minY)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            .clipped()
        }
        .ignoresSafeArea()
    }
}

/// A page that is one list (Räume, Mehr): the list of iOS, inset grouped, in the Glas colours. iOS brings the press
/// state, the chevron of a link, the pointer effect on the iPad and the swipe actions; the page colour sits behind
/// the navigation container as on `PageScroll`. Rows set their surface with `pageListRow()`.
struct PageList<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        List { content }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .containerBackground(.glas(.bg), for: .navigation)
    }
}

extension View {
    /// Pulling the page down: is the connection alive (else connect anew), and the registries again. Not cut off when
    /// the page redraws meanwhile: iOS then cancels the task of the pull, the refresh itself goes on.
    func hpRefreshable() -> some View { modifier(Refreshable()) }
}

private struct Refreshable: ViewModifier {
    @Environment(HomeSession.self) private var session

    func body(content: Content) -> some View {
        content.refreshable { [session] in await Task { await session.refresh() }.value }
    }
}

extension View {
    /// A row of a `PageList`: the row's own insets, so `HPListRow` keeps its 16 inside. The surface is the system's
    /// (light #FFFFFF like Glas `group`, dark #1C1C1E like Glas `card`): a `listRowBackground` of our own took the
    /// press state away (iOS 27.2). Separator in the system colour, starting at the row's first text.
    func pageListRow() -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 16))
    }
}

/// The overview's head: the day, the greeting and the weather. Beside the avatar, where nothing else stands in the bar.
private struct OverviewHead: View {
    let now: Date
    let part: DayPart
    let editing: Bool
    /// beside the avatar instead of below the bar
    let raised: Bool
    /// The iPad in portrait: the greeting is the bar's title (`OverviewBar`), only the day stands here.
    let titled: Bool
    @Environment(AppModel.self) private var model
    @Environment(AppController.self) private var app
    @Environment(HomeSession.self) private var session
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The demo's user is "Demo-Benutzer" here as in the avatar and the settings. While the home is on its way whom the
    /// page greeted the last time, so the greeting does not change under the eyes.
    @MainActor static func name(_ session: HomeSession, demo: Bool, _ l: Localizer) -> String? {
        if demo { return l.t("settings.connection.demoUser") }
        return session.ready ? Greeting.name(user: session.user, persons: session.entities.domain("person")) : LastOverview.name
    }

    var body: some View {
        let l = model.localizer
        let day = Text(now, format: Date.FormatStyle(locale: Locale(identifier: l.locale.rawValue)).weekday(.wide).day().month(.wide))
            .hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label2))
        if titled { day } else { greeting(l, day) }
    }

    private func greeting(_ l: Localizer, _ day: some View) -> some View {
        let name = Self.name(session, demo: app.isDemo, l)
        let large = typeSize.isAccessibilitySize
        return VStack(alignment: .leading, spacing: 1) {
            day
            Group {
                if large {
                    HPWordText(part.greeting(l, name: name), style: .title1, lineLimit: 6, smallest: 0.5)
                } else {
                    // one line, never cut: a long name first makes it smaller, then it goes (beside "Fertig" there is little room)
                    ViewThatFits(in: .horizontal) {
                        Text(part.greeting(l, name: name)).hpText(.title1).lineLimit(1)
                        Text(part.greeting(l, name: name)).hpText(.title2).lineLimit(1)
                        Text(part.greeting(l, name: nil)).hpText(.title1).lineLimit(1).minimumScaleFactor(0.7)
                    }
                }
            }
            .foregroundStyle(.glas(.label))
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("hp.greeting")
        }
        // room for the avatar, while editing also for "Fertig"
        .padding(.trailing, raised ? (editing ? 150 : 56) : 0)
        .padding(.top, raised ? -50 : 0)
    }
}

/// The home's name in the bar, small and only once the greeting has scrolled away; until then the bar has no edge effect, as the
/// greeting stands in it. On the iPad in portrait the tabs take the bar's middle and the other pages have their title in a row
/// of its own below them, with the avatar (`pageTitle`): there the greeting is that title, else the avatar stood a row
/// higher here than on every other page. It keeps its own state: scrolling must not draw the page anew.
private struct OverviewBar: ViewModifier {
    let title: String
    let part: DayPart
    /// the iPad's tabs stand in the middle of the bar
    let taken: Bool
    @Environment(AppModel.self) private var model
    @Environment(AppController.self) private var app
    @Environment(HomeSession.self) private var session
    @State private var scrolled = false

    /// The bar cuts a title it has no room for: a long name goes instead.
    private var greeting: String {
        let l = model.localizer
        let full = part.greeting(l, name: OverviewHead.name(session, demo: app.isDemo, l))
        return full.count <= 32 ? full : part.greeting(l, name: nil)
    }

    @ViewBuilder func body(content: Content) -> some View {
        if taken {
            // exactly what the other pages have, nothing more in the bar: only then iOS gives the title its own row
            content.pageTitle(greeting)
        } else {
            content
                .scrollEdgeEffectHidden(!scrolled, for: .top)
                .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 24 } action: { scrolled = $1 }
                .navigationTitle(title)
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        Text(title).hpText(.headline).foregroundStyle(.glas(.label)).lineLimit(1)
                            .opacity(scrolled ? 1 : 0)
                            .animation(.easeOut(duration: 0.2), value: scrolled)
                            .accessibilityHidden(!scrolled)
                    }
                }
        }
    }
}

extension EnvironmentValues {
    /// The iPad in portrait: the pages stand as tabs in the middle of the bar.
    @Entry var tabsInBar = false
}

/// Overview (stage 5): the greeting with the day, the weather in a line, the summary chips, then the sections in the user's order (`HomeSections`), on the iPad as cards in
/// columns that end on one line (`OverviewGrid`, `LevelGrid`). An empty section is not shown; the rooms have their own page.
/// A device tile's circle switches, the rest opens the detail; a long press shows the context menu.
struct OverviewPage: View {
    /// opened from "Mehr": the way back stands in the bar
    var pushed = false
    @Environment(\.tabsInBar) private var tabsInBar
    /// for the bar, which stands outside the page's clock
    @State private var dayPart = DayPart(.now)
    @Environment(AppModel.self) private var model
    @Environment(AppController.self) private var app
    @Environment(DeviceMode.self) private var device
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(DoorbellModel.self) private var doorbell
    @Environment(SentinelOverviewStore.self) private var sentinel
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The energy card's statistics and its period (like the web, not kept: "Tag" when the app starts).
    @State private var energy = EnergyStore()
    @State private var energyPeriod: EnergyPeriod = .day
    /// How many columns of cards the page is wide, for the cards that look different beside others.
    @State private var columns = 1

    var body: some View {
        let l = model.localizer
        @Bindable var nav = nav
        // every minute: hints depend on the time (waste "today", …)
        TimelineView(.everyMinute) { context in
            let now = max(context.date, Date.now)
            let part = DayPart(now)
            PageScroll(sky: part) {
                VStack(alignment: .leading, spacing: 8) {
                    // the greeting stands from the first moment on, the rest comes in one piece
                    OverviewHead(now: now, part: part, editing: editing, raised: !pushed && !tabsInBar && !typeSize.isAccessibilitySize,
                                 titled: tabsInBar)
                    if ready {
                        WeatherLine(now: now).padding(.top, -10)
                        SummaryChipsRow()
                            .accessibilityIdentifier("hp.scene.shell")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: Int.self) { HomeGrid.columns($0.size.width) } action: { columns = $0 }
                if ready {
                    sections(l, now: now).environment(\.hpPlainHeads, true)
                } else {
                    OverviewPlaceholder(columns: app.isDemo ? columns : LastOverview.columns(of: columns))
                }
            }
            .hpArrives(ready)
            .onChange(of: part, initial: true) { dayPart = part }
        }
        .onChange(of: ready, initial: true) { _, ready in
            guard ready, !app.isDemo else { return }
            LastOverview.keep(name: OverviewHead.name(session, demo: false, model.localizer))
        }
        .onChange(of: energy.day) { _, day in
            guard let day, !app.isDemo else { return }
            LastOverview.keep(change: day.change)
        }
        // the home's name; nothing before the entities are in, so no other name flashes up first
        .modifier(OverviewBar(title: session.loaded ? HomeName.title(entities: session.entities.domain("zone"), appName: session.settings.appName) : "",
                              part: dayPart, taken: tabsInBar))
        .hpRefreshable()
        // opened by the waste card or a hint: on the page, so it stays when the card goes
        .sheet(item: $nav.openBin) { open in
            WasteBinSheet(bin: open.bin) { nav.openBin = nil }
                .hpZoomTarget(open.source)
        }
        .sheet(isPresented: $nav.allBins) { WasteAllSheet().hpZoomTarget(WasteCard.allSource) }
        // a keyboard shortcut can change the page under the open sheet
        .onChange(of: nav.selection) {
            nav.openBin = nil
            nav.allBins = false
        }
        .pageEditButton($nav.overviewEditing, available: ready, scope: "hp.home")
        .onChange(of: nav.overviewPath) { nav.overviewEditing = false }
        .onChange(of: nav.morePath) { nav.overviewEditing = false } // the overview can stand under "Mehr"
        .onChange(of: editing) { _, now in
            if now { nav.closeWindows() } // on the iPad a detail would stay beside the page, its switch in use
        }
        .followsSentinel(every: 15)
        // the statistics once an hour (not with the minute above), anew for another period or a new connection
        .task(id: EnergyRequest(period: energyPeriod, connected: connected)) {
            guard connected else { return }
            await energy.run(session, energyPeriod)
        }
    }

    private var editing: Bool { nav.overviewEditing }

    /// The scene "start" stays with the placeholder, for its picture.
    private var ready: Bool { session.ready && LaunchOptions.current.scene != "start" }

    /// What the cards "Aktivität" and "Energie" show (`Steady`).
    private struct ActivityShown: Equatable {
        let items: [RecentActivity.Item]
        let language: AppLocale
    }

    private struct EnergyShown: Equatable {
        let data: EnergyStore.Loaded
        let stale: Bool
        let period: EnergyPeriod
    }

    private var connected: Bool {
        if case .connected = session.status { true } else { false }
    }

    private struct EnergyRequest: Equatable {
        let period: EnergyPeriod
        let connected: Bool
    }

    private func sections(_ l: Localizer, now: Date) -> some View {
        let doors = doorbell.doorbells(session, locale: Locale(identifier: l.locale.rawValue))
        let cameras = NvrAccess.client(session)
        let bins = WasteCard.bins(session, l, now: now)
        let hints = HintsSection.hints(session, l, now: now, waste: bins, cameras: cameras == nil ? [] : sentinel.cameras,
                                       doorbellMissed: doorbell.missedForHints(doors),
                                       // nobody signs in on a Wand-Display
                                       twoFactorMissing: session.user?.twoFactor == .off && !device.wallDisplay)
        let rooms = OverviewRooms.list(session)
        let favorites = FavoritesSection.devices(session)
        let scenes = ScenesCard.scenes(session)
        let climate = ClimateOverviewCard.Content(session, rooms)
        let blinds = BlindsOverviewCard.rooms(session, rooms)
        let c = session.settings
        let security = SecurityCard.card(session, l, cameras: cameras == nil ? nil : sentinel.cameras)
        let phone = sizeClass == .compact
        let columns = typeSize.isAccessibilitySize ? 1 : self.columns
        // beside other cards the lists show as many rows as end on the line
        let level = columns > 1 && !editing
        let activity = ActivityCard.items(session, l, limit: level ? 8 : 5)
        let shownEnergy = energy.shown(energyPeriod, start: session.energyAtStart, change: app.isDemo ? EnergyStore.usualChange : LastOverview.change, now: now)
        // while editing every card, the hidden ones and those without content, too
        let sections = HomeSections.visible(order: c.strings("homeSectionOrder"), hidden: c.strings("hiddenSections"),
                                            mobileHidden: c.strings("mobileHiddenSections"),
                                            compact: phone, hasWaste: !bins.isEmpty, hasNvr: cameras != nil, hasHints: !hints.isEmpty, editing: editing)
            // only what has something to show: an empty card would still take a place in the grid
            .filter { id in
                switch id {
                case "hints", "waste", "nvr": true
                case "climate": editing || !climate.isEmpty
                case "blinds": editing || !blinds.isEmpty
                case "scenes": editing || !scenes.isEmpty
                case "devices": editing || !favorites.isEmpty
                case "security": editing || security != nil
                case "activity": editing || !activity.isEmpty
                case "energy": editing || shownEnergy != nil
                default: false
                }
            }
        let spans = sections.map { $0 == "nvr" ? NvrHomeCard.span(sentinel, columns: columns) : HomeGrid.span($0) }
        let flex = sections.map { id -> CardFlex in
            switch id {
            case "nvr": NvrHomeCard.flex(sentinel)
            case "energy": .stretch(Double(EnergyCard.give))
            case "security": .stretch(CardFlex.spread * Double(security?.rows.count ?? 0))
            case "waste": .rows(least: min(WasteCard.least, bins.count), most: bins.count, spread: CardFlex.spread)
            case "activity": .rows(least: min(ActivityCard.least, activity.count), most: activity.count, spread: CardFlex.spread)
            default: .fixed
            }
        }
        return OverviewGrid(singleColumn: columns == 1, spans: spans, flex: level ? flex : nil) {
            ForEach(sections, id: \.self) { id in
                PageEditCard(.home, id, shown: sections, editing: editing, scope: "hp.home", acts: Self.acting.contains(id)) {
                    Group { switch id {
                    case "hints":
                        if hints.isEmpty {
                            emptyCard("hints.title", "lucide.bell", "hints.empty", l)
                        } else {
                            Steady(hints, phone: phone, now: now) { HintsCard(hints: hints) { nav.openBin = $0 } }
                        }
                    case "climate":
                        if climate.isEmpty {
                            emptyCard("home.climate.title", "lucide.thermometer", "home.climate.emptyTitle", l)
                        } else {
                            Steady(climate, phone: phone) { ClimateOverviewCard(content: climate) }
                        }
                    case "blinds":
                        if blinds.isEmpty {
                            emptyCard("home.blinds.title", "lucide.blinds", "home.blinds.emptyTitle", l)
                        } else {
                            Steady(blinds, phone: phone) { BlindsOverviewCard(rooms: blinds) }
                        }
                    case "scenes":
                        if scenes.isEmpty {
                            emptyCard("home.scenes.title", "lucide.sparkles", "home.scenes.emptyTitle", l)
                        } else {
                            Steady(scenes, phone: phone) { ScenesCard(scenes: scenes) }
                        }
                    case "devices":
                        if favorites.isEmpty {
                            emptyCard("home.favorites.title", "lucide.star", "home.favorites.empty", l)
                        } else {
                            Steady(favorites, phone: phone) { FavoritesSection(devices: favorites) }
                        }
                    case "security":
                        if let security {
                            Steady(security, phone: phone) {
                                SecurityCard(card: security) { nav.open(.security, compact: phone, more: session.nav.more) }
                            }
                        } else {
                            emptyCard("home.security.title", "lucide.shield", "home.security.notConfigured", l)
                        }
                    case "activity":
                        if activity.isEmpty {
                            emptyCard("home.activity.title", "lucide.activity", "entityDetail.activityEmpty", l)
                        } else {
                            Steady(ActivityShown(items: activity, language: l.locale), phone: phone, now: now) {
                                ActivityCard(items: activity, now: now, link: l.t("home.activity.details")) {
                                    nav.open(.system, compact: phone, more: session.nav.more)
                                }
                            }
                        }
                    case "energy":
                        if let shownEnergy {
                            Steady(EnergyShown(data: shownEnergy.data, stale: shownEnergy.stale, period: energyPeriod), phone: phone) {
                                EnergyCard(data: shownEnergy.data, stale: shownEnergy.stale, period: $energyPeriod) {
                                    nav.open(.energy, compact: phone, more: session.nav.more)
                                }
                            }
                        } else {
                            emptyCard("home.energy.title", "lucide.zap", "glas.energy.noData", l)
                        }
                    case "waste": Steady(bins, phone: phone, now: now) { WasteCard(bins: bins) { nav.openBin = $0 } onAll: { nav.allBins = true } }
                    case "nvr":
                        if let cameras {
                            // it reads the cameras and events itself
                            Steady([cameras.origin, cameras.base, cameras.token, "\(columns)"], phone: phone, now: now) {
                                NvrHomeCard(client: cameras, now: now.timeIntervalSince1970 * 1000, columns: columns) {
                                    nav.open(.nvr, compact: phone, more: session.nav.more)
                                }
                            }
                        }
                    default: EmptyView()
                    } }
                    .onGeometryChange(for: Int?.self) { card in
                        // for the placeholder of the next start; a card of one column tells how many there are
                        guard level, HomeGrid.span(id) == 1, card.size.width > 0 else { return nil }
                        return HomeGrid.columns(card: card.size.width, most: columns)
                    } action: { shown in
                        if let shown, !app.isDemo { LastOverview.keep(columns: shown, of: columns) }
                    }
                }
            }
            .cardsReorderable()
        }
        .environment(\.hpLevel, level)
        .pageReorder(.home, shown: sections, editing: editing, session: session)
        // a card or a notice that comes or goes: what stands below moves along
        .hpRowsMove([sections, hints.map(\.id)])
    }

    /// The cards whose tiles switch or run something on a tap.
    private static let acting: Set<String> = ["climate", "blinds", "scenes", "devices"]

    /// A card with nothing to show now, only there while editing (as on the web).
    private func emptyCard(_ title: String, _ icon: String, _ text: String, _ l: Localizer) -> some View {
        HPSection(HPCardHead(l.t(title), icon: icon)) {
            Text(l.t(text)).hpText(.subhead).foregroundStyle(.glas(.label2))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Shown until the first entity list has arrived.
struct LoadingCard: View {
    var body: some View {
        HPCard {
            ProgressView().frame(maxWidth: .infinity, minHeight: 160)
        }
    }
}

/// A device tile with its context menu (web `useGlasContextMenu`: switch, favourite).
struct DeviceTileCell: View {
    let device: ShellDevice
    /// The name as the tile's section needs it: short under the room's heading, with the room in the favourites.
    let name: String
    /// The section, so the detail grows out of the right one of two tiles of a device.
    let place: String
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav

    var body: some View {
        let l = model.localizer
        let d = device
        let zoomID = "\(place).\(d.id)"
        let state = d.stateText(l, session)
        HPDeviceTile(icon: d.icon, name: name, state: state, isOn: d.isOn, tone: d.tone,
                     toggleLabel: l.t("home.favorites.toggleAria", ["name": .text(d.name)]),
                     openLabel: l.t("glas.devices.detailAria", ["name": .text(d.name), "room": .text(d.room ?? ""), "state": .text(state)]),
                     onToggle: d.canSwitch ? { session.toggle(d.id) } : nil, onOpen: { nav.showDetail(d.id, from: zoomID) })
            .hpZoomSource(zoomID)
            .entityMenu(d.id, source: zoomID, hides: true)
    }
}

/// A page of a later stage: only its title and icon, so the frame can be tried end to end.
struct PlaceholderPage: View {
    let page: NavPage
    @ScaledMetric(relativeTo: .largeTitle) private var symbolSize: CGFloat = 40

    var body: some View {
        PageScroll {
            HPCard {
                Image(systemName: page.symbol).font(.system(size: min(symbolSize, 64), weight: .light))
                    .foregroundStyle(.glas(.label3))
                    .frame(maxWidth: .infinity, minHeight: 160)
            }
            .accessibilityIdentifier("hp.scene.page.\(page.rawValue)")
        }
    }
}
