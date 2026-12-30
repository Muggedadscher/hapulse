import SwiftUI
import HAPulseKit

/// A little window with its blind as far down as it really is (web `.cover-card__chip` in Glas): the slats come from
/// the top, the bottom rail closes them. A decoration beside the position in words, so VoiceOver skips it.
public struct HPBlindWindow: View {
    let open: Double
    private let drawn: CGFloat
    @ScaledMetric(relativeTo: .body) private var unit: CGFloat = 100

    /// - Parameter open: how far the blind is open, 0 (down) … 100 (up)
    public init(open: Double, size: CGFloat = 40) {
        self.open = min(100, max(0, open))
        drawn = size
    }

    /// grows with large text like the symbols' circles it stands among
    private var size: CGFloat { CGFloat(SymbolGrowth.frame(Double(drawn), unit: Double(unit / 100))) }

    public var body: some View {
        // an open blind keeps its rail in sight
        let down = max(4, size * (100 - open) / 100)
        ZStack(alignment: .top) {
            Rectangle().fill(.glas(.fill))
            ZStack(alignment: .bottom) {
                Slats().fill(.glas(.label3))
                Rectangle().fill(.glas(.label2)).frame(height: 2)
            }
            .frame(height: down)
            .hpAnimation(.easeInOut(duration: 0.4), value: down)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Slats 2 high, one every 5 points.
private struct Slats: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            for y in stride(from: rect.minY, to: rect.maxY, by: 5) {
                p.addRect(CGRect(x: rect.minX, y: y, width: rect.width, height: min(2, rect.maxY - y)))
            }
        }
    }
}
