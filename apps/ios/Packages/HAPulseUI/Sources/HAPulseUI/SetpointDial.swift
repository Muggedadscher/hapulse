import SwiftUI
import HAPulseKit

/// A thermostat's target as a ring open at the bottom (`SetpointRing`), with a knob to drag and a small dot at the
/// temperature now. Only the knob takes the finger, so the page scrolls everywhere else on the ring.
public struct HPSetpointDial: View {
    let ring: SetpointRing
    let limits: ClimateSetpoint?
    let value: Double?
    let current: Double?
    let tone: HPTone?
    let glows: Bool
    let size: CGFloat
    let text: String
    let caption: String?
    let onChange: (Double) -> Void
    let onCommit: (Double) -> Void
    let onCancel: () -> Void
    /// The finger's distance from the knob's middle when the drag began, so the knob does not jump under it.
    @State private var grip: CGSize?
    @State private var dragged: Double?
    /// Back to false on its own when iOS takes the finger away (a call, a system gesture): then nothing is sent.
    @GestureState private var touching = false

    /// - Parameters:
    ///   - limits: grid and ends of the thermostat; nil = nothing to drag (off, not reachable)
    ///   - tone: orange heating, blue cooling; nil = idle, grey
    ///   - glows: a soft glow while it really heats or cools
    ///   - text: what stands in the middle
    ///   - onChange: every step under the finger; `onCommit`: once, when the finger lifts after a step; `onCancel`: iOS
    ///     took the finger away, the value before it counts again
    public init(ring: SetpointRing, limits: ClimateSetpoint?, value: Double?, current: Double?, tone: HPTone?, glows: Bool, size: CGFloat,
                text: String, caption: String?, onChange: @escaping (Double) -> Void, onCommit: @escaping (Double) -> Void,
                onCancel: @escaping () -> Void) {
        self.ring = ring
        self.limits = limits
        self.value = value
        self.current = current
        self.tone = tone
        self.glows = glows
        self.size = size
        self.text = text
        self.caption = caption
        self.onChange = onChange
        self.onCommit = onCommit
        self.onCancel = onCancel
    }

    private static let line: CGFloat = 14
    private static let hit: CGFloat = 52
    private var radius: CGFloat { size / 2 - 15 }

    public var body: some View {
        let fill = tone?.fill ?? AnyShapeStyle(.glas(.label3))
        let at = value.map(ring.fraction)
        ZStack {
            Arc(to: 1).stroke(.glas(.fill2), style: StrokeStyle(lineWidth: Self.line, lineCap: .round))
            if let at {
                Arc(to: at).stroke(fill, style: StrokeStyle(lineWidth: Self.line + 10, lineCap: .round)).opacity(glows ? 0.11 : 0)
                Arc(to: at).stroke(fill, style: StrokeStyle(lineWidth: Self.line, lineCap: .round))
            }
            if let current {
                Circle().fill(.glas(.label)).frame(width: 7, height: 7)
                    .modifier(OnRing(at: ring.fraction(current), radius: radius - 17))
            }
            if let at {
                Circle().fill(.glas(.knob))
                    .overlay { Circle().fill(fill).frame(width: 8, height: 8) }
                    .frame(width: 26, height: 26)
                    .scaleEffect(touching ? 1.23 : 1)
                    .hpShadow(.knob)
                    .frame(width: Self.hit, height: Self.hit)
                    .contentShape(Circle())
                    .gesture(drag, isEnabled: limits != nil)
                    .modifier(OnRing(at: at, radius: radius))
            }
        }
        .coordinateSpace(.named("hp.dial"))
        .overlay {
            VStack(spacing: 0) {
                // fixed like the ring it stands in; the same value stands beside it in the user's text size
                Text(text).font(.system(size: size * 0.205, weight: .semibold).monospacedDigit()).foregroundStyle(.glas(.label))
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .contentTransition(.numericText(value: value ?? 0))
                if let caption { Text(caption).font(.system(size: 13)).foregroundStyle(.glas(.label2)) }
            }
            .frame(width: size * 0.56)
            .allowsHitTesting(false)
        }
        .frame(width: size, height: size)
        // open at the bottom: the ring's ends stand well above the square's edge
        .padding(.bottom, -size * 0.07)
        .hpAnimation(HPMotion.snappy, value: value)
        .hpAnimation(HPMotion.snappy, value: touching)
        .hpAnimation(.easeInOut(duration: 0.4), value: tone)
        .hpAnimation(.easeInOut(duration: 0.4), value: glows)
        .onChange(of: touching) { _, now in
            guard !now, grip != nil else { return }
            // the end of the gesture comes in the same turn; what is still open after it was taken away
            Task { @MainActor in
                guard grip != nil else { return }
                grip = nil
                if dragged != nil { onCancel() }
                dragged = nil
            }
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("hp.dial"))
            .updating($touching) { _, on, _ in on = true }
            .onChanged { g in
                guard let limits, let shown = dragged ?? value else { return }
                // a touch, or the start of a scroll, is not a new target; from here on the knob goes with the finger
                guard grip != nil || hypot(g.translation.width, g.translation.height) >= 5 else { return }
                let knob = OnRing.offset(ring.fraction(shown), radius)
                let finger = CGSize(width: g.location.x - size / 2, height: g.location.y - size / 2)
                let hold = grip ?? CGSize(width: finger.width - knob.width, height: finger.height - knob.height)
                if grip == nil { grip = hold }
                let new = ring.value(x: finger.width - hold.width, y: finger.height - hold.height, from: shown, limits)
                if new != shown {
                    dragged = new
                    onChange(new)
                }
            }
            .onEnded { _ in
                let new = dragged
                grip = nil
                dragged = nil
                if let new { onCommit(new) }
            }
    }

    private struct Arc: Shape {
        var to: Double
        var animatableData: Double {
            get { to }
            set { to = newValue }
        }

        func path(in rect: CGRect) -> Path {
            Path { p in
                p.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: min(rect.width, rect.height) / 2 - 15,
                         startAngle: .degrees(SetpointRing.start), endAngle: .degrees(SetpointRing.start + max(0.5, SetpointRing.sweep * to)), clockwise: false)
            }
        }
    }

    /// Moves along the ring, not straight across it.
    private struct OnRing: ViewModifier, Animatable {
        var at: Double
        let radius: CGFloat
        nonisolated var animatableData: Double {
            get { at }
            set { at = newValue }
        }

        static func offset(_ at: Double, _ radius: CGFloat) -> CGSize {
            let a = (SetpointRing.start + SetpointRing.sweep * at) * .pi / 180
            return CGSize(width: cos(a) * radius, height: sin(a) * radius)
        }

        func body(content: Content) -> some View { content.offset(Self.offset(at, radius)) }
    }
}
