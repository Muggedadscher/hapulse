import SwiftUI
import HAPulseKit
import HAPulseUI

/// The energy page's words and numbers (web `EnergyCards.tsx` `fmtEnergy`/`fmtCost`, `EnergyOrigin.tsx`), in the app's
/// language.
struct EnergyPageWords {
    let l: Localizer
    let locale: Locale
    let calendar: Calendar

    init(_ l: Localizer, calendar: Calendar = .current) {
        self.l = l
        locale = Locale(identifier: l.locale.rawValue)
        self.calendar = calendar
    }

    /// Two decimals below 10, one below 100, whole numbers above (web `fmtEnergy`).
    func energy(_ v: Double) -> String {
        let a = abs(v), digits = a >= 100 ? 0 : a >= 10 ? 1 : 2
        return l.number(v, maxDecimals: digits, minDecimals: digits)
    }

    /// The cost as the language writes the currency ("12,34 €", "€12.34"); without a currency two decimals.
    func cost(_ v: Double, _ currency: String?) -> String {
        guard let currency, !currency.isEmpty else { return l.number(v, maxDecimals: 2, minDecimals: 2) }
        return v.formatted(.currency(code: currency).locale(locale))
    }

    /// A whole percent ("85 %" in German, "85%" in English).
    func percent(_ v: Int) -> String {
        (Double(v) / 100).formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    /// "−12 % ggü. gestern"; nil with nothing to compare with.
    func compare(_ change: Int?, _ period: EnergyPagePeriod) -> String? {
        guard let change else { return nil }
        let text = (Double(change) / 100).formatted(.percent.precision(.fractionLength(0)).sign(strategy: .always(includingZero: false)).locale(locale))
        return l.t("energy.compare.\(period.rawValue)", ["change": .text(text.replacingOccurrences(of: "-", with: "−"))])
    }

    /// "Solar, Batterie und Netz".
    func list(_ parts: [String]) -> String { parts.formatted(.list(type: .and).locale(locale)) }

    private var style: Date.FormatStyle { Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone) }
    private var twelveHours: Bool { locale.hourCycle == .oneToTwelve || locale.hourCycle == .zeroToEleven }

    struct Mark { let index: Int; let text: String }

    /// The words under the bars (web `xLabels`): 0, 6, 12, "18 Uhr" (a 12-hour clock: "6 AM"); the weekdays; the 1st,
    /// 8th, 15th, 22nd and 29th day; January, April, July, October.
    func marks(_ bars: [EnergyPage.Bar], _ period: EnergyPagePeriod) -> [Mark] {
        func trimmed(_ s: String) -> String { s.hasSuffix(".") ? String(s.dropLast()) : s }
        switch period {
        case .today:
            let found = [0, 6, 12, 18].compactMap { h in bars.firstIndex { calendar.component(.hour, from: $0.start) == h } }
            return found.enumerated().map { k, i in
                let d = bars[i].start, h = calendar.component(.hour, from: d)
                if twelveHours { return Mark(index: i, text: d.formatted(style.hour())) }
                return Mark(index: i, text: k == found.count - 1 ? l.t("energy.chart.hourLast", ["hour": .number(Double(h))]) : String(h))
            }
        case .week:
            return bars.indices.map { Mark(index: $0, text: trimmed(bars[$0].start.formatted(style.weekday(.abbreviated)))) }
        case .month:
            return [0, 7, 14, 21, 28].filter { $0 < bars.count }.map { Mark(index: $0, text: String($0 + 1)) }
        case .year:
            return [0, 3, 6, 9].filter { $0 < bars.count }.map { Mark(index: $0, text: trimmed(bars[$0].start.formatted(style.month(.abbreviated)))) }
        }
    }
}

