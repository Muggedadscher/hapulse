import HAPulseKit
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// A dot or symbol that breathes calmly for as long as something runs. The system's render server moves it, not
/// SwiftUI: an animation of SwiftUI without an end keeps the main thread at work for every single frame. Still with
/// "Reduce Motion" and in a screenshot scene.
public struct HPBreathing: View {
    private let path: Path
    private let line: CGFloat?
    private let size: CGFloat
    private let color: GlasColor
    private let runs: Bool
    /// a ring that spreads and fades instead
    private let spreads: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hpScene) private var scene
    @Environment(\.colorScheme) private var scheme

    /// A dot, such as the red one of a recording.
    /// - Parameter spreads: it stands still and sends out rings of itself (a live connection); nothing to see without `runs`
    public init(dot size: CGFloat, color: GlasColor, runs: Bool = true, spreads: Bool = false) {
        path = Path(ellipseIn: CGRect(x: 0, y: 0, width: size, height: size))
        line = nil
        self.size = size
        self.color = color
        self.runs = runs
        self.spreads = spreads
    }

    /// A drawn icon (`HPIcon`) of lines.
    public init(icon: String, size: CGFloat, strokeWidth: CGFloat = 2, color: GlasColor, runs: Bool = true) {
        path = IconShape(icon).path(in: CGRect(x: 0, y: 0, width: size, height: size))
        line = strokeWidth * size / 24
        self.size = size
        self.color = color
        self.runs = runs
        spreads = false
    }

    public var body: some View {
        Group {
            #if canImport(UIKit)
            if runs, !reduceMotion, !scene {
                BreathingLayer(path: path, line: line, color: Color(color.value(dark: scheme == .dark)), spreads: spreads)
            } else if !spreads {
                still
            }
            #else
            if !spreads { still }
            #endif
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var still: some View {
        if let line {
            path.stroke(.glas(color), style: StrokeStyle(lineWidth: line, lineCap: .round, lineJoin: .round))
        } else {
            path.fill(.glas(color))
        }
    }
}

#if canImport(UIKit)
private struct BreathingLayer: UIViewRepresentable {
    let path: Path
    let line: CGFloat?
    let color: Color
    let spreads: Bool

    func makeUIView(context: Context) -> BreathingView {
        let view = BreathingView(spreads: spreads)
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: BreathingView, context: Context) {
        let ink = UIColor(color).cgColor
        view.shape.path = path.cgPath
        view.shape.fillColor = line == nil ? ink : nil
        view.shape.strokeColor = line == nil ? nil : ink
        view.shape.lineWidth = line ?? 0
        view.shape.lineCap = .round
        view.shape.lineJoin = .round
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: BreathingView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: .zero)
    }
}

private final class BreathingView: UIView {
    override class var layerClass: AnyClass { CAShapeLayer.self }
    var shape: CAShapeLayer { layer as! CAShapeLayer }
    private let spreads: Bool

    init(spreads: Bool) {
        self.spreads = spreads
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// A layer loses its animations when it leaves the window (another tab), so they start anew when it is back.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        shape.removeAllAnimations()
        guard window != nil else { return }
        for (key, from, to) in spreads ? [("opacity", 0.5, 0), ("transform.scale", 1, 2.2)] : [("opacity", 1, 0.4), ("transform.scale", 1, 0.94)] {
            let breath = CABasicAnimation(keyPath: key)
            breath.fromValue = from
            breath.toValue = to
            breath.duration = spreads ? 1.6 : 1
            breath.autoreverses = !spreads
            breath.repeatCount = .infinity
            breath.timingFunction = CAMediaTimingFunction(name: spreads ? .easeOut : .easeInEaseOut)
            breath.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: 30, preferred: 30)
            // it goes on when the app comes back from the background
            breath.isRemovedOnCompletion = false
            shape.add(breath, forKey: key)
        }
    }
}
#endif
