import HAPulseKit
import HAPulseUI
import SentinelKit
import SwiftUI

/// The overview's "Sentinel NVR" (web `NvrHomeCard`): the cameras as large stills and the latest events; the symbol is red
/// while a camera is offline or its recording hangs. "Alle anzeigen" opens the page "NVR".
///
/// On the phone the cameras are swiped through, the next one looking in. Beside other cards (`columns`) nothing stays
/// empty: a single camera is two columns wide with its events below, or fills the row with them beside it; several share it.
struct NvrHomeCard: View {
    let client: SentinelClient
    let now: Double
    /// of the overview; one: as on the phone
    let columns: Int
    let onAll: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(SentinelOverviewStore.self) private var sentinel
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var width: CGFloat = 0

    /// How many cameras to keep a place for: before Sentinel answers those of the last time.
    @MainActor static func count(_ sentinel: SentinelOverviewStore) -> Int {
        switch sentinel.phase {
        case .loading: LastOverview.cameras
        case .ready: sentinel.cameras.count
        case .failed: 0
        }
    }

    /// The columns it takes (`HomeGrid.span`).
    @MainActor static func span(_ sentinel: SentinelOverviewStore, columns: Int) -> Int {
        HomeGrid.span("nvr", columns: columns, cameras: count(sentinel), events: sentinel.phase == .loading || !sentinel.recent.isEmpty)
    }

    /// Only the picture of a single camera above other cards gives way.
    @MainActor static func flex(_ sentinel: SentinelOverviewStore) -> CardFlex {
        count(sentinel) == 1 ? .picture(less: Double(NvrLevelPicture.less), more: Double(NvrLevelPicture.more)) : .fixed
    }

    var body: some View {
        let l = model.localizer
        let failed = sentinel.phase == .failed
        VStack(alignment: .leading, spacing: 6) {
            HPCardHead(l.t("nvr.home.title"), icon: "lucide.cctv", link: l.t("nvr.home.viewAll"),
                       iconInk: failed || !SentinelProblems.parts(sentinel.cameras, l).isEmpty ? .redInk : .label2, action: onAll)
            if failed {
                NvrUnreachable(status: sentinel.errorStatus ?? 0)
            } else if sentinel.phase == .ready, sentinel.cameras.isEmpty {
                Text(l.t("nvr.cameras.none")).hpText(.subhead).foregroundStyle(.glas(.label2)).padding(.leading, 4)
            } else if columns > 1 {
                besideCards
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    strip
                    if !sentinel.recent.isEmpty { events }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onChange(of: sentinel.phase == .ready ? sentinel.cameras.count : 0, initial: true) { _, count in
            if count > 0 { LastOverview.keep(cameras: count) }
        }
        .keepsEvents(sentinel)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.nvr.home")
    }

    private var events: some View {
        NvrEventsSection(client: client, events: sentinel.recent, several: sentinel.cameras.count > 1, now: now, place: "home", titled: false)
    }

    // MARK: - On the phone

    /// A single camera has the card's width, several leave room for the next to look in.
    private var tileWidth: CGFloat { sentinel.cameras.count != 1 ? width * 0.92 : width }

    private var strip: some View {
        // the card takes the whole row, so its pictures run to the edge of the screen
        let phone = sizeClass == .compact
        return row(tileWidth, waiting: 2, edge: phone ? 16 : 20, clipped: !phone)
    }

    private func row(_ tile: CGFloat, waiting: Int, edge: CGFloat, clipped: Bool) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 10) {
                if sentinel.phase == .loading {
                    // the place is kept while Sentinel has not answered: nothing below jumps
                    ForEach(0..<waiting, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 26, style: .continuous).fill(.glas(.fill))
                            .frame(width: tile, height: tile * 10 / 16)
                    }
                } else {
                    ForEach(sentinel.cameras) {
                        NvrCameraTile(client: client, camera: $0, now: now, place: "home", pictures: 10).frame(width: tile)
                    }
                }
            }
            .scrollTargetLayout()
        }
        .frame(height: tile * 10 / 16)
        .contentMargins(.horizontal, edge, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        .scrollClipDisabled(!clipped)
        .padding(.horizontal, -edge)
    }

    // MARK: - Beside other cards

    @ViewBuilder private var besideCards: some View {
        let count = Self.count(sentinel), span = Self.span(sentinel, columns: columns)
        if count == 1, columns == 2, span == 2 {
            HStack(spacing: CGFloat(HomeGrid.gap)) {
                picture.aspectRatio(16 / 10, contentMode: .fit)
                Color.clear.aspectRatio(16 / 10, contentMode: .fit)
                    .overlay { NvrEventTiles(client: client, events: sentinel.recent, waiting: sentinel.phase == .loading, now: now, place: "home") }
            }
        } else if count == 1 {
            VStack(alignment: .leading, spacing: 12) {
                NvrLevelPicture { picture }
                if !sentinel.recent.isEmpty { events.fixedSize(horizontal: false, vertical: true) }
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                if count <= 4 {
                    NvrTileGrid(client: client, cameras: sentinel.cameras, now: now, place: "home", columns: count, waiting: count, overColumns: true)
                } else {
                    row(276, waiting: 4, edge: 20, clipped: true)
                }
                if !sentinel.recent.isEmpty { events }
            }
        }
    }

    /// The single camera, as large as its place.
    @ViewBuilder private var picture: some View {
        if let camera = sentinel.cameras.first {
            NvrCameraTile(client: client, camera: camera, now: now, place: "home", pictures: 10, fills: true)
        } else {
            RoundedRectangle(cornerRadius: 26, style: .continuous).fill(.glas(.fill))
        }
    }
}

