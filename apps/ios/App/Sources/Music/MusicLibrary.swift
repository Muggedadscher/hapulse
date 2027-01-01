import SwiftUI
import HAPulseKit
import HAPulseUI

/// What "Alle ›" opens: one kind of the library, or what a search found of it.
struct MusicAllPage: Hashable, Identifiable {
    let kind: MusicAssistant.Kind
    /// nil: the library, read in steps
    var found: [MusicAssistant.Item]?
    var id: String { "\(kind.rawValue)\(found == nil ? "" : ".found")" }
}

extension MusicAssistant.Kind {
    var title: String { "music.library.type.\(rawValue)" }
    /// shown when there is no picture
    var icon: String { self == .radio ? "lucide.radio" : self == .playlist ? "lucide.list-music" : "lucide.music-2" }
}

/// The library (web `LibraryCard`): a shelf per kind instead of a switch between them; a kind without an entry is left
/// out. All of it plays on the page's one target.
struct MusicLibrary: View {
    let look: MusicLook
    let model: MusicModel
    let openAll: (MusicAllPage) -> Void
    let retry: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = app.localizer
        // while the first answer is on its way, what the library showed the last time
        let shelves = model.library == .loading && !model.favorites ? session.musicShelves : model.shelves
        let kinds = MusicModel.kinds.filter { shelves[$0]?.isEmpty == false }
        if !kinds.isEmpty {
            ForEach(kinds, id: \.self) { kind in
                MusicShelf(kind: kind, items: shelves[kind] ?? [], look: look, model: model) { openAll(MusicAllPage(kind: kind)) }
            }
        } else if model.library == .loading {
            MusicWaiting(kinds: [.playlist, .album])
        } else if model.library == .failed {
            MusicFailed(retry: retry)
        } else {
            MusicNote(text: l.t(model.favorites ? "music.library.emptySearch" : "music.library.empty"))
        }
    }
}

/// The library's heading: where it plays when that is not the speaker in the head, and only the favourites.
struct MusicLibraryHead: View {
    let look: MusicLook
    let model: MusicModel
    @Environment(AppModel.self) private var app
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = app.localizer
        VStack(alignment: .leading, spacing: 0) {
            MusicSectionHead(l.t("music.library.title")) {
                Button {
                    session.feel(.tap)
                    model.favorites.toggle()
                } label: {
                    Image(systemName: model.favorites ? "star.fill" : "star")
                        .hpSymbolFont(17, weight: .medium)
                        .contentTransition(.symbolEffect(.replace))
                        .foregroundStyle(model.favorites ? AnyShapeStyle(.accentPart(.accentInk)) : AnyShapeStyle(.glas(.label)))
                        .hpSymbolFrame(36)
                        .background(model.favorites ? AnyShapeStyle(.accentPart(.accentSoft)) : AnyShapeStyle(.glas(.fill)), in: Circle())
                        .hpSymbolFrame(44)
                        .contentShape(Circle())
                }
                .buttonStyle(HPPressButtonStyle(scale: 0.9, pointer: .circle))
                .accessibilityLabel(l.t("music.library.favoritesAria"))
                .accessibilityAddTraits(model.favorites ? .isSelected : [])
                .accessibilityIdentifier("hp.musicPage.favorites")
            }
            if let target = look.target {
                if target.id != look.head?.id {
                    note(l.t("music.toast.play", ["player": .text(target.name)]))
                }
            } else {
                note(l.t("music.noPlayer"))
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(verbatim: text).hpText(.subhead).foregroundStyle(.glas(.label2)).padding(.horizontal, 4)
    }
}

/// What the search found, in every kind at once: artists first, then as in the library.
struct MusicFound: View {
    let look: MusicLook
    let model: MusicModel
    let openAll: (MusicAllPage) -> Void
    let retry: () -> Void
    @Environment(AppModel.self) private var app
    private static let order: [MusicAssistant.Kind] = [.artist, .album, .track, .playlist, .radio]

