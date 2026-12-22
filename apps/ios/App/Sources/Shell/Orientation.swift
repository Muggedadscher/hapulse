import SwiftUI
import UIKit

/// The app is upright on the iPhone; a page that needs the width (the camera's picture) allows turning while it is open.
@MainActor
enum Orientation {
    private static var free = false

    final class Delegate: NSObject, UIApplicationDelegate {
        func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
            UIDevice.current.userInterfaceIdiom == .pad ? .all : Orientation.free ? .allButUpsideDown : .portrait
        }
    }

    static func allow(_ on: Bool) {
        guard UIDevice.current.userInterfaceIdiom == .phone, free != on else { return }
        free = on
        for w in windows { w.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations() }
        if !on { turn(.portrait) }
    }

    /// Turns the picture although the iPhone is not turned (button "Vollbild").
    static func turn(_ to: UIInterfaceOrientationMask) {
        for w in windows { w.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: to)) }
    }

    private static var windows: [UIWindow] {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
    }
}
