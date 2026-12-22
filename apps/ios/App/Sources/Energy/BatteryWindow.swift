import Charts
import SwiftUI
import HAPulseKit
import HAPulseUI

/// The battery window the page holds open.
struct OpenBattery: Identifiable {
    let prefs: EnergyPrefs
    var id: String { "battery" }
}

/// The home battery's window (web `EnergyBatteryWindow` with `EnergyBatteryHistory`), read only: the charge now with what
/// it does ("Entlädt · 1,2 kW · reicht bis ca. 8:00 Uhr"), what it did over 24 hours or 7 days with its phases, its mode
/// and its range. The web opens it from the energy page, the app from the battery line of the energy card (the energy
/// page is not in the app yet). Changing the mode, the limits or a plan stays in the web.
struct BatteryWindow: View {
    let prefs: EnergyPrefs
    let onClose: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @State private var history = BatteryHistoryStore()
    @State private var span: Span = .day

    enum Span: Hashable { case day, week }

    var body: some View {
        let l = model.localizer
        TimelineView(.everyMinute) { context in
            let now = max(context.date, .now)
            let detail = EnergyBattery.detail(prefs, session.entities.entities, session.registries, now: now)
            ScrollView {
                VStack(spacing: 0) {
                    HPDetailHeader(icon: "lucide.battery", title: l.t("energy.battery.title"), subtitle: nil, tone: .green,
                                   closeLabel: l.t("common.close"), onClose: onClose)
                    if let detail {
                        VStack(alignment: .leading, spacing: 0) {
                            BatteryHero(detail: detail, now: now)
                            title(l.t("energy.battery.historyTitle"))
                            BatteryHistoryGroup(store: history, span: $span, nowSoc: detail.now.soc, reserve: detail.reserve,
                                                chargeLimit: detail.chargeLimit)
                            if let raw = detail.modeRaw {
                                title(l.t("energy.battery.modeTitle"))
                                mode(raw, key: detail.modeKey, l)
                            }
                            if detail.chargeLimit != nil || detail.reserve != nil {
                                title(l.t("energy.battery.rangeTitle"))
                                range(detail, l)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 24)
                        // anew for other batteries or a new connection, like the energy card's statistics
                        .task(id: HistoryRequest(ids: detail.socIds, connected: connected)) {
                            guard connected else { return }
                            await history.run(session, ids: detail.socIds, capacities: detail.capacities)
                        }
                    }
                }
            }
        }
        .background(.glas(.card))
        .presentationDetents([.large])
        .hpSheetSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.battery.window")
    }

    private var connected: Bool {
        if case .connected = session.status { true } else { false }
    }

    private struct HistoryRequest: Equatable {
        let ids: [String]
        let connected: Bool
    }

    private func title(_ text: String) -> some View {
        Text(text).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label2))
            .padding(.leading, 16).padding(.trailing, 4).padding(.top, 20).padding(.bottom, 7)
            .accessibilityAddTraits(.isHeader)
    }

    /// The mode as Home Assistant has it, with what it means; changing it stays in the web.
    private func mode(_ raw: String, key: String?, _ l: Localizer) -> some View {
        let name = key == "auto" ? l.t("energy.battery.modeAuto") : key == "manual" ? l.t("energy.battery.modeManual") : raw
        let hint = key == "auto" ? l.t("energy.battery.hintModeAuto") : key == "manual" ? l.t("energy.battery.hintModeManual") : nil
        return VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: name).hpText(.body).foregroundStyle(.glas(.label))
            if let hint { Text(verbatim: hint).hpText(.footnote).foregroundStyle(.glas(.label2)) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.vertical, 11)
        .background(.glas(.group), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hp.battery.mode")
    }

    /// "Nutzbar 8,8 kWh", the bar from the reserve to the charge limit, both values and what they mean.
    private func range(_ d: EnergyBattery.Detail, _ l: Localizer) -> some View {
        let words = BatteryText(l)
        let pct = { (v: Double) in l.number(v, maxDecimals: 0) + "\u{00A0}%" }
        let usable = d.capacity.map { ((d.chargeLimit ?? 100) - (d.reserve ?? 0)) / 100 * $0 }
        return VStack(alignment: .leading, spacing: 7) {
          VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(l.t("energy.battery.usable")).foregroundStyle(.glas(.label))
                    Spacer()
                    if let usable { Text(verbatim: words.kwh(usable) + " kWh").foregroundStyle(.glas(.label2)).monospacedDigit() }
                }
                .hpText(.body)
                BatteryRangeBar(reserve: d.reserve, chargeLimit: d.chargeLimit)
            }
            .padding(16)
            if let limit = d.chargeLimit { valueRow(l.t("energy.battery.limitLabel"), pct(limit)) }
            if let reserve = d.reserve { valueRow(l.t("energy.battery.reserveLabel"), pct(reserve)) }
          }
          .background(.glas(.group), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
          .accessibilityElement(children: .combine)
          .accessibilityIdentifier("hp.battery.range")
          Text(l.t("energy.battery.rangeNote")).hpText(.footnote).foregroundStyle(.glas(.label2))
              .padding(.horizontal, 16)
              .accessibilityIdentifier("hp.battery.rangeNote")
        }
    }

    private func valueRow(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name).foregroundStyle(.glas(.label))
            Spacer()
            Text(verbatim: value).foregroundStyle(.glas(.label2)).monospacedDigit()
        }
        .hpText(.body)
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
        .overlay(alignment: .top) { Rectangle().fill(.glas(.sep)).frame(height: 0.5).padding(.leading, 16) }
    }
}

