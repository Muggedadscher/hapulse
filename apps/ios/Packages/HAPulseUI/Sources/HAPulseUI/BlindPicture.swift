import SwiftUI
import HAPulseKit

/// A window with its blind as far down as it really is, the sky behind it by day or night, and a grip to pull the blind
/// up and down. Only the grip takes the finger, so the page scrolls everywhere else.
public struct HPBlindPicture: View {
    let open: Double
    let night: Bool
    let size: CGSize
    let drags: Bool
    let onChange: (Double) -> Void
    let onCommit: (Double) -> Void
    let onCancel: () -> Void
    @State private var grip: CGFloat?
    @State private var dragged: Double?
    @GestureState private var touching = false
    @Environment(\.colorScheme) private var scheme

    /// - Parameters:
    ///   - open: 0 (down) … 100 (up)
    ///   - drags: the blind takes a position; without it there is no grip
    ///   - onChange: every percent under the finger; `onCommit`: once, when the finger lifts after moving it; `onCancel`:
    ///     iOS took the finger away, the place before it counts again
    public init(open: Double, night: Bool, size: CGSize = CGSize(width: 128, height: 148), drags: Bool,
                onChange: @escaping (Double) -> Void, onCommit: @escaping (Double) -> Void,
                onCancel: @escaping () -> Void) {
        self.open = min(100, max(0, open))
        self.night = night
        self.size = size
        self.drags = drags
        self.onChange = onChange
        self.onCommit = onCommit
        self.onCancel = onCancel
    }

    /// An open blind keeps its rail in sight.
    private static let rail: CGFloat = 8

    private func down(_ open: Double) -> CGFloat { max(Self.rail, size.height * (100 - open) / 100) }

    public var body: some View {
        let down = down(open)
        // under the rail, near the sill on it
        let gripY = min(size.height - 11, down + (down > size.height - 20 ? -11 : 10))
        ZStack(alignment: .top) {
            sky
            // the window's frame
            Rectangle().fill(.glas(.card)).opacity(night ? 0.4 : 0.85).frame(width: 3)
            Rectangle().fill(.glas(.card)).opacity(night ? 0.4 : 0.85).frame(height: 3).offset(y: size.height * 0.45)
            ZStack(alignment: .bottom) {
                Rectangle().fill(.glas(.fillSolid))
                Gaps().fill(.glas(.label3))
                Rectangle().fill(.glas(.gray)).frame(height: 3)
            }
            .frame(height: down)
            .hpAnimation(touching ? .linear(duration: 0.05) : .easeInOut(duration: 0.6), value: down)
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(alignment: .top) {
            if drags {
                Capsule().fill(.glas(.gray))
                    .overlay { Capsule().strokeBorder(.glas(.card), lineWidth: 1) }
                    .frame(width: touching ? 44 : 36, height: 6)
                    .frame(width: 72, height: 44)
                    .contentShape(Rectangle())
                    .gesture(drag)
                    .offset(y: gripY - 22)
                    .hpAnimation(touching ? .linear(duration: 0.05) : .easeInOut(duration: 0.6), value: gripY)
            }
        }
        .coordinateSpace(.named("hp.blind"))
        .hpAnimation(HPMotion.snappy, value: touching)
        .onChange(of: touching) { _, now in
            guard !now, grip != nil else { return }
            Task { @MainActor in
                guard grip != nil else { return }
                grip = nil
                if dragged != nil { onCancel() }
                dragged = nil
            }
        }
        .accessibilityHidden(true) // its position stands beside it, its buttons too
    }

    private var sky: some View {
        let top = Color((night ? GlasColor.indigo : .teal).value(dark: scheme == .dark))
        return Rectangle().fill(.glas(night ? .glyphDark : .card))
            .overlay { LinearGradient(colors: [top.opacity(night ? 0.45 : 0.38), top.opacity(night ? 0.2 : 0.12)], startPoint: .top, endPoint: .bottom) }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("hp.blind"))
            .updating($touching) { _, on, _ in on = true }
            .onChanged { g in
                // a touch, or a finger that trembles, does not move a real blind
                guard grip != nil || abs(g.translation.height) >= 5 else { return }
                let shown = dragged ?? open
                let hold = grip ?? g.location.y - down(shown)
                if grip == nil { grip = hold }
                let to = g.location.y - hold
                let at = to <= Self.rail ? 100 : min(100, max(0, (100 - to / size.height * 100).rounded()))
                if at != shown {
                    dragged = at
                    onChange(at)
                }
            }
            .onEnded { _ in
                let new = dragged
                grip = nil
                dragged = nil
                if let new { onCommit(new) }
            }
    }

    /// The line between two slats, every nine points.
    private struct Gaps: Shape {
        func path(in rect: CGRect) -> Path {
            Path { p in
                for y in stride(from: rect.maxY - 12, through: rect.minY, by: -9) {
                    p.addRect(CGRect(x: rect.minX, y: y, width: rect.width, height: 1))
                }
            }
        }
    }
}
