import Charts
import SwiftUI
import HAPulseKit
import HAPulseUI

/// A battery's window: its charge, whether it empties unusually fast, the half year by weeks, and the way to its device.
/// In the inspector on the iPad, a sheet on the phone. (The web opens the sensor's detail, whose history ends after 30
/// days; that stays reachable through the device.)
struct BatteryTrendWindow: View {
    /// the battery's sensor
    let id: String
    /// As a sheet it presents the device's window itself, on top; the inspector shows that in its own place
    /// (`DetailInspector`).
    var presentsDevice = false
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @State private var home = SystemHome()
    @State private var trends = BatteryTrendStore()

    var body: some View {
        let l = model.localizer
        let battery = session.batteries(l).first { $0.id == id }
        VStack(spacing: 0) {
            if let battery {
                head(battery, l)
                ScrollView {
                    VStack(spacing: 14) {
                        card(battery, l)
                        if let device = home.devices.first(where: { $0.id == battery.deviceId }) {
                            HPListGroup {
                                Button { nav.deviceWindow = device } label: {
                                    HPListRow(l.t("system.batteries.openDevice"), minHeight: 50) { RowChevron() }
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .hpPointer(.row)
                                .accessibilityIdentifier("hp.system.battery.device")
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(.glas(.sheetSolid))
        .systemHome($home)
        .task(id: connected) {
            guard connected else { return }
            await trends.run(session, ids: [id])
        }
        .sheet(item: Binding(get: { presentsDevice ? nav.deviceWindow : nil }, set: { if $0 == nil { nav.deviceWindow = nil } })) { device in
            DeviceWindow(device: device, presentsDetail: true)
                .hpFeedback()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .hpSheetSurface()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.system.batteryWindow")
    }

    private var connected: Bool {
        if case .connected = session.status { true } else { false }
    }

    /// Like `HPDetailHeader`, with the charge as a ring in place of the state's tile.
    private func head(_ b: SystemPage.Battery, _ l: Localizer) -> some View {
        HStack(spacing: 12) {
            HPRing(fraction: Double(b.percent ?? 0) / 100, tone: b.level?.tone ?? .green, size: 52, lineWidth: 4) {
                HPIcon(b.charge == nil ? "lucide.cloud-off" : home.icon(b.deviceId, else: "battery"), size: 22, strokeWidth: 1.75)
                    .foregroundStyle(.glas(.label2))
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: b.name).hpText(.headline).foregroundStyle(.glas(.label)).lineLimit(2)
                Text(verbatim: [b.room, l.t("energy.battery.title")].compactMap { $0 }.joined(separator: " · "))
                    .hpText(.footnote).foregroundStyle(.glas(.label2))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Button { nav.batteryWindow = nil } label: {
                HPIcon("lucide.x", size: 18, strokeWidth: 2.25)
                    .foregroundStyle(.glas(.label2))
                    .frame(width: 32, height: 32)
                    .background(.glas(.fill), in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .hpPointer(.circle)
            .keyboardShortcut(.cancelAction) // Esc, ⌘.
            .accessibilityLabel(l.t("common.close"))
            .accessibilityIdentifier("hp.system.battery.close")
        }
        .padding(.top, 16)
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .padding(.bottom, 14)
    }

    private func card(_ b: SystemPage.Battery, _ l: Localizer) -> some View {
        let text = b.charge == nil ? l.t("system.batteries.silent") : b.text(l)
        return VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: text).hpText(b.charge == nil ? .title2 : .weatherHero).foregroundStyle(.glas(.label))
                .lineLimit(1).minimumScaleFactor(0.6)
                .hpCounting(text)
                .accessibilityIdentifier("hp.system.battery.value")
            if let drop = trends.drop(id) {
                Text(verbatim: drop.longText(l)).hpText(.subhead).foregroundStyle(.glas(.label2))
                    .accessibilityIdentifier("hp.system.battery.drop")
            }
            history(b, l).padding(.top, 16)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        // a card's shape on the window's surface, like the group below it
        .background(.glas(.group), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    @ViewBuilder
    private func history(_ b: SystemPage.Battery, _ l: Localizer) -> some View {
        let limit = RoomTile.percent(20, locale: l.locale.rawValue)
        if let weeks = trends.weeks[id], !weeks.isEmpty {
            BatteryTrendChart(weeks: weeks, charge: b.charge, tone: b.level?.tone ?? .green)
                .accessibilityLabel(l.t("system.batteries.chartAria"))
                .accessibilityIdentifier("hp.system.battery.chart")
            Text(l.t("system.batteries.chartNote", ["percent": .text(limit)])).hpText(.footnote).foregroundStyle(.glas(.label2))
                .padding(.top, 8)
        } else if trends.loaded {
            Text(l.t("system.batteries.chartEmpty")).hpText(.subhead).foregroundStyle(.glas(.label2))
                .frame(maxWidth: .infinity, minHeight: 96)
        } else {
            ProgressView().frame(maxWidth: .infinity, minHeight: 190)
        }
    }
}

/// The weekly means as a line in the ring's colour, up to the charge now; dashed where HAPulse calls a battery weak. Weeks
/// without a value leave a gap.
private struct BatteryTrendChart: View {
    let weeks: [BatteryTrend.Week]
    let charge: Double?
    let tone: HPTone
    @Environment(AppModel.self) private var model

    private struct Point: Identifiable {
        let at: Date
        let value: Double
        /// counts up with every gap
        let part: Int
        var id: Date { at }
    }

    /// A week's mean stands in its middle; the running week is the charge now.
    private func points(_ now: Date) -> [Point] {
        var out: [Point] = [], part = 0
        var last: BatteryTrend.Week?
        for w in weeks {
            if let last, w.start.timeIntervalSince(last.end) > 3600 { part += 1 }
            last = w
            let middle = w.start.addingTimeInterval(w.end.timeIntervalSince(w.start) / 2)
            if w.end <= now || charge == nil { out.append(Point(at: min(middle, now), value: w.mean, part: part)) }
        }
        if let charge, let last {
            // it reports again after a gap: a dot of its own
            out.append(Point(at: now, value: min(100, max(0, charge)), part: now.timeIntervalSince(last.end) > 3600 ? part + 1 : part))
        }
        return out
    }

    var body: some View {
        let now = Date.now
        let locale = Locale(identifier: model.localizer.locale.rawValue)
        let points = points(now)
        let start = now.addingTimeInterval(-Double(BatteryTrend.weeksShown) * 7 * 86400)
        Chart {
            ForEach([0.0, 50, 100], id: \.self) { p in
                RuleMark(y: .value("%", p)).foregroundStyle(.glas(p == 0 ? .sepStrong : .sep)).lineStyle(StrokeStyle(lineWidth: p == 0 ? 1 : 0.5))
            }
            ForEach(points) { p in
                AreaMark(x: .value("t", p.at), y: .value("%", p.value), series: .value("part", p.part), stacking: .unstacked)
                    .foregroundStyle(tone.fill)
                    .opacity(0.18)
            }
            RuleMark(y: .value("%", 20.0)).foregroundStyle(.glas(.label2)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            ForEach(points) { p in
                LineMark(x: .value("t", p.at), y: .value("%", p.value), series: .value("part", p.part))
                    .foregroundStyle(tone.fill)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
            if let last = points.last {
                PointMark(x: .value("t", last.at), y: .value("%", last.value)).symbolSize(64).foregroundStyle(tone.fill)
            }
        }
        .chartXScale(domain: start...now)
        .chartYScale(domain: 0...100)
        .chartXAxis {
            AxisMarks(values: months(start, now)) { v in
                AxisValueLabel {
                    if let d = v.as(Date.self) { Text(verbatim: d.formatted(.dateTime.month(.abbreviated).locale(locale))) }
                }
                .font(.caption).foregroundStyle(.glas(.label2))
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: [0.0, 50, 100]) { v in
                AxisValueLabel {
                    if let p = v.as(Double.self) { Text(verbatim: RoomTile.percent(p, locale: locale.identifier)) }
                }
                .font(.caption).foregroundStyle(.glas(.label2))
            }
        }
        // the labels stay apart beside a chart this high
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .frame(height: 170)
    }

    /// The first of each month, none so close to the end that its word would be cut.
    private func months(_ start: Date, _ end: Date) -> [Date] {
        let cal = Calendar.current
        var out: [Date] = []
        var d = cal.dateInterval(of: .month, for: start)?.end ?? end
        while d < end.addingTimeInterval(-12 * 86400) {
            out.append(d)
            d = cal.date(byAdding: .month, value: 1, to: d) ?? end
        }
        return out
    }
}
