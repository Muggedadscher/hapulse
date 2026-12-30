import Foundation
import XCTest
import XCUIAutomation
import notify

/// Takes the place of XCUITest's own application in these tests. Off (the rule) it is the same. With `HP_QUICK=all` or
/// `HP_QUICK=test` a scene follows on another without a new process: the running app gets the next start options and
/// builds itself afresh (`TestRestart` in the app, debug builds only). Ending the app, starting it and "Setting up
/// automation session" take about 6 s each time, 235 times per device.
///
/// `test`: the first start of every test stays a real one, so that nothing of one test reaches the next; `all`: only the
/// starts that need a new process are real.
@MainActor
class XCUIApplication: XCUIAutomation.XCUIApplication {
    private let own: Bool

    override init() {
        own = true
        super.init()
        QuickStart.watch()
    }
    override init(bundleIdentifier: String) {
        own = false
        super.init(bundleIdentifier: bundleIdentifier)
    }

    override func launch() {
        guard own, QuickStart.mode != nil else { return super.launch() }
        let args = launchArguments
        let plain = QuickStart.plain(args)
        if plain, QuickStart.ready, state == .runningForeground, QuickStart.restart(args) { return }
        launchArguments = args + ["-hp-restart", QuickStart.file.path]
        super.launch()
        launchArguments = args
        QuickStart.ready = plain
    }

    /// The next start takes the running app over.
    override func terminate() {
        if own, QuickStart.mode != nil, QuickStart.ready { return }
        super.terminate()
    }
}

@MainActor
enum QuickStart {
    /// nil: every start is a real one.
    static let mode: String? = {
        let value = ProcessInfo.processInfo.environment["HP_QUICK"] ?? ""
        return value.isEmpty ? nil : value
    }()
    /// The running process was started by these tests, plainly, and no test failed in it.
    static var ready = false
    /// Read by the app; the simulator lets it read the test runner's files.
    static let file = FileManager.default.temporaryDirectory.appendingPathComponent("hp-restart.json")

    /// iOS reads the text size only for a new process; icon, Lock Screen and notifications live outside the app; without
    /// a scene it is the real app.
    static func plain(_ args: [String]) -> Bool {
        args.contains("-hp-scene")
            && Set(args).isDisjoint(with: ["-UIPreferredContentSizeCategoryName", "-hp-icon", "-hp-live", "-hp-notify"])
    }

    /// Hands the running app its next start options; false if it does not answer.
    static func restart(_ args: [String]) -> Bool {
        let id = UUID().uuidString
        let done = file.appendingPathExtension("done")
        guard let data = try? JSONEncoder().encode([id] + args), (try? data.write(to: file, options: .atomic)) != nil else { return false }
        notify_post("de.schleerag.hapulse.test.restart")
        let end = Date().addingTimeInterval(5)
        while Date() < end {
            if (try? String(contentsOf: done, encoding: .utf8)) == id {
                rest()
                print("QUICKSTART")
                return true
            }
            Thread.sleep(forTimeInterval: 0.02)
        }
        print("QUICKSTART no answer, real start")
        ready = false
        return false
    }

    /// A real start returns once the app is idle; so does this: the screen looks the same for half a second (as `settle`
    /// in ScreenshotTests), else a picture shows cards still loading and charts half drawn.
    private static func rest(_ limit: TimeInterval = 5) {
        func look() -> Data? { XCUIScreen.main.screenshot().image.cgImage?.dataProvider?.data as Data? }
        let end = Date().addingTimeInterval(limit)
        var last = look(), still = 0
        while still < 2, Date() < end {
            Thread.sleep(forTimeInterval: 0.25)
            let now = look()
            still = now == last ? still + 1 : 0
            last = now
        }
    }

    private static var watching = false
    static func watch() {
        guard mode != nil, !watching else { return }
        watching = true
        XCTestObservationCenter.shared.addTestObserver(Watch())
    }

    /// A failed test leaves the app somewhere: the next one starts it for real.
    private final class Watch: NSObject, XCTestObservation {
        func testCaseWillStart(_ test: XCTestCase) {
            MainActor.assumeIsolated { if QuickStart.mode != "all" { QuickStart.ready = false } }
        }
        func testCase(_ test: XCTestCase, didRecord issue: XCTIssue) {
            MainActor.assumeIsolated { QuickStart.ready = false }
        }
    }
}
