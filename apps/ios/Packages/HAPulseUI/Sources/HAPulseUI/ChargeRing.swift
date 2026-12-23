import SwiftUI

/// A battery's charge as a ring with the bolt in it: it fills when it appears and follows the charge; the bolt
/// breathes while the battery charges. The number stands beside it, so VoiceOver skips it.
public struct HPChargeRing: View {
    let charge: Double
    let charging: Bool
    let size: CGFloat
    let lineWidth: CGFloat
    let symbol: CGFloat
    @State private var filled = false

    /// - Parameter charge: percent, 0…100
    public init(charge: Double, charging: Bool, size: CGFloat, lineWidth: CGFloat, symbol: CGFloat) {
        self.charge = min(100, max(0, charge))
        self.charging = charging
        self.size = size
        self.lineWidth = lineWidth
        self.symbol = symbol
    }

    public var body: some View {
        let shown = filled ? charge / 100 : 0
        ZStack {
            Circle().stroke(.glas(.fill), lineWidth: lineWidth)
            Circle().trim(from: 0, to: shown)
                .stroke(.glas(.chartBattery), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                // a round cap would leave a dot of an empty battery
                .opacity(shown > 0 ? 1 : 0)
                .hpAnimation(.easeOut(duration: 1.1), value: shown)
            HPIcon("lucide.zap", size: symbol, strokeWidth: 2).foregroundStyle(.glas(.greenInk)).hpBreathe(charging)
        }
        .padding(lineWidth / 2)
        .frame(width: size, height: size)
        .onAppear { filled = true }
        .accessibilityHidden(true)
    }
}
