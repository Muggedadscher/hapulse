import SwiftUI
import ImageIO
import HAPulseKit
import HAPulseUI

/// A cover, decoded once at the size it is shown, with how dark and light it gets (for the head's backdrop).
final class MusicArt: Sendable {
    let image: UIImage
    let darkest: Double
    let lightest: Double

    init(_ image: UIImage) {
        self.image = image
        (darkest, lightest) = Self.extremes(image)
    }

    /// The covers of the lists need no more than 320 pixels, the head and the preview up to 900.
    static func decode(_ data: Data, pixels: Int) -> MusicArt? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: pixels,
              ] as CFDictionary) else { return nil }
        return MusicArt(UIImage(cgImage: image))
    }

    /// The darkest and the lightest sixteenth of the picture, 0…1: what is left of it once it is blurred.
    private static func extremes(_ image: UIImage) -> (Double, Double) {
        let n = 4
        var bytes = [UInt8](repeating: 0, count: n * n * 4)
        let drawn = bytes.withUnsafeMutableBytes { raw in
            guard let cg = image.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: raw.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
            return true
        }
        guard drawn else { return (0, 1) } // unknown: the careful end on both sides
        func part(_ pixel: Int, _ channel: Int, _ weight: Double) -> Double { weight * Double(bytes[pixel * 4 + channel]) / 255 }
        let greys: [Double] = (0..<n * n).map { i in part(i, 0, 0.2126) + part(i, 1, 0.7152) + part(i, 2, 0.0722) }
        return (greys.min() ?? 0, greys.max() ?? 1)
    }
}

/// The covers in memory. A picture of Home Assistant comes with its own token, one of Music Assistant from its address
/// at home; what cannot be loaded shows a symbol.
@MainActor
final class MusicArtStore {
    static let shared = MusicArtStore()
    private let cache = NSCache<NSString, MusicArt>()
    private var loading: [String: Task<MusicArt?, Never>] = [:]

    init() { cache.countLimit = 300 }

    private func key(_ source: String, _ large: Bool) -> String { (large ? "L|" : "S|") + source }

    func ready(_ source: String?, large: Bool) -> MusicArt? {
        source.flatMap { cache.object(forKey: key($0, large) as NSString) }
    }

    func art(_ source: String, base: URL?, large: Bool) async -> MusicArt? {
        if let hit = ready(source, large: large) { return hit }
        let key = key(source, large)
        if let running = loading[key] { return await running.value }
        let pixels = large ? 900 : 320
        let task = Task { () -> MusicArt? in
            if source.hasPrefix(DemoArt.scheme) { return DemoArt.draw(String(source.dropFirst(DemoArt.scheme.count)), side: CGFloat(pixels)) }
            guard let url = UserAvatar.pictureURL(source, base: base),
                  let (data, response) = try? await URLSession.shared.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode ?? 200 == 200 else { return nil }
            return await Task.detached(priority: .userInitiated) { MusicArt.decode(data, pixels: pixels) }.value
        }
        loading[key] = task
        let art = await task.value
        loading[key] = nil
        if let art { cache.setObject(art, forKey: key as NSString) }
        return art
    }
}

/// A cover that fills the frame it is given; a symbol where there is no picture. The last cover stays until the next
/// one is there. `base` comes as a parameter: the preview of a context menu inherits no environment.
struct MusicCover: View {
    let source: String?
    let base: URL?
    var large = false
    var icon = "lucide.music-2"
    var iconSize: CGFloat = 20
    @State private var loaded: Loaded?

    private struct Loaded {
        let source: String
        let art: MusicArt?
    }

    var body: some View {
        let ready = MusicArtStore.shared.ready(source, large: large)
        let art = source == nil ? nil : ready ?? loaded?.art
        ZStack {
            Rectangle().fill(.glas(.fill))
            if let art {
                Color.clear.overlay { Image(uiImage: art.image).resizable().scaledToFill() }.clipped()
                    .id(ObjectIdentifier(art))
                    .transition(.opacity)
            } else {
                HPIcon(icon, size: iconSize, strokeWidth: 1.75).hpSymbolsFixed().foregroundStyle(.glas(.label2))
            }
        }
        .hpAnimation(.easeInOut(duration: 0.35), value: art.map(ObjectIdentifier.init))
        .accessibilityHidden(true)
        .task(id: source) {
            guard let source else {
                loaded = nil
                return
            }
            let art = await MusicArtStore.shared.art(source, base: base, large: large)
            guard !Task.isCancelled else { return }
            loaded = Loaded(source: source, art: art)
        }
    }
}