/// A card's head on the energy page (web `CardHead`, Glas: the bare 18-point symbol, the title, the period on the right).
private struct EnergyHead: View {
    let icon: String
    let title: String
    var sub: String?
    /// `sub` is a value still to come
    var blank = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // with the accessibility text sizes the period stands under the title, which then has the whole width
        // (no "Energi/e", no "Verbra…")
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 2) {
                    titleRow
                    if let sub { subText(sub) }
                }
                .padding(.vertical, 6)
            } else {
                HStack(spacing: 8) {
                    titleRow
                    Spacer(minLength: 8)
                    if let sub { subText(sub) }
                }
            }
        }
        .frame(minHeight: 44)
        .padding(.leading, 4)
    }

    private var titleRow: some View {
        HStack(spacing: 8) {
            HPIcon(icon, size: 18, strokeWidth: 2).foregroundStyle(.glas(.label2)).accessibilityHidden(true)
            HPWordText(title, style: .title3, lineLimit: 2).foregroundStyle(.glas(.label))
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func subText(_ sub: String) -> some View {
        Text(verbatim: sub).hpText(.subhead).foregroundStyle(.glas(.label2)).lineLimit(1).hpCounting(sub).valueToCome(blank)
    }
}

/// A head and its surface, 6 + 4 apart (web: the head 44 above the card, the card's gap and 4).
private struct EnergySection<Head: View, Content: View>: View {
    let id: String
    @ViewBuilder var head: Head
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            head
            HPCard { content }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.energyPage.\(id)")
    }
}

// MARK: - Tafel

/// The page's head (web `EnergyTafel`): the period, what the home used with the panels' yield and the change against
/// the period before, then the figures in two columns: battery charged and discharged, from and to the grid, the cost.
struct EnergyTafelCard: View {
    let data: EnergyPageStore.Loaded
    let stale: Bool
    @Binding var period: EnergyPagePeriod
    let currency: String?
    @Environment(AppModel.self) private var model