/// A picture of 16:10, a little lower or higher when the height of its card is named (`OverviewGrid`).
struct NvrLevelPicture: Layout {
    static let less: CGFloat = 60
    static let more: CGFloat = 45

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 440, height: 0)).width, own = width * 10 / 16
        return CGSize(width: width, height: min(own + Self.more, max(own - Self.less, proposal.height ?? own)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        for picture in subviews { picture.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(bounds.size)) }
    }
}

/// "Sentinel NVR" on the security page (web `NvrSecuritySection`): events today and what is wrong, all cameras as small
/// tiles (two in a row on the iPhone, so locks and doors do not move far down), then the latest events.
struct NvrSecuritySection: View {
    let client: SentinelClient
    let now: Double
    let onAll: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(SentinelOverviewStore.self) private var sentinel
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.hpLevel) private var level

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
            // a single camera beside the other cards is as large as its column, its events directly below
            VStack(alignment: .leading, spacing: level && NvrHomeCard.count(sentinel) == 1 ? 12 : 26) {
                if failed {
                    NvrUnreachable(status: sentinel.errorStatus ?? 0)
                } else if sentinel.phase == .ready, sentinel.cameras.isEmpty {
                    Text(l.t("nvr.cameras.none")).hpText(.subhead).foregroundStyle(.glas(.label2)).padding(.leading, 4)
                } else if level, NvrHomeCard.count(sentinel) == 1 {
                    NvrLevelPicture {
                        if let camera = sentinel.cameras.first {
                            NvrCameraTile(client: client, camera: camera, now: now, place: "security", fills: true)
                        } else {
                            RoundedRectangle(cornerRadius: 26, style: .continuous).fill(.glas(.fill))
                        }
                    }
                } else {
                    NvrTileGrid(client: client, cameras: sentinel.cameras, now: now, place: "security", columns: columns(wide), small: true,
                                waiting: sentinel.phase == .loading ? columns(wide) : 0, overColumns: level)
                        .frame(maxWidth: wide && sentinel.cameras.count == 1 ? 440 : .infinity, alignment: .leading)
                }
                if !failed, !sentinel.recent.isEmpty {
                    NvrEventsSection(client: client, events: sentinel.recent, several: sentinel.cameras.count > 1, now: now, place: "security",
                                     titled: !(level && NvrHomeCard.count(sentinel) == 1))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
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