    var body: some View {
        let l = app.localizer
        let kinds = Self.order.filter { model.found[$0]?.isEmpty == false }
        if model.search == .failed {
            MusicFailed(retry: retry)
        } else if model.foundFor != model.trimmedQuery, kinds.isEmpty {
            // the first answer; while a longer word is searched the last one stays
            MusicWaiting(kinds: [.artist, .album])
        } else if kinds.isEmpty {
            MusicNote(text: l.t("music.search.none", ["query": .text(model.trimmedQuery)]))
        } else {
            ForEach(kinds, id: \.self) { kind in
                let items = model.found[kind] ?? []
                MusicShelf(kind: kind, items: items, look: look, model: model) { openAll(MusicAllPage(kind: kind, found: items)) }
            }
        }
    }
}

/// Shelves that are still to come: their headings and covers in grey.
private struct MusicWaiting: View {
    let kinds: [MusicAssistant.Kind]
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach(kinds, id: \.self) { kind in
                VStack(alignment: .leading, spacing: 6) {
                    GreyLine(110, 18).padding(.leading, 4).frame(minHeight: 44)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(0..<8, id: \.self) { _ in MusicGreyTile(kind: kind).frame(width: kind == .artist ? 104 : 146) }
                        }
                    }
                    .scrollClipDisabled()
                }
            }
        }
        .waits(app.localizer.t("common.loading"))
        .accessibilityIdentifier("hp.musicPage.waits")
    }
}

/// A `MusicTile` without its entry.
private struct MusicGreyTile: View {
    let kind: MusicAssistant.Kind

    var body: some View {
        let round = kind == .artist
        VStack(alignment: round ? .center : .leading, spacing: 7) {
            RoundedRectangle(cornerRadius: round ? 400 : 14, style: round ? .circular : .continuous).fill(.glas(.fill))
                .aspectRatio(1, contentMode: .fit)
            // as high as the name and what stands below it
            VStack(spacing: 0) {
                Text(verbatim: " ").hpText(.subhead)
                if !round { Text(verbatim: " ").hpText(.footnote) }
            }
            .frame(maxWidth: .infinity)
            .overlay(alignment: round ? .center : .leading) { GreyLine(72, 11) }
        }
    }
}

struct MusicNote: View {
    let text: String

    var body: some View {
        Text(verbatim: text).hpText(.subhead).foregroundStyle(.glas(.label2)).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
            .accessibilityIdentifier("hp.musicPage.note")
    }
}

private struct MusicFailed: View {
    let retry: () -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        let l = app.localizer
        VStack(spacing: 4) {
            Text(l.t("music.library.error")).hpText(.subhead).foregroundStyle(.glas(.label2)).multilineTextAlignment(.center)
            Button(action: retry) {
                Text(l.t("music.library.retry")).hpText(.subhead, weight: .semibold).foregroundStyle(.accentPart(.accentInk))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(HPPressButtonStyle(pointer: .text))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
    }
}

/// One kind: covers side by side (artists round), titles as a list of five.
private struct MusicShelf: View {
    let kind: MusicAssistant.Kind
    let items: [MusicAssistant.Item]
    let look: MusicLook
    let model: MusicModel
    let openAll: () -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        let l = app.localizer
        VStack(alignment: .leading, spacing: 6) {
            MusicSectionHead(l.t(kind.title)) {
                if items.count > (kind == .track ? 5 : 3) {
                    Button(action: openAll) { MusicAllLabel(text: l.t("music.all")) }
                        .buttonStyle(HPPressButtonStyle(pointer: .text))
                        .accessibilityLabel(Text(verbatim: "\(l.t("music.all")), \(l.t(kind.title))"))
                        .accessibilityIdentifier("hp.musicPage.all.\(kind.rawValue)")
                }
            }
            if kind == .track {
                HPListGroup(separatorInset: 68, separatorGrows: false) {
                    ForEach(items.prefix(5)) { item in MusicTrackRow(item: item, target: look.target, base: look.base, model: model) }
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(items) { item in
                            MusicTile(item: item, kind: kind, target: look.target, base: look.base, model: model)
                                .frame(width: kind == .artist ? 104 : 146)
                        }
                    }
                }
                .scrollClipDisabled()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.musicPage.shelf.\(kind.rawValue)")
    }
}

/// An entry with its cover: a tap plays it, a long press shows the picture large with the four actions.
struct MusicTile: View {
    let item: MusicAssistant.Item
    let kind: MusicAssistant.Kind
    let target: Music.Speaker?
    let base: URL?
    let model: MusicModel
    @Environment(AppModel.self) private var app
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = app.localizer
        let round = kind == .artist
        let shape = RoundedRectangle(cornerRadius: round ? 400 : 14, style: round ? .circular : .continuous)
        Button {
            model.play(item, on: target, session, l)
        } label: {
            VStack(alignment: round ? .center : .leading, spacing: 7) {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay { MusicCover(source: item.image, base: base, icon: kind.icon, iconSize: 34) }
                    .clipShape(shape)
                    .overlay(alignment: .topLeading) {
                        if item.favorite, !round {
                            Image(systemName: "star.fill").font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white)
                                .shadow(color: .black.opacity(0.6), radius: 1.5, y: 1)
                                .padding(9)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if !round {
                            Image(systemName: "play.fill").hpSymbolFont(14, weight: .semibold)
                                .foregroundStyle(.glas(.label))
                                .hpSymbolFrame(36)
                                .background(.regularMaterial, in: Circle())
                                .padding(8)
                        }
                    }
                VStack(alignment: round ? .center : .leading, spacing: 0) {
                    Text(verbatim: item.name).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label)).lineLimit(1)
                    if !round, let under = item.subtitle {
                        Text(verbatim: under).hpText(.footnote).foregroundStyle(.glas(.label2)).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: round ? .center : .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(HPPressButtonStyle(scale: 0.96, pointer: .tile))
        .disabled(target == nil)
        .musicItemMenu(item, kind: kind, target: target, base: base, model: model, l)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: [item.name, item.subtitle, item.favorite ? l.t("music.library.favorites") : nil].compactMap(\.self).joined(separator: ", ")))
        .accessibilityHint(Text(verbatim: l.t("music.library.playNow")))
        .accessibilityIdentifier("hp.music.item.\(item.uri)")
    }
}