    var body: some View {
        let l = model.localizer
        let w = EnergyPageWords(l)
        let d = data.dashboard
        HPCard {
            VStack(alignment: .leading, spacing: 0) {
                HPSegment(EnergyPagePeriod.allCases.map { HPSegmentOption($0, title: l.t("energy.period.\($0.rawValue)")) },
                          selection: $period, label: l.t("energy.period.ariaLabel"))
                    .accessibilityIdentifier("hp.energyPage.period")
                VStack(alignment: .leading, spacing: 0) {
                    total(d, w, l).padding(.top, 14)
                    figures(d, w, l).padding(.top, 12)
                }
                .opacity(stale ? 0.5 : 1)
                .animation(.easeOut(duration: 0.2), value: stale)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.energyPage.hero")
    }

    private func total(_ d: EnergyDashboard, _ w: EnergyPageWords, _ l: Localizer) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                HPIcon("lucide.house", size: 15, strokeWidth: 2).accessibilityHidden(true)
                Text(l.t("energy.hero.homeConsumption"))
            }
            .hpText(.footnote, weight: .semibold).foregroundStyle(.glas(.label2))
            (Text(verbatim: w.energy(d.homeConsumption)).foregroundStyle(.glas(.label))
             + Text(verbatim: " kWh").font(.hp(.headline)).foregroundStyle(.glas(.label2)))
                .hpText(.figure).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
                .hpCounting(w.energy(d.homeConsumption))
                .valueToCome(data.blank)
            if d.hasSolar {
                HStack(spacing: 6) {
                    HPIcon("lucide.sun", size: 15, strokeWidth: 2).foregroundStyle(.glas(.yellowInk)).accessibilityHidden(true)
                    (Text(verbatim: w.energy(d.solarProduced) + "\u{00A0}kWh ").fontWeight(.semibold).foregroundStyle(.glas(.label))
                     + Text(l.t("home.energy.solarProduced")).foregroundStyle(.glas(.label2)))
                        .monospacedDigit()
                        .hpCounting(w.energy(d.solarProduced))
                        .valueToCome(data.blank)
                }
                .hpText(.subhead)
                .padding(.top, 2)
            }
            if let compare = w.compare(data.change, data.period) {
                Text(verbatim: compare).hpText(.footnote).foregroundStyle(.glas(.label2)).hpCounting(compare).valueToCome(data.blank)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hp.energyPage.home")
    }

    private struct Figure: Identifiable {
        let id: String
        let icon: String
        let label: String
        let value: String
        let unit: String?
    }

    private func figures(_ d: EnergyDashboard, _ w: EnergyPageWords, _ l: Localizer) -> some View {
        var items: [Figure] = []
        if d.hasBattery {
            items.append(Figure(id: "batteryIn", icon: "lucide.battery-plus", label: l.t("energy.tafel.batteryIn"), value: w.energy(d.batteryIn), unit: "kWh"))
            items.append(Figure(id: "battery", icon: "lucide.battery", label: l.t("energy.tafel.batteryOut"), value: w.energy(d.batteryOut), unit: "kWh"))
        }
        if d.hasGrid {
            items.append(Figure(id: "grid", icon: "lucide.arrow-down-to-line", label: l.t("energy.hero.fromGrid"), value: w.energy(d.gridConsumed), unit: "kWh"))
            items.append(Figure(id: "returned", icon: "lucide.arrow-up-from-line", label: l.t("energy.hero.returned"), value: w.energy(d.gridReturned), unit: "kWh"))
        }
        if let cost = d.cost {
            items.append(Figure(id: "cost", icon: currency?.uppercased() == "EUR" ? "lucide.euro" : "lucide.banknote",
                                label: l.t("energy.hero.gridCost"), value: w.cost(cost, currency), unit: nil))
        }
        // two columns; an odd last one takes the row
        let rows = stride(from: 0, to: items.count, by: 2).map { Array(items[$0..<min($0 + 2, items.count)]) }
        return VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(rows[r].indices, id: \.self) { k in
                        cell(rows[r][k])
                            .overlay(alignment: .leading) { if k > 0 { Rectangle().fill(.glas(.sep)).frame(width: 0.5) } }
                    }
                }
                .overlay(alignment: .top) { Rectangle().fill(.glas(.sep)).frame(height: 0.5) }
            }
        }
        .padding(.horizontal, -4)
    }

    private func cell(_ f: Figure) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                HPIcon(f.icon, size: 15, strokeWidth: 2).accessibilityHidden(true)
                Text(f.label).lineLimit(1)
            }
            .hpText(.footnote, weight: .semibold).foregroundStyle(.glas(.label2))
            (Text(verbatim: f.value).foregroundStyle(.glas(.label))
             + Text(verbatim: f.unit.map { " " + $0 } ?? "").font(.hp(.headline)).foregroundStyle(.glas(.label2)))
                .hpText(.title1, weight: .semibold).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
                .hpCounting(f.value)
                .valueToCome(data.blank)
        }
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 8))
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hp.energyPage.figure.\(f.id)")
    }
}

// MARK: - Consumption and solar

/// A part of a bar or a share, with its colour.
private enum OriginKind {
    case solar, battery, grid

    var fill: GlasColor {
        switch self {
        case .solar: .chartSolar
        case .battery: .chartBattery
        case .grid: .chartNetz
        }
    }

    var edge: GlasColor? {
        switch self {
        case .solar: .chartSolarEdge
        case .battery: .chartBatteryEdge
        case .grid: nil
        }
    }
}

private struct ShareRow: Identifiable {
    let kind: OriginKind
    let label: String
    let pct: Int
    var id: String { label }
}

/// "Consumption" (web `EnergyUsageCard`): where the home's power came from: "85 % aus eigenem Strom", the shares, the
/// period's chart by origin with its average.
struct EnergyUsageCard: View {
    let data: EnergyPageStore.Loaded
    @Environment(AppModel.self) private var model

