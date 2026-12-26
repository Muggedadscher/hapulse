import HAPulseKit
import HAPulseUI
import SentinelKit
import SwiftUI

/// The overview's "Sentinel NVR" (web `NvrHomeCard`): the cameras as large stills to swipe through, the next one looking
/// in, below them the latest events; the symbol is red while a camera is offline or its recording hangs. "Alle anzeigen"
/// opens the page "NVR".
struct NvrHomeCard: View {
    let client: SentinelClient
    let now: Double
    let onAll: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(SentinelOverviewStore.self) private var sentinel
    @Environment(HomeSession.self) private var session
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.pageGrid) private var grid
    @State private var width: CGFloat = 0

    /// The card takes the whole row, so its pictures run to the edge of the screen; beside another card they end at its own.
    private var fillsRow: Bool {
        sizeClass == .compact || HomeGrid.span("nvr", stored: session.settings.customization["homeSectionSpans"]) >= grid.columns
    }

    var body: some View {
        let l = model.localizer
        let phone = sizeClass == .compact
        let failed = sentinel.phase == .failed
        VStack(alignment: .leading, spacing: 6) {
            HPCardHead(l.t("nvr.home.title"), icon: "lucide.cctv", link: l.t("nvr.home.viewAll"),
                       iconInk: failed || !SentinelProblems.parts(sentinel.cameras, l).isEmpty ? .redInk : .label2, action: onAll)
            if failed {
                NvrUnreachable(status: sentinel.errorStatus ?? 0)
            } else if sentinel.phase == .ready, sentinel.cameras.isEmpty {
                Text(l.t("nvr.cameras.none")).hpText(.subhead).foregroundStyle(.glas(.label2)).padding(.leading, 4)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    tiles(phone: phone)
                    if !sentinel.recent.isEmpty {
                        NvrEventsSection(client: client, events: sentinel.recent, several: sentinel.cameras.count > 1, now: now,
                                         place: "home", titled: false, bleeds: fillsRow)
                    }
                }
                .hpCapped()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.nvr.home")
    }

    /// A single camera has the card's width (the iPad's a sensible one), several leave room for the next to look in.
    private var tileWidth: CGFloat {
        let several = sentinel.cameras.count != 1
        return width < 600 ? (several ? width * 0.92 : width) : (several ? 276 : 440)
    }

    private func tiles(phone: Bool) -> some View {
        let edge: CGFloat = !fillsRow ? 0 : phone ? 16 : 20
        return ScrollView(.horizontal) {
            LazyHStack(spacing: 10) {
                if sentinel.phase == .loading {
                    // the place is kept while Sentinel has not answered: nothing below jumps
                    ForEach(0..<(phone ? 2 : 4), id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 26, style: .continuous).fill(.glas(.fill))
                            .frame(width: tileWidth, height: tileWidth * 10 / 16)
                    }
                } else {
                    ForEach(sentinel.cameras) {
                        NvrCameraTile(client: client, camera: $0, now: now, place: "home", pictures: 10).frame(width: tileWidth)
                    }
                }
            }
            .scrollTargetLayout()
        }
        .frame(height: tileWidth * 10 / 16)
        .contentMargins(.horizontal, edge, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .scrollClipDisabled(phone)
        .padding(.horizontal, -edge)
    }
}

/// "Sentinel NVR" on the security page (web `NvrSecuritySection`): events today and what is wrong, all cameras as small
/// tiles (two in a row on the iPhone, so locks and doors do not move far down), then the latest events.
struct NvrSecuritySection: View {
    let client: SentinelClient
    let now: Double
    let onAll: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.pageGrid) private var grid
    @Environment(SentinelOverviewStore.self) private var sentinel
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let l = model.localizer
        let wide = sizeClass == .regular && !typeSize.isAccessibilitySize
        let failed = sentinel.phase == .failed
        let problems = SentinelProblems.parts(sentinel.cameras, l)
        let meta = failed ? nil : sentinel.stats.map { note($0, problems, l) }
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                HPCardHead(l.t("nvr.home.title"), icon: "lucide.cctv", link: l.t("nvr.home.viewAll"),
                           iconInk: failed || !problems.isEmpty ? .redInk : .label2, note: wide ? meta : nil, action: onAll)
                if !wide, let meta {
                    meta.hpText(.footnote).foregroundStyle(.glas(.label2)).padding(.leading, 4)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("hp.nvr.security.note")
                }
            }
            VStack(alignment: .leading, spacing: 26) {
                if failed {
                    NvrUnreachable(status: sentinel.errorStatus ?? 0)
                } else if sentinel.phase == .ready, sentinel.cameras.isEmpty {
                    Text(l.t("nvr.cameras.none")).hpText(.subhead).foregroundStyle(.glas(.label2)).padding(.leading, 4)
                } else {
                    NvrTileGrid(client: client, cameras: sentinel.cameras, now: now, place: "security", columns: columns(wide), small: true,
                                waiting: sentinel.phase == .loading ? columns(wide) : 0)
                        .frame(maxWidth: wide && sentinel.cameras.count == 1 ? 440 : .infinity, alignment: .leading)
                }
                if !failed, !sentinel.recent.isEmpty {
                    NvrEventsSection(client: client, events: sentinel.recent, several: sentinel.cameras.count > 1, now: now, place: "security",
                                     bleeds: !wide || SecurityPage.span("nvr", stored: session.settings.customization["securitySectionSpans"]) >= grid.columns)
                }
            }
            .hpCapped()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.nvr.security")
    }

    private func columns(_ wide: Bool) -> Int {
        let n = sentinel.phase == .loading ? 4 : sentinel.cameras.count
        if typeSize.isAccessibilitySize || n == 1 { return 1 }
        return wide ? min(max(n, 2), 4) : 2
    }

    /// "11 Ereignisse heute · 1 Kamera offline", what is wrong in red.
    private func note(_ stats: SentinelStats, _ problems: [String], _ l: Localizer) -> Text {
        let today = Text(verbatim: l.t("glas.nvr.eventsToday", ["count": .number(Double(stats.eventsToday))]))
        guard !problems.isEmpty else { return today }
        let wrong = Text(verbatim: problems.joined(separator: " · ")).fontWeight(.semibold).foregroundStyle(.glas(.redInk))
        return Text("\(today) · \(wrong)")
    }
}

/// The cameras an admin gave this room (web `NvrRoomCameras`), as on the page "NVR".
struct NvrRoomCameras: View {
    let client: SentinelClient
    let ids: [String]
    let columns: Int
    @Environment(SentinelOverviewStore.self) private var sentinel

    var body: some View {
        if sentinel.phase == .failed {
            NvrUnreachable(status: sentinel.errorStatus ?? 0)
        } else {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                NvrTileGrid(client: client, cameras: sentinel.cameras.filter { ids.contains($0.id) },
                            now: max(context.date, Date.now).timeIntervalSince1970 * 1000, place: "room", columns: columns,
                            waiting: sentinel.phase == .loading ? ids.count : 0)
            }
        }
    }

    /// The room's cameras: those Sentinel has; before its answer the ones assigned, so the section keeps its place.
    @MainActor static func ids(_ room: String, _ sentinel: SentinelOverviewStore, _ session: HomeSession) -> [String] {
        let assigned = SentinelRooms.assigned(session.settings.customization)
        return sentinel.phase == .ready ? SentinelRooms.cameras(sentinel.cameras, in: room, assigned: assigned).map(\.id)
            : assigned.filter { $0.value == .some(room) }.map(\.key).sorted()
    }
}
