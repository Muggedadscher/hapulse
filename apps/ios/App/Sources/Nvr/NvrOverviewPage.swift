import HAPulseKit
import HAPulseUI
import SentinelKit
import SwiftUI

extension CameraMoment {
    /// What the camera page grows out of: the camera's tile, or the event's picture.
    var zoomID: String { event.map { "nvr.\(camera).\($0)" } ?? "nvr.\(camera)" }
}

/// The page "NVR" (web `NvrOverviewPage`, Glas): the tafel with the state of the cameras, the cameras with a still
/// every 5 s, the latest events, the events per hour and the storage. New figures every 10 s while the page shows. A
/// camera's tile grows into its page; an event opens the recording at its moment. Not set up, not reachable or old
/// figures: the page says so. Assigning rooms and setting Sentinel up come with their stage.
struct NvrOverviewPage: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var store = SentinelOverviewStore()
    /// Tapped "Erneut versuchen": a new round at once.
    @State private var attempt = 0

    var body: some View {
        let l = model.localizer
        let client = NvrAccess.client(session)
        PageScroll {
            if let client {
                content(client, l)
            } else {
                HPCard {
                    ChipWindowEmpty(icon: "lucide.cctv", title: l.t("nvr.title"), text: l.t("globalSettings.nvr.notSetUp"))
                }
                .accessibilityIdentifier("hp.nvr.notSetUp")
            }
        }
        .toolbar {
            if let client, let entry = URL(string: client.entryURL) {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Link(destination: entry) { Label(l.t("nvr.open"), systemImage: "arrow.up.forward.square") }
                    } label: {
                        Label(l.t("glas.headerMenu.label"), systemImage: "ellipsis")
                    }
                    .accessibilityIdentifier("hp.nvr.menu")
                }
            }
        }
        .refreshable { [store] in if let client { await Task { await store.refresh(client) }.value } }
        .task(id: Round(sentinel: client.map { $0.base + "|" + $0.token }, attempt: attempt)) {
            if let client { await store.run(client) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.nvr")
    }

    private struct Round: Equatable {
        let sentinel: String?
        let attempt: Int
    }

    @ViewBuilder
    private func content(_ client: SentinelClient, _ l: Localizer) -> some View {
        switch store.phase {
        case .loading:
            LoadingCard().accessibilityLabel(l.t("nvr.loading"))
        case .failed:
            problem(l)
        case .ready:
            if let stats = store.stats {
                // "vor 4 min" runs on between two answers
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    let now = max(context.date, Date.now).timeIntervalSince1970 * 1000
                    VStack(alignment: .leading, spacing: 26) {
                        VStack(alignment: .leading, spacing: 12) {
                            if store.stale {
                                HStack(spacing: 6) {
                                    HPIcon("lucide.wifi-off", size: 15, strokeWidth: 2).accessibilityHidden(true)
                                    Text(l.t("nvr.error.stale"))
                                }
                                .hpText(.subhead).foregroundStyle(.glas(.label2))
                                .accessibilityElement(children: .combine)
                                .accessibilityIdentifier("hp.nvr.stale")
                            }
                            NvrTafelCard(tafel: SentinelTafel(cameras: store.cameras, stats: stats, now: now, l))
                        }
                        NvrCamerasSection(client: client, cameras: store.cameras, now: now)
                        if !store.recent.isEmpty {
                            NvrEventsSection(client: client, events: store.recent, several: store.cameras.count > 1, now: now)
                        }
                        let layout = sizeClass == .regular && !typeSize.isAccessibilitySize
                            ? AnyLayout(HStackLayout(alignment: .top, spacing: 12)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 26))
                        layout {
                            NvrHistogramCard(buckets: store.histogram, now: now)
                            NvrStorageCard(stats: stats, now: now)
                        }
                    }
                }
            }
        }
    }

    private func problem(_ l: Localizer) -> some View {
        HPCard {
            VStack(spacing: 8) {
                HPIcon("lucide.wifi-off", size: 32, strokeWidth: 1.5).foregroundStyle(.glas(.label3)).accessibilityHidden(true)
                Text(l.t("nvr.error.title")).hpText(.headline).foregroundStyle(.glas(.label))
                Text(SentinelText.problem(store.errorStatus ?? 0, l)).hpText(.subhead).foregroundStyle(.glas(.label2))
                Button { attempt += 1 } label: {
                    Text(l.t("nvr.error.retry")).font(.hp(.headline)).frame(minHeight: 30).padding(.horizontal, 12)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(AccentStyle(.prominent))
                .foregroundStyle(.accentPart(.onProminent))
                .padding(.top, 8)
                .accessibilityIdentifier("hp.nvr.retry")
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.nvr.error")
    }
}

/// A section's title on this page: the bare 18-point symbol and the title, as on the other pages.
private struct NvrHead: View {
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

// MARK: - Tafel

/// The state of the cameras in words, then events today, recordings running, storage used and how far back it reaches;
/// four in a row on the iPad, two on the iPhone, one with the accessibility text sizes.
private struct NvrTafelCard: View {
    let tafel: SentinelTafel
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HPCard {
            VStack(alignment: .leading, spacing: 12) {
                head
                figures
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.nvr.tafel")
    }

    private func ink(_ tone: SentinelTafel.Tone) -> AnyShapeStyle {
        switch tone {
        case .none: AnyShapeStyle(.glas(.label))
        case .ok: AnyShapeStyle(.glas(.greenInk))
        case .warn: AnyShapeStyle(.glas(.warnInk))
        case .danger: AnyShapeStyle(.glas(.redInk))
        }
    }

    private var head: some View {
        let ok = tafel.tone == .ok
        return HStack(spacing: 12) {
            HPIcon("lucide.cctv", size: 28, strokeWidth: 1.75)
                .foregroundStyle(ink(tafel.tone))
                .frame(width: 56, height: 56)
                .background(ok ? AnyShapeStyle(.glas(.greenSoft)) : AnyShapeStyle(.glas(.redSoft)), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: "Sentinel NVR").hpText(.footnote).foregroundStyle(.glas(.label2))
                // a line breaks between the problems, not inside one
                HPFlow(spacing: 0) {
                    ForEach(tafel.parts.indices, id: \.self) { i in
                        Text(verbatim: tafel.parts[i] + (i < tafel.parts.count - 1 ? " · " : ""))
                    }
                }
                .hpText(.title2)
                // red words only for a problem; "alles gut" is told by the green circle
                .foregroundStyle(ok ? AnyShapeStyle(.glas(.label)) : ink(tafel.tone))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hp.nvr.state")
    }

    private var figures: some View {
        let columns = typeSize.isAccessibilitySize ? 1 : sizeClass == .regular ? 4 : 2
        let items = tafel.figures
        let rows = stride(from: 0, to: items.count, by: columns).map { Array(items[$0..<min($0 + columns, items.count)]) }
        return VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(rows[r]) { f in
                        cell(f)
                            .overlay(alignment: .leading) { if f.id != rows[r][0].id { Rectangle().fill(.glas(.sep)).frame(width: 0.5) } }
                    }
                }
                .overlay(alignment: .top) { if r > 0 { Rectangle().fill(.glas(.sep)).frame(height: 0.5) } }
            }
        }
        .padding(.horizontal, -4)
    }

    private func cell(_ f: SentinelTafel.Figure) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                HPIcon(f.icon, size: 15, strokeWidth: 2).accessibilityHidden(true)
                Text(verbatim: f.label).lineLimit(1).minimumScaleFactor(0.8)
            }
            .hpText(.footnote, weight: .semibold).foregroundStyle(.glas(.label2))
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(verbatim: f.value).hpText(.title2).monospacedDigit().foregroundStyle(ink(f.tone)).hpCounting(f.value)
                if let unit = f.unit { Text(verbatim: unit).hpText(.headline).foregroundStyle(.glas(.label2)) }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 8))
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hp.nvr.figure.\(f.id)")
    }
}

