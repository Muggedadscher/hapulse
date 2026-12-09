import SwiftUI

// The zoom of iOS: a room page grows out of the card, row or heading that opened it, the phone's detail sheet out of
// its tile; going back shrinks it there again. iOS replaces it by a fade with "Reduce Motion".

extension EnvironmentValues {
    /// The stack's namespace for zooms (`PageStack`, `MoreStack`): the same room or device can stand in two stacks.
    /// nil outside the frame (catalogue).
    @Entry var hpZoom: Namespace.ID?
}

extension View {
    /// The place a page or sheet opens from.
    func hpZoomSource(_ id: String) -> some View { modifier(ZoomSource(id: id)) }

    /// What grows out of the source `id`; nil = the usual transition.
    func hpZoomTarget(_ id: String?) -> some View { modifier(ZoomTarget(id: id)) }
}

private struct ZoomSource: ViewModifier {
    let id: String
    @Environment(\.hpZoom) private var space

    func body(content: Content) -> some View {
        if let space { content.matchedTransitionSource(id: id, in: space) } else { content }
    }
}

private struct ZoomTarget: ViewModifier {
    let id: String?
    @Environment(\.hpZoom) private var space

    func body(content: Content) -> some View {
        if let space, let id { content.navigationTransition(.zoom(sourceID: id, in: space)) } else { content }
    }
}
