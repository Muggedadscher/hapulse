import SwiftUI
import UIKit

/// The three springs of the style Glas (docs/glas/glas-tokens.json → motion.springs). The web draws them as `linear()`
/// curves; SwiftUI springs with the same duration and overshoot come closest.
public enum HPMotion {
    /// 0.5 s, no overshoot: sheets, page push, press release, inspector.
    public static let smooth = Animation.spring(duration: 0.5, bounce: 0)
    /// 0.35 s, about 4 % overshoot: lenses, segments, switches, menus, swipe reset.
    public static let snappy = Animation.spring(duration: 0.35, bounce: 0.15)
    /// 0.6 s, livelier: confirmations.
    public static let bouncy = Animation.spring(duration: 0.6, bounce: 0.3)
    /// 0.25 s: a state changes its colour, its symbol and its word in place (a lock, a door, a chip).
    public static let state = Animation.easeInOut(duration: 0.25)

    /// `withAnimation` that is switched off with "Reduce Motion": for what a tap changes (hide, move, an edit step).
    @MainActor @discardableResult
    public static func run<Result>(_ animation: Animation, _ change: () throws -> Result) rethrows -> Result {
        try withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : animation, change)
    }

    /// One text takes the place of another (a list and its empty note, a button and its result): the old one is gone
    /// before the new one shows, so the two are never readable on top of each other. At once with "Reduce Motion".
    @MainActor public static var swap: AnyTransition {
        guard !UIAccessibility.isReduceMotionEnabled else { return .identity }
        return .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.1)),
                           removal: .opacity.animation(.easeOut(duration: 0.1)))
    }
}

extension View {
    /// `animation(_:value:)` that is switched off with "Reduce Motion" (the web's `prefers-reduced-motion`).
    public func hpAnimation<V: Equatable>(_ animation: Animation, value: V) -> some View {
        modifier(HPReducedMotionAnimation(animation: animation, value: value))
    }

    /// What shows a state (a circle, a symbol, a word in its colour) fades into the new one when `value` changes.
    public func hpStateFade<V: Equatable>(_ value: V) -> some View { hpAnimation(HPMotion.state, value: value) }

    /// Rows or cards that change their place, come or go: the others move along instead of jumping. Stands on what holds
    /// them all, `order`: their ids. A change with a motion of its own (a drag, edit mode) keeps that one.
    public func hpRowsMove<V: Equatable>(_ order: V) -> some View { modifier(HPRowsMove(order: order)) }

    /// A page whose content arrives: it fades in over the place holder instead of replacing it at once.
    public func hpArrives<V: Equatable>(_ ready: V) -> some View { modifier(HPArrives(ready: ready)) }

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

private struct HPRowsMove<V: Equatable>: ViewModifier {
    let order: V
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transaction(value: order) { t in
            if t.animation == nil, !reduceMotion { t.animation = HPMotion.smooth }
        }
    }
}

private struct HPArrives<V: Equatable>: ViewModifier {
    let ready: V
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hpScene) private var scene

    func body(content: Content) -> some View {
        content.animation(reduceMotion || scene ? nil : .easeOut(duration: 0.2), value: ready)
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

/// Like `.plain`, but a disabled button keeps its colours: a page in edit mode disables its tiles, and pale means hidden there.
public struct HPSteadyButtonStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
    }
}

// MARK: - Motion that shows a state

extension EnvironmentValues {
    /// A screenshot scene: nothing moves on its own (a picture must look the same each time) and the value under a
    /// finger stays after it lifts (the test takes its picture then).
    @Entry public var hpScene = false
    /// A chart that waits until it is on screen (`hpGrowsInView`): false until then.
    @Entry fileprivate var hpInView = true
}

extension View {
    /// A chart's bar that grows from the base line when it appears, one after the other (web `g-en-grow`).
    /// - Parameter delay: seconds until it starts
    public func hpGrow(delay: Double) -> some View { modifier(HPGrow(delay: delay)) }

    /// On what holds the bars of `hpGrow`, inside a scroll view: they wait until the chart is scrolled into view, a page
    /// builds all its cards at once.
    public func hpGrowsInView() -> some View { modifier(HPGrowsInView()) }

    /// A line or a bar that draws itself once from its start to its end when it comes into view (inside a scroll view).
    public func hpDrawsAcross() -> some View { modifier(HPDrawsAcross()) }

    /// A bell that swings while it rings, hung at its top.
    public func hpSwing(_ rings: Bool) -> some View {
        modifier(HPAmbient(active: rings, phases: [0, 14, -12, 9, -6], duration: 0.17) { view, angle in
            AnyView(view.rotationEffect(.degrees(angle), anchor: UnitPoint(x: 0.5, y: 0.1)))
        })
    }

    /// Something that breathes calmly for a short while (a finger is awaited, an alarm). What can run for hours on a
    /// page that stays open (a dot, the battery's bolt) takes `HPBreathing`: this one works out the page every frame.
    public func hpBreathe(_ runs: Bool) -> some View {
        modifier(HPAmbient(active: runs, phases: [1, 0.44], duration: 0.75) { view, v in
            AnyView(view.opacity(v).scaleEffect(0.94 + 0.06 * v))
        })
    }
}

private struct HPGrow: ViewModifier {
    let delay: Double
    @State private var grown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hpScene) private var scene
    @Environment(\.hpInView) private var inView

    func body(content: Content) -> some View {
        content
            .scaleEffect(x: 1, y: grown || reduceMotion || scene ? 1 : 0, anchor: .bottom)
            .onChange(of: inView, initial: true) { _, seen in
                guard seen, !grown else { return }
                withAnimation(reduceMotion || scene ? nil : HPMotion.bouncy.delay(delay)) { grown = true }
            }
    }
}

private struct HPGrowsInView: ViewModifier {
    @State private var seen = false

    func body(content: Content) -> some View {
        content
            .environment(\.hpInView, seen)
            .onScrollVisibilityChange(threshold: 0.3) { if $0 { seen = true } }
    }
}

private struct HPDrawsAcross: ViewModifier {
    @State private var drawn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hpScene) private var scene

    func body(content: Content) -> some View {
        content
            .mask {
                // a little wider than the drawing: round ends and thick lines stand over its edge
                Rectangle().padding(-8).scaleEffect(x: drawn || reduceMotion || scene ? 1 : 0, y: 1, anchor: .leading)
            }
            .onScrollVisibilityChange(threshold: 0.3) { seen in
                guard seen, !drawn else { return }
                withAnimation(reduceMotion || scene ? nil : .easeOut(duration: 0.6)) { drawn = true }
            }
    }
}

/// Runs through `phases` again and again while `active`; still with "Reduce Motion".
private struct HPAmbient: ViewModifier {
    let active: Bool
    let phases: [Double]
    let duration: Double
    let look: (AnyView, Double) -> AnyView
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hpScene) private var scene

    func body(content: Content) -> some View {
        if active, !scene, !reduceMotion {
            content.phaseAnimator(phases) { view, v in
                look(AnyView(view), v)
            } animation: { _ in .easeInOut(duration: duration) }
        } else {
            content
        }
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
        ZStack { self }.hpStateFade(name)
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
