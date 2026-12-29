import HAPulseUI
import SwiftUI

/// HAPulse above, below it what or who belongs to it (at most five): lines run down to each, a check springs up where
/// one arrives, and what is missing keeps a dotted line. The heads of "Verbindungen" and "Einstellungen für alle".
struct LinksDrawing<ID: Hashable>: View {
    enum Face {
        case icon(String, off: Bool)
        /// a person, by the first letter of the name
        case person(String)
    }

    enum Link {
        case none, dotted
        /// `drawn` false: the line has yet to run
        case line(drawn: Bool)

        var isDrawn: Bool { if case .line(true) = self { true } else { false } }
    }

    struct Node: Identifiable {
        let id: ID
        let face: Face
        let name: String
        let link: Link
    }

    let nodes: [Node]
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var width: CGFloat = 0

    /// The drawing's own measures; it scales with the card.
    private static var size: CGSize { CGSize(width: 364, height: 186) }

    var body: some View {
        let scale = width > 0 ? min(width / Self.size.width, 1.25) : 1
        drawing
            .frame(width: Self.size.width, height: Self.size.height)
            .scaleEffect(scale)
            .frame(width: Self.size.width * scale, height: Self.size.height * scale)
            // before the first measure the drawing is wider than a phone's card: it must not stretch it
            .frame(minWidth: 0, maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .accessibilityHidden(true) // the words below it say it
    }

    private var drawing: some View {
        ZStack {
            ForEach(nodes) { node in
                let x = place(node.id)
                switch node.link {
                case .line(let drawn):
                    Line(to: x)
                        .trim(from: 0, to: drawn ? 1 : 0)
                        .stroke(.glas(.green), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        // a round cap of nothing would leave a dot at the start
                        .opacity(drawn ? 1 : 0)
                        .hpAnimation(.easeOut(duration: 0.55), value: drawn)
                case .dotted:
                    Line(to: x)
                        .stroke(.glas(.label3), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [0.1, 7]))
                        .transition(.opacity)
                case .none:
                    EmptyView()
                }
            }
            HPLogo(size: 56).position(x: Self.size.width / 2, y: 32)
            ForEach(nodes) { circle($0) }
        }
        .hpAnimation(HPMotion.smooth, value: nodes.map(\.id))
    }

    private func circle(_ node: Node) -> some View {
        let x = place(node.id), done = node.link.isDrawn
        return ZStack {
            ZStack {
                switch node.face {
                case .icon(let icon, let off):
                    Circle().fill(.glas(.fill))
                    HPIcon(icon, size: 24, strokeWidth: 1.9).hpSymbolsFixed().foregroundStyle(.glas(off ? .label3 : .label))
                case .person(let initial):
                    Circle().fill(.accentPart(.accentSoft))
                    Text(verbatim: initial).hpText(.headline, weight: .bold).foregroundStyle(.accentPart(.accentInk))
                        .dynamicTypeSize(.large) // part of the drawing, which scales as a whole
                }
            }
            .frame(width: 50, height: 50)
            .position(x: x, y: 134)
            ZStack {
                Circle().fill(.glas(.card)).frame(width: 23, height: 23)
                Circle().fill(.glas(.green)).frame(width: 20, height: 20)
                HPIcon("lucide.check", size: 12, strokeWidth: 3.6).hpSymbolsFixed().foregroundStyle(.white)
            }
            .scaleEffect(done ? 1 : 0)
            // when the line arrives
            .hpAnimation(done ? HPMotion.bouncy.delay(0.42) : HPMotion.smooth, value: done)
            .position(x: x + 18, y: 116)
            // with the large sizes there is no room for the names side by side
            if !typeSize.isAccessibilitySize {
                Text(verbatim: node.name).hpText(.caption1, weight: .semibold).foregroundStyle(.glas(.label2))
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: pitch - 2)
                    .position(x: x, y: 174)
            }
        }
    }

    /// The columns' width: 88, five of them a little closer.
    private var pitch: CGFloat { min(88, Self.size.width / CGFloat(max(1, nodes.count))) }

    /// The middle of a node's column, all of them centred.
    private func place(_ id: ID) -> CGFloat {
        let i = nodes.firstIndex { $0.id == id } ?? 0
        return Self.size.width / 2 + (CGFloat(i) - CGFloat(nodes.count - 1) / 2) * pitch
    }
}

/// From under the logo down to a node, first straight, then swinging out.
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
