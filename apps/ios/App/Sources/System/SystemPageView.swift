import SwiftUI
import HAPulseKit
import HAPulseUI

/// A page behind the system page.
enum SystemRoute: Hashable {
    case activity, batteries, unavailable
}

/// The system page (web `pages/System.tsx`, rules in `Home/SystemPage.swift`): how the server is, the last changes, the
/// values of Home Assistant's System Monitor and the batteries, in the user's order on the overview's grid; behind them
/// all changes, all batteries and everything that does not answer. It only shows. Not like the web: a battery without a
/// value is listed instead of left out, the figures in the rings are not repeated below, and a battery has its half year.
/// An admin edits the page (`Shell/PageEditing.swift`).
struct SystemPageView: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var home = SystemHome()
    @State private var trends = BatteryTrendStore()
    @State private var route: SystemRoute?
    @State private var editing = false

    var body: some View {
        let l = model.localizer
        // every minute: how long the server runs, "Jetzt" at a change
        TimelineView(.everyMinute) { context in
            PageScroll {
                if session.loaded {
                    cards(l, now: max(context.date, Date.now))
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("hp.scene.page.system")
                } else {
                    PagePlaceholder(.system)
                }
            }
        }
        .hpArrives(session.loaded)
        .remembersPage("system", complete: session.loaded && !editing)
        .pageEditButton($editing, available: session.loaded, scope: "hp.system")
        .systemHome($home)
        .task(id: TrendRequest(ids: batteryIds, connected: connected)) {
            guard connected else { return }
            await trends.run(session, ids: batteryIds)
        }
        .navigationDestination(item: $route) { route in
            Group {
                switch route {
                case .activity: ActivityPage().pageTitle(l.t("home.activity.title"), pushed: true)
                case .batteries: BatteriesPage(trends: trends).pageTitle(l.t("system.batteries.title"), pushed: true)
                case .unavailable: UnavailablePage().pageTitle(l.t("entityState.unavailable"), pushed: true)
                }
            }
            .hpPageToolbar()
        }
        .hpRefreshable()
    }

    private var connected: Bool {
        if case .connected = session.status { true } else { false }
    }

    private var batteryIds: [String] { session.batteries(model.localizer).filter { $0.charge != nil }.map(\.id).sorted() }

    private struct TrendRequest: Equatable {
        let ids: [String]
        let connected: Bool
    }

    private func cards(_ l: Localizer, now: Date) -> some View {
        let entities = session.entities.entities
        let registries = session.registries ?? Registries()
        let c = session.settings
        let compact = sizeClass == .compact
        let tafel = SystemPage.tafel(entities, registries)
        let batteries = session.batteries(l, hiddenToo: editing)
        let metrics = SystemPage.metrics(entities, registries, l, now: now)
        let most = compact ? 5 : 10
        let level = !editing && !compact && !typeSize.isAccessibilitySize
        // in a column of its own beside the other cards the list grows with them
        let activity = ActivityCard.items(session, l, limit: level ? 20 : most)
        func sections(monitor: Bool) -> [String] {
            SystemPage.sections(activity: editing || !activity.isEmpty, monitor: monitor, batteries: !batteries.isEmpty,
                                order: SystemPage.order(stored: c.strings("systemSectionOrder"), wide: !compact && !typeSize.isAccessibilitySize),
                                hidden: c.strings("hiddenSystemSections"), mobileHidden: c.strings("mobileHiddenSystemSections"), compact: compact, editing: editing)
        }
        let rows = SystemPage.monitorRows(metrics, gauges: tafel.gauges, tafelShown: sections(monitor: true).contains("system_hero"), editing: editing)
        let shown = sections(monitor: !rows.isEmpty)
        let flex = shown.map { id -> CardFlex in
            let known = batteries.count { $0.charge != nil }
            return switch id {
            case "activity": .list(least: ActivityCard.least, fewest: SystemPage.fewest, most: activity.count)
            case "system_monitor": .stretch(CardFlex.spread * Double(rows.count))
            case "batteries": .list(least: BatteriesCard.least, fewest: SystemPage.fewest, most: min(most, known))
            default: .fixed
            }
        }
        return OverviewGrid(singleColumn: typeSize.isAccessibilitySize, maxColumns: 2, spans: shown.map { _ in 1 }, flex: level ? flex : nil,
                            halves: shown.map(SystemPage.isHalf), sparse: SystemPage.sparse.compactMap(shown.firstIndex(of:))) {
            ForEach(shown, id: \.self) { id in
                PageEditCard(.system, id, shown: shown, editing: editing, scope: "hp.system") {
                    switch id {
                    case "system_hero":
                        SystemTafelCard(tafel: tafel, low: batteries.filter(\.isLow).count,
                                        out: session.unavailable(l, home)) { route = $0 }
                    case "activity": ActivityCard(items: activity, now: now, fewest: SystemPage.fewest, surface: .card) { route = .activity }
                    case "system_monitor": SystemMonitorCard(rows: rows)
                    case "batteries": BatteriesCard(batteries: batteries, limit: most, home: home, trends: trends) { route = .batteries }
                    default: EmptyView()
                    }
                }
            }
            .reorderable()
        }
        .environment(\.hpLevel, level)
        .pageReorder(.system, shown: shown, editing: editing, session: session)
    }
}

