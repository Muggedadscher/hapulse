import SwiftUI

/// A share of 100 as a ring, from the top clockwise on a `fill` track, with something in the middle. Follows a new value
/// and a new colour gently, not with "Reduce Motion".
public struct HPRing<Middle: View>: View {
    let fraction: Double
    let tone: HPTone
    let size: CGFloat
    let lineWidth: CGFloat
    let delay: Double
    let middle: Middle

    /// - Parameters:
    ///   - fraction: 0…1
    ///   - delay: seconds before the ring moves, for rings that fill one after the other
    public init(fraction: Double, tone: HPTone, size: CGFloat, lineWidth: CGFloat, delay: Double = 0, @ViewBuilder middle: () -> Middle) {
        self.fraction = fraction
        self.tone = tone
        self.size = size
        self.lineWidth = lineWidth
        self.delay = delay
        self.middle = middle()
    }

    public var body: some View {
        ZStack {
            Circle().stroke(.glas(.fill), lineWidth: lineWidth)
            // both colours lie on top of each other while one fades into the other
            Circle().trim(from: 0, to: max(0, min(1, fraction)))
                .stroke(tone.fill, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(fraction > 0 ? 1 : 0)
                .hpAnimation(HPMotion.smooth.delay(delay), value: fraction)
                .id(tone)
                .transition(.opacity)
        }
        .hpAnimation(.easeInOut(duration: 0.4), value: tone)
        .padding(lineWidth / 2)
        .overlay { middle }
        .frame(width: size, height: size)
    }
}
