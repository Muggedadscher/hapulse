import SwiftUI
import HAPulseKit
import SentinelKit
import HAPulseUI

/// A scrolling page on `bg`, the full width, at the same edge as the large title (16 on the phone, 20 on the iPad).
struct PageScroll<Content: View>: View {
    let content: Content
    /// a list page (settings) keeps Apple's reading width on the iPad, centred, instead of stretching its rows
    let readableWidth: CGFloat?
    @Environment(\.horizontalSizeClass) private var sizeClass

    init(readableWidth: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.content = content()
        self.readableWidth = readableWidth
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
        .containerBackground(.glas(.bg), for: .navigation)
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

/// Overview (stage 5): the weather in a line, the summary chips, then the sections in the user's order (`HomeSections`), on the iPad as cards in
/// columns (`OverviewGrid`). The rooms (a section per room with its devices, like Apple Home) are always a row of their
/// own. An empty section is not shown.
/// A device tile's circle switches, the rest opens the detail; a long press shows the context menu.
struct OverviewPage: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(DoorbellModel.self) private var doorbell
    @Environment(SentinelOverviewStore.self) private var sentinel
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The bin window, opened by the waste card or a hint: the page keeps it, so it stays when the card goes.
    @State private var openBin: OpenBin?
    /// The energy card's statistics and its period (like the web, not kept: "Tag" when the app starts).
    @State private var energy = EnergyStore()
    @State private var energyPeriod: EnergyPeriod = .day

    var body: some View {
        let l = model.localizer
        @Bindable var nav = nav
        // every minute: hints depend on the time (waste "today", …)
        TimelineView(.everyMinute) { context in
            let now = max(context.date, Date.now)
            PageScroll {
                if session.loaded {
                    VStack(alignment: .leading, spacing: 8) {
                        // right under the home's name
                        WeatherLine(now: now).padding(.top, -10)
                        SummaryChipsRow()
                            .accessibilityIdentifier("hp.scene.shell")
                    }
                    sections(l, now: now)
                } else {
                    LoadingCard()
                }
            }
        }
        // the home's name as in Apple's Home app, no greeting; nothing before the entities are in, so no other name
        // flashes up first
        .navigationTitle(session.loaded ? HomeName.title(entities: session.entities.domain("zone"), appName: session.settings.appName) : "")
        .toolbarTitleDisplayMode(.inlineLarge)
        .hpRefreshable()
        .sheet(item: $openBin) { open in
            WasteBinSheet(bin: open.bin) { openBin = nil }
                .hpZoomTarget(open.source)
        }
        // a keyboard shortcut can change the page under the open sheet
        .onChange(of: nav.selection) {
            openBin = nil
        }
        // on the phone "Bearbeiten" is in the avatar's menu, as on the web: in the bar it leaves no room for the home's name
        .pageEditButton($nav.overviewEditing, available: session.loaded && (sizeClass != .compact || editing), scope: "hp.home")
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
        let hints = HintsSection.hints(session, l, now: now, cameras: cameras == nil ? [] : sentinel.cameras,
                                       doorbellMissed: doorbell.missedForHints(doors))
        let rooms = RoomsOverview.rooms(session)
        let devices = ShellDevice.list(session)
        let favorites = FavoritesSection.devices(session)
        let scenes = ScenesCard.scenes(session)
        let climate = ClimateOverviewCard.Content(session, rooms)
        let blinds = BlindsOverviewCard.rooms(session, rooms)
        let bins = WasteCard.bins(session, l, now: now)
        let c = session.settings
        let security = SecurityCard.card(session, l, cameras: cameras == nil ? nil : sentinel.cameras)
        let activity = ActivityCard.items(session, l, limit: PageLayout.home.isTall("activity", in: c.customization, compact: sizeClass == .compact) ? 10 : 5)
        let phone = sizeClass == .compact
        let shownEnergy = energy.shown(energyPeriod, now: now)
        // while editing every card, the hidden ones and those without content, too
        let sections = HomeSections.visible(order: c.strings("homeSectionOrder"), hidden: c.strings("hiddenSections"),
                                            mobileHidden: c.strings("mobileHiddenSections"),
                                            compact: sizeClass == .compact, hasRooms: !rooms.isEmpty || !devices.isEmpty,
                                            hasWaste: !bins.isEmpty, hasNvr: cameras != nil, hasHints: !hints.isEmpty, editing: editing)
            // only what has something to show: an empty card would still take a place in the grid
            .filter { id in
                switch id {
                case "hints", "waste", "rooms", "nvr": true
                case "hero": editing || !rooms.isEmpty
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
        return VStack(alignment: .leading, spacing: 20) {
            // by place, not by content: a hint that comes or goes must not build its block's cards anew. While editing
            // one block, so a card can go past the rooms
            ForEach(Array((editing ? [sections] : HomeGrid.blocks(sections)).enumerated()), id: \.offset) { _, block in
                if block == ["rooms"], !editing {
                    Steady(RoomsOverview.Shown(rooms: rooms, devices: devices), phone: phone) { RoomsOverview(rooms: rooms, devices: devices) }
                } else {
                    let spans = block.map { HomeGrid.span($0, stored: c.customization["homeSectionSpans"]) }
                    OverviewGrid(singleColumn: typeSize.isAccessibilitySize, spans: spans) {
                        ForEach(block, id: \.self) { id in
                            PageEditCard(.home, id, shown: block, editing: editing, scope: "hp.home", acts: Self.acting.contains(id)) {
                                switch id {
                                case "hints":
                                    if hints.isEmpty {
                                        emptyCard("hints.title", "lucide.bell", "hints.empty", l)
                                    } else {
                                        Steady(hints, phone: phone, now: now) { HintsCard(hints: hints) { openBin = $0 } }
                                    }
                                case "hero":
                                    if rooms.isEmpty {
                                        emptyCard("glas.hero.main", "lucide.house", "home.hero.emptyText", l)
                                    } else {
                                        Steady(rooms, phone: phone) { MainRoomCard(rooms: rooms) }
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
                                case "waste": Steady(bins, phone: phone, now: now) { WasteCard(bins: bins) { openBin = $0 } }
                                case "nvr":
                                    if let cameras {
                                        // it reads the cameras and events itself
                                        Steady([cameras.origin, cameras.base, cameras.token], phone: phone, now: now) {
                                            NvrHomeCard(client: cameras, now: now.timeIntervalSince1970 * 1000) {
                                                nav.open(.nvr, compact: phone, more: session.nav.more)
                                            }
                                        }
                                    }
                                case "rooms": // only while editing
                                    if rooms.isEmpty, devices.isEmpty {
                                        emptyCard("glas.edit.card.rooms", "lucide.layout-grid", "home.hero.emptyText", l)
                                    } else {
                                        Steady(RoomsOverview.Shown(rooms: rooms, devices: devices), phone: phone) { RoomsOverview(rooms: rooms, devices: devices) }
                                    }
                                default: EmptyView()
                                }
                            }
                        }
                        .reorderable()
                    }
                    .pageReorder(.home, shown: block, spans: spans, editing: editing, session: session)
                }
            }
        }
    }

    /// The cards whose tiles switch or run something on a tap.
    private static let acting: Set<String> = ["hero", "climate", "blinds", "scenes", "devices", "rooms"]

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