extension HomeSession {
    /// The home's batteries, the lowest first (`SystemPage.batteries`); `hiddenToo`: with the ones the user hid (edit mode).
    func batteries(_ l: Localizer, hiddenToo: Bool = false) -> [SystemPage.Battery] {
        SystemPage.batteries(entities.entities, registries ?? Registries(), hidden: hiddenToo ? [] : Set(settings.hiddenEntities),
                             locale: Locale(identifier: l.locale.rawValue)) { self.settings.ownName($0) }
    }
}

/// The home's devices for the pages here, put together once per change of the registries, not with every state.
struct SystemHome: Equatable {
    var devices: [DeviceModel] = []
    /// the symbol of each device, by its id
    var symbols: [String: String] = [:]

    func icon(_ deviceId: String?, else other: String) -> String {
        "lucide.\(deviceId.flatMap { symbols[$0] } ?? other)"
    }
}

extension View {
    /// Keeps `home` up to date.
    func systemHome(_ home: Binding<SystemHome>) -> some View { modifier(SystemHomeLoader(home: home)) }
}

private struct SystemHomeLoader: ViewModifier {
    @Binding var home: SystemHome
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav

    func body(content: Content) -> some View {
        content.modifier(DevicesSourceWatch { source in
            guard let registries = source.registries else { return }
            let entities = session.entities.entities
            let locale = Locale(identifier: model.localizer.locale.rawValue)
            let devices = Devices.build(registries, hidden: source.hidden, locale: locale) { entities[$0] }
            nav.followDevice(in: devices, session, locale: locale)
            home = SystemHome(devices: devices, symbols: Dictionary(devices.map { d in
                (d.id, DeviceLook.symbol(d) { entities[$0] })
            }) { a, _ in a })
        })
    }
}

// MARK: - Tafel

/// The page's head (web `SystemTafel`): the server's health, its three rings, then what needs a look: weak batteries and
/// what does not answer, each leading to its page (the web only counts them).
private struct SystemTafelCard: View {
    let tafel: SystemPage.Tafel
    let low: Int
    let out: SystemPage.Unavailable
    let open: (SystemRoute) -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let l = model.localizer
        let (icon, soft, ink) = tafel.level.look
        let large = typeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    HPIcon(icon, size: 24, strokeWidth: 1.75)
                        .hpSymbolFade(icon)
                        .foregroundStyle(ink)
                        .hpSymbolFrame(48)
                        .background(soft, in: Circle())
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: version).hpText(.footnote).foregroundStyle(.glas(.label2))
                        HPWordText(l.t(tafel.titleKey), style: .title2, lineLimit: large ? 4 : 2, smallest: large ? 0.5 : 0.8)
                            .foregroundStyle(tafel.level == .unknown ? AnyShapeStyle(.glas(.label)) : ink)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("hp.system.health")
                rings(l)
            }
            .padding(16)
            .hpAnimation(.easeInOut(duration: 0.4), value: tafel.level)
            if low > 0 {
                note("lucide.battery-low", .glas(.orangeInk), l.t("system.hero.lowBatteryCount", ["count": .number(Double(low))]), nil,
                     id: "hp.system.low") { open(.batteries) }
            }
            if out.count > 0 {
                note("lucide.cloud-off", .glas(.label2), l.t("system.hero.unavailableCount", ["count": .number(Double(out.count))]),
                     out.devicesOut > 0 ? l.t("system.unavailable.devicesOut", ["count": .number(Double(out.devicesOut))]) : nil,
                     id: "hp.system.unavailable") { open(.unavailable) }
            }
        }
        // each line at its full height: else the head gives way to the lines below when both wrap at the largest text sizes
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.glas(.card), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.system.tafel")
    }

    private var version: String {
        if case .connected(let version) = session.status, !version.isEmpty { "Home Assistant \(version)" } else { "Home Assistant" }
    }

    @ViewBuilder
    private func rings(_ l: Localizer) -> some View {
        if tafel.gauges.isEmpty {
            Text(l.t("system.hero.noMetrics")).hpText(.subhead).foregroundStyle(.glas(.label2))
        } else {
            // with the accessibility text sizes under each other, the word beside its ring
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
            layout {
                ForEach(tafel.gauges) { SystemRing(gauge: $0) }
            }
        }
    }

    private func note(_ icon: String, _ ink: GlasStyle, _ text: String, _ detail: String?, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                HPIcon(icon, size: 20, strokeWidth: 2).foregroundStyle(ink).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: text).hpText(.body).foregroundStyle(.glas(.label)).hpCounting(text)
                    if let detail {
                        Text(verbatim: detail).hpText(.footnote).foregroundStyle(.glas(.label2)).hpCounting(detail)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                RowChevron()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 52)
            .overlay(alignment: .top) { Rectangle().fill(.glas(.sep)).frame(height: 0.5).accessibilityHidden(true) }
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
        .hpPointer(.row)
        .accessibilityIdentifier(id)
    }
}

