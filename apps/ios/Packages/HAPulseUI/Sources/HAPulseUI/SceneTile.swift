import SwiftUI
import HAPulseKit

/// The colour of a scene tile (web `.scene-tile[data-tone]`): the full colour of the active circle and ring, the ink of
/// the glyph while inactive, the glyph on the full colour.
public enum HPSceneTone: String, Sendable, CaseIterable {
    case yellow, orange, teal, purple, indigo, blue

    public var full: GlasColor {
        switch self {
        case .yellow: .yellow
        case .orange: .orange
        case .teal: .teal
        case .purple: .purple
        case .indigo: .indigo
        case .blue: .blue
        }
    }

    public var ink: GlasColor {
        switch self {
        case .yellow: .yellowInk
        case .orange: .orangeInk
        case .teal: .tealInk
        case .purple: .purpleInk
        case .indigo: .indigoInk
        case .blue: .blueInk
        }
    }

    public var glyph: GlasColor {
        switch self {
        case .yellow, .orange, .teal: .glyphDark
        case .purple, .indigo, .blue: .onBadge
        }
    }
}

/// A scene's symbol in its circle: the tone's ink on `fill`, active the glyph on the tone's full colour with a ring
/// around it (`ring` across, 2.5 thick). Tile 36/20/46, head of the scenes page 56/24/64.
public struct HPSceneCircle: View {
    let icon: String
    let tone: HPSceneTone
    let isActive: Bool
    let size: CGFloat
    let glyph: CGFloat
    let ring: CGFloat
    /// counts the taps: each one draws the ring once around the symbol
    let taps: Int

    public init(icon: String, tone: HPSceneTone, isActive: Bool, size: CGFloat = 36, glyph: CGFloat = 20, ring: CGFloat = 46, taps: Int = 0) {
        self.icon = icon
        self.tone = tone
        self.isActive = isActive
        self.size = size
        self.glyph = glyph
        self.ring = ring
        self.taps = taps
    }

    /// The way of the ring after a tap: from the top once around, there for a moment, gone unless the scene is active.
    private struct Sweep {
        var trim = 1.0
        var opacity = 0.0
        var scale = 1.0
    }

    /// How long the ring needs once around (web `g-scene-sweep`).
    static let sweepSeconds = 0.76

    public var body: some View {
        ZStack {
            Circle().fill(isActive ? AnyShapeStyle(.glas(tone.full)) : AnyShapeStyle(.glas(.fill)))
            HPIcon(icon, size: glyph, strokeWidth: 2)
                .hpSymbolFade(icon)
                .foregroundStyle(.glas(isActive ? tone.glyph : tone.ink))
        }
        .hpSymbolFrame(size)
        .keyframeAnimator(initialValue: Sweep(), trigger: taps) { circle, sweep in
            circle
                .scaleEffect(sweep.scale)
                .overlay {
                    Circle().trim(from: 0, to: sweep.trim)
                        .stroke(.glas(tone.full), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .opacity(isActive ? 1 : sweep.opacity)
                        .padding((size - ring) / 2) // around the circle, also around a grown one
                }
        } keyframes: { _ in
            KeyframeTrack(\.trim) {
                MoveKeyframe(0)
                LinearKeyframe(1, duration: Self.sweepSeconds, timingCurve: .easeInOut)
            }
            KeyframeTrack(\.opacity) {
                MoveKeyframe(1)
                LinearKeyframe(1, duration: Self.sweepSeconds + 0.3)
                LinearKeyframe(0, duration: 0.2)
            }
            KeyframeTrack(\.scale) {
                LinearKeyframe(1.12, duration: 0.245, timingCurve: .easeOut)
                LinearKeyframe(1, duration: 0.455, timingCurve: .easeInOut)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A scene tile (web `.scene-tile` in Glas, overview, room and scenes page): at least 64 high, radius 22, `card`;
/// active on `tileOn` with the lift shadow, the circle in the tone's colour and a ring around it. Circle 36 (glyph 20),
/// name 600 15/20 `label`, optional line 13/18 `label2` ("3 devices"), active 600 `label`. A tap runs the scene: the
/// ring goes once around the symbol, then the colour fills. An unavailable scene steps back and takes no tap.
public struct HPSceneTile: View {
    let icon: String
    let name: String
    let subtitle: String?
    let activeText: String?
    let tone: HPSceneTone
    let isActive: Bool
    let isAvailable: Bool
    let label: String
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hpTileCorner) private var corner
    @State private var taps = 0
    /// the ring is on its way: the colour waits for it
    @State private var sweeping = false

    /// - Parameters:
    ///   - subtitle: the line below the name while the scene is not active
    ///   - activeText: the line while it is, once the ring is round ("Active")
    public init(icon: String, name: String, subtitle: String? = nil, activeText: String? = nil, tone: HPSceneTone, isActive: Bool,
                isAvailable: Bool = true, label: String, action: @escaping () -> Void) {
        self.icon = icon
        self.name = name
        self.subtitle = subtitle
        self.activeText = activeText
        self.tone = tone
        self.isActive = isActive
        self.isAvailable = isAvailable
        self.label = label
        self.action = action
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let filled = isActive && !sweeping
        let line = filled ? activeText ?? subtitle : subtitle
        Button {
            action()
            if !reduceMotion {
                // an active scene keeps its colour, only the ring runs again
                sweeping = !filled
                taps += 1
            }
        } label: {
            HStack(spacing: 10) {
                HPSceneCircle(icon: icon, tone: tone, isActive: filled, taps: taps)
                    .opacity(isAvailable ? 1 : 0.6)
                VStack(alignment: .leading, spacing: 0) {
                    HPWordText(name, style: .subhead, weight: .semibold, lineLimit: 2).foregroundStyle(.glas(.label))
                        .opacity(isAvailable ? 1 : 0.6)
                    if let line {
                        Text(line).hpText(.footnote, weight: filled ? .semibold : nil)
                            .foregroundStyle(.glas(filled ? .label : .label2)).lineLimit(1).hpCounting(line)
                    }
                }
                // no spacer: the gap before it would take 10 points from the name
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, 14)
            .padding(.trailing, corner ? 24 : 8)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .hpFillsRow()
            .background(filled ? AnyShapeStyle(.glas(.tileOn)) : AnyShapeStyle(.glas(.card)), in: shape)
            .hpShadow(filled ? .tileLift : nil)
            .contentShape(shape)
        }
        .buttonStyle(HPPressButtonStyle(pointer: .tile))
        .disabled(!isAvailable)
        .hpAnimation(.easeInOut(duration: 0.35), value: filled)
        .task(id: taps) {
            guard taps > 0 else { return }
            try? await Task.sleep(for: .seconds(HPSceneCircle.sweepSeconds))
            if !Task.isCancelled { sweeping = false }
        }
        .accessibilityLabel(label)
        .accessibilityValue((isActive ? activeText ?? subtitle : subtitle) ?? "")
    }
}
