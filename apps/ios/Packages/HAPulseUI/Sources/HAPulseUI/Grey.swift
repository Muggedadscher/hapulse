import HAPulseKit
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// The grey shape of something that is still loading, with a light running through it, everywhere at the same time. The
/// system's render server moves the light, not SwiftUI (see `HPBreathing`). Still with "Reduce Motion" and in a screenshot
/// scene. Who shows it says for VoiceOver what is loading.
public struct HPGrey<S: Shape>: View {
    private let shape: S
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hpScene) private var scene
    @Environment(\.colorScheme) private var scheme

    public init(_ shape: S) { self.shape = shape }

    public var body: some View {
        shape.fill(.glas(.fill))
            .overlay {
                #if canImport(UIKit)
                // a lighter band in both: the card's own colour over the grey, in the dark the grey once more
                HPShimmer(color: scheme == .dark ? Color(GlasColor.fill.value(dark: true)) : Color(GlasColor.card.value(dark: false)).opacity(0.6),
                          moves: !reduceMotion && !scene)
                    .clipShape(shape)
                #endif
            }
            .accessibilityHidden(true)
    }
}

/// The columns of a chart that is still loading: as many as will come, of different heights.
public struct HPGreyColumns: View {
    private let count: Int
    private let spacing: CGFloat
    private let widest: CGFloat
    private let radius: CGFloat

    public init(_ count: Int, spacing: CGFloat, widest: CGFloat = .infinity, radius: CGFloat = 4) {
        self.count = count
        self.spacing = spacing
        self.widest = widest
        self.radius = radius
    }

    /// Of the chart's height; the web has the same row (`GREY_COLUMNS`).
    public static let heights: [CGFloat] = [0.42, 0.64, 0.5, 0.78, 0.58, 0.34, 0.7]

    public var body: some View {
        GeometryReader { place in
            HStack(alignment: .bottom, spacing: spacing) {
                ForEach(0..<count, id: \.self) { i in
                    HPGrey(UnevenRoundedRectangle(topLeadingRadius: radius, topTrailingRadius: radius, style: .continuous))
                        .frame(maxWidth: widest)
                        .frame(height: place.size.height * Self.heights[i % Self.heights.count])
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }
}

/// The area below the line of a chart that is still loading.
public struct HPGreyArea: Shape {
    public init() {}

    /// Of the height, from the left to the right edge; the web has the same line (`GREY_AREA`).
    private static let line: [CGFloat] = [0.44, 0.52, 0.7, 0.62, 0.48, 0.58, 0.8, 0.72, 0.6]

    public func path(in rect: CGRect) -> Path {
        let step = rect.width / CGFloat(Self.line.count - 1)
        let points = Self.line.enumerated().map { CGPoint(x: rect.minX + CGFloat($0.offset) * step, y: rect.maxY - rect.height * $0.element) }
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: points[0])
        for i in 1..<points.count {
            let (a, b) = (points[i - 1], points[i])
            path.addCurve(to: b, control1: CGPoint(x: a.x + step / 2, y: a.y), control2: CGPoint(x: b.x - step / 2, y: b.y))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

#if canImport(UIKit)
/// Whether something is still loading: a finished page has no grey shape.
@MainActor
public enum HPGreyViews {
    public static func stand(in view: UIView) -> Bool {
        view is ShimmerView || view.subviews.contains { stand(in: $0) }
    }
}

private struct HPShimmer: UIViewRepresentable {
    let color: Color
    let moves: Bool

    func makeUIView(context: Context) -> ShimmerView {
        let view = ShimmerView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: ShimmerView, context: Context) {
        view.tint(UIColor(color))
        view.moves = moves
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: ShimmerView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: .zero)
    }
}

private final class ShimmerView: UIView {
    /// From one light to the next; it takes the first part of it, then the shape rests.
    private static let period: CFTimeInterval = 1.8
    private static let crossing = 0.7

    private let light = CAGradientLayer()
    private var width: CGFloat = 0
    var moves = false {
        didSet { if moves != oldValue { run() } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        light.startPoint = CGPoint(x: 0, y: 0.5)
        light.endPoint = CGPoint(x: 1, y: 0.5)
        layer.addSublayer(light)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func tint(_ color: UIColor) {
        let clear = color.withAlphaComponent(0).cgColor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        light.colors = [clear, color.cgColor, clear]
        CATransaction.commit()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // it rests left of the shape
        light.frame = bounds.offsetBy(dx: -bounds.width, dy: 0)
        CATransaction.commit()
        if width != bounds.width {
            width = bounds.width
            run()
        }
    }

    /// A layer loses its animations when it leaves the window (another tab), so they start anew when it is back.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        run()
    }

    private func run() {
        light.removeAllAnimations()
        guard moves, window != nil, width > 0 else { return }
        let move = CAKeyframeAnimation(keyPath: "transform.translation.x")
        move.values = [0, 2 * width, 2 * width]
        move.keyTimes = [0, NSNumber(value: Self.crossing), 1]
        move.timingFunctions = [CAMediaTimingFunction(name: .easeInEaseOut), CAMediaTimingFunction(name: .linear)]
        move.duration = Self.period
        move.repeatCount = .infinity
        // by one clock, so that all shapes light up together
        let now = light.convertTime(CACurrentMediaTime(), from: nil)
        move.beginTime = (now / Self.period).rounded(.down) * Self.period
        move.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 60, preferred: 60)
        // it goes on when the app comes back from the background
        move.isRemovedOnCompletion = false
        light.add(move, forKey: "shimmer")
    }
}
#endif
