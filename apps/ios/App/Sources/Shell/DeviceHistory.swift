import SwiftUI
import HAPulseKit
import HAPulseUI

/// History and activity in the detail (web `EntityDetailModal`): the time on the right of the title (remembered for
/// the user, as in the web), measured values as a chart, states as one bar, below it the last changes.
struct DeviceHistory: View {
    let device: ShellDevice
    let entity: HAEntity
    let store: EntityHistoryStore
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @State private var picked: HistoryRange?
    @ScaledMetric(relativeTo: .footnote) private var rangeWidth: CGFloat = 168
    @Environment(\.dynamicTypeSize) private var typeSize

    private struct Request: Hashable {
        let id: String
        let range: HistoryRange
        /// read again once Home Assistant is back
        let connected: Bool
    }

    private var range: HistoryRange { picked ?? session.settings.historyRange }
    /// Measured values: a chart, and no activity below it.
    private var measures: Bool { EntityHistory.measures(entity) }
    private var connected: Bool { if case .connected = session.status { true } else { false } }

    var body: some View {
        let l = model.localizer
        let loaded = store.loaded.flatMap { $0.id == device.id ? $0 : nil }
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 12) {
                head(l)
                if let loaded {
                    TimelineView(.everyMinute) { context in
                        HistoryGraph(loaded: loaded, end: max(loaded.end, context.date), device: device,
                                     unit: entity.attributes["unit_of_measurement"]?.string, deviceClass: entity.attributes["device_class"]?.string)
                            .equatable()
                    }
                    // the old series stays until the new one is there (web: dimmed)
                    .opacity(store.loading && loaded.range != range ? 0.45 : 1)
                    .animation(.default, value: store.loading)
                } else {
                    let now = Date.now
                    HPHistoryPlace(chart: measures, time: now.addingTimeInterval(-range.seconds)...now, locale: Locale(identifier: l.locale.rawValue))
                        .waits(l.t("common.loading"))
                        .accessibilityIdentifier("hp.detail.history.waits")
                }
            }
            // measured values have no activity in Home Assistant
            if loaded == nil, !measures {
                VStack(alignment: .leading, spacing: 12) {
                    Text(l.t("entityDetail.activity")).hpText(.title3).foregroundStyle(.glas(.label)).accessibilityAddTraits(.isHeader)
                    VStack(alignment: .leading, spacing: 6) {
                        GreyLine(110, 12).padding(.vertical, 3)
                        VStack(spacing: 0) {
                            ForEach(0..<3, id: \.self) { i in
                                HStack(spacing: 12) {
                                    Circle().fill(.glas(.fill)).frame(width: 8, height: 8)
                                    GreyLine([64, 48, 72][i], 12)
                                    Spacer(minLength: 8)
                                    GreyLine(60, 12)
                                }
                                .frame(height: 44)
                            }
                        }
                    }
                    .waits(l.t("common.loading"))
                }
            }
            if let loaded, !loaded.numeric, let entries = loaded.entries {
                VStack(alignment: .leading, spacing: 12) {
                    Text(l.t("entityDetail.activity")).hpText(.title3).foregroundStyle(.glas(.label)).accessibilityAddTraits(.isHeader)
                    ActivityList(entries: entries, device: device, deviceClass: entity.attributes["device_class"]?.string)
                }
            }
        }
        .hpArrives(loaded == nil)
        .task(id: Request(id: device.id, range: range, connected: connected)) {
            // without a connection the last series stays; only a detail opened offline says that nothing came
            guard connected || store.loaded?.id != device.id else { return }
            await store.load(session, device.id, range)
        }
        .onChange(of: entity.state) { store.follow(entity) }
    }

    private func head(_ l: Localizer) -> some View {
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout())
        return layout {
            Text(l.t("entityDetail.history")).hpText(.title3).foregroundStyle(.glas(.label)).accessibilityAddTraits(.isHeader)
            if !stacked { Spacer() }
            HPSegment(HistoryRange.allCases.map { HPSegmentOption($0, title: $0.label) },
                      selection: Binding(get: { range }, set: { new in
                          picked = new
                          session.updateUser(.init(historyRange: new))
                      }), label: l.t("entityDetail.history"))
                .frame(width: stacked ? nil : min(rangeWidth, 240))
                .frame(maxWidth: stacked ? .infinity : nil)
                .accessibilityIdentifier("hp.detail.range")
        }
    }
}

