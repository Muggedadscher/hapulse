import HAPulseKit
import HAPulseUI
import SentinelKit
import SwiftUI

// What shows cameras on several pages: the overview, the rooms, "Sicherheit" and "NVR" itself. They share the figures
// of one `SentinelOverviewStore` per window; the page in front keeps them fresh (`followsSentinel`).

extension CameraMoment {
    /// What the camera page grows out of: the camera's tile, or the event's picture, on the page it was tapped.
    var zoomID: String { "nvr.\(place).\(camera)" + (event.map { ".\($0)" } ?? "") }
}

extension View {
    /// Asks Sentinel for new figures at once and then every `seconds`, as long as this page shows.
    func followsSentinel(every seconds: Double) -> some View { modifier(SentinelFollower(seconds: seconds)) }
}

private struct SentinelFollower: ViewModifier {
    let seconds: Double
    @Environment(HomeSession.self) private var session
    @Environment(SentinelOverviewStore.self) private var sentinel

    func body(content: Content) -> some View {
        let client = NvrAccess.client(session)
        content.task(id: client.map { $0.base + "|" + $0.token }) {
            if let client { await sentinel.run(client, every: seconds) }
        }
    }
}

/// A section's title on the page "NVR": the bare 18-point symbol and the title, as on the other pages.
struct NvrHead: View {
    let icon: String
    let title: String

    var body: some View {
        HStack(spacing: 8) {
            HPIcon(icon, size: 18, strokeWidth: 2).foregroundStyle(.glas(.label2)).accessibilityHidden(true)
            HPWordText(title, style: .title3, lineLimit: 2).foregroundStyle(.glas(.label)).accessibilityAddTraits(.isHeader)
        }
        .padding(.leading, 4)
    }
}

/// No answer from Sentinel, in one line where the cameras would be.
struct NvrUnreachable: View {
    let status: Int
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            HPIcon("lucide.wifi-off", size: 15, strokeWidth: 2).accessibilityHidden(true)
            Text(SentinelText.problem(status, model.localizer)).fixedSize(horizontal: false, vertical: true)
        }
        .hpText(.subhead).foregroundStyle(.glas(.label2))
        .padding(.leading, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hp.nvr.unreachable")
    }
}

// MARK: - Cameras

/// Camera tiles in `columns`; while Sentinel has not answered yet, as many grey ones as `waiting` says.
struct NvrTileGrid: View {
    let client: SentinelClient
    let cameras: [SentinelCamera]
    let now: Double
    let place: String
    let columns: Int
    var small = false
    var waiting = 0
    /// Two over two columns of cards: the gap between those, so that the edges meet.
    var overColumns = false

    var body: some View {
        let gap: CGFloat = overColumns && columns == 2 ? CGFloat(HomeGrid.gap) : small ? 10 : 12
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap), count: max(1, columns)), spacing: gap) {
            if cameras.isEmpty {
                ForEach(0..<waiting, id: \.self) { _ in
                    HPGrey(RoundedRectangle(cornerRadius: small ? 18 : 26, style: .continuous))
                        .aspectRatio(16 / 10, contentMode: .fit)
                        .accessibilityHidden(true)
                }
            }
            ForEach(cameras) { NvrCameraTile(client: client, camera: $0, now: now, place: place, small: small) }
        }
    }
}

/// A camera's still with a clear glass capsule on it (dot, name, state) and today's events at the bottom. A tap opens
/// the camera's page, which grows out of the tile. `small` ("Sicherheit"): the capsule names only a problem, the events
/// stand without their time.
struct NvrCameraTile: View {
    let client: SentinelClient
    let camera: SentinelCamera
    let now: Double
    let place: String
    var small = false
    /// seconds between two stills
    var pictures: Double = 5
    /// as large as its place instead of 16:10
    var fills = false
    @Environment(AppModel.self) private var model
    @Environment(WindowNav.self) private var nav

