import SwiftUI
import HAPulseKit
import HAPulseUI

/// What changed last (web `ActivityCard` in Glas), on the overview and on the system page: each device with what happened
/// and when. A tap opens the device (the web's rows open nothing).
struct ActivityCard: View {
    let items: [RecentActivity.Item]
    let now: Date
    /// The head's link ("Details"); nil = the title itself leads on.
    var link: String?
    /// `card` on the system page (see `RecentActivityList`).
    var surface: GlasColor = .group
    let onOpen: () -> Void
    @Environment(AppModel.self) private var model

    @MainActor static func items(_ session: HomeSession, _ l: Localizer, limit: Int = 5) -> [RecentActivity.Item] {
        RecentActivity.list(Array(session.visibleEntities.values), l, session.stateTranslations, limit: limit,
                            name: { session.settings.ownName($0.entityId) ?? $0.friendlyName },
                            hasCamera: { e in session.registries.map { RecentActivity.hasCamera(e.entityId, $0) } ?? false })
    }

    var body: some View {
        let l = model.localizer
        VStack(alignment: .leading, spacing: 6) {
            HPCardHead(l.t("home.activity.title"), icon: "lucide.activity", link: link, action: onOpen)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("hp.activity.head")
            RecentActivityList(items: items, now: now, surface: surface)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.activity")
    }
}

/// The changes as rows. One that happens while the list is on screen slides in at the top and glows for a moment.
struct RecentActivityList: View {
    let items: [RecentActivity.Item]
    let now: Date
    /// Under a heading that says the day.
    var underDay = false
    /// `card` beside cards on a page: in the dark `group` is lighter than they are.
    var surface: GlasColor = .group
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var fresh: Set<RecentActivity.Change> = []

    var body: some View {
        let changes = items.map(\.change)
        VStack(spacing: 0) {
            ForEach(items, id: \.change) { item in
                RecentActivityRow(item: item, now: now, underDay: underDay, glows: fresh.contains(item.change), surface: surface)
                    .overlay(alignment: .top) {
                        if item.id != items.first?.id {
                            Rectangle().fill(.glas(.sep)).frame(height: 0.5).padding(.leading, 60).accessibilityHidden(true)
                        }
                    }
                    .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
            }
        }
        .hpAnimation(HPMotion.smooth, value: changes)
        .hpCapped()
        .background(.glas(surface), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .onChange(of: changes) { old, new in
            // a whole new list (connected anew) is no news
            guard !reduceMotion, new.contains(where: old.contains) else { return }
            let added = Set(new.prefix { !old.contains($0) })
            guard !added.isEmpty else { return }
            fresh.formUnion(added)
            Task {
                try? await Task.sleep(for: .seconds(1.4))
                withAnimation(.easeOut(duration: 0.8)) { fresh.subtract(added) }
            }
        }
    }
}

private struct RecentActivityRow: View {
    let item: RecentActivity.Item
    let now: Date
    let underDay: Bool
    let glows: Bool
    let surface: GlasColor
    @Environment(AppModel.self) private var model
    @Environment(WindowNav.self) private var nav

    var body: some View {
        let l = model.localizer
        let source = "activity.\(item.id)"
        let time = RecentActivity.when(item.at, l, now: now, underDay: underDay)
        Button { nav.showDetail(item.id, from: source) } label: {
            HPListRow(item.name, subtitle: item.text, icon: item.symbol, minHeight: 56) {
                Text(verbatim: time).hpText(.subhead).monospacedDigit().foregroundStyle(.glas(.label2))
                    .accessibilityLabel(time.first?.isNumber == true ? l.t("home.activity.atTimeAria", ["time": .text(time)]) : time)
            }
            .background { Rectangle().fill(.accentPart(.accentSoft)).opacity(glows ? 1 : 0) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hpPointer(.row)
        .hpMenuRow(on: surface)
        .hpZoomSource(source)
        .entityMenu(item.id, source: source)
        .accessibilityIdentifier("hp.activity.\(item.id)")
    }
}
