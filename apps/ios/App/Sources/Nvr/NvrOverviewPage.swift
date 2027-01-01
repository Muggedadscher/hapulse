import HAPulseKit
import HAPulseUI
import SentinelKit
import SwiftUI

/// The page "NVR" (web `NvrOverviewPage`, Glas): the tafel with the state of the cameras, the cameras with a still
/// every 5 s, the latest events, the events per hour and the storage. New figures every 10 s while the page shows. A
/// camera's tile grows into its page; an event opens the recording at its moment. Not set up, not reachable or old
/// figures: the page says so. Who may set Sentinel up finds the connection and the cameras' rooms behind "⋯".
struct NvrOverviewPage: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(SentinelOverviewStore.self) private var store
    @Environment(WindowNav.self) private var nav
    @State private var sheet: Sheet?

    private enum Sheet: Identifiable {
        case setup, rooms
        var id: Self { self }
    }

    var body: some View {
        let l = model.localizer
        let client = NvrAccess.client(session)
        PageScroll {
            if let client {
                content(client, l)
            } else if !session.ready {
                // whether there is a Sentinel stands in the home's settings: until then the page as it stands while
                // Sentinel has not answered; nothing is asked yet
                content(SentinelClient(origin: "", token: ""), l)
                    .allowsHitTesting(false)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("hp.page.waits")
            } else if session.canSetUpSentinel {
                welcome(l)
            } else {
                HPCard {
                    ChipWindowEmpty(icon: "lucide.cctv", title: l.t("nvr.title"), text: l.t("globalSettings.nvr.notSetUp"))
                }
                .accessibilityIdentifier("hp.nvr.notSetUp")
            }
        }
        .toolbar {
            if client != nil || session.ready && session.canSetUpSentinel {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if let entry = client.flatMap({ URL(string: $0.entryURL) }) {
                            Link(destination: entry) { Label(l.t("nvr.open"), systemImage: "arrow.up.forward.square") }
                        }
                        if session.canSetUpSentinel {
                            if client != nil, store.phase == .ready {
                                Button(l.t("glas.nvr.menu.rooms"), systemImage: "door.left.hand.open") { sheet = .rooms }
                                    .accessibilityIdentifier("hp.nvr.menu.rooms")
                            }
                            Button(l.t("glas.nvr.menu.setup"), systemImage: "gearshape") { setUp() }
                                .accessibilityIdentifier("hp.nvr.menu.setup")
                        }
                    } label: {
                        Label(l.t("glas.headerMenu.label"), systemImage: "ellipsis")
                    }
                    // in the text's colour, like the back button and the devices page's menu
                    .tint(GlasStyle.glas(.label))
                    .accessibilityIdentifier("hp.nvr.menu")
                }
            }
        }
        .refreshable { [store] in if let client { await Task { await store.refresh(client) }.value } }
        .hpArrives(store.phase == .ready)
        .followsSentinel(every: 10)
        .keepsEvents(store)
        .keepsCameras(store)
        .sheet(item: $sheet) { which in
            switch which {
            case .setup:
                NvrSetupSheet(address: session.settings.sentinelURL, token: session.settings.sentinelToken)
            case .rooms:
                if let client { NvrRoomsSheet(client: client, cameras: store.cameras, session: session) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.nvr")
    }

    /// Admins set everything up in one place, the settings' connections; somebody without that page (no shared settings)
    /// keeps the window here.
    private func setUp() {
        if session.isAdmin { nav.openConnections() } else { sheet = .setup }
    }

    /// Not connected yet, for those who may change that: what it brings and the way there.
    private func welcome(_ l: Localizer) -> some View {
        VStack(spacing: 8) {
            HPIcon("lucide.cctv", size: 32, strokeWidth: 1.5).foregroundStyle(.glas(.label2))
                .hpSymbolFrame(72)
                .background(.glas(.fill), in: Circle())
                .padding(.bottom, 4)
                .accessibilityHidden(true)
            Text(l.t("nvr.setup.title")).hpText(.title3).foregroundStyle(.glas(.label)).accessibilityAddTraits(.isHeader)
            Text(l.t("glas.nvr.setup.intro")).hpText(.subhead).foregroundStyle(.glas(.label2)).frame(maxWidth: 280)
            prominent(l.t("glas.nvr.setup.start"), id: "hp.nvr.setup.start") { setUp() }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .containerRelativeFrame(.vertical) { height, _ in height * 0.7 }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.nvr.welcome")
    }

    private func prominent(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).font(.hp(.headline)).frame(minHeight: 30).padding(.horizontal, 12) }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .tint(AccentStyle(.prominent))
            .foregroundStyle(.accentPart(.onProminent))
            .padding(.top, 8)
            .accessibilityIdentifier(id)
    }

    @ViewBuilder
    private func content(_ client: SentinelClient, _ l: Localizer) -> some View {
        // until Sentinel has answered the page stands there without its figures and pictures
        let blank = store.phase == .loading
        switch store.phase {
        case .failed:
            problem(client, l)
        case .loading, .ready:
            if let stats = blank ? .usual(cameras: LastOverview.cameras, now: Date.now.timeIntervalSince1970 * 1000) : store.stats {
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
                            NvrTafelCard(tafel: SentinelTafel(cameras: store.cameras, stats: stats, now: now, l), blank: blank)
                        }
                        cameras(client, now, l, waiting: blank ? LastOverview.cameras : 0)
                        if blank ? LastOverview.events : !store.recent.isEmpty {
                            NvrEventsSection(client: client, events: store.recent, several: store.cameras.count > 1, now: now, place: "nvr", waiting: blank)
                        }
                        let layout = sizeClass == .regular && !typeSize.isAccessibilitySize
                            ? AnyLayout(HStackLayout(alignment: .top, spacing: 12)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 26))
                        layout {
                            NvrHistogramCard(buckets: store.histogram, now: now, blank: blank)
                            NvrStorageCard(stats: stats, now: now, blank: blank)
                        }
                    }
                }
            }
        }
    }

    private func cameras(_ client: SentinelClient, _ now: Double, _ l: Localizer, waiting: Int) -> some View {
        let count = max(waiting, store.cameras.count)
        return VStack(alignment: .leading, spacing: 10) {
            NvrHead(icon: "lucide.cctv", title: l.t("nvr.cameras.title"))
            if count == 0 {
                Text(l.t("nvr.cameras.none")).hpText(.subhead).foregroundStyle(.glas(.label2)).padding(.leading, 4)
            } else {
                NvrTileGrid(client: client, cameras: store.cameras, now: now, place: "nvr",
                            columns: sizeClass == .regular && count > 1 && !typeSize.isAccessibilitySize ? 2 : 1, waiting: waiting)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.nvr.cameras")
    }

    private func problem(_ client: SentinelClient, _ l: Localizer) -> some View {
        HPCard {
            VStack(spacing: 8) {
                HPIcon("lucide.wifi-off", size: 32, strokeWidth: 1.5).foregroundStyle(.glas(.label3)).accessibilityHidden(true)
                Text(l.t("nvr.error.title")).hpText(.headline).foregroundStyle(.glas(.label))
                Text(SentinelText.problem(store.errorStatus ?? 0, l)).hpText(.subhead).foregroundStyle(.glas(.label2))
                prominent(l.t("nvr.error.retry"), id: "hp.nvr.retry") { Task { await store.refresh(client) } }
                if session.canSetUpSentinel {
                    Button(l.t("nvr.setup.modalTitle")) { setUp() }
                        .hpText(.subhead, weight: .semibold)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("hp.nvr.error.setup")
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.nvr.error")
    }
}

// MARK: - Tafel

/// The state of the cameras in words, then events today, recordings running, storage used and how far back it reaches;
/// four in a row on the iPad, two on the iPhone, one with the accessibility text sizes.
private struct NvrTafelCard: View {
    let tafel: SentinelTafel
    /// Its figures are still to come.
    let blank: Bool
    @Environment(AppModel.self) private var model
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
        .accessibilityLabel(Text(verbatim: model.localizer.t("nvr.loading")), isEnabled: blank)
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
                .foregroundStyle(blank ? AnyShapeStyle(.glas(.label3)) : ink(tafel.tone))
                .hpSymbolFrame(56)
                .background { if blank { HPGrey(Circle()) } }
                .background(blank ? AnyShapeStyle(.clear) : ok ? AnyShapeStyle(.glas(.greenSoft)) : AnyShapeStyle(.glas(.redSoft)), in: Circle())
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
                .valueToCome(blank)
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
            .valueToCome(blank)
        }
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 8))
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hp.nvr.figure.\(f.id)")
    }
}

