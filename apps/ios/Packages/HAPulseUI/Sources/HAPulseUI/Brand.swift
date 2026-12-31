import SwiftUI
import HAPulseKit

/// The HAPulse mark: a rounded square in the accent with the house (web `PulseLogo`, standard symbol) or the symbol the
/// home chose.
public struct HPLogo: View {
    let size: CGFloat
    let symbol: String?
    /// `symbol`: the Lucide symbol of the home's choice (`AppBrand.lucide`), nil = the pulse line.
    public init(size: CGFloat = 36, symbol: String? = AppBrand.lucide(AppBrand.standardIcon)) {
        self.size = size
        self.symbol = symbol
    }

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.25, style: .continuous).fill(.accentPart(.prominent))
            if let symbol {
                HPIcon(symbol, size: size * 0.56, strokeWidth: 2.25).foregroundStyle(.accentPart(.onProminent))
            } else {
                PulseLine().stroke(.accentPart(.onProminent), style: StrokeStyle(lineWidth: size * 2.25 / 36, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(width: size, height: size)
        .hpSymbolsFixed()
        .accessibilityHidden(true)
    }
}

/// The web's polyline `4,18 9,18 12,10 15,26 18,14 21,22 24,18 32,18` in a 36 × 36 box.
private struct PulseLine: Shape {
    func path(in rect: CGRect) -> Path {
        let points: [(CGFloat, CGFloat)] = [(4, 18), (9, 18), (12, 10), (15, 26), (18, 14), (21, 22), (24, 18), (32, 18)]
        let s = rect.width / 36
        var path = Path()
        for (i, p) in points.enumerated() {
            let point = CGPoint(x: rect.minX + p.0 * s, y: rect.minY + p.1 * s)
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}

/// A user's avatar: the picture of the person in Home Assistant, the initial until it is loaded or without one
/// (web `UserAvatar`).
public struct HPAvatar: View {
    let initial: String
    let picture: URL?
    let size: CGFloat

    public init(initial: String, picture: URL? = nil, size: CGFloat = 44) {
        self.initial = initial
        self.picture = picture
        self.size = size
    }

    public var body: some View {
        ZStack {
            Circle().fill(.accentPart(.accentSoft))
            Text(initial)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(.accentPart(.accentInk))
            if let picture {
                AsyncImage(url: picture) { phase in
                    if let image = phase.image {
                        // original colours: in a toolbar an image would otherwise be drawn in the tint
                        image.renderingMode(.original).resizable().scaledToFill()
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}
