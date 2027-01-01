import SwiftUI
import HAPulseKit
import HAPulseUI

/// The page "Musik" (web `pages/Music.tsx`): what plays, the rooms, the other speakers, what comes next, the library.
/// One column on the phone, two side by side on the iPad. Hidden cards stay away; an admin hides and shows them with
/// "Bearbeiten" (`Shell/PageEditing.swift`; their places are fixed as in the web). A search takes the page for itself.
struct MusicPageView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppController.self) private var home
    @Environment(HomeSession.self) private var session
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var model = MusicModel()
    @State private var width: CGFloat = 0
    /// of the window: the keyboard shrinks the page, that is no turn
    @State private var portrait = false
    @State private var window: Window?
    @State private var editing = false
    @State private var all: MusicAllPage?
    @State private var scroll = ScrollPosition()
    @FocusState private var typing: Bool

    private enum Window: String, Identifiable {
        case places, queue, unreachable
        var id: String { rawValue }
    }

    private enum Layout { case column, portrait, side }

    private var layout: Layout {
        if sizeClass == .compact { return .column }
        return width >= 1000 && !portrait ? .side : width >= 700 ? .portrait : .column
    }

    /// What the queue is read for: another player, title or order, or something this page put into it.
    private struct QueueSource: Equatable {
        let player: String?
        let values: [JSONValue?]
        let changes: Int
        let refreshes: Int
    }

    private struct LibrarySource: Equatable {
        let info: MusicAssistant.Info?
        let favorites: Bool
        let refreshes: Int
    }

    private struct SearchSource: Equatable {
        let info: MusicAssistant.Info?
        let query: String
        let refreshes: Int
    }

    var body: some View {
        let l = app.localizer
        let look = MusicLook(session, model, base: home.isDemo ? nil : home.address)
        let shown = Music.sections(hidden: session.settings.strings("hiddenMusicSections"),
                                   mobileHidden: session.settings.strings("mobileHiddenMusicSections"), compact: sizeClass == .compact, editing: editing)
        let info = session.musicAssistant
        let library = info != nil && shown.contains(.library)
        let field = library && sizeClass == .compact
        let searching = library && !editing && (typing || !model.trimmedQuery.isEmpty)
        PageScroll {
            if !session.loaded {
                PagePlaceholder(.music, columns: layout == .column ? 1 : 2, wide: layout == .portrait || layout == .side && width >= 1300,
                                span: layout == .portrait ? 2 : 1)
            } else if look.head == nil {
                ChipWindowEmpty(icon: "lucide.music-2", title: l.t("music.empty.title"), text: l.t("music.empty.description"))
            } else {
                if !searching {
                    cards(look, shown)
                    if library, !editing { MusicLibraryHead(look: look, model: model) }
                }
                // always at this place, so that it keeps the keyboard while the rest goes away
                if field, !editing { MusicSearchField(model: model, focus: $typing) }
                if editing {
                    if library {
                        card(.library) {
                            VStack(alignment: .leading, spacing: 20) {
                                MusicLibraryHead(look: look, model: model)
                                MusicLibrary(look: look, model: model, openAll: { all = $0 }, retry: { model.refresh() })
                            }
                        }
                    }
                } else if searching {
                    if !model.trimmedQuery.isEmpty {
                        MusicFound(look: look, model: model, openAll: { all = $0 }, retry: { model.refresh() })
                    }
                } else if library {
                    MusicLibrary(look: look, model: model, openAll: { all = $0 }, retry: { model.refresh() })
                }
            }
        }
        .hpArrives(session.loaded)
        .remembersPage("music", complete: session.loaded && !editing && !searching, own: true)
        .scrollPosition($scroll)
        .scrollDismissesKeyboard(.immediately)
        .onChange(of: searching) { scroll.scrollTo(edge: .top) }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background { WindowPortraitReader { portrait = $0 } }
        .accessibilityIdentifier("hp.scene.music")
        // as `hpRefreshable`, and the queue and the library anew
        .refreshable { [session, model] in
            await Task { @MainActor in
                await session.refresh()
                model.refresh()
            }.value
        }
        .pageEditButton($editing, available: session.loaded && look.head != nil, scope: "hp.musicPage")
        .onChange(of: editing) { _, on in
            // nothing is searched while editing; on the iPad the field stays in the bar, and typing there ends it
            if on { (typing, model.query) = (false, "") }
        }
        .onChange(of: model.trimmedQuery.isEmpty) { _, none in
            if !none { editing = false }
        }
        .modifier(MusicBarSearch(model: model, on: library && !field, prompt: l.t("music.library.searchPlaceholder")))
        .musicToast(model, base: look.base)
        .navigationDestination(item: $all) { page in MusicAllView(page: page, model: model) }
        .sheet(item: $window) { window in
            sheet(window).hpFeedback()
        }
        .task(id: queueSource(look, shown)) { await model.readQueue(queuePlayer(look, shown), session) }
        .task(id: LibrarySource(info: library ? info : nil, favorites: model.favorites, refreshes: model.refreshes)) {
            await model.readLibrary(library ? info : nil, session)
        }
        .task(id: SearchSource(info: library ? info : nil, query: model.trimmedQuery, refreshes: model.refreshes)) {
            await model.readSearch(library ? info : nil, session)
        }
    }

    @ViewBuilder private func sheet(_ window: Window) -> some View {
        // read here, not handed over: the window follows what changes while it is open
        let look = MusicLook(session, model, base: home.isDemo ? nil : home.address)
        let close = { self.window = nil }
        switch window {
        case .places: MusicPlaceSheet(look: look, model: model, onClose: close)
        case .queue: MusicQueueSheet(model: model, base: look.base, onClose: close)
        case .unreachable: MusicUnreachableSheet(look: look, onClose: close)
        }
    }

    // MARK: queue

    /// Only Music Assistant's own queue, and only while it is what plays: a Sonos with the television's sound still has
    /// an old one.
    private func queuePlayer(_ look: MusicLook, _ shown: Set<Music.Section>) -> String? {
        guard shown.contains(.queue), let head = look.head, head.lead.isAssistant, !head.isTV, head.lead.available else { return nil }
        return head.lead.id
    }

    private func queueSource(_ look: MusicLook, _ shown: Set<Music.Section>) -> QueueSource {
        let player = queuePlayer(look, shown)
        let a = player == nil ? [:] : look.head?.lead.entity.attributes ?? [:]
        return QueueSource(player: player, values: ["media_title", "media_content_id", "shuffle", "repeat"].map { a[$0] },
                           changes: model.queueChanges, refreshes: model.refreshes)
    }

    // MARK: cards

    @ViewBuilder private func cards(_ look: MusicLook, _ shown: Set<Music.Section>) -> some View {
        // while editing an empty card stands there too, with a line instead of its rows: it can be hidden all the same
        let zones = shown.contains(.zones) && (editing || !look.zones.isEmpty)
        let players = shown.contains(.otherPlayers) && (editing || !(look.players.isEmpty && look.unreachable.isEmpty))
        // without Music Assistant there is no queue; while it is read its place stands there
        let coming = editing ? 0 : model.titlesToCome(queuePlayer(look, shown), session)
        let queue = shown.contains(.queue) && (editing ? session.musicAssistant != nil : coming > 0 || !model.upNext.isEmpty)
        switch layout {
        case .column:
            if shown.contains(.nowPlaying) { head(look, wide: false) }
            if zones { self.zones(look) }
            if players { self.players(look) }
            if queue { upNext(look, 3, coming) }
        case .portrait, .side:
            // the columns end on one line; without a queue the other players are a row across
            let across = players && !queue && zones
            OverviewGrid(maxColumns: 2, flex: editing ? nil : flex(look, head: shown.contains(.nowPlaying), titles: queue ? max(coming, model.upNext.count) : nil, zones: zones, players: players, across: across)) {
                if shown.contains(.nowPlaying), look.head != nil {
                    // beside the cover the controls need their room
                    head(look, wide: layout == .portrait || width >= 1300).layoutValue(key: OverviewGrid.Span.self, value: layout == .portrait ? 2 : 1)
                }
                if queue { upNext(look, MusicModel.ahead, coming) }
                if zones { self.zones(look) }
                if players { self.players(look, across: across ? width : nil).layoutValue(key: OverviewGrid.Span.self, value: across ? 2 : 1) }
            }
            .environment(\.hpLevel, !editing)
        }
    }

    /// What each card gives so that the columns end together, in their order.
    private func flex(_ look: MusicLook, head: Bool, titles: Int?, zones: Bool, players: Bool, across: Bool) -> [CardFlex] {
        var out: [CardFlex] = []
        if head, look.head != nil { out.append(.stretch(28)) }
        if let titles {
            let most = min(MusicModel.ahead, titles)
            out.append(.rows(least: min(2, most), most: most, spread: CardFlex.spread))
        }
        if zones { out.append(.stretch(28 * Double((look.zones.count + 1) / 2))) }
        if players { out.append(across ? .fixed : .stretch(CardFlex.spread * Double(look.players.count + (look.unreachable.isEmpty ? 0 : 1)))) }
        return out
    }

    @ViewBuilder private func head(_ look: MusicLook, wide: Bool) -> some View {
        if let speaker = look.head {
            card(.nowPlaying) { MusicHead(speaker: speaker, look: look, model: model, wide: wide) { window = .places } }
        }
    }

    private func players(_ look: MusicLook, across: CGFloat? = nil) -> some View {
        card(.otherPlayers) { MusicPlayers(look: look, model: model, across: across) { window = .unreachable } }
    }

    private func upNext(_ look: MusicLook, _ count: Int, _ coming: Int) -> some View {
        card(.queue) { MusicUpNext(model: model, base: look.base, count: count, coming: coming) { window = .queue } }
    }

    private func zones(_ look: MusicLook) -> some View { card(.zones) { MusicZones(look: look, model: model) } }

    private func card(_ section: Music.Section, @ViewBuilder _ content: () -> some View) -> some View {
        PageEditCard(.music, section.rawValue, shown: [], editing: editing, scope: "hp.musicPage", acts: true, card: content)
    }
}

/// The iPad's search stands in the bar beside the avatar.
private struct MusicBarSearch: ViewModifier {
    @Bindable var model: MusicModel
    let on: Bool
    let prompt: String

    func body(content: Content) -> some View {
        if on {
            content.searchable(text: $model.query, placement: .toolbar, prompt: Text(verbatim: prompt))
        } else {
            content
        }
    }
}