    var body: some View {
        let l = model.localizer
        let moment = CameraMoment(camera: camera.id, place: place)
        let state = small ? camera.shortProblem(l) : camera.stateText(l)
        let today = small ? camera.eventsText(l) : camera.todayText(now: now, l)
        let shape = RoundedRectangle(cornerRadius: small ? 18 : 26, style: .continuous)
        let style: HPText = small ? .footnote : .subhead
        Button { nav.openCamera(moment) } label: {
            still
                .overlay(alignment: .top) { shade(0.35, height: small ? 52 : 76, from: .top) }
                .overlay(alignment: .bottom) { shade(0.6, height: small ? 56 : 90, from: .bottom) }
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 6) {
                        if camera.recordingState != .off { NvrLiveDot(state: camera.recordingState) }
                        Text(verbatim: state.map { "\(camera.name) · \($0)" } ?? camera.name).lineLimit(1)
                    }
                    .hpText(style, weight: .semibold)
                    .padding(.leading, small ? 8 : 12).padding(.trailing, small ? 10 : 14)
                    .frame(minHeight: small ? 26 : 32)
                    .hpGlass(.clear, in: Capsule())
                    .padding(small ? 8 : 12)
                }
                .overlay(alignment: .bottomLeading) {
                    Text(verbatim: today).hpText(style, weight: .semibold).monospacedDigit().hpCounting(today).lineLimit(1)
                        .padding(.horizontal, small ? 12 : 16).padding(.bottom, small ? 10 : 14)
                }
                .foregroundStyle(.glas(.onMedia))
                .clipShape(shape)
                .contentShape(shape)
        }
        .buttonStyle(HPPressButtonStyle(scale: 0.98))
        .hpZoomSource(moment.zoomID)
        .accessibilityLabel([camera.name, camera.stateText(l), today].compactMap(\.self).joined(separator: ", "))
        .accessibilityIdentifier("hp.nvr.camera.\(camera.id)")
    }

    @ViewBuilder private var still: some View {
        let still = NvrStill(client: client, camera: camera, every: pictures)
        if fills { still } else { still.aspectRatio(16 / 10, contentMode: .fit) }
    }

    /// The text on the picture stays readable on any picture.
    private func shade(_ strength: Double, height: CGFloat, from edge: VerticalEdge) -> some View {
        LinearGradient(colors: [.black.opacity(strength), .clear], startPoint: edge == .top ? .top : .bottom, endPoint: edge == .top ? .bottom : .top)
            .frame(height: height)
            .allowsHitTesting(false)
    }
}

// MARK: - Events

/// The events of the last 24 hours as pictures to swipe through, newest first: time (before today with its day), what it
/// was, and which camera. A tap opens the recording there; a long press shows the whole picture first. The
/// strip runs to the edges of the screen: its card takes the whole row.
struct NvrEventsSection: View {
    let client: SentinelClient
    let events: [SentinelRecentEvent]
    let several: Bool
    let now: Double
    let place: String
    var titled = true
    /// Sentinel has not answered yet: grey pictures
    var waiting = false
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let edge: CGFloat = sizeClass == .compact ? 16 : 20
        VStack(alignment: .leading, spacing: 10) {
            if titled { NvrHead(icon: "lucide.zap", title: model.localizer.t("nvr.events.title")) }
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 10) {
                    if waiting {
                        ForEach(0..<8, id: \.self) { _ in
                            VStack(alignment: .leading, spacing: 0) {
                                HPGrey(RoundedRectangle(cornerRadius: 16, style: .continuous)).frame(width: 150, height: 112)
                                Text(verbatim: "08:08").hpText(.subhead).valueToCome(true).padding(.top, 6)
                                Text(verbatim: "Person").hpText(.footnote).valueToCome(true)
                            }
                        }
                        .accessibilityHidden(true)
                    }
                    ForEach(events, id: \.stripID) { NvrEventItem(client: client, event: $0, several: several, now: now, place: place) }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, edge, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .scrollClipDisabled(sizeClass == .compact) // the iPad's row ends at the edge of its page: a sidebar or a window stands beside it
            .padding(.horizontal, -edge)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.nvr.events")
    }
}

extension View {
    /// Whether there are events, for their place on the cameras' page the next time.
    func keepsEvents(_ sentinel: SentinelOverviewStore) -> some View {
        onChange(of: sentinel.phase == .ready ? !sentinel.recent.isEmpty : nil, initial: true) { _, seen in
            if let seen { LastOverview.keep(events: seen) }
        }
    }