/// One of the tafel's rings: it draws itself when the page opens, the number counting along, and follows the value. A tap
/// opens the value's history (the web's rings open nothing).
private struct SystemRing: View {
    let gauge: SystemPage.Gauge
    @Environment(AppModel.self) private var model
    @Environment(WindowNav.self) private var nav
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var drawn = false

    var body: some View {
        let l = model.localizer
        let source = "system.ring.\(gauge.kind.rawValue)"
        let shown = drawn ? gauge : gauge.empty
        let beside = typeSize.isAccessibilitySize
        let layout = beside ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(spacing: 8))
        Button { nav.showDetail(gauge.entityId, from: source) } label: {
            layout {
                HPRing(fraction: shown.fraction, tone: gauge.load.tone, size: 72, lineWidth: 7) {
                    Text(verbatim: shown.text(l)).hpText(.headline).foregroundStyle(.glas(.label))
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .hpCounting(shown.text(l))
                        // the ring does not grow with the text
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                        .padding(.horizontal, 10)
                }
                .hpZoomSource(source)
                Text(l.t(gauge.kind.titleKey)).hpText(.footnote, weight: .semibold).foregroundStyle(.glas(.label2))
            }
            .frame(maxWidth: .infinity, alignment: beside ? .leading : .center)
            .contentShape(Rectangle())
        }
        .buttonStyle(HPPressButtonStyle(pointer: .text))
        .onAppear { drawn = true }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(l.t(gauge.kind.titleKey))
        .accessibilityValue(gauge.text(l))
        .accessibilityAction { nav.showDetail(gauge.entityId, from: source) }
        .accessibilityIdentifier("hp.system.ring.\(gauge.kind.rawValue)")
    }
}

extension SystemPage.Load {
    var tone: HPTone {
        switch self {
        case .ok: .green
        case .warning: .yellow
        case .critical: .red
        }
    }
}

// MARK: - System monitor

/// The values of Home Assistant's System Monitor that the rings do not show (web `SystemMonitorCard`). A tap opens the
/// value's history.
private struct SystemMonitorCard: View {
    let rows: [SystemPage.Metric]
    @Environment(AppModel.self) private var model
    @Environment(WindowNav.self) private var nav
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let l = model.localizer
        VStack(alignment: .leading, spacing: 6) {
            HPCardHead(l.t("system.monitor.title"), icon: "lucide.monitor")
            HPListGroup(surface: .card) {
                ForEach(rows) { m in
                    let source = "system.monitor.\(m.id)"
                    Button { nav.showDetail(m.id, from: source) } label: { row(m, l) }
                        .buttonStyle(.plain)
                        .hpPointer(.row)
                        .hpZoomSource(source)
                        .accessibilityIdentifier("hp.system.monitor.\(m.id)")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.system.monitor")
    }

    private func row(_ m: SystemPage.Metric, _ l: Localizer) -> some View {
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 12))
        let text = m.text(l)
        return VStack(alignment: .leading, spacing: 6) {
            layout {
                Text(verbatim: m.name).hpText(.body).foregroundStyle(.glas(.label)).multilineTextAlignment(.leading)
                if !stacked { Spacer(minLength: 0) }
                Text(verbatim: text).hpText(.body).monospacedDigit().foregroundStyle(.glas(.label2))
                    .multilineTextAlignment(stacked ? .leading : .trailing)
                    .hpCounting(text)
            }
            if let percent = m.percent {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(.glas(.fill))
                        Rectangle().fill(m.load.tone.fill).frame(width: g.size.width * percent / 100)
                    }
                }
                .frame(height: 6)
                .clipShape(Capsule())
                .hpAnimation(HPMotion.smooth, value: percent)
                .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
        .hpFillsRow()
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Activity

/// The last changes, by day (the web has only the card's five).
private struct ActivityPage: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer
        TimelineView(.everyMinute) { context in
            let now = max(context.date, Date.now)
            PageScroll(readableWidth: 700) {
                ForEach(RecentActivity.days(ActivityCard.items(session, l, limit: 50)), id: \.day) { day in
                    VStack(alignment: .leading, spacing: 4) {
                        DevicesHead(title: RecentActivity.dayTitle(day.day, l, now: now), note: "")
                        RecentActivityList(items: day.items, now: now, underDay: true, surface: .card)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.system.activity")
        .hpRefreshable()
    }
}
