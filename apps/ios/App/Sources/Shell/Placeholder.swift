import HAPulseUI
import SwiftUI

/// What stands where data are still to come: the shape of what follows in grey, so nothing below it jumps. Labels that
/// are known stand there for real; a value keeps its place with `valueToCome`.
extension View {
    /// The place of a text whose value is not there yet: grey, as wide and as high as the text. The value then stands there at
    /// once, it does not count up from a made-up one.
    func valueToCome(_ blank: Bool) -> some View {
        opacity(blank ? 0 : 1)
            .overlay { if blank { RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.glas(.fill)).padding(.vertical, 2) } }
            .accessibilityHidden(blank)
            .id(blank)
    }

    /// A shape that waits breathes a little, with reduced motion it stands still. VoiceOver hears `label` instead of it.
    func waits(_ label: String) -> some View {
        modifier(Breathing())
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
    }
}

/// A line of text that is not there yet.
struct GreyLine: View {
    let width: CGFloat?
    let height: CGFloat

    init(_ width: CGFloat?, _ height: CGFloat) {
        self.width = width
        self.height = height
    }

    var body: some View { Capsule().fill(.glas(.fill)).frame(width: width, height: height) }
}

private struct Breathing: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hpScene) private var hpScene

    func body(content: Content) -> some View {
        if reduceMotion || hpScene {
            content
        } else {
            content.phaseAnimator([1, 0.55]) { view, opacity in view.opacity(opacity) } animation: { _ in .easeInOut(duration: 0.9) }
        }
    }
}
