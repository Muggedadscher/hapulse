import HAPulseUI
import SwiftUI

/// What stands where data are still to come: the shape of what follows in grey, so nothing below it jumps, with a light
/// running through it (`HPGrey`). Labels that are known stand there for real; a value keeps its place with `valueToCome`. A
/// whole page that is still to come: `PagePlaceholder`.
extension View {
    /// The place of a text whose value is not there yet: grey, as wide and as high as the text. The value then stands there at
    /// once, it does not count up from a made-up one.
    func valueToCome(_ blank: Bool) -> some View {
        opacity(blank ? 0 : 1)
            .overlay { if blank { HPGrey(RoundedRectangle(cornerRadius: 6, style: .continuous)).padding(.vertical, 2) } }
            .accessibilityHidden(blank)
            .id(blank)
    }

    /// Grey shapes as one: nothing to tap, VoiceOver hears `label` instead of them.
    func waits(_ label: String) -> some View {
        allowsHitTesting(false)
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

    var body: some View { HPGrey(Capsule()).frame(width: width, height: height) }
}