    var body: some View {
        let l = model.localizer
        let w = EnergyPageWords(l)
        let d = data.dashboard, s = data.shares
        let own = d.hasSolar || d.hasBattery
        var rows: [ShareRow] = []
        if d.hasSolar { rows.append(ShareRow(kind: .solar, label: l.t("energy.usage.fromSolar"), pct: s.homePct.solar)) }
        if d.hasBattery { rows.append(ShareRow(kind: .battery, label: l.t("energy.usage.fromBattery"), pct: s.homePct.battery)) }
        if d.hasGrid { rows.append(ShareRow(kind: .grid, label: l.t("energy.usage.fromGrid"), pct: s.homePct.grid)) }
        let any = data.blank || data.bars.contains { $0.hasData }
        return EnergySection(id: "usage") {
            EnergyHead(icon: "lucide.zap", title: l.t("energy.usage.title"), sub: l.t("energy.scope.\(data.period.rawValue)"))
        } content: {
            VStack(alignment: .leading, spacing: 0) {
                if !any {
                    Text(l.t("energy.sources.empty")).hpText(.subhead).foregroundStyle(.glas(.label2))
                } else {
                    if own && s.home > 0 {
                        BigShare(text: w.percent(s.homePct.own), label: l.t("energy.usage.own"), blank: data.blank)
                        ShareList(rows: rows, w: w, blank: data.blank).padding(.top, 8)
                    }
                    OriginChart(bars: data.bars.map { b in
                        OriginChart.Column(parts: [(.grid, b.flows.gridHome), (.battery, b.flows.batteryHome), (.solar, b.flows.solarHome)],
                                           total: b.flows.home, bar: b)
                    }, period: data.period, blank: data.blank, average: true, label: l.t("energy.usage.chartAria", ["parts": .text(w.list(rows.map(\.label)))]))
                    .padding(.top, 8)
                }
            }
        }
    }
}

/// "Solar" (web `EnergySolarShareCard`): where the solar went: "65 % selbst genutzt", the shares, the chart by
/// destination without an average.
struct EnergySolarCard: View {
    let data: EnergyPageStore.Loaded
    @Environment(AppModel.self) private var model

    var body: some View {
        let l = model.localizer
        let w = EnergyPageWords(l)
        let d = data.dashboard, s = data.shares
        var rows = [ShareRow(kind: .solar, label: l.t("energy.solarShare.toHome"), pct: s.solarPct.home)]
        if d.hasBattery { rows.append(ShareRow(kind: .battery, label: l.t("energy.solarShare.toBattery"), pct: s.solarPct.battery)) }
        if d.hasGrid { rows.append(ShareRow(kind: .grid, label: l.t("energy.solarShare.toGrid"), pct: s.solarPct.grid)) }
        return EnergySection(id: "solar") {
            EnergyHead(icon: "lucide.sun", title: l.t("energy.solar.title"), sub: l.t("energy.scope.\(data.period.rawValue)"))
        } content: {
            VStack(alignment: .leading, spacing: 0) {
                if s.produced > 0 {
                    BigShare(text: w.percent(s.solarPct.selfUsed), label: l.t("energy.solarShare.self"), blank: data.blank)
                    ShareList(rows: rows, w: w, blank: data.blank).padding(.top, 8)
                } else {
                    Text(l.t("energy.solarShare.none")).hpText(.subhead).foregroundStyle(.glas(.label2))
                }
                if data.blank || data.bars.contains(where: \.hasData) {
                    OriginChart(bars: data.bars.map { b in
                        let f = b.flows
                        return OriginChart.Column(parts: [(.grid, f.solarGrid), (.battery, f.solarBattery), (.solar, f.solarHome)],
                                                  total: f.solarGrid + f.solarBattery + f.solarHome, bar: b)
                    }, period: data.period, blank: data.blank, average: false, label: l.t("energy.solarShare.chartAria", ["parts": .text(w.list(rows.map(\.label)))]))
                    .padding(.top, 8)
                }
            }
        }
    }
}

