import SwiftUI

/// One column per day with the day below it (web `PoolChartCard`): the chosen one in the tone's full colour, the others
/// pale. A tap or a finger moving sideways chooses, as in Apple Health; up and down still scrolls the page. The columns
/// grow when they come into view.
public struct HPColumnChart: View {
    public struct Column: Equatable, Sendable {
        let value: Double
        let label: String
        public init(value: Double, label: String) {
            self.value = value
            self.label = label
        }
    }

    let columns: [Column]
    @Binding var selected: Int
    let tone: HPTone
    let height: CGFloat
    let spacing: CGFloat
    let label: String
    let valueText: String
    let blank: Bool
    let onStep: () -> Void
    @State private var grown = false

    /// - Parameters:
    ///   - label: what the chart shows, for VoiceOver
    ///   - valueText: the chosen column in words, for VoiceOver
    ///   - blank: the values are still to come: grey columns above the labels
    ///   - onStep: another column was chosen by hand
    public init(_ columns: [Column], selected: Binding<Int>, tone: HPTone, height: CGFloat, spacing: CGFloat, label: String, valueText: String,
                blank: Bool = false, onStep: @escaping () -> Void) {
        self.columns = columns
        _selected = selected
        self.tone = tone
        self.height = height
        self.spacing = spacing
        self.label = label
        self.valueText = valueText
        self.blank = blank
        self.onStep = onStep
    }

    public var body: some View {
        // under one unit the columns do not fill the height: a few minutes are not much
        let top = max(columns.map(\.value).max() ?? 0, 1)
        VStack(spacing: 5) {
            HStack(alignment: .bottom, spacing: spacing) {
                ForEach(columns.indices, id: \.self) { i in
                    let value = columns[i].value
                    UnevenRoundedRectangle(topLeadingRadius: 5, topTrailingRadius: 5, style: .continuous)
                        .fill(tone.fill)
                        .opacity(i == selected ? 1 : 0.36)
                        .frame(height: value > 0 && grown ? max(height * value / top, height * 0.04) : 0)
                        .frame(maxWidth: .infinity)
                        .hpAnimation(HPMotion.smooth.delay(Double(i) * 0.02), value: grown)
                        .hpAnimation(HPMotion.snappy, value: value)
                }
            }
            .frame(height: height, alignment: .bottom)
            .overlay { if blank { HPGreyColumns(columns.count, spacing: spacing, radius: 5) } }
            .overlay(alignment: .bottom) { Rectangle().fill(.glas(.sep)).frame(height: 0.5) }
            HStack(spacing: spacing) {
                ForEach(columns.indices, id: \.self) { i in
                    Text(columns[i].label).hpText(.caption1, weight: i == selected ? .bold : nil)
                        .foregroundStyle(.glas(i == selected ? .label : .label2))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity)
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
        .hpAnimation(.easeOut(duration: 0.15), value: selected)
        .contentShape(Rectangle())
        .overlay {
            GeometryReader { geo in
                Color.clear.contentShape(Rectangle())
                    .onTapGesture { choose(at: $0.x, width: geo.size.width) }
                    .hpHorizontalPan { pan in
                        if pan.phase == .changed { choose(at: pan.location.x, width: geo.size.width) }
                    }
            }
        }
        .onScrollVisibilityChange(threshold: 0.3) { if $0 { grown = true } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(valueText)
        .accessibilityAdjustableAction { choose($0 == .increment ? selected + 1 : selected - 1) }
    }

    private func choose(at x: CGFloat, width: CGFloat) {
        guard width > 0 else { return }
        // the space between two columns belongs half to each
        choose(min(columns.count - 1, max(0, Int((x + spacing / 2) / (width + spacing) * CGFloat(columns.count)))))
    }

    private func choose(_ i: Int) {
        guard columns.indices.contains(i), i != selected else { return }
        selected = i
        onStep()
    }
}
