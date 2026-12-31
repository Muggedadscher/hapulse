import SwiftUI
import HAPulseKit
import HAPulseUI

/// The overview's energy card (web `EnergyGlas.tsx`, Glas variant V4): the segment Tag | Woche | Monat, what the home
/// used with the change against the period before and the panels' yield, the bars (grid at the bottom, the home battery
/// in the middle, the solar the home used itself on top) with the axis on the right and the dashed average, hours still
/// to come as stubs; below it the battery right now. A tap on a bar shows its value above the chart, a second tap hides
/// it. Data from `EnergyStore`; until the first is in, the card stands there without its values, as high as with them; while
/// another period loads, the last one stays dimmed. Not set up in Home Assistant: no
/// card (the web shows its setup prompt). "Details" leads to the energy page.
struct EnergyCard: View {
    /// How much higher the bars may be, where the card ends on a line with others.
    static let give: CGFloat = 40
    let data: EnergyStore.Loaded
    let stale: Bool
    @Binding var period: EnergyPeriod
    /// "Details": the page opens the energy page
    var onDetails: () -> Void = {}
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let l = model.localizer
        let words = EnergyText(l)
        let prefs = data.prefs
        VStack(alignment: .leading, spacing: 6) {
            HPCardHead(l.t("home.energy.title"), icon: "lucide.zap", link: l.t("home.energy.details"), action: onDetails)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("hp.energy.details")
            HPCard {
                VStack(alignment: .leading, spacing: 0) {
                    HPSegment(EnergyPeriod.allCases.map { HPSegmentOption($0, title: l.t(Self.periodKey[$0]!)) },
                              selection: $period, label: l.t("energy.period.ariaLabel"))
                        .accessibilityIdentifier("hp.energy.period")
                    VStack(alignment: .leading, spacing: 0) {
                        figure(words, l)
                            .padding(.top, 12)
                        EnergyChart(data: data, words: words)
                            .padding(.top, 22)
                            // a new period and the first values draw their bars anew, no bar wanders into another
                            .id("\(data.period.rawValue)\(data.blank)")
                        legend(words, l)
                            .padding(.top, 12)
                    }
                    .opacity(stale ? 0.5 : 1)
                    .animation(.easeOut(duration: 0.2), value: stale)
                    if prefs.hasBattery {
                        EnergyBatteryLine(prefs: prefs)
                            .padding(.top, 14)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.energy")
    }

    static let periodKey: [EnergyPeriod: String] = [.day: "glas.energy.period.day", .week: "energy.period.week", .month: "energy.period.month"]

    /// "8,4 kWh Verbrauch", below it the change and the PV yield.
    private func figure(_ words: EnergyText, _ l: Localizer) -> some View {
        let compare = words.compare(data.change, data.period)
        return VStack(alignment: .leading, spacing: 2) {
            FigureLine(words.figure(data.home), blank: data.blank) {
                (Text(verbatim: "kWh ").fontWeight(.semibold) + Text(l.t("glas.energy.consumption"))).hpText(.headline, weight: .regular)
            }
            if compare != nil || data.prefs.hasSolar {
                HPFlow(spacing: 12) {
                    if let compare {
                        Text(verbatim: compare).hpText(.subhead).foregroundStyle(.glas(.label2)).valueToCome(data.blank)
                    }
                    if data.prefs.hasSolar {
                        HStack(spacing: 6) {
                            HPIcon("lucide.sun", size: 15, strokeWidth: 2.25).foregroundStyle(.glas(.yellowInk)).accessibilityHidden(true)
                            (Text(verbatim: words.figure(data.produced) + " kWh ").fontWeight(.semibold).foregroundStyle(.glas(.label))
                             + Text(l.t("home.energy.solarProduced")).foregroundStyle(.glas(.label2)))
                                .hpText(.subhead)
                                .hpCounting(words.figure(data.produced))
                                .valueToCome(data.blank)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private func legend(_ words: EnergyText, _ l: Localizer) -> some View {
        let average = data.blank ? 1 : Energy.average(data.bars)
        return HPFlow(spacing: 14) {
            if data.prefs.hasGrid { key(.chartNetz, nil, l.t("energy.sources.legendGrid")) }
            if data.prefs.hasBattery { key(.chartBattery, .chartBatteryEdge, l.t("energy.sources.legendBattery")) }
            if data.prefs.hasSolar { key(.chartSolar, .chartSolarEdge, l.t("energy.sources.legendSolar")) }
            if let average {
                Text(l.t(data.period == .day ? "glas.energy.avgHour" : "glas.energy.avgDay", ["value": .text(words.one(average))]))
                    .valueToCome(data.blank)
                    .accessibilityHidden(true) // the chart says it
            }
        }
        .hpText(.footnote)
        .foregroundStyle(.glas(.label2))
    }

    private func key(_ fill: GlasColor, _ edge: GlasColor?, _ text: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(.glas(fill)).overlay { if let edge { Circle().strokeBorder(.glas(edge), lineWidth: 1) } }
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text(verbatim: text)
        }
    }
}

/// A big number and its words on one line; where the line is too narrow for them (largest text on the phone) the words
/// stand below it, uncut.
struct FigureLine<Words: View>: View {
    let figure: String
    let blank: Bool
    let words: Words

    /// `blank`: only the place of the number
    init(_ figure: String, blank: Bool = false, @ViewBuilder words: () -> Words) {
        self.figure = figure
        self.blank = blank
        self.words = words()
    }

    var body: some View {
        let number = Text(verbatim: figure).hpText(.figure).monospacedDigit().foregroundStyle(.glas(.label)).hpCounting(figure).valueToCome(blank)
        let words = self.words.foregroundStyle(.glas(.label2))
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 4) { number; words }.lineLimit(1)
            VStack(alignment: .leading, spacing: 0) {
                number.lineLimit(1).minimumScaleFactor(0.7)
                words
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// The place of a text whose value is not there yet: grey, as wide and as high as the text. The value then stands there at
    /// once, it does not count up from a made-up one.
    fileprivate func valueToCome(_ blank: Bool) -> some View {
        opacity(blank ? 0 : 1)
            .overlay { if blank { RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.glas(.fill)).padding(.vertical, 2) } }
            .accessibilityHidden(blank)
            .id(blank)
    }
}

/// The value axis beside the energy bars (overview and energy page): it grows with the type size up to `largest`, so the
/// bars keep more than half the width of a phone; VoiceOver and the text beside the chart say the values in full size.
enum ChartAxis {
    static let largest = DynamicTypeSize.accessibility1
    static let widest: CGFloat = 80
    static let tallestLine: CGFloat = 26

    /// A tick the "Ø" would touch is left out: closer than a line of text, at least a tenth of the axis.
    static func touches(_ value: Double, _ average: Double?, top: Double, height: CGFloat, line: CGFloat) -> Bool {
        guard let average, top > 0 else { return false }
        return abs(value - average) / top < max(0.1, Double(min(line, tallestLine) / height))
    }
}

/// The bars with their axis, the average and the value of the picked bar.
private struct EnergyChart: View {
    let data: EnergyStore.Loaded
    let words: EnergyText
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.hpLevel) private var level
    @State private var picked: Int?
    @State private var hovered: Int?
    /// under the finger drawn over the bars
    @State private var scrubbed: Int?
    @State private var bubbleWidth: CGFloat = 0

    /// Per period: space between the bars, their widest, the radius of their top, how much later each bar grows.
    private var look: (gap: CGFloat, widest: CGFloat, radius: CGFloat, delay: Double) {
        switch data.period {
        case .day: (3, 14, 4, 0.014)
        case .week: (4, 26, 6, 0.04)
        case .month: (3, 10, 3, 0.009)
        }
    }

    /// The axis' labels to the right of the plot.
    @ScaledMetric(relativeTo: .caption) private var scaledAxis: CGFloat = 44
    @ScaledMetric(relativeTo: .caption) private var scaledLine: CGFloat = 14
    private var axisWidth: CGFloat { min(scaledAxis, ChartAxis.widest) }

    var body: some View {
        let l = model.localizer
        let bars = data.bars
        let step = Energy.axisStep(bars.map(\.total).max() ?? 0), top = 2 * step
        let average = Energy.average(bars)
        let own: CGFloat = typeSize.isAccessibilitySize ? 180 : 132
        let lit = scrubbed ?? hovered ?? picked
        let chart = { (height: CGFloat) in
            HStack(alignment: .top, spacing: 0) {
                plot(bars, top: top, average: average, height: height, lit: lit)
                axis(step: step, top: top, average: average, height: height)
            }
        }
        VStack(alignment: .leading, spacing: 6) {
            if level {
                GeometryReader { chart($0.size.height) }.frame(minHeight: own, idealHeight: own, maxHeight: own + EnergyCard.give)
            } else {
                chart(own)
            }
            marks(l)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(chartLabel(l, average))
        .accessibilityIdentifier("hp.energy.chart")
    }

    private func plot(_ bars: [Energy.Bar], top: Double, average: Double?, height: CGFloat, lit: Int?) -> some View {
        let solar = data.prefs.hasSolar, battery = data.prefs.hasBattery
        return HStack(alignment: .bottom, spacing: look.gap) {
            ForEach(bars.indices, id: \.self) { i in
                column(bars[i], top: top, height: height)
                    .hpGrow(delay: Double(i) * look.delay)
                    .opacity(lit != nil && lit != i ? 0.35 : 1)
                    .frame(maxWidth: .infinity)
                    .accessibilityElement()
                    .accessibilityLabel(words.spoken(bars[i], data.period, solar: solar, battery: battery))
                    .accessibilityHidden(bars[i].isStub || data.blank)
            }
        }
        .frame(height: height, alignment: .bottom)
        .hpGrowsInView()
        .background(alignment: .bottom) { rules(top: top, average: average, height: height) }
        .overlay(alignment: .topLeading) { bubbleLayer(bars, top: top, height: height, lit: lit) }
        .contentShape(Rectangle())
        .onTapGesture(coordinateSpace: .local) { at in pick(at.x, bars) }
        .hpScrub { x in
            scrubbed = x.flatMap { index($0, bars) }
            // the finger's value goes with it, no older pick comes back
            picked = nil
        }
        .hpScrubFeedback(scrubbed)
        .onContinuousHover(coordinateSpace: .local) { phase in
            switch phase {
            case .active(let at): hovered = index(at.x, bars)
            case .ended: hovered = nil
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { plotWidth = $0 }
        .hpAnimation(.spring(duration: 0.35), value: lit)
    }

    @State private var plotWidth: CGFloat = 0

    private func index(_ x: CGFloat, _ bars: [Energy.Bar]) -> Int? {
        guard plotWidth > 0, !bars.isEmpty, !data.blank else { return nil }
        let column = (plotWidth - look.gap * CGFloat(bars.count - 1)) / CGFloat(bars.count)
        let i = min(bars.count - 1, max(0, Int(x / (column + look.gap))))
        return bars[i].isStub ? nil : i
    }

    private func pick(_ x: CGFloat, _ bars: [Energy.Bar]) {
        let i = index(x, bars)
        picked = i == picked ? nil : i
    }

    private func centre(_ i: Int, _ n: Int) -> CGFloat {
        let column = (plotWidth - look.gap * CGFloat(n - 1)) / CGFloat(n)
        return column * (CGFloat(i) + 0.5) + look.gap * CGFloat(i)
    }

    /// One bar: its parts from the top (solar, battery, grid), at least 1.5 % high; a stub for what is still to come.
    @ViewBuilder
    private func column(_ bar: Energy.Bar, top: Double, height: CGFloat) -> some View {
        if bar.isStub || data.blank {
            Capsule().fill(.glas(.fill)).frame(maxWidth: look.widest).frame(height: 3)
        } else if !bar.hasData {
            Color.clear.frame(height: 1)
        } else {
            let share = bar.total > 0 ? max(0.015, min(1, bar.total / top)) : 0.015
            let total = height * share
            // from the top solar, battery, grid; 1.5 apart, each its share, the bottom one fills the rest (web `col--both`)
            let parts = bar.total <= 0 ? [(1.0, GlasColor.chartNetz, GlasColor?.none)]
                : [(bar.solar, .chartSolar, .chartSolarEdge), (bar.battery, .chartBattery, .chartBatteryEdge), (bar.grid, .chartNetz, nil)]
                    .filter { $0.0 > 0 }
            VStack(spacing: 1.5) {
                ForEach(parts.indices, id: \.self) { k in
                    let (value, fill, edge) = parts[k]
                    Rectangle().fill(.glas(fill))
                        .overlay { if let edge { Rectangle().strokeBorder(.glas(edge), lineWidth: 1) } }
                        .frame(height: k == parts.count - 1 ? nil : total * value / max(bar.total, 1e-9))
                        .frame(maxHeight: k == parts.count - 1 ? .infinity : nil)
                }
            }
            .frame(maxWidth: look.widest)
            .frame(height: total)
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: look.radius, topTrailingRadius: look.radius, style: .continuous))
        }
    }

    /// Fine lines at 0, step and top, the dashed average.
    private func rules(top: Double, average: Double?, height: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            ForEach([0, 0.5, 1.0], id: \.self) { f in
                Rectangle().fill(.glas(f == 0 ? .sepStrong : .sep)).frame(height: 1).offset(y: -height * f)
            }
            if let average {
                Line().stroke(.glas(.chartAvg), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .frame(height: 1)
                    .opacity(0.7)
                    .offset(y: -height * min(1, average / top))
            }
        }
        .frame(height: height, alignment: .bottom)
        .accessibilityHidden(true)
    }

    /// Right of the plot: the values of the lines, "kWh" at the top, "Ø" at the average; a value the Ø would touch is left out.
    private func axis(step: Double, top: Double, average: Double?, height: CGFloat) -> some View {
        let l = model.localizer
        let ticks = [0, step, top]
        return ZStack(alignment: .bottomLeading) {
            ForEach(ticks.indices, id: \.self) { k in
                let v = ticks[k]
                let hidden = ChartAxis.touches(v, average, top: top, height: height, line: scaledLine)
                Text(verbatim: l.number(v, maxDecimals: 2) + (k == 2 ? " kWh" : ""))
                    .fixedSize()
                    .opacity(hidden || data.blank ? 0 : 1)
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
        .frame(width: axisWidth, height: height, alignment: .bottomLeading)
        .padding(.leading, 4)
        .accessibilityHidden(true)
    }

    /// The words under the bars, each under its own column; with the largest text every second weekday or date from the
    /// last. They take no width of their own (it would push the columns apart and the card over the screen's edge) and
    /// grow as far as the axis does.
    private func marks(_ l: Localizer) -> some View {
        let marks = words.marks(data.bars, data.period)
        let thin = typeSize.isAccessibilitySize && data.period != .day
        let byIndex = Dictionary(marks.enumerated().map { ($1.index, (k: $0, text: $1.text)) }, uniquingKeysWith: { a, _ in a })
        return HStack(spacing: look.gap) {
            ForEach(data.bars.indices, id: \.self) { i in
                ZStack(alignment: data.period == .week ? .center : .leading) {
                    Color.clear.frame(height: 1)
                    if let m = byIndex[i], !thin || (marks.count - 1 - m.k) % 2 == 0 {
                        Text(verbatim: m.text).fixedSize().frame(width: 0, alignment: data.period == .week ? .center : .leading)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .hpText(.caption1)
        .foregroundStyle(.glas(.label2))
        .dynamicTypeSize(...ChartAxis.largest)
        .padding(.trailing, axisWidth + 4)
        .accessibilityHidden(true)
    }

    /// Above the picked bar: when and how much, a line down to the bar.
    @ViewBuilder
    private func bubbleLayer(_ bars: [Energy.Bar], top: Double, height: CGFloat, lit: Int?) -> some View {
        if let lit, bars.indices.contains(lit), plotWidth > 0 {
            let bar = bars[lit]
            let x = centre(lit, bars.count)
            let barTop = height * (bar.total > 0 ? max(0.015, min(1, bar.total / top)) : 0.015)
            let half = bubbleWidth / 2
            let left = min(max(0, x - half), max(0, plotWidth - bubbleWidth))
            Rectangle().fill(.glas(.sepStrong)).frame(width: 1, height: max(0, height - barTop - 30))
                .offset(x: x - 0.5, y: 30)
            bubble(bar)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { bubbleWidth = $0 }
                .offset(x: left, y: -16)
        }
    }

    private func bubble(_ bar: Energy.Bar) -> some View {
        let l = model.localizer
        var value = bar.hasData ? words.one(bar.total) + " kWh" : l.t("glas.energy.noData")
        if bar.hasData, data.prefs.hasSolar { value += " · " + l.t("glas.energy.solarShort", ["value": .text(words.one(bar.solar))]) }
        if bar.hasData, data.prefs.hasBattery { value += " · " + l.t("glas.energy.batteryShort", ["value": .text(words.one(bar.battery))]) }
        return VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: words.when(bar, data.period)).hpText(.caption1).foregroundStyle(.glas(.label2))
            Text(verbatim: value).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label))
        }
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.glas(.card2), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        // VoiceOver reads each bar itself; the bubble stays an element so UI tests can find it
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hp.energy.bubble")
    }

    private func chartLabel(_ l: Localizer, _ average: Double?) -> String {
        let p = data.prefs
        let key = switch data.period {
        case .day: "glas.energy.chartAria.day"
        case .week: "glas.energy.chartAria.week"
        case .month: "glas.energy.chartAria.month"
        }
        var text = l.t(key)
        if p.hasBattery { text += ", " + l.t(p.hasSolar ? "glas.energy.chartAriaStackedBattery" : "glas.energy.chartAriaStackedGridBattery") }
        else if p.hasSolar, p.hasGrid { text += ", " + l.t("glas.energy.chartAriaStacked") }
        text += "."
        if data.blank { return text + " " + l.t("energy.loading") }
        // the web adds "Pfeiltasten wählen einen Balken": with VoiceOver each bar is an element of its own
        if let average {
            text += " " + l.t(data.period == .day ? "glas.energy.chartAriaAvgHour" : "glas.energy.chartAriaAvgDay", ["value": .text(words.one(average))])
        }
        return text
    }
}

/// A horizontal line across the frame (for the dashed average).
private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return p
    }
}

/// The battery right now (web `EnergyBatteryLine`): a ring with the charge, "Batterie", "71 % · Lädt". It reads the
/// entities itself, so only this line follows them.
private struct EnergyBatteryLine: View {
    let prefs: EnergyPrefs
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        // only shown, as in the web: the battery's window opens from the energy page
        if let now = EnergyBattery.now(prefs, session.registries, entity: { session.entities[$0] }) {
            line(now)
                .accessibilityIdentifier("hp.energy.battery")
        }
    }

    private func line(_ now: EnergyBattery.Now) -> some View {
        // one line with the charge on the right; where it does not fit (large text), name and charge stand one under the other
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                ring(now)
                name.fixedSize()
                Spacer(minLength: 0)
                value(now).fixedSize()
            }
            HStack(spacing: 10) {
                ring(now)
                VStack(alignment: .leading, spacing: 2) {
                    name
                    value(now)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 8)
        }
        .hpText(.subhead)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
        .overlay(alignment: .top) { Rectangle().fill(.glas(.sep)).frame(height: 0.5) }
        .accessibilityElement(children: .combine)
    }

    private func ring(_ now: EnergyBattery.Now) -> some View {
        ZStack {
            Circle().stroke(.glas(.fill), lineWidth: 3)
            Circle().trim(from: 0, to: max(0, min(100, now.soc ?? 0)) / 100)
                .stroke(.glas(.chartBattery), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .hpAnimation(HPMotion.smooth, value: now.soc)
        }
        .padding(1.5)
        .frame(width: 20, height: 20)
        .accessibilityHidden(true)
    }

    private var name: some View {
        Text(model.localizer.t("energy.battery.title")).foregroundStyle(.glas(.label))
    }

    @ViewBuilder
    private func value(_ now: EnergyBattery.Now) -> some View {
        let l = model.localizer
        if let soc = now.soc {
            let state = now.state
            (Text(verbatim: l.number(soc, maxDecimals: 0) + "\u{00A0}%").fontWeight(.semibold).foregroundStyle(.glas(.label))
             + Text(verbatim: state == nil ? "" : " · ").foregroundStyle(.glas(.label2))
             + Text(state.map { l.t("energy.battery.\($0.rawValue)") } ?? "")
                .fontWeight(state == .charging || state == .full || state == .reserve ? .semibold : .regular)
                .foregroundStyle(.glas(state == .reserve ? .warnInk : state == .charging || state == .full ? .greenInk : .label2)))
                .monospacedDigit()
                .hpCounting(l.number(soc, maxDecimals: 0))
        } else {
            Text(l.t("energy.battery.unavailable")).foregroundStyle(.glas(.label2))
        }
    }
}
