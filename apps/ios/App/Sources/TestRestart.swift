#if DEBUG
import UIKit

/// The tests that run inside the app (target HAPulseInAppTests) start it afresh without a new process: other start
/// options, a new model, session and view tree. Nothing of this is in a release build.
@MainActor
enum TestRestart {
    /// The start options of the running test; nil: the process's own.
    nonisolated(unsafe) static var arguments: [String]?
    /// Set by the app's window.
    static var replace: (() -> Void)?

    static func start(_ args: [String]) {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                window.endEditing(true)
                window.overrideUserInterfaceStyle = .unspecified
                window.rootViewController?.dismiss(animated: false)
            }
        }
        arguments = args
        NvrAccess.restart()
        PushCenter.shared.restart()
        replace?()
    }
}
#endif
