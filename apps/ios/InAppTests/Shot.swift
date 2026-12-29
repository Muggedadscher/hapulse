import UIKit

/// The picture of the app's windows, one drawn over the other as on the screen. Not in it: the status bar and what other
/// processes draw (keyboard, system alerts).
@MainActor
enum Shot {
    /// Without iOS's window for text selection and keyboard: from its first use on it draws black over all others.
    private static var windows: [UIWindow] {
        Tree.windows.filter { !String(describing: type(of: $0)).contains("TextEffectsWindow") }
    }

    static func take(after: Bool = true) -> UIImage {
        let screen = Tree.windows.first?.windowScene?.screen ?? UIScreen.main
        let format = UIGraphicsImageRendererFormat(for: screen.traitCollection)
        format.scale = screen.scale
        format.opaque = true
        return UIGraphicsImageRenderer(bounds: screen.bounds, format: format).image { _ in
            for window in windows { window.drawHierarchy(in: window.frame, afterScreenUpdates: after) }
        }
    }

    /// A quarter of the size, only to see whether something still moves.
    static func small() -> Data {
        guard let screen = Tree.windows.first?.windowScene?.screen else { return Data() }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 0.5
        format.opaque = true
        let image = UIGraphicsImageRenderer(bounds: screen.bounds, format: format).image { _ in
            for window in windows { window.drawHierarchy(in: window.frame, afterScreenUpdates: false) }
        }
        return image.cgImage?.dataProvider?.data as Data? ?? Data()
    }
}