/// A title of the library: a tap plays it, "⋯" and a long press show the four actions.
struct MusicTrackRow: View {
    let item: MusicAssistant.Item
    let target: Music.Speaker?
    let base: URL?
    let model: MusicModel
    @Environment(AppModel.self) private var app
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = app.localizer
        let under = [item.subtitle, item.album].compactMap(\.self).joined(separator: " · ")
        HStack(spacing: 4) {
            Button {
                model.play(item, on: target, session, l)
            } label: {
                HStack(spacing: 12) {
                    MusicCover(source: item.image, base: base, iconSize: 18)
                        .frame(width: 40, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: item.name).hpText(.body).foregroundStyle(.glas(.label)).lineLimit(1)
                        if !under.isEmpty { Text(verbatim: under).hpText(.footnote).foregroundStyle(.glas(.label2)).lineLimit(1) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(HPPressButtonStyle(pointer: .row))
            .accessibilityElement(children: .combine)
            .accessibilityHint(Text(verbatim: l.t("music.library.playNow")))
            .accessibilityIdentifier("hp.music.item.\(item.uri)")
            Menu {
                MusicItemActions(item: item, target: target, model: model, session: session, l: l)
            } label: {
                Image(systemName: "ellipsis").hpSymbolFont(16, weight: .semibold).foregroundStyle(.glas(.label2))
                    .hpSymbolFrame(44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text(verbatim: l.t("music.library.itemMenuAria", ["name": .text(item.name)])))
        }
        .disabled(target == nil)
        .padding(.leading, 16)
        .padding(.trailing, 4)
        .padding(.vertical, 6)
        .frame(minHeight: 56)
        .musicItemMenu(item, kind: .track, target: target, base: base, model: model, l)
    }
}

/// Play, next, append, replace (web `LibraryItemMenu`). What it needs comes as parameters: a menu inherits no
/// environment for sure.
private struct MusicItemActions: View {
    let item: MusicAssistant.Item
    let target: Music.Speaker?
    let model: MusicModel
    let session: HomeSession
    let l: Localizer

    var body: some View {
        MenuEntry(l.t("music.library.playNow"), "play") { model.play(item, .play, on: target, session, l) }
        MenuEntry(l.t("music.library.playNext"), "text.line.first.and.arrowtriangle.forward") { model.play(item, .next, on: target, session, l) }
        MenuEntry(l.t("music.library.addQueue"), "text.line.last.and.arrowtriangle.forward") { model.play(item, .add, on: target, session, l) }
        Divider()
        MenuEntry(l.t("music.library.replaceQueue"), "arrow.triangle.2.circlepath") { model.play(item, .replace, on: target, session, l) }
    }
}

private extension View {
    func musicItemMenu(_ item: MusicAssistant.Item, kind: MusicAssistant.Kind, target: Music.Speaker?, base: URL?, model: MusicModel,
                       _ l: Localizer) -> some View {
        modifier(MusicItemMenu(item: item, kind: kind, target: target, base: base, model: model, l: l))
    }
}

private struct MusicItemMenu: ViewModifier {
    let item: MusicAssistant.Item
    let kind: MusicAssistant.Kind
    let target: Music.Speaker?
    let base: URL?
    let model: MusicModel
    let l: Localizer
    @Environment(HomeSession.self) private var session

    func body(content: Content) -> some View {
        content.contextMenu {
            if target != nil { MusicItemActions(item: item, target: target, model: model, session: session, l: l) }
        } preview: {
            VStack(alignment: .leading, spacing: 0) {
                MusicCover(source: item.image, base: base, large: true, icon: kind.icon, iconSize: 64)
                    .frame(width: 262, height: 262)
                    .clipped()
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: item.name).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label)).lineLimit(2)
                    let on = target.map { l.t("music.on", ["player": .text($0.name)]) }
                    Text(verbatim: [item.subtitle, on].compactMap(\.self).joined(separator: " · "))
                        .hpText(.footnote).foregroundStyle(.glas(.label2)).lineLimit(2)
                }
                .padding(.horizontal, 16)
                .padding(.top, 9)
                .padding(.bottom, 14)
            }
            .frame(width: 262)
            .background(.glas(.card))
        }
    }
}