/// The head's colours: its cover, blurred, as strong as its text allows (`Music.backdropOpacity`).
struct MusicBackdrop: View {
    let source: String?
    let base: URL?
    @State private var art: MusicArt?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        // plain with "Reduce Transparency" and "Increase Contrast"
        let shown = reduceTransparency || contrast == .increased ? nil : art
        ZStack {
            if let shown {
                Color.clear.overlay { Image(uiImage: shown.image).resizable().scaledToFill() }
                    .padding(-60)
                    .blur(radius: 46)
                    .saturation(1.3)
                    .opacity(Music.backdropOpacity(darkest: shown.darkest, lightest: shown.lightest, dark: scheme == .dark))
                    .id(ObjectIdentifier(shown))
                    .transition(.opacity)
            }
        }
        .hpAnimation(.easeInOut(duration: 0.8), value: shown.map(ObjectIdentifier.init))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: source) {
            guard let source else {
                art = nil
                return
            }
            let next = await MusicArtStore.shared.art(source, base: base, large: false)
            if !Task.isCancelled { art = next }
        }
    }
}

/// Three bars that move while something plays, over its small cover. They stand still with "Reduce Motion" and in
/// screenshots.
struct MusicBars: View {
    let color: AnyShapeStyle
    var height: CGFloat = 18
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let screenshot = LaunchOptions.current.scene != nil

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: reduceMotion || Self.screenshot)) { context in
            let t = reduceMotion || Self.screenshot ? 0.4 : context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(0..<3, id: \.self) { i in
                    let wave = (sin(t * (5.1 + Double(i) * 1.7) + Double(i) * 2.1) + 1) / 2
                    Capsule().fill(color).frame(width: 3.5, height: height * (0.35 + 0.65 * wave))
                }
            }
            .frame(height: height, alignment: .bottom)
        }
        .accessibilityHidden(true)
    }
}

/// The demo home has no covers (nor has the web's demo): drawn from the title, always the same for the same name.
@MainActor
enum DemoArt {
    static let scheme = "demo-cover:"

    /// background from, background to, shape
    private static let palettes: [(UIColor, UIColor, UIColor)] = [
        (rgb(11, 61, 92), rgb(31, 162, 166), rgb(246, 198, 103)), (rgb(43, 16, 85), rgb(117, 151, 222), rgb(247, 178, 217)),
        (rgb(122, 31, 31), rgb(224, 102, 47), rgb(255, 217, 160)), (rgb(15, 47, 42), rgb(63, 155, 108), rgb(216, 240, 176)),
        (rgb(35, 35, 43), rgb(107, 107, 128), rgb(232, 228, 218)), (rgb(64, 16, 90), rgb(194, 52, 127), rgb(255, 177, 153)),
        (rgb(16, 51, 107), rgb(47, 125, 225), rgb(191, 227, 255)), (rgb(90, 58, 16), rgb(212, 154, 42), rgb(255, 240, 194)),
    ]

    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> UIColor {
        UIColor(red: r / 255, green: g / 255, blue: b / 255, alpha: 1)
    }

    static func draw(_ name: String, side: CGFloat) -> MusicArt {
        // not `hashValue`: that differs with every start
        let seed = name.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) & 0xFFFFFF }
        let (from, to, shape) = palettes[seed % palettes.count]
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: side, height: side)
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [from.cgColor, to.cgColor] as CFArray, locations: [0, 1]) {
                cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: side, y: side), options: [])
            }
            shape.withAlphaComponent(0.85).set()
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * side, y: y * side) }
            func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> UIBezierPath {
                UIBezierPath(arcCenter: p(x, y), radius: r * side, startAngle: 0, endAngle: .pi * 2, clockwise: true)
            }
            switch seed / palettes.count % 5 {
            case 0:
                let triangle = UIBezierPath()
                triangle.move(to: p(0.5, 0.14))
                triangle.addLine(to: p(0.84, 0.78))
                triangle.addLine(to: p(0.16, 0.78))
                triangle.close()
                triangle.fill()
                from.set()
                circle(0.5, 0.58, 0.1).fill()
            case 1:
                circle(0.5, 0.45, 0.24).fill()
                from.withAlphaComponent(0.6).set()
                UIRectFill(CGRect(x: 0, y: 0.62 * side, width: side, height: 0.38 * side))
            case 2:
                let wave = UIBezierPath()
                wave.move(to: p(0, 0.66))
                wave.addCurve(to: p(0.5, 0.7), controlPoint1: p(0.18, 0.5), controlPoint2: p(0.32, 0.6))
                wave.addCurve(to: p(1, 0.56), controlPoint1: p(0.68, 0.8), controlPoint2: p(0.86, 0.72))
                wave.addLine(to: p(1, 1))
                wave.addLine(to: p(0, 1))
                wave.close()
                wave.fill()
            case 3:
                for r in [0.12, 0.2, 0.28, 0.36] as [CGFloat] {
                    let ring = circle(0.62, 0.4, r)
                    ring.lineWidth = 0.022 * side
                    ring.stroke()
                }
            default:
                for (i, h) in ([0.6, 0.6, 0.42, 0.32, 0.5] as [CGFloat]).enumerated() {
                    UIBezierPath(roundedRect: CGRect(x: (0.14 + 0.155 * CGFloat(i)) * side, y: (0.8 - h) * side, width: 0.09 * side, height: h * side),
                                 cornerRadius: 0.045 * side).fill()
                }
            }
        }
        return MusicArt(image)
    }
}
