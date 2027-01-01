import SwiftUI
import Charts
import HAPulseKit

// MARK: - Header

/// A round button's symbol in a window's head (× left, star, "⋯" or ✓ right): 44, glass like the buttons iOS puts into
/// the bar of a sheet; `prominent` = the ✓ in the accent.
public struct HPHeadSymbol: View {
    let icon: String
    let filled: Bool
    let prominent: Bool
    @Environment(\.glasStrength) private var strength
    @Environment(\.legibilityWeight) private var legibility

    /// - Parameter filled: the symbol filled in the accent (a favourite's star)
    public init(_ icon: String, filled: Bool = false, prominent: Bool = false) {
        self.icon = icon
        self.filled = filled
        self.prominent = prominent
    }

    public var body: some View {
        // with "Fetter Text" as heavy as the bar's own ×
        let symbol = HPIcon(icon, size: 20, strokeWidth: (prominent ? 2.5 : 2) + (legibility == .bold ? 0.6 : 0))
            .background { if filled { IconShape(icon).fill(.foreground).transition(.scale(scale: 0.4).combined(with: .opacity)) } }
            .hpAnimation(HPMotion.snappy, value: filled)
            .frame(width: 44, height: 44)
            .contentShape(Circle())
            .hpSymbolsFixed() // like the buttons of a bar
        if prominent {
            symbol.foregroundStyle(.accentPart(.onProminent)).background(.accentPart(.prominent), in: Circle())
        } else if strength == .opaque {
            // without glass the circle needs a tone of its own on the window's ground
            symbol.foregroundStyle(ink).background(.glas(.fill), in: Circle())
        } else {
            symbol.foregroundStyle(ink).hpGlass(in: Circle(), interactive: true)
        }
    }

    private var ink: AnyShapeStyle { filled ? AnyShapeStyle(.accentPart(.accentInk)) : AnyShapeStyle(.glas(.label)) }
}

/// The head of a window (web `SheetHeader`, `GlasDetailHead`; design rules in CLAUDE.md): × left, title 600 17/22 and
/// subtitle 13/18 `label2` in the middle, right one button of the window's own (star, "⋯", ✓). With `icon` the state tile
/// 40 (radius 12) stands before the title: only where it says something, a device or a bin in its colour.
public struct HPDetailHeader<Trailing: View>: View {
    let icon: String?
    let mark: AnyView?
    let title: String
    let subtitle: String?
    let subtitleInk: GlasColor
    let caption: String?
    let tone: HPTone?
    let subtitleLines: Int
    let closes: Bool
    let closeLabel: String
    let onClose: () -> Void
    let trailing: Trailing

