#if DEBUG
import UIKit
import notify

/// Tests start the app afresh without a new process: other start options, a new model, session and view tree. Those inside
/// the app (target HAPulseInAppTests) call `start`, the UI tests from outside ask for it (`listen`, UITests/QuickStart.swift).
/// Nothing of this is in a release build.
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

    /// `-hp-restart <file>`: at the notification the app reads its next start options from the file (first an id) and
    /// answers with the id in `<file>.done` once it stands anew.
    static func listen() {
        let args = ProcessInfo.processInfo.arguments
        guard token == nil, let i = args.firstIndex(of: "-hp-restart"), i + 1 < args.count else { return }
        let file = URL(fileURLWithPath: args[i + 1])
        var made: Int32 = 0
        notify_register_dispatch("de.schleerag.hapulse.test.restart", &made, .main) { _ in
            MainActor.assumeIsolated {
                guard let data = try? Data(contentsOf: file), let next = try? JSONDecoder().decode([String].self, from: data),
                      let id = next.first else { return }
                let before = presented()
                start([args[0]] + next.dropFirst())
                Task {
                    // SwiftUI takes the sheets of the old start away only later: until then a test would find the old scene
                    // in them and be content with it. If one stays there is no answer, and the test starts the app for real.
                    let end = Date().addingTimeInterval(4)
                    repeat { try? await Task.sleep(for: .milliseconds(50)) } while before.contains { $0.viewIfLoaded?.window != nil } && Date() < end
                    guard !before.contains(where: { $0.viewIfLoaded?.window != nil }) else { return }
                    try? id.write(to: file.appendingPathExtension("done"), atomically: true, encoding: .utf8)
                }
            }
        }
        token = made
    }
    private static var token: Int32?

    /// Everything that lies over the windows' own pages: sheets, alerts, menus.
    private static func presented() -> [UIViewController] {
        var all: [UIViewController] = []
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                var next = window.rootViewController?.presentedViewController
                while let controller = next { all.append(controller); next = controller.presentedViewController }
            }
        }
        return all
    }
}
#endif
