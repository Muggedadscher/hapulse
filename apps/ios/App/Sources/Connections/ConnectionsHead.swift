import HAPulseKit
import HAPulseUI
import SwiftUI

/// The head of the connections page: HAPulse above, below it what it is connected to. One after the other the lines draw
/// themselves to what answers and a check springs up there; what is missing keeps a dotted line. With "Reduce Motion"
/// everything stands there at once.
struct ConnectionsHead: View {
    let states: [Connections.Part: Connections.State]
    let shared: Bool
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hpScene) private var scene
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The parts whose line is drawn.
    @State private var drawn: Set<Connections.Part> = []
    @State private var width: CGFloat = 0

    /// The drawing's own measures; it scales with the card.
    private static let size = CGSize(width: 364, height: 186)

    private var shown: [Connections.Part] { Connections.shown(states) }
    private var on: [Connections.Part] { shown.filter { Connections.isOn(states[$0]) } }
    private var still: Bool { reduceMotion || scene }

    var body: some View {
        let l = model.localizer
        let connecting = !still && !Set(on).isSubset(of: drawn)
        let head = Connections.head(connecting ? states.merging([on[0]: .checking]) { $1 } : states, shared: shared, l)
        let scale = width > 0 ? min(width / Self.size.width, 1.25) : 1
        VStack(spacing: 2) {
            drawing(l)
                .frame(width: Self.size.width, height: Self.size.height)
                .scaleEffect(scale)
                .frame(width: Self.size.width * scale, height: Self.size.height * scale)
                // before the first measure the drawing is wider than a phone's card: it must not stretch it
                .frame(minWidth: 0, maxWidth: .infinity)
                .accessibilityHidden(true) // the head's text and the rows say it
            Group {
                Text(head.title).hpText(.title2).foregroundStyle(.glas(.label))
                    .padding(.top, 12)
                    .id(head.title)
                Text(head.note).hpText(.subhead).foregroundStyle(.glas(.label2))
                    .id(head.note)
            }
            .transition(.opacity)
        }
        .multilineTextAlignment(.center)
        .hpAnimation(HPMotion.smooth, value: head.title + head.note)
        .padding(.horizontal, 16)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width - 32 } action: { width = $0 }
        .background(.glas(.card), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hp.connections.head")
        .task(id: on) { await draw() }
    }

    private func draw() async {
        let on = on
        guard !still else {
            drawn = Set(on)
            return
        }
        drawn.formIntersection(on)
        let new = on.filter { !drawn.contains($0) }
        guard !new.isEmpty else { return }
        do {
            for part in new {
                try await Task.sleep(for: .milliseconds(drawn.isEmpty ? 450 : 380))
                drawn.insert(part)
            }
            // the last check has sprung up
            try await Task.sleep(for: .milliseconds(500))
        } catch { return }
        if on == shown { session.feel(.success) }
    }

    private func drawing(_ l: Localizer) -> some View {
        ZStack {
            ForEach(shown) { part in
                let x = place(part), state = states[part] ?? .checking
                if Connections.isOn(state) {
                    Line(to: x)
                        .trim(from: 0, to: drawn.contains(part) ? 1 : 0)
                        .stroke(.glas(.green), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        // a round cap of nothing would leave a dot at the start
                        .opacity(drawn.contains(part) ? 1 : 0)
                        .hpAnimation(.easeOut(duration: 0.55), value: drawn.contains(part))
                } else if state != .checking {
                    Line(to: x)
                        .stroke(.glas(.label3), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [0.1, 7]))
                        .transition(.opacity)
                }
            }
            HPLogo(size: 56).position(x: Self.size.width / 2, y: 32)
            ForEach(shown) { part in node(part, l) }
        }
        .hpAnimation(HPMotion.smooth, value: shown)
    }

    private func node(_ part: Connections.Part, _ l: Localizer) -> some View {
        let state = states[part] ?? .checking, x = place(part), done = drawn.contains(part)
        let off = state == .missing || state == .failed
        return ZStack {
            ZStack {
                Circle().fill(.glas(.fill))
                HPIcon(part.icon, size: 24, strokeWidth: 1.9).foregroundStyle(.glas(off ? .label3 : .label))
            }
            .frame(width: 50, height: 50)
            .position(x: x, y: 134)
            ZStack {
                Circle().fill(.glas(.card)).frame(width: 23, height: 23)
                Circle().fill(.glas(.green)).frame(width: 20, height: 20)
                HPIcon("lucide.check", size: 12, strokeWidth: 3.6).foregroundStyle(.white)
            }
            .scaleEffect(done ? 1 : 0)
            // when the line arrives
            .hpAnimation(done ? HPMotion.bouncy.delay(0.42) : HPMotion.smooth, value: done)
            .position(x: x + 18, y: 116)
            // with the large sizes there is no room for four names side by side; the rows below carry them
            if !typeSize.isAccessibilitySize {
                Text(part.title(l)).hpText(.caption1, weight: .semibold).foregroundStyle(.glas(.label2))
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: 86)
                    .position(x: x, y: 174)
            }
        }
    }

    /// The middle of a part's column: 88 apart, centred.
    private func place(_ part: Connections.Part) -> CGFloat {
        let i = shown.firstIndex(of: part) ?? 0
        return Self.size.width / 2 + (CGFloat(i) - CGFloat(shown.count - 1) / 2) * 88
    }

    /// From under the logo down to a part, first straight, then swinging out.
    private struct Line: Shape {
        var x: CGFloat
        init(to x: CGFloat) { self.x = x }
        var animatableData: CGFloat {
            get { x }
            set { x = newValue }
        }

        func path(in rect: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: rect.midX, y: 58))
            p.addCurve(to: CGPoint(x: x, y: 108), control1: CGPoint(x: rect.midX, y: 92), control2: CGPoint(x: x, y: 74))
            return p
        }
    }
}
