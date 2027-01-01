import SwiftUI
import HAPulseKit
import HAPulseUI

/// "Als Nächstes" (web `QueueCard`): the titles after the one that plays; the whole queue stands behind "Alle ›". The
/// page leaves it out while nothing follows, except in edit mode.
struct MusicUpNext: View {
    let model: MusicModel
    let base: URL?
    /// how many titles the layout has room for
    let count: Int
    /// titles that are still on their way: grey rows
    let coming: Int
    let openAll: () -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        let l = app.localizer
        let titles = Array(model.upNext.prefix(count).enumerated()), least = min(2, titles.count)
        VStack(alignment: .leading, spacing: 6) {
            MusicSectionHead(l.t("music.queue.nextLabel")) {
                if !titles.isEmpty {
                    Button(action: openAll) {
                        MusicAllLabel(text: l.t("music.queue.all", ["total": .number(Double(model.queue?.count ?? titles.count))]))
                    }
                    .buttonStyle(HPPressButtonStyle(pointer: .text))
                    .accessibilityLabel(l.t("music.queue.title"))
                    .accessibilityIdentifier("hp.musicPage.queue.all")
                } else if coming > 0 {
                    MusicAllLabel(text: l.t("music.queue.all", ["total": .number(Double(coming))])).valueToCome(true)
                }
            }
            if coming > 0 {
                let most = min(count, coming)
                HPRowsThatFit(least: min(2, most), most: most) { shown in
                    HPListGroup(separatorInset: 68, separatorGrows: false) {
                        ForEach(0..<shown, id: \.self) { MusicGreyRow(width: [150, 118, 176, 132][$0 % 4]) }
                    }
                }
                .waits(l.t("common.loading"))
                .accessibilityIdentifier("hp.musicPage.queue.waits")
            } else if titles.isEmpty {
                MusicNote(text: l.t("music.queue.empty"))
            } else {
                // on the iPad as many as the column has room for
                HPRowsThatFit(least: least, most: titles.count) { shown in
                    HPListGroup(separatorInset: 68, separatorGrows: false) {
                        ForEach(titles.prefix(shown), id: \.offset) { _, item in MusicQueueRow(item: item, base: base) }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.musicPage.queue")
    }
}

/// A title of the queue: cover, title, artist, length. The one that plays stands in the accent, with moving bars.
struct MusicQueueRow: View {
    let item: MusicAssistant.QueueItem
    let base: URL?
    var playing = false
    /// can be dragged to another place
    var movable = false

    var body: some View {
        HStack(spacing: 12) {
            MusicCover(source: item.image, base: base, iconSize: 18)
                .overlay {
                    if playing {
                        ZStack {
                            Color.black.opacity(0.36)
                            MusicBars(color: AnyShapeStyle(Color.white), height: 16)
                        }
                    }
                }
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: item.name).hpText(.body, weight: playing ? .semibold : nil)
                    .foregroundStyle(playing ? AnyShapeStyle(.accentPart(.accentInk)) : AnyShapeStyle(.glas(.label)))
                    .lineLimit(1)
                if let artist = item.artist {
                    Text(verbatim: artist).hpText(.footnote).foregroundStyle(.glas(.label2)).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let seconds = item.seconds, seconds > 0 {
                Text(verbatim: Music.time(seconds)).hpText(.subhead).monospacedDigit().foregroundStyle(.glas(.label2))
            }
            if movable {
                Image(systemName: "line.3.horizontal").hpText(.body).foregroundStyle(.glas(.label3))
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(minHeight: 56)
        .accessibilityElement(children: .combine)
    }
}

/// A `MusicQueueRow` without its title.
private struct MusicGreyRow: View {
    let width: CGFloat

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.glas(.fill)).frame(width: 40, height: 40)
            // as high as title and artist
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: " ").hpText(.body).overlay(alignment: .leading) { GreyLine(width, 12) }
                Text(verbatim: " ").hpText(.footnote).overlay(alignment: .leading) { GreyLine(width * 0.6, 9) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(minHeight: 56)
    }
}

/// The whole queue as a window. It reads on in steps while it is scrolled; Home Assistant before 2026.12 gives only
/// the next title, then that is all it shows without a direct line to Music Assistant.
///
/// Over that line (`HomeSession.musicFirstEditable`) a title can be held and dragged to another place, and swiped away. The
/// list changes at once; once Music Assistant has answered it is read again, so a refused change goes back.
struct MusicQueueSheet: View {
    let model: MusicModel
    let base: URL?
    let onClose: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(HomeSession.self) private var session
    @State private var titles: [MusicAssistant.QueueItem] = []
    /// everything after the one that plays is there
    @State private var complete = false
    @State private var reading = false
    /// which titles can be changed; nil: none
    @State private var edit: MusicQueueEdit?
    /// What `titles` and `edit` belong to: the player, and the place of the title that plays.
    @State private var shown: Shown?
    /// changes under way, one after the other, and how many of them
    @State private var changing: Task<Void, Never>?
    @State private var changes = 0
    private static let step = 50

    private struct Shown: Equatable {
        let player: String
        let position: Int
    }

    /// A row keeps its identity when it moves; a title without an id of its own never does.
    private struct Row: Identifiable {
        let id: String
        let index: Int
        let item: MusicAssistant.QueueItem
    }

    private var rows: [Row] {
        titles.enumerated().map { Row(id: $1.queueItemId ?? "#\($0)", index: $0, item: $1) }
    }

    /// What the list belongs to: it starts anew when another title plays or the queue has changed.
    private struct Source: Equatable {
        let player: String?
        let position: Int?
        let count: Int?
        let shuffle: Bool?
        let changes: Int
    }

    private var source: Source {
        Source(player: model.queueOf, position: model.queue?.position, count: model.queue?.count, shuffle: model.queue?.shuffle,
               changes: model.queueChanges)
    }

    var body: some View {
        let l = app.localizer
        VStack(spacing: 0) {
            HPDetailHeader(title: l.t("music.queue.title"), closeLabel: l.t("common.close"), onClose: onClose)
                .accessibilityIdentifier("hp.music.queue")
            List {
                if let current = model.queue?.current {
                    Section {
                        MusicQueueRow(item: current, base: base, playing: true).musicQueueRow()
                    }
                }
                if !titles.isEmpty {
                    Section {
                        ForEach(rows) { row in
                            title(row, l)
                                .onAppear { if row.index == titles.count - 1 { readOn() } }
                        }
                        .onMove { from, to in
                            if let from = from.first { move(from, to) }
                        }
                    } header: {
                        MusicSectionHead(l.t("music.queue.nextLabel"), count: following.map { l.t("music.queue.tracks", ["count": .number(Double($0))]) })
                            .textCase(nil)
                            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 2, trailing: 0))
                    }
                } else if complete, model.queue?.current == nil {
                    Text(l.t("music.queue.empty")).hpText(.subhead).foregroundStyle(.glas(.label2))
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
            }
            .listStyle(.insetGrouped)
            // the list's own space above its first group would stand between the head and the title that plays
            .contentMargins(.top, 4, for: .scrollContent)
            .scrollContentBackground(.hidden)
        }
        .background(.glas(.sheetSolid))
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .hpSheetSurface()
        .task(id: source) { await start() }
    }

    /// how many titles come after the one that plays
    private var following: Int? { model.queue.map { max(0, $0.count - ($0.position ?? 0)) } }

    @ViewBuilder
    private func title(_ row: Row, _ l: Localizer) -> some View {
        let item = row.item, movable = edit?.allows(row.index, item) == true
        let name = ["name": I18nArg.text(item.name)]
        MusicQueueRow(item: item, base: base, movable: movable)
            .accessibilityActions {
                if movable {
                    if edit?.allows(row.index - 1, item) == true {
                        Button(l.t("settings.rooms.moveUpAria", name)) { move(row.index, row.index - 1) }
                    }
                    if row.index < titles.count - 1 {
                        Button(l.t("settings.rooms.moveDownAria", name)) { move(row.index, row.index + 2) }
                    }
                }
            }
            .accessibilityIdentifier("hp.music.queue.row.\(row.index)")
            .hpSwipeAction(l.t("glas.music.queue.remove"), tone: .delete, enabled: movable) { remove(row.index) }
            .musicQueueRow()
            .moveDisabled(!movable)
    }

    private func start() async {
        guard let player = model.queueOf else {
            (titles, edit, shown, complete) = ([], nil, nil, true)
            return
        }
        // a change is under way: the queue is read once it is done
        guard changes == 0 else { return }
        let now = Shown(player: player, position: model.queue?.position ?? 0)
        if shown != now {
            // what the page knows stands there at once
            (titles, edit, shown, complete) = (model.upNext, nil, now, false)
        }
        // after a change as many as before, so the list does not jump
        let count = max(Self.step, titles.count)
        let answer = await read(now, count, skip: 0)
        guard changes == 0, !Task.isCancelled else { return }
        if let answer {
            HPMotion.run(.snappy) { titles = answer }
            complete = answer.count < count
        } else {
            complete = true
        }
        let first: Int? = if let id = model.queue?.queueId { await session.musicFirstEditable(id) } else { nil }
        guard changes == 0, !Task.isCancelled else { return }
        edit = first.map { MusicQueueEdit(start: now.position, firstEditable: $0) }
    }

    /// `count` titles after the one that plays and `skip` more; nil: nobody lists them.
    private func read(_ from: Shown, _ count: Int, skip: Int) async -> [MusicAssistant.QueueItem]? {
        let offset = from.position + skip
        if let items = (try? await session.musicQueue(from.player, titles: count, offset: offset))?.items { return items }
        guard let id = model.queue?.queueId else { return nil }
        return try? await session.musicTitles(id, limit: count, offset: offset)
    }

    private func readOn() {
        guard !complete, !reading, changes == 0, titles.count >= Self.step, let now = shown else { return }
        reading = true
        let from = source, skip = titles.count
        Task {
            defer { reading = false }
            let items = await read(now, Self.step, skip: skip)
            // the queue went on or was changed meanwhile: these titles belong to another count
            guard from == source, changes == 0, titles.count == skip, let items else { return }
            titles += items
            complete = items.count < Self.step
        }
    }

    private func move(_ from: Int, _ to: Int) {
        guard let edit, let id = model.queue?.queueId, let moved = edit.move(&titles, from: from, to: to) else { return }
        change { await session.musicMove(id, moved.item, by: moved.by) }
    }

    private func remove(_ index: Int) {
        guard let edit, let id = model.queue?.queueId else { return }
        guard let item = HPMotion.run(.snappy, { edit.remove(&titles, at: index) }) else { return }
        session.feel(.tap)
        change { await session.musicRemove(id, item) }
    }

    private func change(_ work: @escaping @MainActor () async -> Void) {
        let before = changing
        changes += 1
        changing = Task {
            await before?.value
            await work()
            changes -= 1
            if changes == 0 { model.queueChanged() }
        }
    }
}

private extension View {
    func musicQueueRow() -> some View {
        listRowInsets(EdgeInsets())
            .listRowBackground(Rectangle().fill(.glas(.group)))
            .alignmentGuide(.listRowSeparatorLeading) { _ in 68 }
    }
}