// MARK: - Events per hour

/// Today's events per hour of the day, the current hour marked.
private struct NvrHistogramCard: View {
    let buckets: [Int]
    let now: Double
    /// Grey columns: the values are still to come.
    let blank: Bool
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
                                    .fill(values[h] > 0 ? AnyShapeStyle(.accentPart(.prominent)) : AnyShapeStyle(.glas(.sepStrong)))
                                    .frame(maxWidth: 14)
                                    // an hour without events is a small stub, as in the web
                                    .frame(height: max(3, 150 * Double(values[h]) / top))
                                    .hpGrow(delay: Double(h) * 0.014)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: 150)
                    .hpGrowsInView()
                    .opacity(blank ? 0 : 1)
                    .overlay { if blank { HPGreyColumns(24, spacing: 3, widest: 14) } }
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
    /// The values are still to come.
    let blank: Bool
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
                            .valueToCome(blank)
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
        .opacity(blank ? 0 : 1)
        .frame(height: 10)
        .hpDrawsAcross()
        .id(blank)
        .background { if blank { HPGrey(Capsule()) } else { Rectangle().fill(.glas(.fill)) } }
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }

    private func legend(_ name: String, _ bytes: Double, _ color: some ShapeStyle, _ l: Localizer) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
            Text(verbatim: "\(name) \(size(bytes, l))").lineLimit(1).valueToCome(blank)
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
            .valueToCome(blank)
        }
        .hpText(.subhead)
        .accessibilityElement(children: .combine)
    }
}
