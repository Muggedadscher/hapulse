import SwiftUI

// The zoom of iOS: a room page grows out of the card, row or heading that opened it, the phone's detail sheet out of
// its tile; going back shrinks it there again. iOS replaces it by a fade with "Reduce Motion".

extension EnvironmentValues {
    /// The stack's namespace for zooms (`PageStack`, `MoreStack`): the same room or device can stand in two stacks.
    /// nil outside the frame (catalogue).
    @Entry var hpZoom: Namespace.ID?
    /// The namespace of the windows the frame itself presents (`AppShell`: a chip's, climate, blinds, weather,
    /// notifications); those hang above the pages' stacks and do not see a stack's namespace.
    @Entry var hpWindowZoom: Namespace.ID?
}

extension View {
    /// The place a page or sheet opens from.
    func hpZoomSource(_ id: String) -> some View { modifier(ZoomSource(id: id)) }

    /// What grows out of the source `id`; nil = the usual transition.
    func hpZoomTarget(_ id: String?) -> some View { modifier(ZoomTarget(id: id)) }

    /// The place one of the frame's own windows opens from (`WindowNav.show(_:from:)`).
    func hpWindowSource(_ id: String) -> some View { modifier(ZoomSource(id: id, window: true)) }

    /// One of the frame's own windows, growing out of the source `id`; nil = it rises from below.
    func hpWindowTarget(_ id: String?) -> some View { modifier(ZoomTarget(id: id, window: true)) }
}

private struct ZoomSource: ViewModifier {
    let id: String
    var window = false
    @Environment(\.hpZoom) private var stack
    @Environment(\.hpWindowZoom) private var windows

    func body(content: Content) -> some View {
        if let space = window ? windows : stack { content.matchedTransitionSource(id: id, in: space) } else { content }
    }
}

private struct ZoomTarget: ViewModifier {
    let id: String?
    var window = false
    @Environment(\.hpZoom) private var stack
    @Environment(\.hpWindowZoom) private var windows

    func body(content: Content) -> some View {
        if let space = window ? windows : stack, let id { content.navigationTransition(.zoom(sourceID: id, in: space)) } else { content }
    }
}