/// The ring with the charge, "71 %", "Entlädt · 1,2 kW · reicht bis ca. 8:00 Uhr", "7,3 von 10 kWh geladen".
private struct BatteryHero: View {
    let detail: EnergyBattery.Detail
    let now: Date
    @Environment(AppModel.self) private var model

    var body: some View {
        let l = model.localizer
        let words = BatteryText(l)
        let nowMs = Int64((now.timeIntervalSince1970 * 1000).rounded(.down))
        HStack(spacing: 16) {
            ZStack {
                Circle().stroke(.glas(.fill), lineWidth: 8)
                Circle().trim(from: 0, to: max(0, min(100, detail.now.soc ?? 0)) / 100)
                    .stroke(.glas(.chartBattery), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                HPIcon("lucide.zap", size: 28, strokeWidth: 2).foregroundStyle(.glas(.greenInk))
            }
            .padding(4)
            .frame(width: 76, height: 76)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                if let soc = detail.now.soc {
                    (Text(verbatim: l.number(soc, maxDecimals: 0)).font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(.glas(.label))
                     + Text(verbatim: "\u{00A0}%").font(.system(size: 17, weight: .semibold)).foregroundStyle(.glas(.label2)))
                        .monospacedDigit()
                    if let state = detail.now.state {
                        let moving = (state == .charging || state == .discharging) && detail.power != nil
                        let rest = [moving ? detail.power.map(words.power) : nil, words.fullAt(detail.fullAt, now: nowMs),
                                    words.lastsUntil(detail.until, now: nowMs)].compactMap { $0 }
                        // in the window the state word is always semibold, black where the line has it grey
                        (Text(l.t("energy.battery.\(state.rawValue)")).fontWeight(.semibold)
                            .foregroundStyle(.glas(state == .reserve ? .warnInk : state == .charging || state == .full ? .greenInk : .label))
                         + Text(verbatim: rest.isEmpty ? "" : " · " + rest.joined(separator: " · ")).foregroundStyle(.glas(.label2)))
                            .hpText(.subhead)
                            .accessibilityIdentifier("hp.battery.state")
                    }
                    if let capacity = detail.capacity {
                        Text(verbatim: words.stored(soc: soc, capacity: capacity)).hpText(.footnote).foregroundStyle(.glas(.label2))
                            .padding(.top, 2)
                    }
                } else {
                    Text(l.t("energy.battery.unavailable")).hpText(.subhead).foregroundStyle(.glas(.label2))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background(.glas(.group), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hp.battery.now")
    }
}

/// The range bar: the reserve in grey, what can be used in the battery's green.
private struct BatteryRangeBar: View {
    let reserve: Double?
    let chargeLimit: Double?

    var body: some View {
        let low = max(0, min(100, reserve ?? 0)), high = max(low, min(100, chargeLimit ?? 100))
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(.glas(.fill))
                if reserve != nil { Rectangle().fill(.glas(.label3)).frame(width: g.size.width * low / 100) }
                Rectangle().fill(.glas(.chartBattery))
                    .overlay { Rectangle().strokeBorder(.glas(.chartBatteryEdge), lineWidth: 1) }
                    .frame(width: g.size.width * (high - low) / 100)
                    .offset(x: g.size.width * low / 100)
            }
        }
        .frame(height: 10)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// "24 Std. | 7 Tage", the charge as a line with the reserve, the phases below, newest first.
private struct BatteryHistoryGroup: View {
    let store: BatteryHistoryStore
    @Binding var span: BatteryWindow.Span
    let nowSoc: Double?
    let reserve: Double?
    let chargeLimit: Double?
    @Environment(AppModel.self) private var model

    var body: some View {
        let l = model.localizer
        VStack(alignment: .leading, spacing: 0) {
            HPSegment([HPSegmentOption(BatteryWindow.Span.day, title: l.t("energy.battery.history24h")),
                       HPSegmentOption(BatteryWindow.Span.week, title: l.t("energy.battery.history7d"))],
                      selection: $span, label: l.t("energy.battery.historySpan"))
                .accessibilityIdentifier("hp.battery.span")
                .padding(.bottom, 12)
            content(l)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .background(.glas(.group), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.battery.history")
    }

    @ViewBuilder private func content(_ l: Localizer) -> some View {
        if let points = store.points {
            let now = store.at
            let start = span == .day ? now - BatteryHistory.day : BatteryText(l).midnight(now - 6 * BatteryHistory.day)
            let step = span == .day ? 5 : 20
            let chart = points.enumerated().filter { $0.element.t >= start && ($0.offset % step == 0 || $0.offset == points.count - 1) }
                .map(\.element)
            if chart.isEmpty {
                note(l.t("energy.battery.historyEmpty"))
            } else {
                let shown = chart.filter { $0.t < now } + (nowSoc.map { [BatteryHistory.Point(t: now, v: $0)] } ?? [])
                SocChart(points: shown, start: start, end: now, reserve: reserve, span: span)
                    .accessibilityLabel(l.t(span == .day ? "energy.battery.historyAriaDay" : "energy.battery.historyAriaWeek"))
                    .padding(.bottom, 8)
                let phases = Array(BatteryHistory.phases(points, now: now).filter { $0.to == nil || $0.to! > start }.reversed())
                if !phases.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(phases, id: \.from) { p in PhaseRow(phase: p, start: start, now: now, reserve: reserve, chargeLimit: chargeLimit) }
                    }
                    .padding(.horizontal, -16)
                }
            }
        } else {
            note(l.t(store.failed ? "energy.battery.historyFailed" : "energy.battery.historyLoading"))
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).hpText(.subhead).foregroundStyle(.glas(.label2))
            .frame(maxWidth: .infinity, minHeight: 96)
            .padding(.bottom, 12)
    }
}

/// One phase: the symbol in its colour, "Entladen von 88 % auf 20 %" with the tag, "Heute 08:10 – 13:05".
private struct PhaseRow: View {
    let phase: BatteryHistory.Phase
    let start: Int64
    let now: Int64
    let reserve: Double?
    let chargeLimit: Double?
    @Environment(AppModel.self) private var model

    var body: some View {
        let words = BatteryText(model.localizer)
        let tag = words.tag(phase, reserve: reserve, chargeLimit: chargeLimit)
        HStack(spacing: 12) {
            HPIcon(phase.kind == .charge ? "lucide.arrow-up-right" : phase.kind == .discharge ? "lucide.arrow-down-right" : "lucide.minus",
                   size: 17, strokeWidth: 2)
                .foregroundStyle(.glas(phase.kind == .rest ? .label : .glyphDark))
                .frame(width: 30, height: 30)
                .background(.glas(phase.kind == .charge ? .green : phase.kind == .discharge ? .orange : .fill2),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                (Text(verbatim: words.what(phase)).foregroundStyle(.glas(.label))
                 + Text(verbatim: tag.map { "  " + $0 } ?? "").font(.footnote.weight(.semibold))
                    .foregroundStyle(.glas(phase.kind == .discharge ? .warnInk : .greenInk)))
                    .hpText(.body)
                Text(verbatim: words.when(phase, start: start, now: now)).hpText(.footnote).foregroundStyle(.glas(.label2))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
        .frame(minHeight: 60)
        .overlay(alignment: .top) { Rectangle().fill(.glas(.sep)).frame(height: 0.5).padding(.leading, 58) }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hp.battery.phase")
    }
}

/// The charge as a line over the span (web `SocChart`): rules at 0, 50 and 100 % with their values on the right, the
/// reserve dashed, the area under the line, a dot at the last reading; the hours (24 h) or weekdays (7 days) below.
struct SocChart: View {
    let points: [BatteryHistory.Point]
    let start: Int64
    let end: Int64
    let reserve: Double?
    let span: BatteryWindow.Span
    /// The energy page's card: the whole day to the next midnight, labels at 0, 6, 12 and 18 o'clock and the rest of the
    /// day as a track (web `EnergyBatterySocChart` without a range).
    var wholeDay = false
    @Environment(AppModel.self) private var model

    private func date(_ ms: Int64) -> Date { Date(timeIntervalSince1970: Double(ms) / 1000) }

    var body: some View {
        let l = model.localizer
        let locale = Locale(identifier: l.locale.rawValue)
        let pct = { (v: Double) in (v / 100).formatted(.percent.precision(.fractionLength(0)).locale(locale)) }
        let rules: [Double] = [0, 50, 100]
        Chart {
            ForEach(rules, id: \.self) { p in
                RuleMark(y: .value("soc", p))
                    .foregroundStyle(.glas(p == 0 ? .sepStrong : .sep))
                    .lineStyle(StrokeStyle(lineWidth: p == 0 ? 1 : 0.5))
            }
            if let reserve {
                RuleMark(y: .value("soc", reserve))
                    .foregroundStyle(.glas(.label2))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            ForEach(points, id: \.t) { p in
                AreaMark(x: .value("t", date(p.t)), y: .value("soc", max(0, min(100, p.v))))
                    .foregroundStyle(.glas(.greenSoft))
            }
            ForEach(points, id: \.t) { p in
                LineMark(x: .value("t", date(p.t)), y: .value("soc", max(0, min(100, p.v))))
                    .foregroundStyle(.glas(.greenInk))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineJoin: .round))
            }
            if wholeDay, let last = points.last, last.t < end {
                RuleMark(xStart: .value("t", date(last.t)), xEnd: .value("t", date(end)), y: .value("soc", 0))
                    .foregroundStyle(.glas(.fill))
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                    .offset(y: -1.5)
            }
            if let last = points.last {
                PointMark(x: .value("t", date(last.t)), y: .value("soc", max(0, min(100, last.v))))
                    .symbolSize(64)
                    .foregroundStyle(.glas(.greenInk))
            }
        }
        .chartXScale(domain: date(start)...date(end))
        .chartYScale(domain: 0...100)
        .chartXAxis {
            AxisMarks(values: ticks()) { v in
                AxisValueLabel {
                    if let d = v.as(Date.self) {
                        Text(verbatim: span == .day ? d.formatted(.dateTime.hour().locale(locale)) : d.formatted(.dateTime.weekday(.abbreviated).locale(locale)))
                    }
                }
                .font(.caption).foregroundStyle(.glas(.label2))
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: yLabels()) { v in
                AxisValueLabel {
                    if let p = v.as(Double.self) {
                        Text(verbatim: reserve.map { abs($0 - p) < 0.01 } == true ? l.t("energy.battery.reserveLine") : pct(p))
                    }
                }
                .font(.caption).foregroundStyle(.glas(.label2))
            }
        }
        .frame(height: 96 + 22)
        .accessibilityElement(children: .ignore)
    }

    /// 50 and 100 % unless the reserve stands near, and the reserve.
    private func yLabels() -> [Double] {
        var out = [50.0, 100].filter { p in reserve.map { abs(p - $0) >= 12 } ?? true }
        if let reserve { out.append(reserve) }
        return out
    }

    /// Every 6 hours on the clock (24 h) or each midnight (7 days), none in the last hours before now.
    private func ticks() -> [Date] {
        let cal = Calendar.current
        var out: [Date] = []
        if wholeDay {
            let day = date(start)
            return [0, 6, 12, 18].compactMap { cal.date(bySettingHour: $0, minute: 0, second: 0, of: day) }
        }
        if span == .day {
            let s = date(start)
            var d = cal.date(bySettingHour: (cal.component(.hour, from: s) / 6) * 6, minute: 0, second: 0, of: s) ?? s
            d = cal.date(byAdding: .hour, value: 6, to: d) ?? d
            while d.timeIntervalSince1970 * 1000 < Double(end - 2 * 3_600_000) {
                out.append(d)
                d = cal.date(byAdding: .hour, value: 6, to: d) ?? d.addingTimeInterval(21_600)
            }
        } else {
            var d = date(start)
            while d.timeIntervalSince1970 * 1000 < Double(end - 6 * 3_600_000) {
                out.append(d)
                d = cal.startOfDay(for: d.addingTimeInterval(30 * 3600))
            }
        }
        return out
    }
}