/// "85 %" big with "aus eigenem Strom" beside it.
private struct BigShare: View {
    let text: String
    let label: String
    let blank: Bool

    var body: some View {
        FigureLine(text, blank: blank) { Text(label).hpText(.headline) }
            .accessibilityIdentifier("hp.energyPage.big")
    }
}

private struct ShareList: View {
    let rows: [ShareRow]
    let w: EnergyPageWords
    let blank: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(rows) { r in
                HStack(spacing: 8) {
                    Circle().fill(.glas(r.kind.fill))
                        .overlay { if let edge = r.kind.edge { Circle().strokeBorder(.glas(edge), lineWidth: 1) } }
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                    Text(verbatim: r.label).frame(maxWidth: .infinity, alignment: .leading)
                    Text(verbatim: w.percent(r.pct)).monospacedDigit().hpCounting(w.percent(r.pct)).valueToCome(blank)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .hpText(.footnote)
        .foregroundStyle(.glas(.label2))
    }
}

/// The period's chart (web `OriginChart`): stacked columns with the axis on the right, the dashed average over the
/// finished columns and its line below; hours and days still to come and those without data as stubs.
private struct OriginChart: View {
    struct Column {
        /// bottom to top
        let parts: [(OriginKind, Double)]
        let total: Double
        let bar: EnergyPage.Bar
    }

    let bars: [Column]
    let period: EnergyPagePeriod
    /// Grey columns: the values are still to come.
    let blank: Bool
    let average: Bool
    let label: String
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.hpLevel) private var level

    @ScaledMetric(relativeTo: .caption) private var scaledAxis: CGFloat = 44
    @ScaledMetric(relativeTo: .caption) private var scaledLine: CGFloat = 14
    private var axisWidth: CGFloat { min(scaledAxis, ChartAxis.widest) }

    /// Per count of columns: space between them, their widest, the radius of their top, how much later each one grows.
    private var look: (gap: CGFloat, widest: CGFloat, radius: CGFloat, delay: Double) {
        bars.count <= 12 ? (4, 26, 6, 0.04) : bars.count <= 25 ? (3, 14, 4, 0.014) : (3, 10, 3, 0.009)
    }
    /// under the finger drawn over the columns
    @State private var scrubbed: Int?
    @State private var plotWidth: CGFloat = 0

    private func centre(_ i: Int) -> CGFloat {
        let step = (plotWidth + look.gap) / CGFloat(bars.count)
        return (CGFloat(i) + 0.5) * step - look.gap / 2
    }

    private func index(_ x: CGFloat) -> Int? {
        guard plotWidth > 0, !bars.isEmpty else { return nil }
        let i = min(bars.count - 1, max(0, Int(x / ((plotWidth + look.gap) / CGFloat(bars.count)))))
        return bars[i].bar.future || !bars[i].bar.hasData ? nil : i
    }

