import Charts
import SwiftUI

extension View {
    /// The finger drawn sideways over a chart: where it is (in the view), nil once it lifts. Vertical moves still
    /// scroll the page.
    public func hpScrub(_ action: @escaping (CGFloat?) -> Void) -> some View {
        modifier(HPScrub(action: action))
    }

    /// A light tick from value to value while a finger is drawn over a chart; none when it lifts.
    public func hpScrubFeedback<V: Equatable>(_ value: V?) -> some View {
        sensoryFeedback(.selection, trigger: value) { _, new in new != nil }
    }

    /// The finger over a line chart: a line and a dot at the nearest reading, its value and time above.
    /// - Parameter text: when and how much, as the bubble shows them
    public func hpChartScrub(_ points: [HPHistoryPoint], ink: AnyShapeStyle,
                             text: @escaping (HPHistoryPoint) -> (when: String, value: String)) -> some View {
        modifier(HPChartScrub(points: points, ink: ink, text: text))
    }
}

private struct HPScrub: ViewModifier {
    let action: (CGFloat?) -> Void
    @Environment(\.hpScene) private var scene

    func body(content: Content) -> some View {
        content.hpHorizontalPan { v in
            if v.phase == .changed { action(v.location.x) } else if !scene { action(nil) }
        }
    }
}

/// When and how much, above the picked place of a chart (the look of the energy card's).
public struct HPScrubBubble: View {
    let when: String
    let value: String

    public init(when: String, value: String) {
        self.when = when
        self.value = value
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: when).hpText(.caption1).foregroundStyle(.glas(.label2))
            Text(verbatim: value).hpText(.subhead, weight: .semibold).monospacedDigit().foregroundStyle(.glas(.label))
        }
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(.glas(.card2), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hp.scrub.bubble")
    }
}

/// Puts a bubble over `x`, inside `width`.
public struct HPScrubPlace<Bubble: View>: View {
    let x: CGFloat
    let width: CGFloat
    let bubble: Bubble
    @State private var bubbleWidth: CGFloat = 0

    public init(x: CGFloat, width: CGFloat, @ViewBuilder bubble: () -> Bubble) {
        self.x = x
        self.width = width
        self.bubble = bubble()
    }

    public var body: some View {
        bubble
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { bubbleWidth = $0 }
            .offset(x: min(max(0, x - bubbleWidth / 2), max(0, width - bubbleWidth)))
    }
}

private struct HPChartScrub: ViewModifier {
    let points: [HPHistoryPoint]
    let ink: AnyShapeStyle
    let text: (HPHistoryPoint) -> (when: String, value: String)
    @State private var picked: HPHistoryPoint?

    func body(content: Content) -> some View {
        content
            .chartOverlay(alignment: .topLeading) { proxy in
                GeometryReader { geo in
                    let plot = proxy.plotFrame.map { geo[$0] } ?? .zero
                    ZStack(alignment: .topLeading) {
                        Color.clear.contentShape(Rectangle())
                            .hpScrub { x in
                                picked = x.flatMap { proxy.value(atX: min(max(0, $0 - plot.minX), plot.width), as: Date.self) }.flatMap(nearest)
                            }
                        if let picked, let x = proxy.position(forX: picked.time), let y = proxy.position(forY: picked.value) {
                            let t = text(picked)
                            Rectangle().fill(.glas(.sepStrong)).frame(width: 1, height: plot.height)
                                .offset(x: plot.minX + x - 0.5, y: plot.minY)
                            Circle().fill(ink).overlay { Circle().strokeBorder(.glas(.card), lineWidth: 2) }
                                .frame(width: 12, height: 12)
                                .offset(x: plot.minX + x - 6, y: plot.minY + y - 6)
                            HPScrubPlace(x: plot.minX + x, width: geo.size.width) { HPScrubBubble(when: t.when, value: t.value) }
                                .offset(y: -20)
                        }
                    }
                }
            }
            .hpScrubFeedback(picked)
    }

    /// The reading closest in time; the points are in order.
    private func nearest(_ date: Date) -> HPHistoryPoint? {
        var low = 0, high = points.count
        while low < high {
            let mid = (low + high) / 2
            if points[mid].time < date { low = mid + 1 } else { high = mid }
        }
        let after = low < points.count ? points[low] : nil, before = low > 0 ? points[low - 1] : nil
        guard let after else { return before }
        guard let before else { return after }
        return date.timeIntervalSince(before.time) < after.time.timeIntervalSince(date) ? before : after
    }
}

extension HPTimeTicks {
    /// The moment under the finger: the time, with the day once the axis covers more than a day.
    static func moment(_ d: Date, days: Bool, locale: Locale) -> String {
        days ? d.formatted(.dateTime.weekday(.abbreviated).day().month(.defaultDigits).hour().minute().locale(locale))
             : d.formatted(.dateTime.hour().minute().locale(locale))
    }
}