    /// How many cameras there are, for their places the next time.
    func keepsCameras(_ sentinel: SentinelOverviewStore) -> some View {
        onChange(of: sentinel.phase == .ready ? sentinel.cameras.count : 0, initial: true) { _, count in
            if count > 0 { LastOverview.keep(cameras: count) }
        }
    }
}

/// The latest events beside a single camera, as many as fill the place without a gap: six in two rows, else fewer.
struct NvrEventTiles: View {
    let client: SentinelClient
    let events: [SentinelRecentEvent]
    let waiting: Bool
    let now: Double
    let place: String

    var body: some View {
        let count = waiting ? 6 : events.count
        let (rows, columns) = count >= 6 ? (2, 3) : count >= 4 ? (2, 2) : count >= 2 ? (1, 2) : (1, 1)
        VStack(spacing: 10) {
            ForEach(0..<rows, id: \.self) { row in
                HStack(spacing: 10) {
                    ForEach(row * columns..<(row + 1) * columns, id: \.self) { i in
                        if waiting {
                            HPGrey(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        } else if events.indices.contains(i) {
                            // by the event, not by its place: a new one must not show the old one's picture
                            NvrEventItem(client: client, event: events[i], several: false, now: now, place: place, fills: true).id(events[i].stripID)
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.nvr.events")
    }
}

private extension SentinelRecentEvent {
    var stripID: String { "\(camera)-\(ts)" }
}

private struct NvrEventItem: View {
    let client: SentinelClient
    let event: SentinelRecentEvent
    let several: Bool
    let now: Double
    let place: String
    /// as large as its place, the time on the picture (beside the camera)
    var fills = false
    @Environment(AppModel.self) private var model
    @Environment(WindowNav.self) private var nav

    var body: some View {
        let l = model.localizer
        let locale = Locale(identifier: l.locale.rawValue)
        let time = Date(timeIntervalSince1970: event.ts / 1000).formatted(Date.FormatStyle(locale: locale).hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits))
        let day = SentinelText.dayPrefix(event.ts, now: now, locale: locale)
        let what = event.label(l) + (several ? " · \(event.cameraName)" : "")
        let moment = CameraMoment(camera: event.camera, at: event.playTs, event: event.ts, place: place)
        let when = HStack(spacing: 4) {
            if let day { Text(verbatim: day).foregroundStyle(fills ? .glas(.onMedia) : .glas(.label2)) }
            Text(verbatim: time).fontWeight(.semibold).monospacedDigit().foregroundStyle(fills ? .glas(.onMedia) : .glas(.label))
        }
        Button { nav.openCamera(moment) } label: {
            if fills {
                NvrEventPicture(client: client, camera: event.camera, ts: event.ts)
                    .overlay(alignment: .bottom) {
                        LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom).frame(height: 44)
                    }
                    .overlay(alignment: .bottomLeading) {
                        when.hpText(.footnote).lineLimit(1).minimumScaleFactor(0.8).padding(.horizontal, 10).padding(.bottom, 7)
                    }
                    .clipShape(.rect(cornerRadius: 16, style: .continuous))
                    .contentShape(Rectangle())
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    NvrEventPicture(client: client, camera: event.camera, ts: event.ts)
                        .frame(width: 150, height: 112)
                        .clipShape(.rect(cornerRadius: 16, style: .continuous))
                    when.hpText(.subhead).padding(.top, 6)
                    Text(verbatim: what).hpText(.footnote).foregroundStyle(.glas(.label2))
                }
                .lineLimit(1)
                .frame(width: 150, alignment: .leading)
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(HPPressButtonStyle())
        .hpZoomSource(moment.zoomID)
        .contextMenu {
            MenuEntry(l.t("nvr.player.play"), "play") { nav.openCamera(moment) }
        } preview: {
            NvrEventPicture(client: client, camera: event.camera, ts: event.ts, large: true).frame(width: 340, height: 255)
        }
        .accessibilityLabel([[day, time].compactMap(\.self).joined(separator: " "), event.label(l), several ? event.cameraName : nil].compactMap(\.self).joined(separator: ", "))
        .accessibilityIdentifier("hp.nvr.event")
    }
}
