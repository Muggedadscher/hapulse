import SwiftUI

/// The hours of a day as 24 grey bars, the chosen one in the accent (energy page's bars, one colour). A tap or a sideways
/// drag chooses an hour, a tap on the chosen one lets it go; the page still scrolls. VoiceOver steps through the hours.
public struct HPHourBars: View {
    let values: [Int]
    @Binding var selection: Int?
    let height: CGFloat
    let marks: [String]
    let end: String
    let label: String
    let valueText: String
    let blank: Bool
    @State private var width: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var typeSize

    /// - Parameters:
    ///   - values: 24, one per hour
    ///   - marks: the words under 0, 6, 12 and 18 o'clock
    ///   - end: the word at the right end ("24 Uhr")
    ///   - valueText: what VoiceOver says for the chosen hour or the day
    ///   - blank: the values are still on their way: grey columns
    public init(_ values: [Int], selection: Binding<Int?>, height: CGFloat = 56, marks: [String], end: String, label: String, valueText: String,
                blank: Bool = false) {
        self.values = values
        _selection = selection
        self.height = height
        self.marks = marks
        self.end = end
        self.label = label
        self.valueText = valueText
        self.blank = blank
    }

    public var body: some View {
        VStack(spacing: 4) {
            if blank {
                HPGreyColumns(values.count, spacing: 3, radius: 3).frame(height: height)
            } else {
                bars
            }
            ticks
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(valueText)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: selection = selection.map { min($0 + 1, values.count - 1) } ?? 0
            case .decrement: selection = selection.map { max($0 - 1, 0) } ?? values.count - 1
            @unknown default: break
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }

    private var bars: some View {
        let most = max(values.max() ?? 0, 1)
        return HStack(alignment: .bottom, spacing: 3) {
            ForEach(values.indices, id: \.self) { i in
                let v = values[i]
                UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3, style: .continuous)
                    .fill(i == selection ? AnyShapeStyle(.accentPart(.accent)) : AnyShapeStyle(.glas(v > 0 ? .chartNetz : .fill)))
                    .frame(height: v > 0 ? max(height * 0.08, height * CGFloat(v) / CGFloat(most)) : 2)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height, alignment: .bottom)
        .hpAnimation(HPMotion.snappy, value: values)
        .overlay(alignment: .bottom) { Rectangle().fill(.glas(.sep)).frame(height: 0.5) }
        .contentShape(Rectangle())
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onTapGesture { p in
            let hour = hour(at: p.x)
            selection = selection == hour ? nil : hour
        }
        .hpHorizontalPan { pan in
            if pan.phase == .changed { selection = hour(at: pan.location.x) }
        }
    }

    private func hour(at x: CGFloat) -> Int {
        guard width > 0 else { return 0 }
        return min(max(Int(x / width * CGFloat(values.count)), 0), values.count - 1)
    }

    /// With the accessibility text sizes only the two ends, five words would overlap.
    private var ticks: some View {
        HStack(spacing: 0) {
            ForEach(Array(marks.enumerated()), id: \.offset) { i, text in
                if i == 0 || !typeSize.isAccessibilitySize {
                    Text(verbatim: text).fixedSize().frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .overlay(alignment: .trailing) { Text(verbatim: end).fixedSize() }
        .hpText(.caption1)
        .foregroundStyle(.glas(.label2))
    }
}

/// The same day in a list row's second line, 62 × 15, only to look at.
public struct HPHourSpark: View {
    let values: [Int]

    public init(_ values: [Int]) { self.values = values }

    public var body: some View {
        Canvas { context, size in
            guard !values.isEmpty else { return }
            let most = CGFloat(max(values.max() ?? 0, 1)), step = (size.width + 1) / CGFloat(values.count)
            for (i, v) in values.enumerated() {
                let h = v > 0 ? max(2, size.height * CGFloat(v) / most) : 1
                let bar = CGRect(x: CGFloat(i) * step, y: size.height - h, width: max(step - 1, 0.5), height: h)
                context.fill(Path(bar), with: .style(GlasStyle(v > 0 ? .chartNetz : .fill)))
            }
        }
        .frame(width: 62, height: 15)
        .accessibilityHidden(true)
    }
}
