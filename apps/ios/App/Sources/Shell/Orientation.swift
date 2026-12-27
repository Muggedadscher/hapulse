import SwiftUI
import UIKit

/// The app is upright on the iPhone; a page that needs the width (the camera's picture) allows turning while it is open.
@MainActor
enum Orientation {
    /// the open pages that allow it: one replaces another in either order
    private static var pages: Set<UUID> = []

    /// The app's delegate: which way up, and Apple's answers about notifications.
    final class Delegate: NSObject, UIApplicationDelegate {
        func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
            PushCenter.shared.launched()
            return true
        }

        func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
            PushCenter.shared.received(deviceToken)
        }

        func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: any Error) {
            PushCenter.shared.refusedToken()
        }

        func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
            UIDevice.current.userInterfaceIdiom == .pad ? .all : !Orientation.pages.isEmpty ? .allButUpsideDown : .portrait
        }
    }

    static func allow(_ on: Bool, for page: UUID) {
        let before = pages.isEmpty
        if on { pages.insert(page) } else { pages.remove(page) }
        guard UIDevice.current.userInterfaceIdiom == .phone, pages.isEmpty != before else { return }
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
