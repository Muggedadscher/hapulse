import UIKit

/// The picture of the app's windows, one drawn over the other as on the screen. Not in it: the status bar and what other
/// processes draw (keyboard, system alerts).
@MainActor
enum Shot {
    static func take(after: Bool = true) -> UIImage {
        let screen = Tree.windows.first?.windowScene?.screen ?? UIScreen.main
        let format = UIGraphicsImageRendererFormat(for: screen.traitCollection)
        format.scale = screen.scale
        format.opaque = true
        return UIGraphicsImageRenderer(bounds: screen.bounds, format: format).image { _ in
            for window in Tree.windows { window.drawHierarchy(in: window.frame, afterScreenUpdates: after) }
        }
    }
}
