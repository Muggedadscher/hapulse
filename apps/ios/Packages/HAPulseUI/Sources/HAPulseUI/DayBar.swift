import SwiftUI

/// A day from 0 to 24 o'clock with its periods (web `HeatingDayBar`): 12 high `fill` capsule, the periods in the tone's
/// colour, a mark for now, hours below (only first and last with the accessibility text sizes). The thin one (6, no marks) stands under the times of a group of days.
public struct HPDayBar: View {
    let periods: [ClosedRange<Int>]
    let now: Int?
    let tone: HPTone
    let muted: Bool
    let thin: Bool
    let lastTick: String?
    let blank: Bool
    let label: String

    /// - Parameters:
    ///   - periods: minutes since midnight
    ///   - now: the minute of the mark; none without
    ///   - muted: the periods do not hold at the moment: grey
    ///   - lastTick: the last hour's label ("24 Uhr"); no hours without
    ///   - blank: the periods are still on their way: a light runs through the bar
    ///   - label: what VoiceOver reads
    public init(periods: [ClosedRange<Int>], now: Int? = nil, tone: HPTone = .orange, muted: Bool = false, thin: Bool = false,
                lastTick: String? = nil, blank: Bool = false, label: String) {
        self.periods = periods
        self.now = now
        self.tone = tone
        self.muted = muted
        self.thin = thin
        self.lastTick = lastTick
        self.blank = blank
        self.label = label
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    public var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let w = geo.size.width
                // the mark is higher than a thin bar and must not stretch it
                let bar: CGFloat? = thin ? 6 : nil
                ZStack(alignment: .leading) {
                    if blank {
                        HPGrey(Capsule()).frame(height: bar)
                    } else {
                        Capsule().fill(.glas(.fill)).frame(height: bar)
                    }
                    ForEach(periods, id: \.self) { p in
                        Capsule()
                            .fill(muted ? AnyShapeStyle(.glas(.fill2)) : tone.fill)
                            .frame(width: max(w * CGFloat(p.upperBound - p.lowerBound) / 1440, 3), height: bar)
                            .offset(x: w * CGFloat(p.lowerBound) / 1440)
                    }
                    if let now {
                        Capsule().fill(.glas(.label))
                            .frame(width: 3, height: thin ? 12 : 20)
                            .overlay(Capsule().stroke(.glas(.card), lineWidth: 1.5).padding(-1.5))
                            .offset(x: min(max(w * CGFloat(now) / 1440 - 1.5, 0), w - 3))
                    }
                }
            }
            .frame(height: thin && now == nil ? 6 : 12)
            if let lastTick {
                HStack(spacing: 0) {
                    ForEach(typeSize.isAccessibilitySize ? ["0"] : ["0", "6", "12", "18"], id: \.self) { t in
                        Text(t).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .overlay(alignment: .trailing) { Text(lastTick) }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .hpText(.caption1)
                .foregroundStyle(.glas(.label2))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}