// MARK: - Cameras

/// Per camera a large still with a clear glass capsule on it (dot, name, state) and today's events at the bottom; one
/// below the other on the iPhone, two in a row on the iPad. A tap opens the camera's page, which grows out of the tile.
private struct NvrCamerasSection: View {
    let client: SentinelClient
    let cameras: [SentinelCamera]
    let now: Double
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let l = model.localizer
        let columns = sizeClass == .regular && cameras.count > 1 ? 2 : 1
        VStack(alignment: .leading, spacing: 10) {
            NvrHead(icon: "lucide.cctv", title: l.t("nvr.cameras.title"))
            if cameras.isEmpty {
                Text(l.t("nvr.cameras.none")).hpText(.subhead).foregroundStyle(.glas(.label2)).padding(.leading, 4)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columns), spacing: 12) {
                    ForEach(cameras) { NvrCameraTile(client: client, camera: $0, now: now) }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.nvr.cameras")
    }
}

struct NvrCameraTile: View {
    let client: SentinelClient
    let camera: SentinelCamera
    let now: Double
    @Environment(AppModel.self) private var model
    @Environment(WindowNav.self) private var nav

    var body: some View {
        let l = model.localizer
        let moment = CameraMoment(camera: camera.id)
        let state = camera.stateText(l)
        let today = camera.todayText(now: now, l)
        Button { nav.openCamera(moment) } label: {
            NvrStill(client: client, camera: camera)
                .aspectRatio(16 / 10, contentMode: .fit)
                .overlay(alignment: .top) { shade(0.35, height: 76, from: .top) }
                .overlay(alignment: .bottom) { shade(0.6, height: 90, from: .bottom) }
                .overlay(alignment: .topLeading) {
                    HStack(spacing: 6) {
                        if camera.recordingState != .off { NvrLiveDot(state: camera.recordingState) }
                        Text(verbatim: state.map { "\(camera.name) · \($0)" } ?? camera.name).lineLimit(1)
                    }
                    .hpText(.subhead, weight: .semibold)
                    .padding(.leading, 12).padding(.trailing, 14)
                    .frame(minHeight: 32)
                    .hpGlass(.clear, in: Capsule())
                    .padding(12)
                }
                .overlay(alignment: .bottomLeading) {
                    Text(verbatim: today).hpText(.subhead, weight: .semibold).monospacedDigit().hpCounting(today).lineLimit(1)
                        .padding(.horizontal, 16).padding(.bottom, 14)
                }
                .foregroundStyle(.glas(.onMedia))
                .clipShape(.rect(cornerRadius: 26, style: .continuous))
                .contentShape(.rect(cornerRadius: 26, style: .continuous))
        }
        .buttonStyle(HPPressButtonStyle(scale: 0.98))
        .hpZoomSource(moment.zoomID)
        .accessibilityLabel([camera.name, state, today].compactMap(\.self).joined(separator: ", "))
        .accessibilityIdentifier("hp.nvr.camera.\(camera.id)")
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
/// was, and which camera. A tap opens the recording there; a long press shows the whole picture first.
private struct NvrEventsSection: View {
    let client: SentinelClient
    let events: [SentinelRecentEvent]
    let several: Bool
    let now: Double
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let edge: CGFloat = sizeClass == .compact ? 16 : 20
        VStack(alignment: .leading, spacing: 10) {
            NvrHead(icon: "lucide.zap", title: model.localizer.t("nvr.events.title"))
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 10) {
                    ForEach(events, id: \.stripID) { NvrEventItem(client: client, event: $0, several: several, now: now) }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, edge, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .padding(.horizontal, -edge)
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
    @Environment(AppModel.self) private var model
    @Environment(WindowNav.self) private var nav

    var body: some View {
        let l = model.localizer
        let locale = Locale(identifier: l.locale.rawValue)
        let time = Date(timeIntervalSince1970: event.ts / 1000).formatted(Date.FormatStyle(locale: locale).hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits))
        let day = SentinelText.dayPrefix(event.ts, now: now, locale: locale)
        let what = event.label(l) + (several ? " · \(event.cameraName)" : "")
        let moment = CameraMoment(camera: event.camera, at: event.playTs, event: event.ts)
        Button { nav.openCamera(moment) } label: {
            VStack(alignment: .leading, spacing: 0) {
                NvrEventPicture(client: client, camera: event.camera, ts: event.ts)
                    .frame(width: 150, height: 112)
                    .clipShape(.rect(cornerRadius: 16, style: .continuous))
                HStack(spacing: 4) {
                    if let day { Text(verbatim: day).foregroundStyle(.glas(.label2)) }
                    Text(verbatim: time).fontWeight(.semibold).monospacedDigit().foregroundStyle(.glas(.label))
                }
                .hpText(.subhead)
                .padding(.top, 6)
                Text(verbatim: what).hpText(.footnote).foregroundStyle(.glas(.label2))
            }
            .lineLimit(1)
            .frame(width: 150, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(HPPressButtonStyle())
        .hpZoomSource(moment.zoomID)
        .contextMenu {
            Button(l.t("nvr.player.play"), systemImage: "play") { nav.openCamera(moment) }
        } preview: {
            NvrEventPicture(client: client, camera: event.camera, ts: event.ts, large: true).frame(width: 340, height: 255)
        }
        .accessibilityLabel([[day, time].compactMap(\.self).joined(separator: " "), event.label(l), several ? event.cameraName : nil].compactMap(\.self).joined(separator: ", "))
        .accessibilityIdentifier("hp.nvr.event")
    }
}

// MARK: - Events per hour

/// Today's events per hour of the day, the current hour marked.
private struct NvrHistogramCard: View {
    let buckets: [Int]
    let now: Double
    @Environment(AppModel.self) private var model

    var body: some View {
        let l = model.localizer
        let values = (0..<24).map { $0 < buckets.count ? buckets[$0] : 0 }
        let top = Double(max(1, values.max() ?? 1))
        let hour = Calendar.current.component(.hour, from: Date(timeIntervalSince1970: now / 1000))
        VStack(alignment: .leading, spacing: 10) {
            NvrHead(icon: "lucide.chart-column", title: l.t("nvr.histogram.title"))
            HPCard {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .bottom, spacing: 3) {
                        ForEach(0..<24, id: \.self) { h in
                            ZStack(alignment: .bottom) {
                                UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4)
                                    .fill(h == hour ? AnyShapeStyle(.glas(.fill)) : AnyShapeStyle(.clear))
                                UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4)
                                    .fill(.accentPart(.prominent))
                                    .frame(maxWidth: 14)
                                    .frame(height: 150 * Double(values[h]) / top)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: 150)
                    .hpAnimation(HPMotion.snappy, value: values)
                    .overlay(alignment: .bottom) { Rectangle().fill(.glas(.sepStrong)).frame(height: 1) }
                    marks(l)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(l.t("nvr.histogram.title"))
            .accessibilityValue(values.indices.filter { values[$0] > 0 }.map { "\(hourText($0, l)): \(values[$0])" }.joined(separator: ", "))
            .accessibilityIdentifier("hp.nvr.histogram")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 0, 6, 12, "18 Uhr" under their columns, like the energy page's day (a 12-hour clock: "6 AM").
    private func marks(_ l: Localizer) -> some View {
        HStack(spacing: 0) {
            ForEach([0, 6, 12, 18], id: \.self) { h in
                Text(verbatim: h == 18 || twelveHours(l) ? hourText(h, l) : String(h))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .hpText(.caption1).foregroundStyle(.glas(.label2)).lineLimit(1).minimumScaleFactor(0.7)
    }

    private func twelveHours(_ l: Localizer) -> Bool {
        let cycle = Locale(identifier: l.locale.rawValue).hourCycle
        return cycle == .oneToTwelve || cycle == .zeroToEleven
    }

    private func hourText(_ h: Int, _ l: Localizer) -> String {
        guard twelveHours(l) else { return l.t("energy.chart.hourLast", ["hour": .number(Double(h))]) }
        let day = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 5, hour: h)) ?? .now
        return day.formatted(Date.FormatStyle(locale: Locale(identifier: l.locale.rawValue)).hour())
    }
}

// MARK: - Storage

/// What lies on the recordings' disk, how fast it grows, and whether the wanted days fit.
private struct NvrStorageCard: View {
    let stats: SentinelStats
    let now: Double
    @Environment(AppModel.self) private var model

    var body: some View {
        let l = model.localizer
        let fc = SentinelStorageForecast(stats, now: now)
        VStack(alignment: .leading, spacing: 10) {
            NvrHead(icon: "lucide.hard-drive", title: l.t("nvr.storage.title"))
            HPCard {
                VStack(alignment: .leading, spacing: 12) {
                    meter(fc)
                    HPFlow(spacing: 14) {
                        legend(l.t("nvr.storage.recordings"), stats.bytes, .accentPart(.prominent), l)
                        legend(l.t("nvr.storage.system"), fc.other, .glas(.gray), l)
                        legend(l.t("nvr.storage.free"), stats.diskFree, .glas(.fill2), l)
                        legend(l.t("nvr.storage.reserve"), fc.reserve, .glas(.label3), l)
                    }
                    VStack(spacing: 8) {
                        row(l.t("nvr.storage.rate"), fc.ratePerDay > 0 ? l.t("nvr.storage.perDay", ["value": .text(size(fc.ratePerDay, l))]) : "–")
                        row(l.t("nvr.storage.capacity"), size(fc.capacity, l), fc.ratePerDay > 0 ? "≈ " + SentinelText.days(fc.fitsDays, l) : nil)
                        row(l.t("nvr.storage.retention"), fc.spanDays > 0 ? "~" + SentinelText.days(fc.spanDays, l) : "–",
                            "/ " + l.t("nvr.storage.target", ["days": .number(stats.retentionDays)]))
                        row(l.t("nvr.storage.segments"), l.number(Double(stats.segments), maxDecimals: 0))
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Rectangle().fill(.glas(.sep)).frame(height: 0.5)
                        Text(verbatim: SentinelText.storageNote(stats, fc, l)).hpText(.footnote)
                            .foregroundStyle(fc.status == .unreachable ? AnyShapeStyle(.glas(.warnInk)) : AnyShapeStyle(.glas(.label2)))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hp.nvr.storage")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func size(_ b: Double, _ l: Localizer) -> String {
        let s = SentinelText.bytes(b, locale: l.locale.rawValue)
        return s.value + "\u{00A0}" + s.unit
    }

    private func meter(_ fc: SentinelStorageForecast) -> some View {
        GeometryReader { g in
            let part = { (b: Double) in stats.diskTotal > 0 ? g.size.width * min(1, max(0, b / stats.diskTotal)) : 0 }
            HStack(spacing: 0) {
                Rectangle().fill(.accentPart(.prominent)).frame(width: part(stats.bytes))
                Rectangle().fill(.glas(.gray)).frame(width: part(fc.other))
                Spacer(minLength: 0)
                Rectangle().fill(.glas(.label3)).frame(width: part(min(fc.reserve, stats.diskFree)))
            }
        }
        .frame(height: 10)
        .background(.glas(.fill))
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }

    private func legend(_ name: String, _ bytes: Double, _ color: some ShapeStyle, _ l: Localizer) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
            Text(verbatim: "\(name) \(size(bytes, l))").lineLimit(1)
        }
        .hpText(.footnote).foregroundStyle(.glas(.label2))
    }

    private func row(_ name: String, _ value: String, _ more: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(verbatim: name).foregroundStyle(.glas(.label2))
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(verbatim: value).fontWeight(.semibold).foregroundStyle(.glas(.label))
                if let more { Text(verbatim: more).foregroundStyle(.glas(.label2)) }
            }
            .monospacedDigit()
            .multilineTextAlignment(.trailing)
        }
        .hpText(.subhead)
        .accessibilityElement(children: .combine)
    }
}
