import SwiftUI

extension EnvironmentValues {
    /// The window has regular width (iPad): sheets stand in its middle. Set by `AppShell`; a sheet's own size class is
    /// compact there and cannot tell.
    @Entry var hpWideWindow = false
}

extension View {
    /// A sheet as high as what it shows: on the phone and in a narrow window it can be pulled up to full height
    /// (`pulled`; without it the sheet has the one height), in a wide window it stands in the middle. (With a height of
    /// its own iOS 27.2 puts a sheet at the lower edge of the iPad.)
    /// - Parameter height: nil = not measured yet
    func hpWindowHeight(_ height: CGFloat?, pulled: Binding<Bool>? = nil) -> some View { modifier(WindowHeight(height: height, pulled: pulled)) }
}

private struct WindowHeight: ViewModifier {
    let height: CGFloat?
    let pulled: Binding<Bool>?
    @Environment(\.hpWideWindow) private var wide

    @ViewBuilder func body(content: Content) -> some View {
        if wide {
            content.presentationSizing(FittedSheet(height: height))
        } else {
            let fitting = height.map { PresentationDetent.height($0) } ?? .medium
            if let pulled {
                content
                    .presentationDetents([fitting, .large], selection: Binding(get: { pulled.wrappedValue ? .large : fitting },
                                                                              set: { pulled.wrappedValue = $0 == .large }))
                    .presentationDragIndicator(.visible)
            } else {
                content.presentationDetents([fitting]).presentationDragIndicator(.visible)
            }
        }
    }
}

/// The width of iOS's form sheet, the height of the content.
private struct FittedSheet: PresentationSizing {
    let height: CGFloat?

    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        ProposedViewSize(width: 540, height: height ?? 420)
    }
}