/// The chart or bar. Only drawn again when its own data change (a month holds thousands of changes).
private struct HistoryGraph: View, @MainActor Equatable {
    let loaded: EntityHistoryStore.Loaded
    let end: Date
    let device: ShellDevice
    let unit: String?
    let deviceClass: String?
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    static func == (a: Self, b: Self) -> Bool {
        a.loaded == b.loaded && a.end == b.end && a.device.domain == b.device.domain && a.unit == b.unit && a.deviceClass == b.deviceClass
    }

    var body: some View {
        let l = model.localizer
        let locale = Locale(identifier: l.locale.rawValue)
        let start = end.addingTimeInterval(-loaded.range.seconds)
        Group {
            if loaded.failed || loaded.points.isEmpty {
                Text(l.t(loaded.failed ? "entityDetail.historyFailed" : "entityDetail.historyEmpty"))
                    .hpText(.subhead).foregroundStyle(.glas(.label2))
            } else if loaded.numeric {
                HPHistoryChart(points: EntityHistory.values(loaded.points, start: start, end: end).map { HPHistoryPoint(time: $0.time, value: $0.value) },
                               tone: chartTone, locale: locale, shown: start...end, emptyText: l.t("entityDetail.historyEmpty")) {
                    l.number($0) + (unit.map { $0 == "%" ? "\u{00A0}%" : " " + $0 } ?? "")
                }
            } else {
                let word = session.stateWord(l)
                HPOnOffBar(segments: EntityHistory.drawable(EntityHistory.segments(loaded.points, start: start, end: end)).map { s in
                    let state: HPOnOffSegment.State = switch EntityHistory.tone(s.state) {
                    case .active: .on
                    case .neutral: .off
                    case .unavailable: .unavailable
                    }
                    return HPOnOffSegment(start: s.from, end: s.to, state: state, label: word(device.domain, s.state, deviceClass))
                }, onLabel: l.t("entityDetail.history"), tone: device.historyTone(deviceClass), locale: locale)
            }
        }
        // a container: the bubble under the finger keeps its own identifier
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.detail.history")
    }

    /// The web's chart colours (`glasChartTone`).
    private var chartTone: HPTone {
        switch deviceClass {
        case "temperature": .orange
        case "humidity", "moisture": .blue
        default: .accent
        }
    }
}

extension ShellDevice {
    /// The colour of "on" in the history: a binary sensor's by what it reports (its icon has one only while it is on).
    func historyTone(_ deviceClass: String?) -> HPTone {
        guard domain == "binary_sensor" else { return tone }
        return switch SensorTone.of(deviceClass: deviceClass) {
        case .danger: .red
        case .positive: .green
        case .info: .yellow
        case .accent: .blue
        }
    }
}

/// The last changes, newest first (web `ActivityList`): per day a title ("Heute · 9. Dezember 2026"), per change a dot,
/// the state and the time; six, the rest (at most 40) behind "show more".
struct ActivityList: View {
    let entries: [LogbookEntry]
    let device: ShellDevice
    let deviceClass: String?
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let collapsed = 6, most = 40

