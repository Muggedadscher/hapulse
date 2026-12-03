import SwiftUI
import HAPulseKit

/// The HAPulse mark: a rounded square in the accent with the pulse line (web `PulseLogo`, default glyph).
public struct HPLogo: View {
    let size: CGFloat
    public init(size: CGFloat = 36) { self.size = size }

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.25, style: .continuous).fill(.accentPart(.prominent))
            PulseLine().stroke(.accentPart(.onProminent), style: StrokeStyle(lineWidth: size * 2.25 / 36, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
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
                        image.resizable().scaledToFill()
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}
