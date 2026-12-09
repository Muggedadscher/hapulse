import SwiftUI

/// The three springs of the style Glas (docs/glas/glas-tokens.json → motion.springs). The web draws them as `linear()`
/// curves; SwiftUI springs with the same duration and overshoot come closest.
public enum HPMotion {
    /// 0.5 s, no overshoot: sheets, page push, press release, inspector.
    public static let smooth = Animation.spring(duration: 0.5, bounce: 0)
    /// 0.35 s, about 4 % overshoot: lenses, segments, switches, menus, swipe reset.
    public static let snappy = Animation.spring(duration: 0.35, bounce: 0.15)
    /// 0.6 s, livelier: confirmations.
    public static let bouncy = Animation.spring(duration: 0.6, bounce: 0.3)
}

extension View {
    /// `animation(_:value:)` that is switched off with "Reduce Motion" (the web's `prefers-reduced-motion`).
    public func hpAnimation<V: Equatable>(_ animation: Animation, value: V) -> some View {
        modifier(HPReducedMotionAnimation(animation: animation, value: value))
    }

    /// Scales down a little while pressed (web: `scale(.97)` over 90–120 ms), not with "Reduce Motion".
    public func hpPressScale(_ pressed: Bool, to scale: CGFloat = 0.97) -> some View {
        modifier(HPPressScale(pressed: pressed, scale: scale))
    }
}

struct HPReducedMotionAnimation<V: Equatable>: ViewModifier {
    let animation: Animation?
    let value: V
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : animation, value: value)
    }
}

struct HPPressScale: ViewModifier {
    let pressed: Bool
    let scale: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(pressed && !reduceMotion ? scale : 1)
            .animation(.easeOut(duration: 0.12), value: pressed)
    }
}

/// A button style that only adds the Glas press feedback (scale) and the pointer effect, the look stays with the label.
public struct HPPressButtonStyle: ButtonStyle {
    let scale: CGFloat
    let pointer: HPPointer
    public init(scale: CGFloat = 0.97, pointer: HPPointer = .capsule) {
        self.scale = scale
        self.pointer = pointer
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label.hpPressScale(configuration.isPressed, to: scale).hpPointer(pointer)
    }
}

// MARK: - Values that change in place

extension View {
    /// A text whose value changes while it is on screen: its digits count to the new value (percent, temperature,
    /// counts), words fade over. Nothing moves with "Reduce Motion". Set it on the `Text` that shows `text`.
    public func hpCounting(_ text: String, animates: Bool = true) -> some View {
        contentTransition(HPCounting.value(text).map { .numericText(value: $0) } ?? .opacity)
            .modifier(HPReducedMotionAnimation(animation: animates ? HPMotion.snappy : nil, value: text))
    }

    /// A symbol that changes its meaning in place (door closed → open): the old one fades into the new one.
    public func hpSymbolFade(_ name: String) -> some View {
        id(name).transition(.opacity).hpFadeContainer(name)
    }

    fileprivate func hpFadeContainer(_ name: String) -> some View {
        ZStack { self }.hpAnimation(.easeInOut(duration: 0.25), value: name)
    }
}

enum HPCounting {
    /// The first number in a text ("20,5 °C" → 20.5), only to know whether it counts up or down; nil = words.
    static func value(_ text: String) -> Double? {
        guard let start = text.firstIndex(where: \.isNumber) else { return nil }
        let digits = text[start...].prefix { $0.isNumber || $0 == "," || $0 == "." }
        let number = Double(digits.replacingOccurrences(of: ",", with: ".")) ?? 0
        return text[..<start].last.map { $0 == "-" || $0 == "−" } == true ? -number : number
    }
}

// MARK: - Pointer (iPad with trackpad or mouse)

/// What the pointer does over something that can be tapped.
public enum HPPointer: Sendable {
    /// a tile with its own surface: it lifts
    case tile
    case capsule, circle
    /// a row of a list group: lit over its whole width
    case row
    /// text or a symbol without a surface: lit with a little room around it
    case text
}

extension View {
    /// The pointer effect of iPadOS in the shape of what can be tapped. Without a pointer nothing changes.
    public func hpPointer(_ kind: HPPointer) -> some View { modifier(HPPointerEffect(kind: kind)) }
}

private struct HPPointerEffect: ViewModifier {
    let kind: HPPointer

    func body(content: Content) -> some View {
        switch kind {
        case .tile:
            content.contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 22, style: .continuous)).hoverEffect(.lift)
        case .capsule:
            content.contentShape(.hoverEffect, Capsule()).hoverEffect(.highlight)
        case .circle:
            content.contentShape(.hoverEffect, Circle()).hoverEffect(.highlight)
        case .row:
            content.contentShape(.hoverEffect, Rectangle()).hoverEffect(.highlight)
        case .text:
            content.contentShape(.hoverEffect, RoundedRectangle(cornerRadius: 12, style: .continuous).inset(by: -6)).hoverEffect(.highlight)
        }
    }
}
