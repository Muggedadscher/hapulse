import SwiftUI
import HAPulseKit
import HAPulseUI

/// A scrolling page on `bg`, the full width, at the same edge as the large title (16 on the phone, 20 on the iPad).
struct PageScroll<Content: View>: View {
    let content: Content
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// Told whether the page is scrolled further than `scrolledAfter` points (the overview's title).
    let onScrolled: ((Bool) -> Void)?
    let scrolledAfter: CGFloat

    init(scrolledAfter: CGFloat = 0, onScrolled: ((Bool) -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.content = content()
        self.onScrolled = onScrolled
        self.scrolledAfter = scrolledAfter
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) { content }
                .padding(.horizontal, sizeClass == .compact ? 16 : 20)
                .padding(.top, 8)
                .padding(.bottom, 32)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onScrollGeometryChange(for: Bool.self) { g in
            g.contentOffset.y + g.contentInsets.top > scrolledAfter
        } action: { _, scrolled in
            onScrolled?(scrolled)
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
    /// A row of a `PageList`: the row's own insets, so `HPListRow` keeps its 16 inside. The surface is the system's
    /// (light #FFFFFF like Glas `group`, dark #1C1C1E like Glas `card`): a `listRowBackground` of our own took the
    /// press state away (iOS 27.2). Separator in the system colour, starting at the row's first text.
    func pageListRow() -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 16))
    }
}

/// Overview (stage 5): the summary chips, then the sections in the user's order (`HomeSections`). Ported so far:
/// notices, scenes, devices (the favourites), rooms (a section per room with its devices, like Apple Home), waste; the
/// other sections (hero, energy, climate, blinds, security, NVR, activity) come with their stages. An empty section is
/// not shown.
/// A device tile's circle switches, the rest opens the detail; a long press shows the context menu.
struct OverviewPage: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// The page is scrolled: the bar names the page instead of greeting (web: the scroll edge's small title, K21).
    @State private var scrolled = false

    var body: some View {
        let l = model.localizer
        // every minute: the greeting follows the hour, hints depend on the time (waste "today", …)
        TimelineView(.everyMinute) { context in
            let now = max(context.date, Date.now)
            PageScroll(scrolledAfter: 24, onScrolled: { scrolled = $0 }) {
                if session.loaded {
                    SummaryChipsRow()
                        .accessibilityIdentifier("hp.scene.shell")
                    sections(l, now: now)
                } else {
                    LoadingCard()
                }
            }
            // the greeting is the page's title, in the bar's row beside the avatar, its line the subtitle
            .navigationTitle(scrolled ? l.t("nav.overview") : greeting(l, now: now))
            .navigationSubtitle(scrolled ? "" : l.t("home.greeting.subtitle"))
        }
        .toolbarTitleDisplayMode(.inlineLarge)
        .roomDestination()
    }

    /// "Guten Morgen, Alice 👋" (web `GreetingBlock`); the weather line follows with the weather stage.
    private func greeting(_ l: Localizer, now: Date) -> String {
        Greeting.title(l, hour: Calendar.current.component(.hour, from: now),
                       name: Greeting.displayName(userName: session.settings.userName, user: session.user,
                                                  entities: session.entities.entities))
    }

    private func sections(_ l: Localizer, now: Date) -> some View {
        let hints = HintsSection.hints(session, l, now: now)
        let rooms = RoomsOverview.rooms(session)
        let devices = ShellDevice.list(session)
        let favorites = FavoritesSection.devices(session)
        let scenes = ScenesCard.scenes(session)
        let bins = WasteCard.bins(session, l, now: now)
        let c = session.settings
        let sections = HomeSections.visible(order: c.strings("homeSectionOrder"), hidden: c.strings("hiddenSections"),
                                            mobileHidden: c.strings("mobileHiddenSections"),
                                            compact: sizeClass == .compact, hasRooms: !rooms.isEmpty || !devices.isEmpty,
                                            hasWaste: !bins.isEmpty, hasNvr: false, hasHints: !hints.isEmpty)
        return VStack(alignment: .leading, spacing: 20) {
            ForEach(sections, id: \.self) { id in
                switch id {
                case "hints": HintsCard(hints: hints)
                case "scenes": if !scenes.isEmpty { ScenesCard(scenes: scenes) }
                case "devices": if !favorites.isEmpty { FavoritesSection(devices: favorites) }
                case "rooms": RoomsOverview(rooms: rooms, devices: devices)
                case "waste": WasteCard(bins: bins)
                default: EmptyView()
                }
            }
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
            .contextMenu {
                if d.canSwitch {
                    Button {
                        session.toggle(d.id)
                    } label: {
                        Label { Text(l.t(d.isOn ? "glas.context.turnOff" : "glas.context.turnOn")) } icon: { HPIconImage.image("lucide.power") }
                    }
                }
                Button {
                    session.toggleFavorite(d.id)
                } label: {
                    Label { Text(l.t(session.settings.favorites.contains(d.id) ? "glas.context.favoriteRemove" : "glas.context.favoriteAdd")) }
                        icon: { HPIconImage.image("lucide.star") }
                }
                Button {
                    nav.showDetail(d.id, from: zoomID)
                } label: {
                    Label { Text(l.t("glas.context.details")) } icon: { HPIconImage.image("lucide.info") }
                }
            }
    }
}

/// A page of a later stage: only its title and icon, so the frame can be tried end to end.
struct PlaceholderPage: View {
    let page: NavPage

    var body: some View {
        PageScroll {
            HPCard {
                HPIcon(page.icon, size: 44, strokeWidth: 1.5)
                    .foregroundStyle(.glas(.label3))
                    .frame(maxWidth: .infinity, minHeight: 160)
            }
            .accessibilityIdentifier("hp.scene.page.\(page.rawValue)")
        }
    }
}
