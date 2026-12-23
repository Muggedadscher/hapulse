import HAPulseUI
import SwiftUI

/// The ✓ at the top right of a sheet, as in the web (`.g-sched-done`): the prominent circle in the accent with the ink
/// that reads on it, half as strong while there is nothing to save. The bar's own ✓ recolours its sign: in dark mode it
/// came out pale on the light accent, whatever colour it was given. So this one brings its own circle; its item sits in
/// `.topBarTrailing` with `.sharedBackgroundVisibility(.hidden)`.
struct SheetConfirmButton: View {
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            HPHeadSymbol("lucide.check", prominent: true)
                .opacity(enabled ? 1 : 0.5)
                // the bar adds 10 on both sides of a face without its glass (see `FilledFilterFace`)
                .padding(.horizontal, -10)
        }
        .buttonStyle(.plain)
    }
}