/// The search field in the page on the phone; the iPad has the system's in the bar.
struct MusicSearchField: View {
    @Bindable var model: MusicModel
    let focus: FocusState<Bool>.Binding
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let l = app.localizer
        HStack(spacing: 8) {
            HPIcon("lucide.search", size: 18, strokeWidth: 2).foregroundStyle(.glas(.label2)).accessibilityHidden(true)
            // the system's own placeholder is too pale on the field
            TextField(l.t("music.library.searchPlaceholder"), text: $model.query, prompt: Text(l.t("music.library.searchPlaceholder"))
                .foregroundStyle(Color(GlasColor.label2.value(dark: scheme == .dark))))
                .font(.body)
                .foregroundStyle(.glas(.label))
                .focused(focus)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .accessibilityIdentifier("hp.musicPage.search")
            if focus.wrappedValue || !model.query.isEmpty {
                Button {
                    model.query = ""
                    focus.wrappedValue = false
                } label: {
                    Image(systemName: "xmark.circle.fill").hpSymbolFont(17).foregroundStyle(.glas(.label2))
                        .hpSymbolFrame(44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l.t("music.search.clear"))
                .accessibilityIdentifier("hp.musicPage.search.clear")
            }
        }
        .padding(.leading, 13)
        .frame(minHeight: 44)
        .background(.glas(.fill), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { focus.wrappedValue = true }
    }
}

/// All of one kind: a grid (titles as a list) that reads on while it is scrolled, with the favourites as a choice.
struct MusicAllView: View {
    let page: MusicAllPage
    let model: MusicModel
    @Environment(AppModel.self) private var app
    @Environment(AppController.self) private var home
    @Environment(HomeSession.self) private var session
    @State private var favorites: Bool
    @State private var items: [MusicAssistant.Item] = []
    @State private var phase: MusicModel.Phase = .loading
    @State private var offset = 0
    @State private var complete = false
    @State private var reading = false
    @State private var attempt = 0
    /// as many as the web shows on a page
    private static let step = 36

    init(page: MusicAllPage, model: MusicModel) {
        self.page = page
        self.model = model
        _favorites = State(initialValue: model.favorites)
        if let found = page.found {
            _items = State(initialValue: found)
            _phase = State(initialValue: .ready)
            _complete = State(initialValue: true)
        }
    }

    private struct Source: Equatable {
        let favorites: Bool
        let attempt: Int
        let info: MusicAssistant.Info?
    }

