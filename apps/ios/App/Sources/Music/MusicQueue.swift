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
    let openAll: () -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        let l = app.localizer
        let titles = Array(model.upNext.prefix(count).enumerated())
        VStack(alignment: .leading, spacing: 6) {
            MusicSectionHead(l.t("music.queue.nextLabel")) {
                if !titles.isEmpty {
                    Button(action: openAll) {
                        MusicAllLabel(text: l.t("music.queue.all", ["total": .number(Double(model.queue?.count ?? titles.count))]))
                    }
                    .buttonStyle(HPPressButtonStyle(pointer: .text))
                    .accessibilityLabel(l.t("music.queue.title"))
                    .accessibilityIdentifier("hp.musicPage.queue.all")
                }
            }
            if titles.isEmpty {
                MusicNote(text: l.t("music.queue.empty"))
            } else {
                HPListGroup(separatorInset: 68) {
                    ForEach(titles, id: \.offset) { _, item in MusicQueueRow(item: item, base: base) }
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
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(minHeight: 56)
        .accessibilityElement(children: .combine)
    }
}

/// The whole queue as a window. It reads on in steps while it is scrolled; Home Assistant before 2026.12 gives only
/// the next title, then that is all it shows.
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
    private static let step = 50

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
                        ForEach(Array(titles.enumerated()), id: \.offset) { index, item in
                            MusicQueueRow(item: item, base: base).musicQueueRow()
                                .onAppear { if index == titles.count - 1 { readOn() } }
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
            .scrollContentBackground(.hidden)
        }
        .background(.glas(.sheetSolid))
        .presentationDetents([.large])
        .hpSheetSurface()
        .task(id: source) { await start() }
    }

    /// how many titles come after the one that plays
    private var following: Int? { model.queue.map { max(0, $0.count - ($0.position ?? 0)) } }

    private func start() async {
        // what the page knows stands there at once
        titles = model.upNext
        complete = false
        guard let player = model.queueOf else {
            complete = true
            return
        }
        let answer = try? await session.musicQueue(player, titles: Self.step, offset: model.queue?.position ?? 0)
        guard !Task.isCancelled else { return }
        if let items = answer?.items {
            titles = items
            complete = items.count < Self.step
        } else {
            complete = true
        }
    }

    private func readOn() {
        guard !complete, !reading, titles.count >= Self.step, let player = model.queueOf else { return }
        reading = true
        let from = source
        Task {
            defer { reading = false }
            let answer = try? await session.musicQueue(player, titles: Self.step, offset: (from.position ?? 0) + titles.count)
            // the queue went on meanwhile: these titles belong to another count
            guard from == source else { return }
            guard let items = answer?.items else { return }
            titles += items
            complete = items.count < Self.step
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