    var body: some View {
        let l = model.localizer
        let locale = Locale(identifier: l.locale.rawValue)
        let word = session.stateWord(l)
        VStack(alignment: .leading, spacing: 12) {
            if entries.isEmpty {
                Text(l.t("entityDetail.activityEmpty")).hpText(.subhead).foregroundStyle(.glas(.label2))
            }
            ForEach(EntityHistory.days(Array(entries.prefix(expanded ? Self.most : Self.collapsed))), id: \.day) { group in
                VStack(alignment: .leading, spacing: 6) {
                    Text(title(group.day, l, locale)).hpText(.footnote, weight: .semibold).foregroundStyle(.glas(.label2))
                        .accessibilityAddTraits(.isHeader)
                    VStack(spacing: 0) {
                        ForEach(Array(group.rows.enumerated()), id: \.element) { i, e in
                            if i > 0 { Divider().padding(.leading, 20) }
                            row(e, word(device.domain, e.state, deviceClass), locale)
                        }
                    }
                }
            }
            if entries.count > Self.collapsed {
                Button(l.t(expanded ? "entityDetail.showLess" : "entityDetail.showMore")) {
                    withAnimation(reduceMotion ? nil : HPMotion.smooth) { expanded.toggle() }
                }
                    .hpText(.subhead, weight: .semibold)
                    .foregroundStyle(.accentPart(.accentInk))
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("hp.detail.activity.more")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.detail.activity")
    }

    private func row(_ e: LogbookEntry, _ word: String, _ locale: Locale) -> some View {
        HStack(spacing: 12) {
            Circle().fill(EntityHistory.tone(e.state) == .active ? device.historyTone(deviceClass).fill : AnyShapeStyle(.glas(.fill2))).frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text(word).hpText(.body).foregroundStyle(.glas(.label))
            Spacer(minLength: 8)
            // with seconds, as in the web: motion comes and goes within one minute
            Text(e.when.formatted(.dateTime.hour().minute().second().locale(locale))).hpText(.subhead).monospacedDigit().foregroundStyle(.glas(.label2))
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    private func title(_ day: Date, _ l: Localizer, _ locale: Locale) -> String {
        let date = day.formatted(.dateTime.day().month(.wide).year().locale(locale))
        if Calendar.current.isDateInToday(day) { return "\(l.t("entityDetail.today")) · \(date)" }
        if Calendar.current.isDateInYesterday(day) { return "\(l.t("entityDetail.yesterday")) · \(date)" }
        return date
    }
}

/// The members of a group; a tap opens the member's detail in the same place.
struct MemberList: View {
    let entity: HAEntity
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav

    var body: some View {
        let l = model.localizer
        let members = EntityAttributes.members(entity).compactMap { session.device($0) }
        if !members.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(l.t("entityDetail.members")).hpText(.title3).foregroundStyle(.glas(.label)).accessibilityAddTraits(.isHeader)
                HPListGroup {
                    ForEach(members) { m in
                        Button { nav.showDetail(m.id) } label: {
                            HPListRow(m.name, subtitle: m.stateText(l, session), icon: m.icon, tone: m.symbolTone) {
                                HPIcon("lucide.chevron-right", size: 16, strokeWidth: 2).foregroundStyle(.glas(.label3)).accessibilityHidden(true)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

/// What else Home Assistant knows about the device, closed at first.
struct AttributeList: View {
    let entity: HAEntity
    @Environment(AppModel.self) private var model
    @State private var open = false

    var body: some View {
        let l = model.localizer
        let label = l.t("home.entityDetail.attributesLabel")
        DisclosureGroup(isExpanded: $open) {
            let rows = open ? EntityAttributes.rows(entity, l) : []
            VStack(spacing: 0) {
                if rows.isEmpty {
                    Text(l.t("home.entityDetail.emptyAttrs")).hpText(.subhead).foregroundStyle(.glas(.label2))
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
                }
                ForEach(rows) { r in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.title).hpText(.footnote).foregroundStyle(.glas(.label2))
                        Text(r.value).hpText(.subhead).foregroundStyle(.glas(.label)).textSelection(.enabled)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
                    .accessibilityElement(children: .combine)
                    if r.id != rows.last?.id { Divider() }
                }
            }
            .padding(.top, 4)
        } label: {
            // the web writes it small; a title here
            Text(label.prefix(1).uppercased() + label.dropFirst()).hpText(.title3).foregroundStyle(.glas(.label))
                .frame(minHeight: 44)
        }
        .tint(.secondary)
        .accessibilityIdentifier("hp.detail.attributes")
    }
}