    var body: some View {
        let l = model.localizer
        let w = EnergyPageWords(l)
        let step = Energy.axisStep(bars.map(\.total).max() ?? 0), top = 2 * step
        let done = bars.filter { !$0.bar.future && !$0.bar.current && $0.bar.hasData }
        let avg = average && !done.isEmpty ? done.reduce(0) { $0 + $1.total } / Double(done.count) : nil
        let height: CGFloat = typeSize.isAccessibilitySize ? 200 : 150
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if level {
                    // a little higher where its column has to end on a line with the other
                    GeometryReader { plot($0.size.height, step: step, top: top, avg: avg, w) }
                        .frame(minHeight: height, idealHeight: height, maxHeight: height + EnergyCard.give)
                } else {
                    plot(height, step: step, top: top, avg: avg, w)
                }
            }
            // room for the top value's label, which stands centred on the top line
            .padding(.top, 10)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(blank ? label + " " + l.t("energy.loading") : label)
            .accessibilityIdentifier("hp.energyPage.chart")
            marks(w)
            if let words = blank && average ? 1 : avg {
                let key = switch period {
                case .today: "energy.chart.avgHour"
                case .week, .month: "energy.chart.avgDay"
                case .year: "energy.chart.avgMonth"
                }
                Text(l.t(key, ["value": .text(l.number(words, maxDecimals: 1, minDecimals: 1))]))
                    .hpText(.footnote).foregroundStyle(.glas(.label2))
                    .valueToCome(blank)
                    .padding(.top, 2)
            }
        }
    }

    private func plot(_ height: CGFloat, step: Double, top: Double, avg: Double?, _ w: EnergyPageWords) -> some View {
        let l = model.localizer
        return HStack(alignment: .top, spacing: 0) {
            HStack(alignment: .bottom, spacing: look.gap) {
                if blank {
                    HPGreyColumns(bars.count, spacing: look.gap, widest: look.widest, radius: look.radius)
                } else {
                    ForEach(bars.indices, id: \.self) { i in
                        column(bars[i], top: top, height: height)
                            .hpGrow(delay: Double(i) * look.delay)
                            .opacity(scrubbed != nil && scrubbed != i ? 0.35 : 1)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .frame(height: height, alignment: .bottom)
            .hpGrowsInView()
            .background(alignment: .bottom) { rules(top: top, average: avg, height: height) }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { plotWidth = $0 }
            .overlay(alignment: .topLeading) {
                if let i = scrubbed, bars.indices.contains(i) {
                    HPScrubPlace(x: centre(i), width: plotWidth) {
                        HPScrubBubble(when: EnergyText(l).when(bars[i].bar, period), value: w.energy(bars[i].total) + " kWh")
                    }
                    .offset(y: -22)
                }
            }
            .contentShape(Rectangle())
            .hpScrub { x in scrubbed = x.flatMap(index) }
            .hpScrubFeedback(scrubbed)
            .hpAnimation(.spring(duration: 0.35), value: scrubbed)
            // a new period and the first values grow their columns anew
            .id("\(period.rawValue)\(blank)")
            axis(step: step, top: top, average: avg, height: height, l)
        }
    }

    @ViewBuilder
    private func column(_ c: Column, top: Double, height: CGFloat) -> some View {
        if c.bar.future || !c.bar.hasData {
            Capsule().fill(.glas(.fill)).frame(maxWidth: look.widest).frame(height: 3)
        } else if c.total <= 1e-9 {
            Color.clear.frame(height: 1)
        } else {
            let total = height * max(0.015, min(1, c.total / top))
            // from the top solar, battery, grid; 1.5 apart, each its share
            let parts = c.parts.filter { $0.1 > c.total * 1e-6 }.reversed().map { $0 }
            VStack(spacing: 1.5) {
                ForEach(parts.indices, id: \.self) { k in
                    let (kind, value) = parts[k]
                    Rectangle().fill(.glas(kind.fill))
                        .overlay { if let edge = kind.edge { Rectangle().strokeBorder(.glas(edge), lineWidth: 1) } }
                        .frame(height: max(0, (total - 1.5 * CGFloat(parts.count - 1)) * value / c.total))
                }
            }
            .frame(maxWidth: look.widest)
            .frame(height: total, alignment: .bottom)
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: look.radius, topTrailingRadius: look.radius, style: .continuous))
        }
    }

    private func rules(top: Double, average: Double?, height: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            ForEach([0, 0.5, 1.0], id: \.self) { f in
                Group {
                    if f == 0 {
                        Rectangle().fill(.glas(.sepStrong)).frame(height: 1)
                    } else {
                        Line().stroke(.glas(.sep), style: StrokeStyle(lineWidth: 1, dash: [2, 3])).frame(height: 1)
                    }
                }
                .offset(y: -height * f)
            }
            if let average {
                Line().stroke(.glas(.chartAvg), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .frame(height: 1)
                    .opacity(0.7)
                    .offset(y: -height * min(1, average / top))
            }
        }
        .frame(height: height, alignment: .bottom)
    }

    private func axis(step: Double, top: Double, average: Double?, height: CGFloat, _ l: Localizer) -> some View {
        let ticks = [0, step, top]
        return ZStack(alignment: .bottomTrailing) {
            ForEach(ticks.indices, id: \.self) { k in
                let v = ticks[k]
                let hidden = ChartAxis.touches(v, average, top: top, height: height, line: scaledLine)
                Text(verbatim: l.number(v, maxDecimals: 2) + (k == 2 ? " kWh" : ""))
                    .fixedSize()
                    .opacity(hidden || blank ? 0 : 1)
                    .alignmentGuide(.bottom) { $0[VerticalAlignment.center] }
                    .offset(y: -height * v / top)
            }
            if let average {
                Text(verbatim: "Ø").fontWeight(.semibold).foregroundStyle(.glas(.label))
                    .alignmentGuide(.bottom) { $0[VerticalAlignment.center] }
                    .offset(y: -height * min(1, average / top))
            }
        }
        .hpText(.caption1)
        .foregroundStyle(.glas(.label2))
        .monospacedDigit()
        .dynamicTypeSize(...ChartAxis.largest)
        .frame(width: axisWidth, height: height, alignment: .bottomTrailing)
    }

    private func marks(_ w: EnergyPageWords) -> some View {
        let byIndex = Dictionary(w.marks(bars.map(\.bar), period).map { ($0.index, $0.text) }, uniquingKeysWith: { a, _ in a })
        return HStack(spacing: look.gap) {
            ForEach(bars.indices, id: \.self) { i in
                ZStack {
                    Color.clear.frame(height: 1)
                    // no width of its own: it would push the columns apart
                    if let text = byIndex[i] { Text(verbatim: text).fixedSize().frame(width: 0) }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .hpText(.caption1)
        .foregroundStyle(.glas(.label2))
        .dynamicTypeSize(...ChartAxis.largest)
        .padding(.trailing, axisWidth)
        .accessibilityHidden(true)
    }
}

private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: rect.minX, y: rect.midY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}

// MARK: - Devices, water, gas

/// "Geräte" (web `EnergyDevicesCard`): each device's consumption with a bar relative to the largest.
struct EnergyDevicesCard: View {
    let dashboard: EnergyDashboard
    let blank: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.hpLevel) private var level

    var body: some View {
        let l = model.localizer
        let w = EnergyPageWords(l)
        let most = max(0.001, dashboard.devices.map(\.consumed).max() ?? 0)
        EnergySection(id: "devices") {
            EnergyHead(icon: "lucide.plug", title: l.t("energy.devices.title"), sub: w.energy(dashboard.devicesTotal) + " kWh", blank: blank)
        } content: {
            if dashboard.devices.isEmpty {
                Text(l.t("energy.devices.empty")).hpText(.subhead).foregroundStyle(.glas(.label2))
            } else {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 14) {
                    ForEach(dashboard.devices, id: \.id) { d in
                        GridRow {
                            Text(verbatim: d.name).hpText(.subhead).foregroundStyle(.glas(.label))
                                .frame(minWidth: 96, maxWidth: .infinity, maxHeight: level ? .infinity : nil, alignment: .leading)
                            Capsule().fill(.glas(.fill)).frame(height: 6)
                                .opacity(blank ? 0 : 1)
                                .overlay { if blank { HPGrey(Capsule()) } }
                                .overlay(alignment: .leading) {
                                    GeometryReader { g in
                                        Capsule().fill(.accentPart(.accent)).frame(width: blank ? 0 : g.size.width * max(0, min(1, d.consumed / most)))
                                            .hpAnimation(HPMotion.smooth, value: blank ? 0 : d.consumed / most)
                                    }
                                    .hpDrawsAcross()
                                }
                                .frame(minWidth: 48, maxWidth: .infinity)
                                .accessibilityHidden(true)
                            Text(verbatim: w.energy(d.consumed) + " kWh").hpText(.footnote, weight: .semibold)
                                .foregroundStyle(.glas(.label2)).monospacedDigit()
                                .hpCounting(w.energy(d.consumed))
                                .valueToCome(blank)
                                .gridColumnAlignment(.trailing)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }
}

/// "Wasser" and "Gas" (web `EnergyWaterCard`, `EnergyGasCard`): the total as the card's figure; water with more than one
/// meter lists each.
struct EnergyMeterCard: View {
    enum Kind { case water, gas }
    let kind: Kind
    let dashboard: EnergyDashboard
    let blank: Bool
    @Environment(AppModel.self) private var model

    var body: some View {
        let l = model.localizer
        let w = EnergyPageWords(l)
        let d = dashboard
        let unit = kind == .water ? d.waterUnit : d.gasUnit
        let total = w.energy(kind == .water ? d.waterConsumed : d.gasConsumed) + " " + unit
        let title = l.t(kind == .water ? "energy.water.title" : "energy.gas.title")
        let icon = kind == .water ? "lucide.droplets" : "lucide.flame"
        let id = kind == .water ? "water" : "gas"
        if kind == .water && d.water.count > 1 {
            EnergySection(id: id) {
                EnergyHead(icon: icon, title: title, sub: total, blank: blank)
            } content: {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(d.water, id: \.id) { m in
                        HStack {
                            Text(verbatim: Self.meterName(m.id)).foregroundStyle(.glas(.label2)).frame(maxWidth: .infinity, alignment: .leading)
                            Text(verbatim: w.energy(m.consumed) + " " + unit).fontWeight(.semibold).foregroundStyle(.glas(.label)).monospacedDigit()
                                .valueToCome(blank)
                        }
                        .hpText(.subhead)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        } else {
            EnergySection(id: id) {
                EnergyHead(icon: icon, title: title)
            } content: {
                Text(verbatim: total).hpText(.title2, weight: .semibold).monospacedDigit().foregroundStyle(.glas(.label)).hpCounting(total).valueToCome(blank)
            }
        }
    }

    /// The meter's name as the web makes it: the id's second part with spaces ("sensor.garten_wasser" → "garten wasser").
    static func meterName(_ id: String) -> String {
        let parts = id.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        return parts.count > 1 ? parts[1].replacingOccurrences(of: "_", with: " ") : id
    }
}

// MARK: - Not set up

/// Home Assistant has no energy settings yet (web `EnergyNotConfigured`): what is missing, the way to Home Assistant's
/// energy settings.
struct EnergyNotConfiguredCard: View {
    let address: URL?
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        let l = model.localizer
        HPCard {
            VStack(spacing: 0) {
                HPIcon("lucide.zap", size: 28, strokeWidth: 1.75).foregroundStyle(.glas(.label2))
                    .hpSymbolFrame(56)
                    .background(.glas(.fill), in: Circle())
                    .accessibilityHidden(true)
                Text(l.t("energy.notConfigured.title")).hpText(.headline).foregroundStyle(.glas(.label))
                    .multilineTextAlignment(.center)
                    .padding(.top, 12)
                Text(l.t("energy.notConfigured.description")).hpText(.subhead).foregroundStyle(.glas(.label2))
                    .multilineTextAlignment(.center)
                    .padding(.top, 4)
                if let url = address.map({ $0.appending(path: "config/energy") }) {
                    Button { openURL(url) } label: {
                        HStack(spacing: 6) {
                            Text(l.t("energy.notConfigured.openSettings"))
                            HPIcon("lucide.external-link", size: 18, strokeWidth: 2).accessibilityHidden(true)
                        }
                        .hpText(.headline)
                        .foregroundStyle(.accentPart(.onProminent))
                        .padding(.horizontal, 20)
                        .frame(minHeight: 48)
                        .background(.accentPart(.prominent), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 16)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.energyPage.notConfigured")
    }
}