    /// - Parameters:
    ///   - icon: the state tile's symbol; nil = no tile
    ///   - mark: a view of its own in place of the tile (a battery's ring), about 44 high
    ///   - subtitleInk: `warnInk` with weight 600 while the subtitle names something out of order, else `label2`
    ///   - caption: a second line under the subtitle
    ///   - tone: lit state colour; nil = off (`fill` / `label2`)
    ///   - subtitleLines: lines the subtitle and the caption may take each
    ///   - closes: false while editing: the ✓ in `trailing` ends it, there is no ×
    ///   - trailing: one round button (`HPHeadSymbol`), 44 wide
    public init(icon: String? = nil, mark: AnyView? = nil, title: String, subtitle: String? = nil, subtitleInk: GlasColor = .label2, caption: String? = nil, tone: HPTone? = nil, subtitleLines: Int = 1,
                closes: Bool = true, closeLabel: String, onClose: @escaping () -> Void, @ViewBuilder trailing: () -> Trailing) {
        self.icon = icon
        self.mark = mark
        self.title = title
        self.subtitle = subtitle
        self.subtitleInk = subtitleInk
        self.tone = tone
        self.subtitleLines = subtitleLines
        self.closes = closes
        self.closeLabel = closeLabel
        self.onClose = onClose
        self.caption = caption
        self.trailing = trailing()
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    public var body: some View {
        // with the accessibility text sizes the texts stand below, over the full width
        let stacked = typeSize.isAccessibilitySize
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                // both sides equally wide, so the title stands in the middle with or without a button
                Color.clear.frame(width: 44, height: 44).overlay {
                    if closes {
                        Button(action: onClose) { HPHeadSymbol("lucide.x") }
                            .buttonStyle(.plain)
                            .hpPointer(.circle)
                            .keyboardShortcut(.cancelAction) // Esc, ⌘.
                            .accessibilityLabel(closeLabel)
                    }
                }
                HStack(spacing: 10) {
                    if let mark { mark } else if let icon { tile(icon) }
                    if !stacked { texts }
                }
                .frame(maxWidth: .infinity)
                Color.clear.frame(width: 44, height: 44).overlay { trailing }
            }
            if stacked { texts.frame(maxWidth: .infinity) }
        }
        .padding(.top, 16)
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        // a container of its own: an identifier set from outside must not replace the ones of its buttons
        .accessibilityElement(children: .contain)
    }

    private func tile(_ icon: String) -> some View {
        HPIcon(icon, size: 22, strokeWidth: 1.75)
            .foregroundStyle(tone?.glyph ?? AnyShapeStyle(.glas(.label2)))
            .hpSymbolFrame(40)
            .background(tone?.fill ?? AnyShapeStyle(.glas(.fill)), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityHidden(true)
    }

    private var texts: some View {
        // beside the tile on one left edge, else each line in the middle
        let beside = (icon != nil || mark != nil) && !typeSize.isAccessibilitySize
        return VStack(alignment: beside ? .leading : .center, spacing: 0) {
            HPWordText(title, style: .headline, smallest: typeSize.isAccessibilitySize ? 0.5 : 0.8).foregroundStyle(.glas(.label))
            if let subtitle {
                Text(subtitle).hpText(.footnote, weight: subtitleInk == .label2 ? nil : .semibold).foregroundStyle(.glas(subtitleInk))
                    .lineLimit(subtitleLines).hpCounting(subtitle)
            }
            if let caption {
                Text(caption).hpText(.footnote).foregroundStyle(.glas(.label2)).lineLimit(subtitleLines)
            }
        }
        .multilineTextAlignment(beside ? .leading : .center)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

extension HPDetailHeader where Trailing == EmptyView {
    public init(icon: String? = nil, mark: AnyView? = nil, title: String, subtitle: String? = nil, subtitleInk: GlasColor = .label2, caption: String? = nil, tone: HPTone? = nil, subtitleLines: Int = 1,
                closeLabel: String, onClose: @escaping () -> Void) {
        self.init(icon: icon, mark: mark, title: title, subtitle: subtitle, subtitleInk: subtitleInk, caption: caption, tone: tone, subtitleLines: subtitleLines,
                  closeLabel: closeLabel, onClose: onClose) { EmptyView() }
    }
}

/// The big value of a detail (web `.g-detail-state__value`): 700 22/28 `label`, the "when" 13/18 `label2` on the right.
public struct HPDetailValue: View {
    let value: String
    let when: String?

    public init(_ value: String, when: String? = nil) {
        self.value = value
        self.when = when
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    public var body: some View {
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                             : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        layout {
            Text(value).hpText(.title2).foregroundStyle(.glas(.label)).lineLimit(1).minimumScaleFactor(0.6).hpCounting(value)
            if !stacked { Spacer(minLength: 8) }
            if let when {
                Text(when).hpText(.footnote).foregroundStyle(.glas(.label2))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - History chart

/// A measured value at a time.
public struct HPHistoryPoint: Identifiable, Sendable, Hashable {
    public let time: Date
    public let value: Double
    public var id: Date { time }
    public init(time: Date, value: Double) {
        self.time = time
        self.value = value
    }
}

/// The value history of a detail (web line chart): the area in the tone at 22 %, the line 2.5 in the tone's ink, the
/// y range min…max with 10 % padding, max and min written on the right (12/16 `label2`), 5 time ticks below
/// (HH:MM, short weekday beyond 48 h). Sits on a `group` surface, radius 22, padding 14 14 10. Swift Charts brings
/// the audio graph for VoiceOver.
public struct HPHistoryChart: View {
    let points: [HPHistoryPoint]
    let tone: HPTone
    let height: CGFloat
    let valueText: (Double) -> String
    let emptyText: String
    let locale: Locale
    let shown: ClosedRange<Date>?

    /// - Parameter shown: the time the axis covers; nil = from the first to the last point
    public init(points: [HPHistoryPoint], tone: HPTone = .accent, height: CGFloat = 120, locale: Locale, shown: ClosedRange<Date>? = nil,
                emptyText: String, valueText: @escaping (Double) -> String) {
        self.points = points
        self.shown = shown
        self.tone = tone
        self.height = height
        self.locale = locale
        self.emptyText = emptyText
        self.valueText = valueText
    }

    private var domain: ClosedRange<Double> {
        let values = points.map(\.value)
        guard let lo = values.min(), let hi = values.max() else { return 0...1 }
        let pad = max((hi - lo) * 0.1, 0.5)
        return (lo - pad)...(hi + pad)
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    private var time: ClosedRange<Date> {
        if let shown { return shown }
        guard let a = points.first?.time, let b = points.last?.time, b >= a else { return .now ... .now }
        return a...b
    }

    public var body: some View {
        Group {
            if points.count < 2 {
                Text(emptyText)
                    .hpText(.subhead)
                    .foregroundStyle(.glas(.label2))
                    .frame(maxWidth: .infinity, minHeight: height)
            } else {
                chart
            }
        }
        .padding(.top, 14)
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
        .background(.glas(.group), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var chart: some View {
        let lo = domain.lowerBound
        let values = points.map(\.value)
        // max/min beside the chart; below it with the accessibility text sizes, so the chart keeps its width
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        return layout {
            VStack(spacing: 6) {
                Chart(points) { p in
                    AreaMark(x: .value("t", p.time), yStart: .value("v", lo), yEnd: .value("v", p.value))
                        .foregroundStyle(tone.fill)
                        .opacity(0.22)
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("t", p.time), y: .value("v", p.value))
                        .foregroundStyle(tone.ink)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                        .interpolationMethod(.monotone)
                }
                .chartYScale(domain: domain)
                .chartYAxis(.hidden)
                .chartXScale(domain: time)
                .chartXAxis(.hidden)
                .hpDrawsAcross()
                .hpChartScrub(points, ink: tone.ink) { p in
                    (HPTimeTicks.moment(p.time, days: time.upperBound.timeIntervalSince(time.lowerBound) > 25 * 3600, locale: locale), valueText(p.value))
                }
                .frame(height: height)
                HPTimeTicks(time: time, locale: locale)
            }
            Group {
                if stacked {
                    HStack {
                        Text(valueText(values.min() ?? 0))
                        Spacer()
                        Text(valueText(values.max() ?? 0))
                    }
                } else {
                    VStack(alignment: .trailing) {
                        Text(valueText(values.max() ?? 0))
                        Spacer()
                        Text(valueText(values.min() ?? 0))
                    }
                    .frame(height: height)
                }
            }
            .hpText(.caption1)
            .foregroundStyle(.glas(.label2))
            .accessibilityHidden(true)
        }
    }
}

/// The place of a history that is still to come: as high as `HPHistoryChart` or `HPOnOffBar`, its time axis is known already.
public struct HPHistoryPlace: View {
    let chart: Bool
    let time: ClosedRange<Date>
    let height: CGFloat
    let locale: Locale
    @Environment(\.dynamicTypeSize) private var typeSize

    /// - Parameter chart: measured values, else the bar of states
    public init(chart: Bool, time: ClosedRange<Date>, height: CGFloat = 120, locale: Locale) {
        self.chart = chart
        self.time = time
        self.height = height
        self.locale = locale
    }

    public var body: some View {
        if chart {
            let stacked = typeSize.isAccessibilitySize
            let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
            layout {
                VStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.glas(.fill)).frame(height: height)
                    HPTimeTicks(time: time, locale: locale)
                }
                let labels = stacked ? AnyLayout(HStackLayout()) : AnyLayout(VStackLayout(alignment: .trailing))
                labels {
                    label
                    Spacer()
                    label
                }
                .frame(height: stacked ? nil : height)
            }
            .padding(.top, 14)
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
            .background(.glas(.group), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        } else {
            VStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.glas(.fill)).frame(height: 36)
                HPTimeTicks(time: time, locale: locale)
            }
        }
    }

    private var label: some View {
        Text(verbatim: "21,4 °C").hpText(.caption1).hidden().overlay { Capsule().fill(.glas(.fill)).padding(.vertical, 2) }
    }
}

/// The words under a time axis, spread evenly (web: 5 ticks): the time, beyond 48 h the weekday, beyond a week the date
/// (a weekday would not say which week). Only start and end with the accessibility text sizes, where five would overlap.
struct HPTimeTicks: View {
    let time: ClosedRange<Date>
    let locale: Locale
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let parts = typeSize.isAccessibilitySize ? 1 : 4
        let span = time.upperBound.timeIntervalSince(time.lowerBound)
        HStack(spacing: 0) {
            ForEach(0...parts, id: \.self) { i in
                Text(text(time.lowerBound.addingTimeInterval(span * Double(i) / Double(parts)), span)).fixedSize()
                if i < parts { Spacer(minLength: 0) }
            }
        }
        .hpText(.caption1)
        .foregroundStyle(.glas(.label2))
        .accessibilityHidden(true)
    }

    private func text(_ d: Date, _ span: TimeInterval) -> String {
        if span <= 48 * 3600 { return d.formatted(.dateTime.hour().minute().locale(locale)) }
        if span <= 8 * 86400 { return d.formatted(.dateTime.weekday(.abbreviated).locale(locale)) }
        return d.formatted(.dateTime.day().month(.defaultDigits).locale(locale))
    }
}

// MARK: - On/off bar

/// A stretch of an on/off history.
public struct HPOnOffSegment: Identifiable, Sendable, Hashable {
    public enum State: Sendable { case on, off, unavailable }
    public let start: Date
    public let end: Date
    public let state: State
    /// The state in words where "on" does not say it ("Open", "Heat"); nil = the bar's `onLabel`
    public let label: String?
    public var id: Date { start }
    public init(start: Date, end: Date, state: State, label: String? = nil) {
        self.start = start
        self.end = end
        self.state = state
        self.label = label
    }
}

/// The on/off history of a switchable entity (web: not a bar chart but one bar): 36 high, radius 10, `fill`; on
/// stretches yellow, unavailable ones `fill2`. The on label sits on the longest on stretch if it covers more than 18 %.
/// Below it the times (web `timeTicks`: 5 evenly spaced, short weekdays beyond 48 h; only start and end with the
/// accessibility text sizes).
public struct HPOnOffBar: View {
    let segments: [HPOnOffSegment]
    let onLabel: String
    let tone: HPTone
    let locale: Locale

    /// - Parameter locale: for the times VoiceOver reads ("On: 07:00–08:30, 18:00–23:00")
    public init(segments: [HPOnOffSegment], onLabel: String, tone: HPTone = .yellow, locale: Locale = .current) {
        self.segments = segments
        self.onLabel = onLabel
        self.tone = tone
        self.locale = locale
    }

    /// The on stretches as times, for VoiceOver; empty when it was never on.
    private var onRanges: String {
        // the locale's own clock (18:00 in German, 6:00 PM in English)
        let days = span > 48 * 3600
        let time = Date.FormatStyle.dateTime.hour().minute().locale(locale)
        let start = days ? time.day().month(.defaultDigits) : time
        // the newest ones; hundreds of a month would never end
        return segments.filter { $0.state == .on }.suffix(8)
            .map { "\($0.label.map { $0 + " " } ?? "")\($0.start.formatted(start))–\($0.end.formatted(days ? start : time))" }
            .joined(separator: ", ")
    }

    private var span: TimeInterval {
        guard let start = segments.first?.start, let end = segments.last?.end else { return 0 }
        return end.timeIntervalSince(start)
    }

    /// The stretch under the finger and where it is.
    @State private var picked: (segment: HPOnOffSegment, x: CGFloat)?
    @State private var width: CGFloat = 0

    /// The stretch at `x`, with its words; nil without a word for it.
    private func pick(_ x: CGFloat) -> (segment: HPOnOffSegment, x: CGFloat)? {
        guard width > 0, span > 0, let start = segments.first?.start else { return nil }
        let at = min(max(0, x), width)
        let date = start.addingTimeInterval(at / width * span)
        guard let s = segments.last(where: { $0.start <= date }), s.label != nil || s.state == .on else { return nil }
        return (s, at)
    }

    public var body: some View {
        VStack(spacing: 4) {
            bar
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .overlay(alignment: .topLeading) {
                    if let picked {
                        let days = span > 25 * 3600, s = picked.segment
                        ZStack(alignment: .topLeading) {
                            Rectangle().fill(.glas(.label)).frame(width: 2, height: 36).offset(x: min(picked.x, width - 2))
                            HPScrubPlace(x: picked.x, width: width) {
                                HPScrubBubble(when: HPTimeTicks.moment(s.start, days: days, locale: locale) + " – "
                                                  + HPTimeTicks.moment(s.end, days: days, locale: locale),
                                              value: s.label ?? onLabel)
                            }
                            .offset(y: -46)
                        }
                    }
                }
                .contentShape(Rectangle())
                .hpScrub { x in picked = x.flatMap(pick) }
                .hpScrubFeedback(picked?.segment)
            if let start = segments.first?.start, let end = segments.last?.end, end > start {
                HPTimeTicks(time: start...end, locale: locale)
            }
        }
    }

    private var bar: some View {
        GeometryReader { geo in
            let start = segments.first?.start ?? .now
            let total = max((segments.last?.end ?? .now).timeIntervalSince(start), 1)
            let longest = segments.filter { $0.state == .on }.max { $0.end.timeIntervalSince($0.start) < $1.end.timeIntervalSince($1.start) }
            ZStack(alignment: .leading) {
                Rectangle().fill(.glas(.fill))
                ForEach(segments.filter { $0.state != .off }) { s in
                    let x = s.start.timeIntervalSince(start) / total * geo.size.width
                    let w = s.end.timeIntervalSince(s.start) / total * geo.size.width
                    Rectangle()
                        .fill(s.state == .on ? tone.fill : AnyShapeStyle(.glas(.fill2)))
                        .frame(width: max(w, 1))
                        .overlay {
                            if s == longest, w / geo.size.width > 0.18 {
                                Text(s.label ?? onLabel).hpText(.footnote, weight: .semibold).foregroundStyle(tone.glyph).lineLimit(1)
                            }
                        }
                        .offset(x: x)
                }
            }
        }
        .frame(height: 36)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(onLabel)
        .accessibilityValue(onRanges.isEmpty ? "0" : onRanges)
    }
}