    var body: some View {
        let l = app.localizer
        let look = MusicLook(session, model, base: home.isDemo ? nil : home.address)
        PageScroll {
            if page.found == nil {
                HStack(spacing: 8) {
                    HPChoicePill(l.t("music.all"), isSelected: !favorites) { favorites = false }
                    HPChoicePill(l.t("music.library.favorites"), isSelected: favorites) { favorites = true }
                }
            }
            // the shelf's entries are the page's first ones
            let shown = phase == .loading && !favorites && page.found == nil ? session.musicShelves[page.kind] ?? [] : items
            if !shown.isEmpty {
                if page.kind == .track { list(shown, look) } else { grid(shown, look) }
            } else if phase == .loading {
                waiting
            } else if phase == .failed {
                MusicFailed { attempt += 1 }
            } else {
                MusicNote(text: l.t(favorites ? "music.library.emptySearch" : "music.library.empty"))
            }
        }
        .accessibilityIdentifier("hp.musicAll")
        .musicToast(model, base: look.base)
        .navigationTitle(l.t(page.kind.title))
        .toolbarTitleDisplayMode(.inline)
        .task(id: Source(favorites: favorites, attempt: attempt, info: session.musicAssistant)) { await start() }
    }

    private var columns: [GridItem] {
        let artist = page.kind == .artist
        return [GridItem(.adaptive(minimum: artist ? 104 : 146, maximum: artist ? 160 : 220), spacing: 12, alignment: .top)]
    }

    private var waiting: some View {
        Group {
            if page.kind == .track {
                VStack(spacing: 0) {
                    ForEach(0..<8, id: \.self) { i in
                        HStack(spacing: 12) {
                            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.glas(.fill)).frame(width: 40, height: 40)
                            GreyLine([150, 118, 176, 132][i % 4], 12)
                            Spacer(minLength: 0)
                        }
                        .padding(.leading, 16)
                        .frame(minHeight: 56)
                    }
                }
                .background(.glas(.group), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            } else {
                LazyVGrid(columns: columns, spacing: 18) {
                    ForEach(0..<12, id: \.self) { _ in MusicGreyTile(kind: page.kind) }
                }
            }
        }
        .waits(app.localizer.t("common.loading"))
    }

    private func grid(_ items: [MusicAssistant.Item], _ look: MusicLook) -> some View {
        LazyVGrid(columns: columns, spacing: 18) {
            ForEach(items) { item in
                MusicTile(item: item, kind: page.kind, target: look.target, base: look.base, model: model)
                    .onAppear { if item.id == items.last?.id { readOn() } }
            }
        }
    }

    private func list(_ items: [MusicAssistant.Item], _ look: MusicLook) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(items) { item in
                MusicTrackRow(item: item, target: look.target, base: look.base, model: model)
                    .overlay(alignment: .bottom) {
                        if item.id != items.last?.id {
                            HPSeparator(leading: 68, grows: false)
                        }
                    }
                    .onAppear { if item.id == items.last?.id { readOn() } }
            }
        }
        .background(.glas(.group), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func start() async {
        guard page.found == nil else { return }
        guard let info = session.musicAssistant else {
            phase = .failed
            return
        }
        (items, offset, complete, phase) = ([], 0, false, .loading)
        do {
            let first = try await session.musicLibrary(info, page.kind, favorite: favorites, limit: Self.step)
            guard !Task.isCancelled else { return }
            take(first)
            phase = .ready
        } catch {
            if !Task.isCancelled { phase = .failed }
        }
    }

    private func readOn() {
        guard !complete, !reading, phase == .ready, let info = session.musicAssistant else { return }
        reading = true
        let (only, from) = (favorites, offset)
        Task {
            defer { reading = false }
            guard let next = try? await session.musicLibrary(info, page.kind, favorite: only, limit: Self.step, offset: from),
                  only == favorites, from == offset, phase == .ready else { return }
            take(next)
        }
    }

    private func take(_ next: MusicAssistant.Page) {
        offset += Self.step
        // an entry that moved between two pages stands there once
        let known = Set(items.map(\.id))
        let new = next.items.filter { !known.contains($0.id) }
        items += new
        complete = next.items.count < Self.step
    }
}
