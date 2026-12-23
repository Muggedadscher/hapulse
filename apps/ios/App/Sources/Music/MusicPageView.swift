import SwiftUI
import HAPulseKit
import HAPulseUI

/// The page "Musik" (web `pages/Music.tsx`): what plays, the rooms, the other speakers, what comes next, the library.
/// One column on the phone, two side by side on the iPad. Cards the user hid in the web stay away. A search takes the
/// page for itself.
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
                                   mobileHidden: session.settings.strings("mobileHiddenMusicSections"), compact: sizeClass == .compact)
        let info = session.musicAssistant
        let library = info != nil && shown.contains(.library)
        let field = library && sizeClass == .compact
        let searching = library && (typing || !model.trimmedQuery.isEmpty)
        PageScroll {
            if !session.loaded {
                LoadingCard()
            } else if look.head == nil {
                ChipWindowEmpty(icon: "lucide.music-2", title: l.t("music.empty.title"), text: l.t("music.empty.description"))
            } else {
                if !searching {
                    cards(look, shown)
                    if library { MusicLibraryHead(look: look, model: model) }
                }
                // always at this place, so that it keeps the keyboard while the rest goes away
                if field { MusicSearchField(model: model, focus: $typing) }
                if searching {
                    if !model.trimmedQuery.isEmpty {
                        MusicFound(look: look, model: model, openAll: { all = $0 }, retry: { model.refresh() })
                    }
                } else if library {
                    MusicLibrary(look: look, model: model, openAll: { all = $0 }, retry: { model.refresh() })
                }
            }
        }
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
        let zones = shown.contains(.zones) && !look.zones.isEmpty
        let players = shown.contains(.otherPlayers) && !(look.players.isEmpty && look.unreachable.isEmpty)
        let queue = shown.contains(.queue) && !model.upNext.isEmpty
        switch layout {
        case .column:
            if shown.contains(.nowPlaying) { head(look, wide: false) }
            if zones { MusicZones(look: look, model: model) }
            if players { self.players(look) }
            if queue { upNext(look, 3) }
        case .portrait:
            if shown.contains(.nowPlaying) { head(look, wide: true) }
            if queue, zones || players {
                HStack(alignment: .top, spacing: 20) {
                    upNext(look, MusicModel.ahead)
                    VStack(alignment: .leading, spacing: 20) {
                        if zones { MusicZones(look: look, model: model) }
                        if players { self.players(look) }
                    }
                    .frame(maxWidth: .infinity)
                }
            } else {
                HStack(alignment: .top, spacing: 20) {
                    if queue { upNext(look, MusicModel.ahead) }
                    if zones { MusicZones(look: look, model: model).frame(maxWidth: .infinity) }
                    if players { self.players(look).frame(maxWidth: .infinity) }
                }
            }
        case .side:
            HStack(alignment: .top, spacing: 20) {
                if shown.contains(.nowPlaying) || queue {
                    VStack(alignment: .leading, spacing: 20) {
                        // beside the cover the controls need their room
                        if shown.contains(.nowPlaying) { head(look, wide: width >= 1000) }
                        if queue { upNext(look, 4) }
                    }
                    .frame(maxWidth: .infinity)
                }
                if zones || players {
                    VStack(alignment: .leading, spacing: 20) {
                        if zones { MusicZones(look: look, model: model) }
                        if players { self.players(look) }
                    }
                    .frame(maxWidth: 360)
                }
            }
        }
    }

    @ViewBuilder private func head(_ look: MusicLook, wide: Bool) -> some View {
        if let speaker = look.head {
            MusicHead(speaker: speaker, look: look, model: model, wide: wide) { window = .places }
        }
    }

    private func players(_ look: MusicLook) -> some View {
        MusicPlayers(look: look, model: model) { window = .unreachable }
    }

    private func upNext(_ look: MusicLook, _ count: Int) -> some View {
        MusicUpNext(model: model, base: look.base, count: count) { window = .queue }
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
