import HAPulseUI
import SwiftUI

/// The ✓ at the top right of a sheet (iOS 27: the system's prominent glass circle in the accent). The system draws the
/// sign white, which does not show on the light accent of dark mode, so it takes the ink that reads on it.
struct SheetConfirmButton: View {
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(role: .confirm, action: action) {
            Image(systemName: "checkmark")
                .fontWeight(.semibold)
                .foregroundStyle(enabled ? AnyShapeStyle(.accentPart(.onAccentInk)) : AnyShapeStyle(.tertiary))
        }
    }
}
