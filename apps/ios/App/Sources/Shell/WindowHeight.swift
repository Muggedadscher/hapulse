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

    /// A window for lists: full height on the phone; on the iPad as wide as a page, in the middle, and only as high as
    /// what it shows.
    /// - Parameter height: nil = not measured yet
    func hpPageWindow(_ height: CGFloat?) -> some View { modifier(PageWindow(height: height)) }

    /// The safe area below a window's scroll view, for `HPWindowFoot`.
    func hpSafeBottom(_ value: Binding<CGFloat>) -> some View {
        onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { value.wrappedValue = $0 }
    }
}

enum HPWindowFoot {
    /// The room below the last card of a window that is as high as its content: 24 pt to the window's edge. iOS adds the
    /// safe area (home indicator) to the height it is given, so that counts towards it.
    static func padding(safeBottom: CGFloat) -> CGFloat { max(24 - safeBottom, 0) }
}

private struct PageWindow: ViewModifier {
    let height: CGFloat?
    @Environment(\.hpWideWindow) private var wide

    @ViewBuilder func body(content: Content) -> some View {
        if wide {
            content
                .frame(idealHeight: height ?? 640)
                .presentationSizing(.page.fitted(horizontal: false, vertical: true))
        } else {
            content.presentationDetents([.large]).presentationDragIndicator(.visible)
        }
    }
}

private struct WindowHeight: ViewModifier {
    let height: CGFloat?
    let pulled: Binding<Bool>?
    @Environment(\.hpWideWindow) private var wide

    @ViewBuilder func body(content: Content) -> some View {
        if wide {
            // the ideal height is what `fitted` asks for, and the window follows when it changes; a `PresentationSizing` of
            // one's own that only returns the measured height is asked once, when the sheet comes up
            content
                .frame(idealHeight: height ?? 420)
                .presentationSizing(.form.fitted(horizontal: false, vertical: true))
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
