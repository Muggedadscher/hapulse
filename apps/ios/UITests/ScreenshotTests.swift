import UIKit
import XCTest
import notify

/// Screenshots of every scene in light and dark (catalogue of the building blocks: overview, controls, tiles, detail;
/// the sign-in page; the frame on the demo home: overview, rooms, a room, settings, detail sheet, the lights window of the chips,
/// the notifications sheet). With `SCREENSHOT_DIR` set (CI:
/// `TEST_RUNNER_SCREENSHOT_DIR`), PNGs and an accessibility dump per scene are written there; they are always attached
/// to the test result too.
final class ScreenshotTests: XCTestCase {
    private let scenes = ["catalog", "controls", "tiles", "detail", "signin", "shell", "rooms", "room", "settings", "sheet", "chip", "notifications"]
    private let locales = ["de", "en"]

    override func setUp() {
        continueAfterFailure = false
    }

    /// Every scene in German and English, light and dark. One start per scene and language: the light picture, then
    /// the app switches to dark in place (`SchemeSwitch`) for the dark one, which halves the starts.
    @MainActor
    func testScenes() throws {
        for scene in scenes {
            for locale in locales {
                let app = XCUIApplication()
                app.launchArguments = ["-hp-scene", scene, "-hp-locale", locale, "-hp-scheme", "light"]
                // with the star of a home whose settings the admin manages, as the real one
                if scene == "sheet" { app.launchArguments += ["-hp-managed", "on"] }
                app.launch()
                for scheme in ["light", "dark"] {
                    let name = "\(scene)-\(locale)-\(scheme)"
                    if scheme == "dark" { switchScheme(to: "dark") }
                    // every scene marks its title with `hp.scene.<name>` once it is on screen
                    let appeared = app.descendants(matching: .any)["hp.scene.\(scene)"].waitForExistence(timeout: 20)
                    if !appeared, let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty {
                        // what was on screen instead: the picture and the element tree go into the artefact
                        let base = URL(fileURLWithPath: dir)
                        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
                        try XCUIScreen.main.screenshot().pngRepresentation.write(to: base.appendingPathComponent("FAILED-\(name).png"))
                        try "state: \(app.state.rawValue)\n\(app.debugDescription)".write(to: base.appendingPathComponent("FAILED-\(name).ax.txt"), atomically: true, encoding: .utf8)
                    }
                    XCTAssertTrue(appeared, "scene \(scene) did not appear")
                    let shot = XCUIScreen.main.screenshot()
                    let attachment = XCTAttachment(screenshot: shot)
                    attachment.name = name
                    attachment.lifetime = .keepAlways
                    add(attachment)
                    if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty {
                        let base = URL(fileURLWithPath: dir)
                        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
                        try shot.pngRepresentation.write(to: base.appendingPathComponent("\(name).png"))
                        try app.debugDescription.write(to: base.appendingPathComponent("\(name).ax.txt"), atomically: true, encoding: .utf8)
                    }
                }
                app.terminate()
            }
        }
    }

    /// Switches the running app (a screenshot scene) to light or dark (`SchemeSwitch` in the app), then waits until
    /// the screen has changed and come to rest.
    @MainActor
    private func switchScheme(to scheme: String) {
        let before = Self.pixels(XCUIScreen.main.screenshot())
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFNotificationName("de.schleerag.hapulse.test.scheme.\(scheme)" as CFString),
                                             nil, nil, true)
        let end = Date().addingTimeInterval(5)
        while Date() < end, Self.pixels(XCUIScreen.main.screenshot()) == before {
            Thread.sleep(forTimeInterval: 0.1)
        }
        settle()
    }

    /// Waits until the screen stops changing (screenshots a quarter second apart alike for half a second), at most `limit` seconds;
    /// in place of a fixed sleep before a picture or a tap, so an animation is waited for exactly as long as it runs.
    @MainActor
    private func settle(_ limit: TimeInterval = 3) {
        XCTContext.runActivity(named: "Settle") { _ in
            let start = Date()
            var change: TimeInterval = 0
            var shots = 1
            var last = Self.pixels(XCUIScreen.main.screenshot())
            var still = 0
            repeat {
                Thread.sleep(forTimeInterval: 0.25)
                let now = Self.pixels(XCUIScreen.main.screenshot())
                shots += 1
                // alike twice in a row (half a second): a short pause in an animation or a load does not count as rest
                if now == last { still += 1 } else { still = 0; change = Date().timeIntervalSince(start) }
                last = now
            } while still < 2 && Date().timeIntervalSince(start) < limit
            // read by scripts/ui-times.py: the log shows no line of its own for screenshots and sleeps
            let result = still < 2 ? "limit" : "still"
            let text = String(format: "Settled %@ after %.2f s, last change %.2f s, %d pictures", result, Date().timeIntervalSince(start), change, shots)
            XCTContext.runActivity(named: text) { _ in }
        }
    }

    /// A screenshot's raw pixels (cheaper to compare than its PNG).
    @MainActor
    private static func pixels(_ shot: XCUIScreenshot) -> Data {
        if let data = shot.image.cgImage?.dataProvider?.data { return data as Data }
        return shot.pngRepresentation
    }

    /// The way through the app, German, light: sign-in page → demo home → overview with tiles; then settings → sign
    /// out → sign-in page again. Proves that the frame runs on the session of the sign-in. (Two launches, so the test
    /// does not depend on where iPhone and iPad put the settings tab.)
    @MainActor
    func testSignInToFrameAndBack() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-hp-scene", "signin", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        var any = app.descendants(matching: .any)
        XCTAssertTrue(any["hp.scene.signin"].waitForExistence(timeout: 20), "sign-in page did not appear")
        let demo = any["hp.signin.demo"]
        app.buttons["hp.signin.other"].firstMatch.tap()
        XCTAssertTrue(demo.waitForExistence(timeout: 10), "the other ways did not open")
        demo.tap()
        XCTAssertTrue(any["hp.scene.shell"].waitForExistence(timeout: 20), "overview did not appear after the demo sign-in")
        try save(app, "flow-demo-de-light")
        app.terminate()

        app.launchArguments = ["-hp-scene", "settings", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        any = app.descendants(matching: .any)
        XCTAssertTrue(any["hp.scene.settings"].waitForExistence(timeout: 20), "settings did not appear")
        // the iPad shows "Konto und Verbindung" beside the list, the iPhone opens it from the head card
        let signOut = any["hp.session.signout"]
        if !signOut.waitForExistence(timeout: 3) { any["hp.settings.account"].firstMatch.tap() }
        XCTAssertTrue(signOut.waitForExistence(timeout: 10), "sign-out button missing")
        for _ in 0..<8 where !signOut.isHittable { app.swipeUp() }
        signOut.tap()
        XCTAssertTrue(any["hp.scene.signin"].waitForExistence(timeout: 20), "sign-in page did not come back after signing out")
        settle() // the settings are still leaving, the homes are being asked for
        try save(app, "flow-signout-de-light")
        app.terminate()
    }

    /// The settings as a list with pages (draft "Einstellungen" version 2), German, light and dark: the list with its
    /// head card, a page (pushed on the iPhone, beside the list on the iPad), the search with a word from inside a page,
    /// and nothing found.
    @MainActor
    func testSettingsPages() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-hp-scene", "settings", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        let any = app.descendants(matching: .any)
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        XCTAssertTrue(any["hp.scene.settings"].waitForExistence(timeout: 20), "settings did not appear")
        XCTAssertTrue(any["hp.settings.tafel"].waitForExistence(timeout: 10), "head card missing")
        XCTAssertTrue(any["hp.settings.language"].exists, "language row missing")
        XCTAssertFalse(any["hp.settings.row.assistant"].exists, "the demo offers no assistant")
        try save(app, "settings-list-de-light")
        switchScheme(to: "dark")
        try save(app, "settings-list-de-dark")
        switchScheme(to: "light")

        // the version leads to "Über HAPulse"
        any["hp.settings.version"].firstMatch.tap()
        XCTAssertTrue(any["hp.settings.about"].waitForExistence(timeout: 10), "about page did not open")
        try save(app, "settings-about-de-light")
        if !pad { app.navigationBars.buttons.element(boundBy: 0).tap() }

        // the head card leads to "Konto und Verbindung"
        let head = any["hp.settings.account"].firstMatch
        XCTAssertTrue(head.waitForExistence(timeout: 10), "head card is gone after going back")
        head.tap()
        XCTAssertTrue(any["hp.session.signout"].waitForExistence(timeout: 10), "account page did not open")
        XCTAssertTrue(any["hp.session.status"].exists, "connection status missing")
        try save(app, "settings-account-de-light")
        switchScheme(to: "dark")
        try save(app, "settings-account-de-dark")
        switchScheme(to: "light")
        if !pad { app.navigationBars.buttons.element(boundBy: 0).tap() }

        // the search finds a word inside a page ("Abmelden" → the account) and says when nothing matches
        XCTAssertTrue(any["hp.settings.tafel"].waitForExistence(timeout: 10), "list is gone after going back")
        if !pad { app.swipeDown() } // the search field sits collapsed above the list on the iPhone
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10), "search field missing")
        field.tap()
        field.typeText("abmel")
        XCTAssertTrue(any["hp.settings.hit.account"].waitForExistence(timeout: 10), "search does not find the sign-out")
        try save(app, "settings-search-de-light")
        any["hp.settings.hit.account"].firstMatch.tap()
        XCTAssertTrue(any["hp.session.signout"].waitForExistence(timeout: 10), "the hit does not open its page")
        if !pad { app.navigationBars.buttons.element(boundBy: 0).tap() }
        let field2 = app.searchFields.firstMatch
        XCTAssertTrue(field2.waitForExistence(timeout: 10), "search field gone")
        field2.tap()
        field2.typeText("xyz")
        XCTAssertTrue(any["hp.settings.search.none"].waitForExistence(timeout: 10), "no 'Nichts gefunden'")
        try save(app, "settings-search-none-de-light")
        app.terminate()
    }

    /// The ways behind "Andere Möglichkeiten", German, light: a missing address, typing it (the main button stays in reach
    /// above the keyboard), what the sign-in is about to ask, and the token way with its own problem.
    @MainActor
    func testSignInForms() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-hp-scene", "signin", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        let any = app.descendants(matching: .any)
        let problem = any["hp.signin.problem"].firstMatch, back = app.navigationBars.buttons.element(boundBy: 0)
        let field = app.textFields["hp.signin.url"].firstMatch, next = app.buttons["hp.signin.addressnext"].firstMatch
        let other = app.buttons["hp.signin.other"].firstMatch
        XCTAssertTrue(any["hp.scene.signin"].waitForExistence(timeout: 20), "sign-in page did not appear")
        other.tap()
        XCTAssertTrue(app.buttons["hp.signin.addressopen"].firstMatch.waitForExistence(timeout: 10), "the other ways did not open")
        settle()
        try save(app, "signin-ways-de-light")
        app.buttons["hp.signin.addressopen"].firstMatch.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 10), "no page for the address")
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 5) // it comes once the page stands
        settle()
        next.tap()
        XCTAssertTrue(problem.waitForExistence(timeout: 5), "the missing address is not reported")
        settle()
        try save(app, "signin-problem-de-light")
        checkGuide(app, "hp.signin.addresspage", next)
        field.tap()
        field.typeText("ha.local")
        XCTAssertFalse(problem.exists, "the problem stands beside the corrected address")
        settle()
        XCTAssertTrue(next.isHittable, "the keyboard covers the main button")
        try save(app, "signin-typing-de-light")
        checkGuide(app, "hp.signin.addresspage", next)
        next.tap()
        let submit = app.buttons["hp.signin.submit"].firstMatch
        XCTAssertTrue(submit.waitForExistence(timeout: 10), "the address does not lead on")
        settle()
        try save(app, "signin-how-de-light")
        checkGuide(app, "hp.signin.how", submit)

        back.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 10), "no way back to the address")
        settle()
        back.tap()
        let token = app.buttons["hp.signin.tokenopen"].firstMatch
        XCTAssertTrue(token.waitForExistence(timeout: 10), "no way back to the other ways")
        settle()
        token.tap()
        let second = app.textFields["hp.signin.tokenurl"].firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 10), "the token way did not open")
        XCTAssertEqual(second.value as? String, "ha.local", "the address has to be typed twice")
        app.buttons["hp.signin.tokensubmit"].firstMatch.tap()
        XCTAssertTrue(problem.waitForExistence(timeout: 5), "the missing token is not reported")
        settle()
        try save(app, "signin-token-de-light")
        checkGuide(app, "hp.signin.tokenpage", app.buttons["hp.signin.tokensubmit"].firstMatch)
        app.terminate()

        // iOS keeps the app from the local network: the reason and the way out, no sign-in page
        app.launchArguments += ["-hp-network", "denied", "-hp-homes", "one"]
        app.launch()
        let start = app.buttons["hp.signin.next"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 20), "sign-in page did not appear")
        start.tap()
        XCTAssertTrue(submit.waitForExistence(timeout: 10), "the home does not lead on")
        settle()
        submit.tap()
        XCTAssertTrue(app.buttons["hp.signin.iossettings"].waitForExistence(timeout: 5), "no way to the iOS settings")
        settle()
        try save(app, "signin-network-de-light")
        app.terminate()
    }

    /// The homes of the HAPulse server on the first page: the first one is chosen, a long name, "Weiter" says what is about to
    /// be asked, the token way starts with the chosen home's address.
    @MainActor
    func testSignInHomes() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-hp-scene", "signin", "-hp-locale", "de", "-hp-scheme", "light", "-hp-homes", "one"]
        app.launch()
        let any = app.descendants(matching: .any)
        let home = app.buttons["hp.signin.home"].firstMatch, other = app.buttons["hp.signin.other"].firstMatch
        let next = app.buttons["hp.signin.next"].firstMatch, submit = app.buttons["hp.signin.submit"].firstMatch
        XCTAssertTrue(home.waitForExistence(timeout: 20), "the home is not offered")
        XCTAssertTrue(home.isSelected, "the only home is not chosen")
        settle()
        try save(app, "signin-home-de-light")
        checkGuide(app, "hp.scene.signin", next)
        switchScheme(to: "dark")
        try save(app, "signin-home-de-dark")
        switchScheme(to: "light")

        next.tap()
        XCTAssertTrue(submit.waitForExistence(timeout: 10), "\"Weiter\" does not lead on")
        XCTAssertFalse(app.textFields["hp.signin.url"].exists, "an address is asked for although a home is chosen")
        settle()
        try save(app, "signin-how-home-de-light")
        checkGuide(app, "hp.signin.how", submit)
        switchScheme(to: "dark")
        try save(app, "signin-how-home-de-dark")
        switchScheme(to: "light")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(other.waitForExistence(timeout: 10), "no way back")
        settle()
        other.tap()
        let token = app.buttons["hp.signin.tokenopen"].firstMatch
        XCTAssertTrue(token.waitForExistence(timeout: 10), "the other ways did not open")
        settle()
        try save(app, "signin-other-de-light")
        token.tap()
        let second = app.textFields["hp.signin.tokenurl"].firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 10), "the token way did not open")
        XCTAssertEqual(second.value as? String, "https://ha.example.org", "the home's address has to be typed")
        app.terminate()

        app.launchArguments = ["-hp-scene", "signin", "-hp-locale", "de", "-hp-scheme", "light", "-hp-homes", "many"]
        app.launch()
        XCTAssertTrue(home.waitForExistence(timeout: 20), "the homes are not offered")
        let homes = app.buttons.matching(identifier: "hp.signin.home")
        XCTAssertEqual(homes.count, 2)
        homes.element(boundBy: 1).tap()
        XCTAssertTrue(homes.element(boundBy: 1).isSelected, "the second home cannot be chosen")
        settle() // the check mark is still moving
        try save(app, "signin-homes-de-light")
        app.terminate()

        app.launchArguments = ["-hp-scene", "signin", "-hp-locale", "de", "-hp-scheme", "light", "-hp-homes", "slow"]
        app.launch()
        XCTAssertTrue(any["hp.scene.signin"].waitForExistence(timeout: 20), "sign-in page did not appear")
        XCTAssertFalse(next.isEnabled, "nothing to sign in to yet")
        try save(app, "signin-homes-loading-de-light")
        app.terminate()
    }

    /// The frame and the building blocks with the largest accessibility text size (Dynamic Type), German, light:
    /// layouts must stay usable (one tile column, nothing cut mid-word). The segment is the system's: its text does
    /// not grow past the system's limit (iOS 27.2).
    @MainActor
    func testLargeText() throws {
        for scene in ["shell", "controls", "detail", "signin"] {
            let app = XCUIApplication()
            app.launchArguments = ["-hp-scene", scene, "-hp-locale", "de", "-hp-scheme", "light",
                                   "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
            app.launch()
            XCTAssertTrue(app.descendants(matching: .any)["hp.scene.\(scene)"].waitForExistence(timeout: 20), "scene \(scene) did not appear")
            let name = "\(scene)-de-light-a11y"
            let shot = XCUIScreen.main.screenshot()
            let attachment = XCTAttachment(screenshot: shot)
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
            if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty {
                let base = URL(fileURLWithPath: dir)
                try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
                try shot.pngRepresentation.write(to: base.appendingPathComponent("\(name).png"))
            }
            if scene == "signin" {
                // the buttons scroll with the page here: both have to be reachable
                let other = app.buttons["hp.signin.other"].firstMatch
                settle()
                // half a button in sight counts as hittable: the whole one has to be on the screen
                for _ in 0..<5 where other.frame.maxY > app.frame.maxY - 8 { app.swipeUp(); settle() }
                XCTAssertTrue(other.isHittable && other.frame.maxY <= app.frame.maxY - 8, "the other ways cannot be reached with large text")
                try save(app, "\(name)-end")
            }
            app.terminate()
        }
    }

    /// The iPad frame in landscape: overview with the detail inspector, and the sidebar opened from the tab bar
    /// (German, light and dark). Skipped on the phone (portrait only).
    @MainActor
    func testIPadLandscape() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        for (scene, scheme) in [("shell", "light"), ("sheet", "light"), ("sheet", "dark")] {
            let app = XCUIApplication()
            app.launchArguments = ["-hp-scene", scene, "-hp-locale", "de", "-hp-scheme", scheme] + (scene == "sheet" ? ["-hp-managed", "on"] : [])
            app.launch()
            XCTAssertTrue(app.descendants(matching: .any)["hp.scene.\(scene)"].waitForExistence(timeout: 20), "\(scene) did not appear")
            settle(4) // the sidebar and inspector settle after the rotation
            try save(app, "landscape-\(scene)-de-\(scheme)")
            if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty {
                try app.debugDescription.write(to: URL(fileURLWithPath: dir).appendingPathComponent("landscape-\(scene)-de-\(scheme).ax.txt"),
                                               atomically: true, encoding: .utf8)
            }
            app.terminate()
        }
    }

    /// The overview's head (German): day, greeting and the sky behind them; the home's name comes into the bar only when the
    /// greeting has scrolled away. The climate chip opens the climate's window. On iPhone and iPad.
    @MainActor
    func testOverviewHead() throws {
        for scheme in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", scheme]
            app.launch()
            let any = app.descendants(matching: .any)
            XCTAssertTrue(any["hp.scene.shell"].waitForExistence(timeout: 20), "overview did not appear")
            // on the iPad in portrait it is the bar's title
            let greeting = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Guten '")).firstMatch
            XCTAssertTrue(greeting.waitForExistence(timeout: 5), "no greeting")
            XCTAssertTrue(greeting.label.hasPrefix("Guten "), "the greeting says \(greeting.label)")
            let avatar = app.buttons["hp.avatar"].firstMatch
            XCTAssertFalse(greeting.frame.intersects(avatar.frame), "the greeting runs under the avatar")
            // the iPad's tabs in portrait: any button named after the page that stands in the bar
            let tabs = app.buttons.matching(NSPredicate(format: "label == 'Übersicht'")).allElementsBoundByIndex
            XCTAssertFalse(tabs.contains { greeting.frame.intersects($0.frame) }, "the greeting runs under the tabs")
            let line = any["hp.weather.line"].firstMatch
            XCTAssertTrue(line.isHittable && greeting.frame.maxY <= line.frame.maxY, "the weather does not stand under the greeting")
            settle()
            try save(app, "overview-head-de-\(scheme)")
            app.swipeUp()
            settle()
            try save(app, "overview-head-scrolled-de-\(scheme)")
            for _ in 0..<4 where !line.isHittable { app.swipeDown() }
            let climate = app.buttons["hp.chip.climate"].firstMatch
            XCTAssertTrue(climate.waitForExistence(timeout: 5), "no climate chip")
            XCTAssertTrue(climate.label.contains("Klima") && climate.label.contains("°"), "the climate chip says \(climate.label)")
            climate.tap()
            XCTAssertTrue(any["hp.scene.climate"].firstMatch.waitForExistence(timeout: 10), "the climate chip opens no window")
            app.terminate()
        }
    }

    /// The overview while the home is on its way: the greeting is there, the rest stands in grey where it comes.
    @MainActor
    func testOverviewStart() throws {
        for scheme in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-hp-scene", "start", "-hp-locale", "de", "-hp-scheme", scheme]
            app.launch()
            let any = app.descendants(matching: .any)
            XCTAssertTrue(any["hp.home.start"].firstMatch.waitForExistence(timeout: 20), "no placeholder")
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Guten '")).firstMatch.exists, "no greeting")
            XCTAssertFalse(app.buttons["hp.chip.lights"].exists, "chips beside the placeholder")
            settle()
            try save(app, "overview-start-de-\(scheme)")
            app.terminate()
        }
    }

    /// The avatar menu (German, light and dark): the avatar at the top right opens "Benachrichtigungen" and
    /// "Einstellungen"; "Benachrichtigungen" opens the sheet, where × and "Alle verwerfen" dismiss (demo home) and leave the
    /// messages, which count as read once the sheet was closed and go one by one down to the empty state;
    /// "Einstellungen" opens the settings. On iPhone and iPad.
    @MainActor
    func testAvatarMenu() throws {
        for scheme in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", scheme]
            app.launch()
            let any = app.descendants(matching: .any)
            XCTAssertTrue(any["hp.scene.shell"].waitForExistence(timeout: 20), "overview did not appear")
            let avatar = app.buttons["hp.avatar"].firstMatch
            XCTAssertTrue(avatar.waitForExistence(timeout: 10), "avatar missing")
            avatar.tap()
            let notifications = app.buttons["hp.avatar.notifications"].firstMatch
            XCTAssertTrue(notifications.waitForExistence(timeout: 10), "menu item Benachrichtigungen missing")
            XCTAssertTrue(app.buttons["hp.avatar.settings"].firstMatch.exists, "menu item Einstellungen missing")
            settle() // the menu settles
            try save(app, "avatar-menu-de-\(scheme)")
            notifications.tap()
            XCTAssertTrue(any["hp.scene.notifications"].waitForExistence(timeout: 10), "notifications sheet did not open")
            // the newest three of the messages, one of them unread
            let messages = app.buttons.matching(identifier: "hp.message.delete")
            XCTAssertTrue(messages.firstMatch.waitForExistence(timeout: 10), "no messages")
            XCTAssertEqual(messages.count, 3, "not the newest three messages")
            // × dismisses one row, "Alle verwerfen" the rest, but no message; then the avatar loses its dot
            let rows = app.buttons.matching(identifier: "hp.notification.dismiss")
            XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10), "no notification rows")
            let before = rows.count
            XCTAssertGreaterThan(before, 1, "the demo should hold several notifications")
            rows.firstMatch.tap()
            XCTAssertTrue(waitFor { rows.count == before - 1 }, "× did not dismiss exactly one notification")
            app.buttons["hp.notifications.dismissAll"].firstMatch.tap()
            XCTAssertTrue(waitFor { rows.count == 0 }, "rows left after Alle verwerfen")
            XCTAssertEqual(messages.count, 3, "Alle verwerfen took messages")
            settle()
            try save(app, "notifications-messages-de-\(scheme)")
            let close = app.buttons.matching(NSPredicate(format: "label == %@", "Schließen")).firstMatch
            close.tap()
            XCTAssertTrue(waitFor { !any["hp.scene.notifications"].exists }, "sheet did not close")
            XCTAssertTrue(waitFor { !avatar.label.contains("Benachrichtigung") }, "avatar still announces notifications: \(avatar.label)")
            try save(app, "avatar-none-de-\(scheme)")
            // read messages stay until they are deleted
            avatar.tap()
            XCTAssertTrue(notifications.waitForExistence(timeout: 10), "menu item Benachrichtigungen missing")
            notifications.tap()
            let all = app.buttons["hp.messages.all"].firstMatch
            XCTAssertTrue(all.waitForExistence(timeout: 10), "no \"Alle 4 anzeigen\"")
            all.tap()
            XCTAssertTrue(waitFor { messages.count == 4 && !all.exists }, "not all messages")
            for left in stride(from: 3, through: 0, by: -1) {
                messages.firstMatch.tap()
                XCTAssertTrue(waitFor { messages.count == left }, "× did not delete exactly one message")
            }
            XCTAssertTrue(any["hp.notifications.empty"].waitForExistence(timeout: 10), "empty state missing without messages")
            settle()
            try save(app, "notifications-empty-de-\(scheme)")
            close.tap()
            XCTAssertTrue(waitFor { !any["hp.scene.notifications"].exists }, "sheet did not close")
            // "Einstellungen" in the menu opens the settings page
            avatar.tap()
            let settings = app.buttons["hp.avatar.settings"].firstMatch
            XCTAssertTrue(settings.waitForExistence(timeout: 10), "menu item Einstellungen missing")
            settings.tap()
            XCTAssertTrue(any["hp.scene.settings"].waitForExistence(timeout: 10), "Einstellungen did not open the settings")
            app.terminate()
        }
    }

    /// Polls `condition` for up to `timeout` seconds.
    @MainActor
    private func waitFor(timeout: TimeInterval = 10, _ condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        return condition()
    }

    /// A guided page (`GuidePage`) at rest: its title is in sight and its main button stands below it, in the lower part of the
    /// page. An empty second place once pulled the bar over the whole page (31.12.2026). With the keyboard up the button stands
    /// above it, and a long page may have scrolled.
    @MainActor
    private func checkGuide(_ app: XCUIApplication, _ page: String, _ main: XCUIElement, line: UInt = #line) {
        let title = app.descendants(matching: .any)[page].firstMatch
        XCTAssertTrue(waitFor(timeout: 3) { main.exists && main.isHittable }, "\(page): the main button is out of reach", line: line)
        XCTAssertLessThan(title.frame.maxY, main.frame.minY, "\(page): the main button stands on the title", line: line)
        let keys = app.keyboards.firstMatch
        guard !keys.exists else {
            // the iPad's small window with digits (`NumberPadInPlace`) lies on the page
            XCTAssertGreaterThan(keys.frame.width, app.frame.width * 0.9, "\(page): the keyboard floats over the page", line: line)
            // the keyboard has a window of its own: a button behind it still counts as hittable
            return XCTAssertLessThanOrEqual(main.frame.maxY, keys.frame.minY, "\(page): the keyboard covers the main button", line: line)
        }
        XCTAssertTrue(title.isHittable, "\(page): the title is covered", line: line)
        // the iPad shows the page as a column or a window in the middle of the screen
        let part = UIDevice.current.userInterfaceIdiom == .pad ? 0.55 : 0.75
        XCTAssertGreaterThan(main.frame.midY, app.frame.height * part, "\(page): the main button stands too high", line: line)
    }

    /// Face ID of the simulator, as its menu Features → Face ID does (the BiometricKit notifications the simulator
    /// listens to; the test runner lives in the same simulator). The iOS 27.2 runtime has a device code, so unlocking
    /// and opening ask for Face ID or that code; enrolled, a matching face answers.
    private static func faceID(enrolled: Bool) {
        var token: Int32 = 0
        notify_register_check("com.apple.BiometricKit.enrollmentChanged", &token)
        notify_set_state(token, enrolled ? 1 : 0)
        notify_post("com.apple.BiometricKit.enrollmentChanged")
    }

    /// Waits until `done`, showing a matching face every 0.2 s from a timer of its own. Shown from inside the wait, a
    /// face came only between two queries of `done`, and on a page with many elements one query likely takes seconds:
    /// Face ID then gave up after about 6 s with -1000 and no question (PR 269, testOverviewCards red in 7 and 9 of 10 runs).
    @MainActor
    private func withMatchingFace(_ done: () -> Bool) -> Bool {
        let timer = Self.matchingFaces()
        defer { timer.cancel() }
        return waitFor(timeout: 15, done)
    }

    /// Asks (`ask` taps the action and its confirmation) and answers with a matching face until `done`, at most five
    /// times with a short pause between. The simulated Face ID refuses with -1000 when the system's Face ID window does
    /// not come up within 5 s (coreauthd: "UI activation timed out after 5 seconds"), which happens under the load of
    /// two simulators at once (diagnosis in PR 269: twice in a row on both devices in one of three parallel runs). The
    /// app then simply stays as it was, so asking again is what a person would do.
    @MainActor
    private func askWithMatchingFace(_ ask: () -> Void, _ done: () -> Bool) -> Bool {
        for attempt in 0..<5 {
            if attempt > 0 { Thread.sleep(forTimeInterval: 2) } // let the load that held the window back pass
            ask()
            if withMatchingFace(done) { return true }
        }
        return false
    }

    /// Outside the main actor: a handler made inside the test class would inherit its isolation, and Swift stops the
    /// runner when it then runs on the timer's queue.
    private nonisolated static func matchingFaces() -> DispatchSourceTimer {
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .userInitiated))
        timer.schedule(deadline: .now(), repeating: .milliseconds(200))
        timer.setEventHandler { notify_post("com.apple.BiometricKit_Sim.pearl.match") }
        timer.resume()
        return timer
    }

    /// The "More" page on the phone with its foot "Version … · F…" (German, light and dark). Skipped on the iPad
    /// (all pages in the sidebar, no "More").
    @MainActor
    func testMorePage() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("phone only") }
        for scheme in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-hp-scene", "more", "-hp-locale", "de", "-hp-scheme", scheme]
            app.launch()
            let foot = app.descendants(matching: .any)["hp.more.foot"]
            for _ in 0..<6 where !foot.exists { app.swipeUp() }
            XCTAssertTrue(foot.waitForExistence(timeout: 20), "foot of More missing")
            XCTAssertTrue(foot.label.hasPrefix("Version "), "foot reads \(foot.label)")
            // the pages in the groups of the iPad sidebar
            for group in ["Zuhause", "Bereiche", "System"] {
                XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", group)).firstMatch.exists, "group \(group) missing in More")
            }
            try save(app, "more-de-\(scheme)")
            app.terminate()
        }
    }

    /// The overview without favourites shows no empty section; a tile's long press adds a favourite, which then stands in
    /// "Favoriten" with its full name, and removes it again (German, light). On iPhone and iPad.
    @MainActor
    func testFavorites() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", "light", "-hp-drag", "off"]
        app.launch()
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["hp.scene.shell"].waitForExistence(timeout: 20), "overview did not appear")
        XCTAssertFalse(any["hp.favorites"].exists, "an empty favourites section is shown")
        XCTAssertFalse(any["hp.scenes"].exists, "an empty scenes section is shown")
        // from its room, whose tiles leave the room's name out: the overview shows no rooms
        openRoom("Badezimmer", app)
        let tile = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Spiegellicht'")).firstMatch
        let add = app.buttons["Zu Favoriten"].firstMatch
        longPress(tile, until: add, app)
        XCTAssertTrue(add.exists, "context menu has no favourite action")
        add.tap()
        // a tap in the very moment the minute changes can get lost (1 of 7 there, 0 of 24 otherwise); the menu stays open
        if !waitFor(timeout: 3, { !add.exists }) { add.tap() }
        app.buttons["Übersicht"].firstMatch.tap()
        let favorites = any["hp.favorites"]
        XCTAssertTrue(favorites.waitForExistence(timeout: 10), "favourites section did not appear")
        scrollUp(to: favorites, app)
        XCTAssertTrue(favorites.staticTexts["Badezimmer Spiegellicht"].waitForExistence(timeout: 5)
                      || favorites.buttons.matching(NSPredicate(format: "label CONTAINS 'Spiegellicht'")).firstMatch.exists, "favourite tile missing")
        settle()
        try save(app, "favorites-de-light")
        // as with adding, the tap on "Aus Favoriten" can get lost (iPad, 22.12.2026: the menu closed, the favourite
        // stayed): then once more from the long press
        for attempt in 0..<2 where any["hp.favorites"].exists {
            let remove = app.buttons["Aus Favoriten"].firstMatch
            longPress(favorites.buttons.matching(NSPredicate(format: "label CONTAINS 'Spiegellicht' AND label CONTAINS 'Badezimmer'")).firstMatch,
                      until: remove, app)
            XCTAssertTrue(remove.exists, "context menu does not offer to remove")
            remove.tap()
            if waitFor(timeout: attempt == 0 ? 4 : 10, { !any["hp.favorites"].exists }) { break }
        }
        XCTAssertFalse(any["hp.favorites"].exists, "empty favourites section stayed")
        app.terminate()
    }

    /// The doorbell (only with `-hp-doorbell`: the web's demo has none): missed rings as a notice, the list of rings,
    /// then a ring with its window.
    @MainActor
    func testDoorbell() throws {
        Self.faceID(enrolled: true)
        defer { Self.faceID(enrolled: false) }
        let app = XCUIApplication()
        app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", "light", "-hp-doorbell", "on", "-hp-nvr", "busy"]
        app.launch()
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["hp.scene.shell"].waitForExistence(timeout: 20), "overview did not appear")
        let hint = app.buttons["hp.hint.doorbell-missed"].firstMatch
        XCTAssertTrue(hint.waitForExistence(timeout: 15), "no notice about the missed rings")
        XCTAssertTrue(hint.label.contains("2-mal geklingelt"), "wrong notice: \(hint.label)")
        scrollUp(to: hint, app)
        settle()
        try save(app, "doorbell-hint-de-light")
        hint.tap()
        XCTAssertTrue(any["hp.doorbell.history"].waitForExistence(timeout: 10), "the list of rings did not open")
        XCTAssertTrue(app.staticTexts["Klingel Haustür · verpasst"].firstMatch.waitForExistence(timeout: 5), "the rings are not marked missed")
        settle()
        try save(app, "doorbell-history-de-light")
        app.buttons["hp.doorbell.history.close"].firstMatch.tap()
        XCTAssertTrue(waitFor { !hint.exists }, "the notice stayed after the list was seen")
        app.terminate()

        app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", "light", "-hp-doorbell", "ring", "-hp-nvr", "busy"]
        app.launch()
        XCTAssertTrue(any["hp.doorbell.ring"].waitForExistence(timeout: 30), "the ring window did not open")
        XCTAssertTrue(app.staticTexts["Klingel Haustür"].firstMatch.exists, "the window does not name the doorbell")
        settle()
        try save(app, "doorbell-ring-de")
        // live in the place of the still, with the button for the sound
        let liveButton = any["hp.doorbell.live"].firstMatch
        XCTAssertTrue(liveButton.waitForExistence(timeout: 5), "no Live ansehen")
        XCTAssertFalse(any["hp.doorbell.sound"].firstMatch.exists, "a sound button without a video")
        liveButton.tap()
        XCTAssertTrue(any["hp.doorbell.sound"].firstMatch.waitForExistence(timeout: 15), "the picture does not run live")
        settle()
        try save(app, "doorbell-live-de")
        // a quick reply: the list, one tap plays it and says so
        let reply = app.buttons["hp.doorbell.reply"].firstMatch
        XCTAssertTrue(reply.exists, "no Antworten although the doorbell has quick replies")
        reply.tap()
        let option = app.buttons["Komme gleich"].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 5), "the quick replies did not open")
        settle()
        try save(app, "doorbell-replies-de")
        option.tap()
        XCTAssertTrue(any["hp.doorbell.sent"].waitForExistence(timeout: 5), "no note that the reply was played")
        // Öffnen asks first; only the answer opens
        let open = app.buttons["hp.doorbell.open"].firstMatch
        XCTAssertTrue(open.exists && open.isEnabled, "no usable Öffnen although the doorbell has a lock")
        open.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "Öffnen did not ask")
        XCTAssertTrue(alert.staticTexts.containing(NSPredicate(format: "label CONTAINS 'öffnen?'")).firstMatch.exists, "the wrong question")
        settle()
        try save(app, "doorbell-open-ask-de")
        // the video runs on behind the question, as at a real ring; the simulator's Face ID can refuse under that load
        XCTAssertTrue(askWithMatchingFace({
            guard !open.label.contains("Geöffnet") else { return } // a late answer opened it after all
            if !alert.exists { open.tap() }
            if alert.waitForExistence(timeout: 5) { alert.buttons["Öffnen"].tap() }
        }, { open.label.contains("Geöffnet") }), "the button did not say Geöffnet: \(open.label)")
        settle()
        try save(app, "doorbell-opened-de")
        app.buttons["hp.doorbell.close"].firstMatch.tap()
        XCTAssertTrue(waitFor { !any["hp.doorbell.ring"].exists }, "the ring window stayed")
        // closing saw the ring and everything before it
        XCTAssertFalse(app.buttons["hp.hint.doorbell-missed"].exists, "a notice although the ring was seen")
        app.terminate()

        // without a camera a bell stands in for the picture, and nothing leads to one
        app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", "light", "-hp-doorbell", "ring"]
        app.launch()
        XCTAssertTrue(any["hp.doorbell.ring"].waitForExistence(timeout: 30), "the ring window did not open without Sentinel")
        XCTAssertFalse(any["hp.doorbell.camera"].firstMatch.exists, "a way to a camera there is not")
        settle()
        try save(app, "doorbell-ring-no-camera-de")
        app.terminate()

        // "Zur Kamera" closes the window and opens the camera's page
        app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", "light", "-hp-doorbell", "ring", "-hp-nvr", "busy"]
        app.launch()
        let toCamera = any["hp.doorbell.camera"].firstMatch
        XCTAssertTrue(toCamera.waitForExistence(timeout: 30), "no Zur Kamera")
        settle() // the window still slides in: a tap at its first place misses the button
        toCamera.tap()
        // in this order: a tap that missed leaves the window open, a camera that does not come closes it
        XCTAssertTrue(waitFor { !any["hp.doorbell.ring"].exists }, "Zur Kamera did not close the ring window")
        XCTAssertTrue(any["hp.nvr.cam.status"].firstMatch.waitForExistence(timeout: 15), "the window closed, but the camera did not open")
        app.terminate()

        if UIDevice.current.userInterfaceIdiom == .pad {
            // a Wand-Display shows it live without a tap
            app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", "light", "-hp-doorbell", "ring", "-hp-nvr", "busy", "-hp-wall", "on"]
            app.launch()
            XCTAssertTrue(any["hp.doorbell.sound"].firstMatch.waitForExistence(timeout: 40), "a Wand-Display does not start live")
            settle()
            try save(app, "doorbell-ring-wall-de")
            app.terminate()
        }

        // a ring while a device's detail is open comes on top of it
        app.launchArguments = ["-hp-scene", "sheet", "-hp-locale", "de", "-hp-scheme", "light", "-hp-doorbell", "ring"]
        app.launch()
        XCTAssertTrue(any["hp.doorbell.ring"].waitForExistence(timeout: 30), "the ring window did not open over the detail")
        settle()
        try save(app, "doorbell-ring-over-detail-de")
        app.buttons["hp.doorbell.close"].firstMatch.tap()
        XCTAssertTrue(waitFor { !any["hp.doorbell.ring"].exists }, "the ring window stayed")
        app.terminate()
    }

    /// "Sprechen" at a camera with a speaker (the drawn Sentinel's doorbell; no microphone is opened and nothing is
    /// sent): in the ring window with one tap from the still to talking, when the speaker takes long or does not open,
    /// without the microphone's permission, on a Wand-Display and in the largest text; then on the camera's page and on
    /// the front door's.
    @MainActor
    func testTalk() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        let talk = app.buttons["hp.doorbell.talk"].firstMatch
        func ring(_ extra: [String] = []) {
            app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", "light", "-hp-doorbell", "ring", "-hp-nvr", "busy"] + extra
            app.launch()
            XCTAssertTrue(talk.waitForExistence(timeout: 40), "no Sprechen although the doorbell has a speaker")
            settle() // the window comes by itself 3 s after the start; a tap while it slides in is lost (28.12.2026)
        }
        func says(_ button: XCUIElement, _ value: String, _ timeout: TimeInterval = 25) -> Bool {
            waitFor(timeout: timeout) { button.exists && button.value as? String ?? "" == value }
        }

        // slow: grey and "Verbindet" until the camera listens; four buttons beside each other
        ring(["-hp-talk", "slow"])
        let row = ["reply", "talk", "open", "close"].map { app.buttons["hp.doorbell.\($0)"].firstMatch }
        XCTAssertTrue(row.allSatisfy(\.exists), "not all four buttons")
        XCTAssertTrue(zip(row, row.dropFirst()).allSatisfy { $0.frame.maxX <= $1.frame.minX + 1 && abs($0.frame.minY - $1.frame.minY) < 1 },
                      "the buttons do not stand in one row: \(row.map(\.frame))")
        XCTAssertTrue(app.frame.contains(row[0].frame) && app.frame.contains(row[3].frame), "the row is wider than the screen")
        try save(app, "talk-ring-ready-de")
        talk.tap()
        XCTAssertTrue(says(talk, "Verbindet"), "no word while it connects: \(String(describing: talk.value))")
        XCTAssertTrue(any["hp.doorbell.sound"].firstMatch.waitForExistence(timeout: 20), "Sprechen does not start the live picture")
        XCTAssertEqual(talk.value as? String, "Verbindet", "it says to be on before the camera listens")
        try save(app, "talk-ring-connecting-de")
        XCTAssertTrue(says(talk, "Mikrofon an"), "the slow speaker never opened")
        try save(app, "talk-ring-on-de")
        // the second tap: off, the picture runs on
        talk.tap()
        XCTAssertTrue(says(talk, "", 5), "the microphone stays on")
        XCTAssertTrue(any["hp.doorbell.sound"].firstMatch.exists, "the picture stopped with the talk")
        // closing while talking
        talk.tap()
        XCTAssertTrue(says(talk, "Mikrofon an"), "no second talk")
        app.buttons["hp.doorbell.close"].firstMatch.tap()
        XCTAssertTrue(waitFor { !any["hp.doorbell.ring"].exists }, "the ring window stayed")
        app.terminate()

        // the camera's speaker does not open: said in the window, and the button is ready again
        ring(["-hp-talk", "fails"])
        talk.tap()
        XCTAssertTrue(any["hp.doorbell.talkFailed"].firstMatch.waitForExistence(timeout: 25), "nothing says that it failed")
        XCTAssertTrue(says(talk, "", 5), "it still says to connect")
        try save(app, "talk-ring-failed-de")
        app.terminate()

        // no permission for the microphone: why, and the way to the settings; the picture runs all the same
        ring(["-hp-talk", "denied"])
        talk.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 10), "nothing explains the missing microphone")
        XCTAssertTrue(alert.staticTexts["Mikrofon ist aus"].exists && alert.buttons["Einstellungen"].exists, "the wrong question")
        settle()
        try save(app, "talk-ring-denied-de")
        alert.buttons["Abbrechen"].firstMatch.tap()
        XCTAssertTrue(waitFor { !alert.exists }, "the question stayed")
        XCTAssertTrue(says(talk, "", 5), "it talks without a microphone")
        app.terminate()

        // the largest text: nothing cut off, and the picture still shows who rings
        ring(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        XCTAssertTrue(row.allSatisfy { $0.exists && app.frame.contains($0.frame) }, "a button is cut off: \(row.map(\.frame))")
        try save(app, "talk-ring-large-de")
        let picture = any["hp.doorbell.picture"].firstMatch.frame
        let watch = app.buttons["hp.doorbell.live"].firstMatch.frame, camera = app.buttons["hp.doorbell.camera"].firstMatch.frame
        XCTAssertGreaterThan(picture.height, 180, "the words push the picture away: \(picture)")
        XCTAssertTrue(picture.insetBy(dx: -1, dy: -1).contains(watch), "\"Live ansehen\" leaves the picture: \(watch) in \(picture)")
        XCTAssertFalse(watch.intersects(camera), "two buttons lie on each other: \(watch), \(camera)")
        app.terminate()

        if UIDevice.current.userInterfaceIdiom == .pad {
            ring(["-hp-wall", "on"])
            talk.tap()
            XCTAssertTrue(says(talk, "Mikrofon an", 40), "no talk from a Wand-Display")
            try save(app, "talk-ring-wall-de")
            XCUIDevice.shared.orientation = .landscapeLeft
            settle()
            XCTAssertEqual(talk.value as? String, "Mikrofon an", "turning ends the talk")
            try save(app, "talk-ring-wall-landscape-de")
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }

        // the camera's page: bottom left, opposite the sound; the status says it in words
        app.launchArguments = ["-hp-scene", "nvr", "-hp-locale", "de", "-hp-scheme", "light", "-hp-buttons", "stay", "-hp-doorbell", "on", "-hp-nvr", "busy"]
        app.launch()
        let tile = any["hp.nvr.camera.1"].firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 20), "no camera tile")
        for _ in 0..<4 where !tile.isHittable { app.swipeUp() }
        tile.tap()
        let status = any["hp.nvr.cam.status"].firstMatch, page = app.buttons["hp.nvr.cam.talk"].firstMatch
        XCTAssertTrue(waitFor(timeout: 25) { status.staticTexts["Live"].exists }, "no live picture")
        XCTAssertTrue(page.exists && page.isEnabled, "no button to talk on the camera's page")
        XCTAssertLessThan(page.frame.maxX, app.buttons["hp.nvr.cam.sound"].firstMatch.frame.minX, "the microphone is not left of the sound")
        page.tap()
        XCTAssertTrue(says(page, "Mikrofon an"), "no talk on the camera's page")
        XCTAssertTrue(waitFor { status.staticTexts["Live · Mikrofon an"].exists }, "the status does not say it")
        try save(app, "talk-camera-on-de")
        app.buttons["hp.nvr.cam.full"].tap()
        let exit = app.buttons["hp.nvr.cam.exit"]
        XCTAssertTrue(exit.waitForExistence(timeout: 5), "no full screen")
        XCTAssertTrue(says(page, "Mikrofon an", 5), "full screen ends the talk")
        settle() // the iPhone is still turning
        try save(app, "talk-camera-full-de")
        exit.tap()
        XCTAssertTrue(waitFor { !exit.exists }, "full screen does not end")
        // a recording: nobody to talk to
        let line = any["hp.nvr.timeline"].firstMatch
        XCTAssertTrue(line.waitForExistence(timeout: 10), "no timeline")
        line.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.8)).press(forDuration: 0.05, thenDragTo: line.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.3)))
        XCTAssertTrue(waitFor(timeout: 25) { status.staticTexts["Wiedergabe"].exists }, "scrolling back does not play the recording")
        XCTAssertTrue(says(page, "", 5), "the talk goes on in a recording")
        XCTAssertFalse(page.isEnabled, "a recording can be talked to")
        try save(app, "talk-camera-recording-de")
        app.buttons["hp.nvr.cam.golive"].tap()
        XCTAssertTrue(waitFor(timeout: 25) { status.staticTexts["Live"].exists }, "not live again")
        XCTAssertTrue(page.isEnabled && page.value as? String ?? "" == "", "the talk begins by itself")
        app.terminate()

        // the front door's page, once its picture is live
        let door = launchDoor()
        openDoorPage(door)
        let parts = door.descendants(matching: .any), button = door.buttons["hp.door.talk"].firstMatch
        XCTAssertFalse(button.exists, "a button to talk without a video")
        scrollUp(to: parts["hp.door.live"].firstMatch, door)
        parts["hp.door.live"].firstMatch.tap()
        XCTAssertTrue(button.waitForExistence(timeout: 15), "no button to talk on the front door's page")
        button.tap()
        XCTAssertTrue(says(button, "Mikrofon an"), "no talk on the front door's page")
        try save(door, "talk-door-de")
        door.terminate()
    }

    /// Settings → "Klingel" (admins): the doorbell with its lock, where it rings, the speakers with Home Assistant's
    /// answer, and trying it; on the iPad also "Dieses Gerät". Nothing plays: the gong is silent in a scene.
    @MainActor
    func testDoorbellSettings() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        app.launchArguments = ["-hp-scene", "settings", "-hp-locale", "de", "-hp-scheme", "light", "-hp-doorbell", "on", "-hp-nvr", "busy"]
        app.launch()
        /// only the track switches, not the words beside it
        func flip(_ id: String) {
            app.switches[id].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -42, dy: 0)).tap()
        }
        func isOn(_ id: String) -> Bool { app.switches[id].firstMatch.value as? String == "1" }

        let row = any["hp.settings.row.doorbell"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "no row Klingel for an admin")
        row.tap()
        let page = any["hp.settings.page.doorbell"].firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 10), "the page Klingel did not open")
        XCTAssertTrue(app.switches["hp.settings.doorbell.enabled"].firstMatch.waitForExistence(timeout: 10), "the doorbell is missing")
        XCTAssertTrue(isOn("hp.settings.doorbell.enabled"))
        settle()
        try save(app, "doorbell-settings-de-light")
        switchScheme(to: "dark")
        try save(app, "doorbell-settings-de-dark")
        switchScheme(to: "light")

        // the lock in a menu
        let lock = any["hp.settings.doorbell.lock"].firstMatch
        lock.tap()
        XCTAssertTrue(app.buttons["Keins"].firstMatch.waitForExistence(timeout: 5), "no choice without a lock")
        settle()
        try save(app, "doorbell-settings-lock-de")
        app.buttons["Keins"].firstMatch.tap()
        XCTAssertTrue(waitFor { lock.value as? String == "Keins" }, "the lock stayed: \(String(describing: lock.value))")

        // a wall display without a gong needs no volume
        reveal(app.switches["hp.settings.doorbell.walls"].firstMatch, app)
        XCTAssertTrue(any["hp.settings.doorbell.wallVolume"].firstMatch.exists, "no volume for wall displays")
        flip("hp.settings.doorbell.walls")
        XCTAssertTrue(waitFor { !isOn("hp.settings.doorbell.walls") && !any["hp.settings.doorbell.wallVolume"].firstMatch.exists }, "the volume stayed")
        flip("hp.settings.doorbell.walls")
        XCTAssertTrue(waitFor { any["hp.settings.doorbell.wallVolume"].firstMatch.exists }, "the volume did not come back")

        // a speaker: Home Assistant gets the automation and says so
        let speaker = app.switches.matching(NSPredicate(format: "identifier BEGINSWITH 'hp.settings.doorbell.speaker.'")).firstMatch
        reveal(speaker, app)
        let id = speaker.identifier
        flip(id)
        let status = any["hp.settings.doorbell.speakerStatus"].firstMatch
        XCTAssertTrue(waitFor(timeout: 20) { isOn(id) && status.exists && status.label.hasPrefix("In Home Assistant eingerichtet") },
                      "the speaker was not set up: \(status.exists ? status.label : "no status")")
        reveal(status, app)
        settle()
        try save(app, "doorbell-settings-speakers-de")

        // trying it: the ring window, only here
        let test = any["hp.settings.doorbell.test"].firstMatch
        reveal(test, app)
        settle()
        try save(app, "doorbell-settings-end-de")
        test.tap()
        XCTAssertTrue(any["hp.doorbell.ring"].waitForExistence(timeout: 10), "Probeklingeln opens nothing")
        settle()
        try save(app, "doorbell-test-de")
        app.buttons["hp.doorbell.close"].firstMatch.tap()
        XCTAssertTrue(waitFor { !any["hp.doorbell.ring"].exists }, "the ring window stayed")
        app.terminate()

        let wall = any["hp.settings.row.device"].firstMatch
        app.launch()
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            XCTAssertFalse(wall.exists, "an iPhone offers to be a Wand-Display")
            return app.terminate()
        }
        wall.tap()
        XCTAssertTrue(any["hp.settings.page.device"].firstMatch.waitForExistence(timeout: 10), "the page Dieses Gerät did not open")
        settle()
        try save(app, "device-settings-off-de")
        flip("hp.settings.device.wall")
        XCTAssertTrue(waitFor { isOn("hp.settings.device.wall") && wall.label.contains("Wand-Display") }, "the row in the list does not say Wand-Display")
        settle()
        try save(app, "device-settings-on-de")
        switchScheme(to: "dark")
        try save(app, "device-settings-on-de-dark")
        app.terminate()
    }

    /// Starts on the security page of the demo home with its front-door controller (`DemoDoor`), a doorbell and a drawn
    /// Sentinel, and opens the door's page.
    @MainActor
    private func launchDoor(_ scene: String = "on", scheme: String = "light", extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-hp-scene", "security", "-hp-locale", "de", "-hp-scheme", scheme, "-hp-door", scene, "-hp-doorbell", "on", "-hp-nvr", "busy"] + extra
        app.launch()
        return app
    }

    @MainActor
    private func openDoorPage(_ app: XCUIApplication) {
        let row = app.buttons["hp.securityPage.door.page"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "no front door on the security page")
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["hp.door.hero"].firstMatch.waitForExistence(timeout: 10), "the door's page did not open")
    }

    /// A row whose words are read as one ("Bob, Finger · …").
    @MainActor
    private func doorText(_ app: XCUIApplication, _ start: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", start)).firstMatch
    }

    /// The front door: its row on "Sicherheit", the page with picture and activity, "Öffnen" with its question and
    /// Face ID, the buzzer until the contact opens; light and dark, then the largest text.
    @MainActor
    func testDoorPage() throws {
        Self.faceID(enrolled: true)
        defer { Self.faceID(enrolled: false) }
        var app = launchDoor()
        var any = app.descendants(matching: .any)
        let row = any["hp.securityPage.door"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "no front door on the security page")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Entriegeln, Gartentor")).firstMatch.exists,
                       "the controller's lock stands among the locks too")
        settle()
        try save(app, "door-row-de-light")
        openDoorPage(app)
        XCTAssertTrue(any["hp.door.state"].firstMatch.label.contains("Verriegelt"), "wrong state: \(any["hp.door.state"].firstMatch.label)")
        XCTAssertTrue(any["hp.door.activity"].firstMatch.waitForExistence(timeout: 10), "no activity")
        XCTAssertTrue(doorText(app, "Bob").waitForExistence(timeout: 10), "nobody in the activity")
        settle()
        try save(app, "door-de-light")
        // Öffnen asks, "Abbrechen" opens nothing
        let open = any["hp.door.open"].firstMatch
        open.tap()
        XCTAssertTrue(any["hp.question"].firstMatch.waitForExistence(timeout: 5), "Öffnen does not ask")
        settle()
        try save(app, "door-open-ask-de-light")
        any["hp.question.cancel"].firstMatch.tap()
        XCTAssertTrue(waitFor { !any["hp.question"].firstMatch.exists }, "the question stayed")
        XCTAssertTrue(any["hp.door.state"].firstMatch.label.contains("Verriegelt"), "cancelled, still opened")
        open.tap()
        XCTAssertTrue(any["hp.question.confirm"].firstMatch.waitForExistence(timeout: 5), "Öffnen does not ask again")
        any["hp.question.confirm"].firstMatch.tap()
        XCTAssertTrue(withMatchingFace { any["hp.door.state"].firstMatch.label.contains("Summer läuft") || any["hp.door.state"].firstMatch.label.contains("Tür offen") },
                      "the door did not open")
        // Face ID's own picture fades first
        sleep(1)
        try save(app, "door-buzzing-de-light")
        XCTAssertTrue(waitFor(timeout: 15) { any["hp.door.state"].firstMatch.label.contains("Tür offen") }, "the contact does not say open")
        settle()
        try save(app, "door-just-open-de-light")
        // live in the same place, and back
        scrollUp(to: any["hp.door.live"].firstMatch, app)
        any["hp.door.live"].firstMatch.tap()
        XCTAssertTrue(any["hp.door.sound"].firstMatch.waitForExistence(timeout: 10), "no live picture")
        settle()
        try save(app, "door-live-de-light")
        // the parts below, and all of the activity
        reveal(any["hp.door.guests"].firstMatch.buttons.firstMatch, app)
        settle()
        try save(app, "door-people-de-light")
        reveal(any["hp.door.tech"].firstMatch, app)
        settle()
        try save(app, "door-end-de-light")
        // the bell's sound has its place in the settings; back leads here again
        let sound = any["hp.door.bellSound"].firstMatch
        XCTAssertTrue(sound.exists, "no Klingelton although the door has a doorbell")
        sound.tap()
        XCTAssertTrue(any["hp.settings.page.doorbell"].firstMatch.waitForExistence(timeout: 10), "Klingelton does not lead to the settings")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(waitFor { any["hp.door.tech"].firstMatch.exists && !any["hp.settings.page.doorbell"].firstMatch.exists }, "back does not lead to the door")
        app.terminate()

        app = launchDoor(scheme: "dark")
        any = app.descendants(matching: .any)
        openDoorPage(app)
        settle()
        try save(app, "door-de-dark")
        let all = any["hp.door.activity"].firstMatch.buttons.matching(NSPredicate(format: "label CONTAINS 'Alle'")).firstMatch
        reveal(all, app)
        all.tap()
        XCTAssertTrue(any["hp.door.activityWindow"].firstMatch.waitForExistence(timeout: 10), "all of the activity did not open")
        settle()
        try save(app, "door-activity-de-dark")
        XCTAssertTrue(doorText(app, "Falscher Finger").exists, "no wrong finger among all of it")
        // in the window alone: the page under it shows the newest lines too
        let wrong = any["hp.door.activityWindow"].firstMatch.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH 'Falscher Finger'")).firstMatch
        XCTAssertTrue(wrong.exists, "no wrong finger in the window")
        app.buttons["Geklingelt"].firstMatch.tap()
        XCTAssertTrue(waitFor { !wrong.exists }, "the filter shows more than rings")
        settle()
        try save(app, "door-activity-rings-de-dark")
        app.terminate()

        app = launchDoor(extra: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"])
        any = app.descendants(matching: .any)
        let large = app.buttons["hp.securityPage.door.page"].firstMatch
        XCTAssertTrue(large.waitForExistence(timeout: 20), "no front door with large text")
        reveal(large, app)
        settle()
        try save(app, "door-row-de-xl")
        large.tap()
        XCTAssertTrue(any["hp.door.hero"].firstMatch.waitForExistence(timeout: 10), "the door's page did not open with large text")
        settle()
        try save(app, "door-de-xl")
        app.swipeUp()
        settle()
        try save(app, "door-below-de-xl")
        app.terminate()

        // the iPad across: three columns beside the sidebar, the windows in the middle
        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        app = launchDoor()
        any = app.descendants(matching: .any)
        openDoorPage(app)
        settle()
        try save(app, "door-landscape-de-light")
        any["hp.door.open"].firstMatch.tap()
        XCTAssertTrue(any["hp.question.confirm"].firstMatch.waitForExistence(timeout: 5), "Öffnen does not ask")
        settle()
        try save(app, "door-open-ask-landscape-de-light")
        app.terminate()
    }

    /// The door as it is not every day: open, locked out, not reachable, without contact and activity.
    @MainActor
    func testDoorStates() throws {
        for (scene, state) in [("open", "Tür offen"), ("locked", "Verriegelt"), ("offline", "Nicht erreichbar"), ("bare", "Verriegelt")] {
            let app = launchDoor(scene)
            let any = app.descendants(matching: .any)
            openDoorPage(app)
            XCTAssertTrue(waitFor { any["hp.door.state"].firstMatch.label.contains(state) }, "\(scene): \(any["hp.door.state"].firstMatch.label)")
            let open = any["hp.door.open"].firstMatch
            XCTAssertEqual(open.isEnabled, scene != "offline", "\(scene): Öffnen")
            settle()
            try save(app, "door-\(scene)-de-light")
            if scene == "locked" {
                let release = any["hp.door.release"].firstMatch
                XCTAssertTrue(release.waitForExistence(timeout: 5), "no Sperre aufheben")
                release.tap()
                XCTAssertTrue(waitFor { !release.exists }, "the lockout stayed")
            }
            if scene == "bare" {
                // the contact is chosen in "Technik", then the page shows the door
                reveal(any["hp.door.tech"].firstMatch, app)
                any["hp.door.tech"].firstMatch.tap()
                let contact = any["hp.door.tech.contact"].firstMatch
                XCTAssertTrue(contact.waitForExistence(timeout: 10), "no door contact to choose")
                settle()
                try save(app, "door-tech-bare-de-light")
                contact.tap()
                let choice = app.buttons["Gartentor Kontakt"].firstMatch
                XCTAssertTrue(choice.waitForExistence(timeout: 5), "the contact is not offered")
                choice.tap()
                XCTAssertTrue(waitFor { contact.label.contains("82") }, "the contact was not kept: \(contact.label)")
            }
            app.terminate()
        }
    }

    /// Fingers: a person's window, a finger's name, enrolling with the circle, deleting; enrolling that fails and is
    /// tried again.
    @MainActor
    func testDoorFingers() throws {
        var app = launchDoor()
        var any = app.descendants(matching: .any)
        openDoorPage(app)
        let alice = any["hp.door.person.person.alice"].firstMatch
        XCTAssertTrue(alice.waitForExistence(timeout: 10), "no people")
        reveal(alice, app)
        alice.tap()
        XCTAssertTrue(any["hp.door.personWindow"].firstMatch.waitForExistence(timeout: 10), "the person's window did not open")
        settle()
        try save(app, "door-person-de-light")
        any["hp.door.finger.0"].firstMatch.tap()
        let name = app.textFields["hp.door.finger.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5), "the finger did not open")
        XCTAssertTrue(any["hp.door.finger.used"].firstMatch.waitForExistence(timeout: 5), "no Zuletzt benutzt")
        settle()
        try save(app, "door-finger-de-light")
        name.tap()
        name.typeText(" neu")
        let save = app.buttons["hp.door.save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 5), "nothing to keep the new name with")
        save.tap()
        XCTAssertTrue(doorText(app, "Daumen rechts neu").waitForExistence(timeout: 10), "the finger kept its old name")
        settle() // the window comes back from the finger's page; a tap on its way is lost (iPad)
        any["hp.door.addFinger"].firstMatch.tap()
        XCTAssertTrue(any["hp.door.choose.middle"].firstMatch.waitForExistence(timeout: 5), "no choice of fingers")
        XCTAssertFalse(any["hp.door.choose.index"].firstMatch.isEnabled, "an enrolled finger can be chosen again")
        any["hp.door.choose.middle"].firstMatch.tap()
        settle()
        try self.save(app, "door-choose-finger-de-light")
        any["hp.door.enroll"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Finger auflegen"].firstMatch.waitForExistence(timeout: 10), "enrolling did not start")
        try self.save(app, "door-enroll-touch-de-light")
        XCTAssertTrue(app.staticTexts["Anheben und wieder auflegen"].firstMatch.waitForExistence(timeout: 10), "no second step")
        try self.save(app, "door-enroll-again-de-light")
        let done = any["hp.door.enroll.done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 20), "the finger was not stored")
        settle()
        try self.save(app, "door-enroll-done-de-light")
        done.tap()
        XCTAssertTrue(waitFor { alice.label.contains("3 Finger") }, "the new finger is not counted: \(alice.label)")
        // delete one again
        alice.tap()
        let last = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Mittelfinger rechts'")).firstMatch
        XCTAssertTrue(last.waitForExistence(timeout: 10), "the new finger is not in the list")
        last.tap()
        XCTAssertTrue(any["hp.door.finger.delete"].firstMatch.waitForExistence(timeout: 5), "no Finger löschen")
        any["hp.door.finger.delete"].firstMatch.tap()
        XCTAssertTrue(any["hp.question.confirm"].firstMatch.waitForExistence(timeout: 5), "deleting does not ask")
        settle()
        try self.save(app, "door-finger-delete-de-light")
        any["hp.question.confirm"].firstMatch.tap()
        XCTAssertTrue(waitFor { any["hp.door.personWindow"].firstMatch.exists && !last.exists }, "the finger stayed")
        app.terminate()

        app = launchDoor("mismatch")
        any = app.descendants(matching: .any)
        openDoorPage(app)
        let bob = any["hp.door.person.person.bob"].firstMatch
        XCTAssertTrue(bob.waitForExistence(timeout: 10), "no people")
        reveal(bob, app)
        bob.tap()
        XCTAssertTrue(any["hp.door.addFinger"].firstMatch.waitForExistence(timeout: 10), "the person's window did not open")
        any["hp.door.addFinger"].firstMatch.tap()
        XCTAssertTrue(any["hp.door.enroll"].firstMatch.waitForExistence(timeout: 5), "no choice of fingers")
        any["hp.door.enroll"].firstMatch.tap()
        XCTAssertTrue(any["hp.door.enroll.retry"].firstMatch.waitForExistence(timeout: 20), "a failed enrolment offers no second try")
        settle()
        try self.save(app, "door-enroll-failed-de-light")
        any["hp.door.enroll.retry"].firstMatch.tap()
        // the second try works in the demo (its first step stands for a second only, too short to wait for)
        XCTAssertTrue(any["hp.door.enroll.done"].firstMatch.waitForExistence(timeout: 20), "it did not start again")
        app.terminate()
    }

    /// Guests: an expired one gets more time, a new one is added with a finger, one is deleted.
    @MainActor
    func testDoorGuests() throws {
        let app = launchDoor()
        let any = app.descendants(matching: .any)
        openDoorPage(app)
        let painter = any["hp.door.guest.Maler Weber"].firstMatch
        XCTAssertTrue(painter.waitForExistence(timeout: 10), "no guests")
        XCTAssertTrue(painter.label.contains("Abgelaufen"), "the painter's time is over: \(painter.label)")
        reveal(painter, app)
        painter.tap()
        XCTAssertTrue(any["hp.door.guestWindow"].firstMatch.waitForExistence(timeout: 10), "the guest's window did not open")
        settle()
        try save(app, "door-guest-expired-de-light")
        any["hp.door.guest.extend"].firstMatch.tap()
        let keep = app.buttons["hp.door.save"].firstMatch
        XCTAssertTrue(keep.waitForExistence(timeout: 5), "nothing to keep the longer visit with")
        settle()
        try save(app, "door-guest-extend-de-light")
        keep.tap()
        XCTAssertTrue(waitFor { !any["hp.door.guestWindow"].firstMatch.exists && painter.label.contains("Darf öffnen bis") }, "the visit was not extended: \(painter.label)")
        let add = any["hp.door.addGuest"].firstMatch
        reveal(add, app)
        add.tap()
        let name = app.textFields["hp.door.guest.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10), "the new guest's window did not open")
        XCTAssertFalse(any["hp.door.guest.next"].firstMatch.isEnabled, "a guest without a name")
        name.tap()
        name.typeText("Tante Erna\n")
        settle()
        try save(app, "door-guest-new-de-light")
        any["hp.door.term.week"].firstMatch.tap()
        any["hp.door.guest.next"].firstMatch.tap()
        XCTAssertTrue(any["hp.door.enroll"].firstMatch.waitForExistence(timeout: 5), "no choice of fingers")
        any["hp.door.enroll"].firstMatch.tap()
        XCTAssertTrue(any["hp.door.enroll.more"].firstMatch.waitForExistence(timeout: 25), "the guest's finger was not stored")
        // another one: the choice again, for the guest who is stored now
        any["hp.door.enroll.more"].firstMatch.tap()
        XCTAssertTrue(any["hp.door.choose.index"].firstMatch.waitForExistence(timeout: 10), "no choice for a second finger")
        XCTAssertTrue(waitFor { !any["hp.door.choose.index"].firstMatch.isEnabled }, "the first finger is offered again")
        app.navigationBars["Finger hinzufügen"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(any["hp.door.guest.delete"].firstMatch.waitForExistence(timeout: 10), "back does not lead to the guest")
        settle()
        try save(app, "door-guest-stored-de-light")
        // the window is as high as what it shows: nothing to scroll
        XCTAssertTrue(any["hp.door.guest.delete"].firstMatch.isHittable, "Gast löschen is cut off")
        any["hp.door.guest.delete"].firstMatch.tap()
        XCTAssertTrue(any["hp.question.confirm"].firstMatch.waitForExistence(timeout: 5), "deleting does not ask")
        settle()
        try save(app, "door-guest-delete-de-light")
        any["hp.question.confirm"].firstMatch.tap()
        XCTAssertTrue(waitFor { !any["hp.door.guestWindow"].firstMatch.exists && !any["hp.door.guest.Tante Erna"].firstMatch.exists }, "the guest stayed")
        // the technical side, and its restart asks
        reveal(any["hp.door.tech"].firstMatch, app)
        any["hp.door.tech"].firstMatch.tap()
        XCTAssertTrue(any["hp.door.techWindow"].firstMatch.waitForExistence(timeout: 10), "Technik did not open")
        settle()
        try save(app, "door-tech-de-light")
        any["hp.door.tech.restart"].firstMatch.tap()
        XCTAssertTrue(any["hp.question.confirm"].firstMatch.waitForExistence(timeout: 5), "the restart does not ask")
        app.terminate()
    }

    /// What stands on a page while its data are on their way is as large as what comes: nothing moves when it is there.
    @MainActor
    func testPlacesWhileLoading() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        struct Case {
            let name: String, scene: [String]
            /// there from the first moment, and still there and in the same place at the end
            let places: [String]
            let waits: () -> Bool
        }
        let cases = [
            Case(name: "energy-page", scene: ["-hp-scene", "energy"],
                 places: ["hp.energyPage.hero", "hp.energyPage.battery", "hp.energyPage.usage", "hp.energyPage.solar", "hp.energyPage.devices"],
                 waits: { any["hp.energyPage.chart"].firstMatch.label.contains("werden geladen") }),
            Case(name: "nvr", scene: ["-hp-scene", "nvr", "-hp-nvr", "calm"], places: ["hp.nvr.tafel", "hp.nvr.cameras"],
                 waits: { !any["hp.nvr.camera.1"].firstMatch.exists }),
            Case(name: "history", scene: ["-hp-scene", "sheet", "-hp-detail", "sensor.living_room_temperature"], places: ["hp.detail.range", "hp.detail.attributes"],
                 waits: { any["hp.detail.history.waits"].firstMatch.exists }),
            Case(name: "pool", scene: ["-hp-scene", "pool"], places: ["hp.pool.chart", "hp.pool.admin.pump"],
                 waits: { (any["hp.pool.chart"].firstMatch.value as? String ?? "").contains("geladen") }),
            Case(name: "music", scene: ["-hp-scene", "music"], places: ["hp.musicPage.head", "hp.musicPage.queue", "hp.musicPage.zones", "hp.musicPage.players"],
                 waits: { any["hp.musicPage.waits"].firstMatch.exists || any["hp.musicPage.queue.waits"].firstMatch.exists }),
        ]
        for c in cases {
            app.launchArguments = c.scene + ["-hp-locale", "de", "-hp-scheme", "light", "-hp-energy-wait", "12"]
            app.launch()
            XCTAssertTrue(waitFor(timeout: 20) { c.waits() }, "\(c.name): nothing waits")
            settle()
            let before = c.places.map { ($0, any[$0].firstMatch.exists ? any[$0].firstMatch.frame : nil) }
            try save(app, "\(c.name)-wait-de-light")
            XCTAssertTrue(c.waits(), "\(c.name): the data came before the measurement")
            XCTAssertTrue(waitFor(timeout: 40) { !c.waits() }, "\(c.name): no data")
            settle()
            for (id, was) in before {
                // further down than the page has built: nothing to compare
                guard let was, any[id].firstMatch.exists else { continue }
                let now = any[id].firstMatch.frame
                XCTAssertLessThan(max(abs(now.minX - was.minX), abs(now.minY - was.minY)), 1.5, "\(c.name): \(id) moved from \(was) to \(now)")
            }
            app.terminate()
        }
    }

    /// Every page right after the start, before the home has answered: grey shapes, no spinner and no "not set up"; then
    /// the page itself, its head where the grey one stood and its sections as wide, so in as many columns.
    @MainActor
    func testPagesBeforeTheHome() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        let waits = any["hp.page.waits"].firstMatch
        struct Page {
            let name: String
            /// the finished page's head, and its sections as a pattern
            let head: String?, sections: String?
            var extra: [String] = []
        }
        let pages = [
            Page(name: "rooms", head: nil, sections: nil),
            Page(name: "room", head: "hp.room.glance", sections: nil, extra: ["-hp-room", "living_room"]),
            Page(name: "security", head: "hp.securityPage.security_hero", sections: nil),
            Page(name: "energy", head: "hp.energyPage.hero", sections: nil),
            Page(name: "devices", head: "hp.devices.tafel", sections: #"hp\.devices\.section\.[^.]+"#),
            Page(name: "scenes", head: "hp.scenesPage.hero", sections: #"hp\.scenesPage\.section\.[^.]+"#),
            Page(name: "automations", head: "hp.automations.tafel", sections: #"hp\.automations\.(activity|section\.[^.]+)"#),
            Page(name: "system", head: "hp.system.tafel", sections: #"hp\.system\.monitor"#),
            Page(name: "pool", head: "hp.pool.tafel", sections: nil),
            Page(name: "music", head: "hp.page.head", sections: #"hp\.musicPage\.zones"#),
            Page(name: "nvr", head: "hp.nvr.tafel", sections: nil, extra: ["-hp-nvr", "calm"]),
            Page(name: "door", head: "hp.page.head", sections: nil, extra: ["-hp-door", "on", "-hp-doorbell", "on", "-hp-nvr", "busy"]),
        ]
        // only what is on the screen: further down the iPhone reports a section without its rows
        func widths(_ pattern: String) -> [CGFloat] {
            let end = app.frame.maxY - 60
            return any.matching(NSPredicate(format: "identifier MATCHES %@", pattern)).allElementsBoundByIndex.map(\.frame).filter { $0.minY < end }.map(\.width)
        }
        for page in pages {
            app.launchArguments = ["-hp-scene", page.name, "-hp-locale", "de", "-hp-scheme", page.name == "energy" ? "dark" : "light"] + page.extra
            if page.name == "door" {
                // whether there is a picture of the door is known from the last time
                app.launch()
                XCTAssertTrue(any["hp.door.live"].firstMatch.waitForExistence(timeout: 30), "door: no picture")
                app.terminate()
            }
            app.launchArguments += ["-hp-start-wait", "12"]
            app.launch()
            XCTAssertTrue(waits.waitForExistence(timeout: 7), "\(page.name): no grey shapes")
            XCTAssertEqual(app.activityIndicators.count, 0, "\(page.name): a spinner")
            try save(app, "start-\(page.name)-de")
            let phone = app.frame.width < 600
            // NVR keeps its own head; the phone's rooms are a list of iOS
            let rows = page.name == "rooms" && phone
            let grey = rows ? app.cells.firstMatch : any[page.name == "nvr" ? "hp.nvr.tafel" : "hp.page.waits.head"].firstMatch
            XCTAssertTrue(grey.exists, "\(page.name): no grey head")
            let was = grey.frame, wide = page.sections == nil ? [] : widths(#"hp\.page\.waits\.section"#)
            XCTAssertTrue(waits.exists, "\(page.name): the home was there before the measurement")
            XCTAssertTrue(waits.waitForNonExistence(timeout: 30), "\(page.name): still grey")
            let head = rows ? app.cells.firstMatch : any[page.head ?? "hp.scene.rooms"].firstMatch
            XCTAssertTrue(head.waitForExistence(timeout: 20), "\(page.name): no page")
            settle()
            try save(app, "start-\(page.name)-ready-de")
            let now = head.frame
            XCTAssertLessThan(max(abs(now.minX - was.minX), abs(now.minY - was.minY)), 2, "\(page.name): the head moved from \(was) to \(now)")
            if page.name != "room" { // its measures are as wide as their text
                XCTAssertLessThan(abs(now.width - was.width), 2, "\(page.name): the head was \(was.width) wide, is \(now.width)")
            }
            // on the iPad the columns end on one line, which makes a head higher; a name may take a second line
            if phone { XCTAssertLessThan(abs(now.height - was.height), 24, "\(page.name): the head was \(was.height) high, is \(now.height)") }
            if let sections = page.sections {
                let before = try XCTUnwrap(wide.min(), "\(page.name): no grey sections")
                let after = try XCTUnwrap(widths(sections).min(), "\(page.name): no sections")
                XCTAssertLessThan(abs(after - before), 2, "\(page.name): sections were \(before) wide, are \(after)")
            }
            app.terminate()
        }
    }

    /// A page that was open before waits in its own shape (`PageMemory`): the cards stand in grey where they stood the last
    /// time, a room and the front door have their name at once. After the sign-out nothing of it is left.
    @MainActor
    func testPagesAsTheyLookedLast() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        let phone = UIDevice.current.userInterfaceIdiom == .phone
        struct Page {
            let name: String
            let ready: String
            var title: String?
            var extra: [String] = []
        }
        var pages = [
            Page(name: "shell", ready: "hp.chip.lights"),
            Page(name: "room", ready: "hp.room.glance", title: "Wohnzimmer", extra: ["-hp-room", "living_room"]),
            Page(name: "security", ready: "hp.securityPage.security_hero"),
            Page(name: "energy", ready: "hp.energyPage.hero"),
            Page(name: "devices", ready: "hp.devices.tafel"),
            Page(name: "scenes", ready: "hp.scenesPage.hero"),
            Page(name: "automations", ready: "hp.automations.tafel"),
            Page(name: "system", ready: "hp.system.tafel"),
            Page(name: "pool", ready: "hp.pool.tafel"),
            Page(name: "music", ready: "hp.page.head"),
            Page(name: "door", ready: "hp.door.live", title: "Gartentor", extra: ["-hp-door", "on", "-hp-doorbell", "on", "-hp-nvr", "busy"]),
        ]
        // the phone's rooms are a list of iOS, which only remembers how many there were
        if !phone { pages.append(Page(name: "rooms", ready: "hp.scene.rooms")) }
        let wait = ["-hp-start-wait", "12"]
        func start(_ page: Page, _ more: [String] = []) {
            app.launchArguments = ["-hp-scene", page.name, "-hp-locale", "de", "-hp-scheme", "light", "-hp-keep"] + page.extra + more
            app.launch()
        }
        for page in pages {
            // the head's own frame is there only in this test (`measuredHead`)
            start(page, ["-hp-start-wait", "1"])
            XCTAssertTrue(any[page.ready].firstMatch.waitForExistence(timeout: 30), "\(page.name): no page")
            XCTAssertTrue(any["hp.page.kept"].firstMatch.waitForExistence(timeout: 60), "\(page.name): not kept")
            app.terminate()

            start(page, wait)
            let grey = any[page.name == "shell" ? "hp.home.start" : "hp.page.waits.kept"].firstMatch
            XCTAssertTrue(grey.waitForExistence(timeout: 7), "\(page.name): does not wait as it looked the last time")
            if let title = page.title {
                XCTAssertTrue(app.navigationBars.staticTexts[title].firstMatch.exists || app.staticTexts[title].firstMatch.exists, "\(page.name): no name")
            }
            let before = XCUIScreen.main.screenshot()
            XCTAssertTrue(grey.exists, "\(page.name): the home was there before the picture")
            try keep(before, "kept-\(page.name)-de")
            XCTAssertTrue(grey.waitForNonExistence(timeout: 30), "\(page.name): still grey")
            XCTAssertTrue(any[page.ready].firstMatch.waitForExistence(timeout: 20), "\(page.name): no page")
            settle()
            let after = XCUIScreen.main.screenshot()
            try keep(after, "kept-\(page.name)-ready-de")
            let other = try XCTUnwrap(Self.groundMoved(before, after), "\(page.name): no pictures to compare")
            print("KEPT \(page.name): \(other)")
            // what remains: a headline's letters against its bar
            XCTAssertLessThan(other, 0.06, "\(page.name): the cards stand elsewhere than before")
            app.terminate()
        }

        // signed out: the next one on this device starts with the general shapes
        app.launchArguments = ["-hp-scene", "settings", "-hp-locale", "de", "-hp-scheme", "light", "-hp-keep"]
        app.launch()
        let signOut = any["hp.session.signout"]
        if !signOut.waitForExistence(timeout: 5) { any["hp.settings.account"].firstMatch.tap() }
        XCTAssertTrue(signOut.waitForExistence(timeout: 10), "sign-out button missing")
        for _ in 0..<8 where !signOut.isHittable { app.swipeUp() }
        signOut.tap()
        XCTAssertTrue(any["hp.scene.signin"].waitForExistence(timeout: 20), "no sign-in page after signing out")
        app.terminate()
        start(pages[1], wait)
        XCTAssertTrue(any["hp.page.waits"].firstMatch.waitForExistence(timeout: 7), "no grey shapes")
        XCTAssertFalse(any["hp.page.waits.kept"].firstMatch.exists, "the page was still known after signing out")
        XCTAssertFalse(app.staticTexts["Wohnzimmer"].firstMatch.exists, "the room's name was still known after signing out")
        app.terminate()
    }

    /// How much of the screen between the bars is the page's ground in one picture and something else in the other.
    @MainActor
    private static func groundMoved(_ a: XCUIScreenshot, _ b: XCUIScreenshot) -> Double? {
        func ground(_ shot: XCUIScreenshot) -> [Bool]? {
            guard let image = upright(shot.image).cgImage else { return nil }
            let (width, height) = (image.width, image.height)
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            var all: [Bool] = []
            for y in stride(from: height / 6, to: height * 7 / 8, by: 6) {
                for x in stride(from: 0, to: width, by: 6) {
                    let at = (y * width + x) * 4
                    // a card is white, the ground is not
                    all.append(abs(Int(bytes[at]) - 242) < 4 && abs(Int(bytes[at + 1]) - 242) < 4 && abs(Int(bytes[at + 2]) - 247) < 4)
                }
            }
            return all
        }
        guard let first = ground(a), let second = ground(b), first.count == second.count, !first.isEmpty else { return nil }
        return Double(zip(first, second).count { $0 != $1 }) / Double(first.count)
    }

    /// The energy card with the demo's statistics: the three periods, the value of a tapped bar, the battery line; then
    /// dark and with the largest text.
    @MainActor
    func testEnergyCard() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", "light"]
        let any = app.descendants(matching: .any)
        let card = any["hp.energy"].firstMatch

        // the statistics come later: the card stands in its place before, nothing moves when they are in (a tap would meet
        // another row)
        app.launchArguments += ["-hp-energy-wait", "15"]
        app.launch()
        XCTAssertTrue(card.waitForExistence(timeout: 20), "no place for the energy card")
        settle()
        let ids = ["hp.energy", "hp.energy.chart", "hp.energy.battery", "hp.security", "hp.activity", "hp.waste", "hp.scenes"]
        func places() -> [String: CGRect] {
            Dictionary(uniqueKeysWithValues: ids.compactMap { id in
                let e = any[id].firstMatch
                return e.exists ? (id, e.frame) : nil
            })
        }
        let before = places()
        try save(app, "energy-wait-de-light")
        // the chart always says what it shows; the average would be missing in the first hour of a day
        func loading() -> Bool { any["hp.energy.chart"].firstMatch.label.contains("werden geladen") }
        XCTAssertTrue(loading(), "the statistics came before the measurement")
        XCTAssertTrue(waitFor(timeout: 30) { !loading() }, "no statistics")
        settle()
        let after = places()
        XCTAssertGreaterThan(before.count, 4, "cards found: \(before.keys.sorted())")
        XCTAssertEqual(before.keys.sorted(), after.keys.sorted())
        for (id, was) in before {
            guard let now = after[id] else { continue }
            XCTAssertLessThan(max(abs(now.minX - was.minX), abs(now.minY - was.minY), abs(now.maxY - was.maxY)), 1, "\(id) moved from \(was) to \(now)")
        }
        app.terminate()

        app.launchArguments.removeLast(2)
        app.launch()
        XCTAssertTrue(card.waitForExistence(timeout: 20), "no energy card")
        let battery = any["hp.energy.battery"].firstMatch
        XCTAssertTrue(battery.waitForExistence(timeout: 10), "no battery line")
        XCTAssertTrue(battery.label.contains("71"), "battery line says \(battery.label)")
        let chart = any["hp.energy.chart"].firstMatch
        XCTAssertTrue(chart.label.contains("je Stunde heute"), "chart says \(chart.label)")
        settle()
        try save(app, "energy-day-de-light")
        for (title, words, name) in [("Woche", "letzte 7 Tage", "energy-week-de-light"), ("Monat", "letzte 30 Tage", "energy-month-de-light")] {
            app.buttons[title].firstMatch.tap()
            XCTAssertTrue(waitFor { chart.label.contains(words) }, "\(title): chart says \(chart.label)")
            settle()
            try save(app, name)
        }
        app.buttons["Woche"].firstMatch.tap()
        XCTAssertTrue(waitFor { chart.label.contains("letzte 7 Tage") })
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.6)).tap()
        let bubble = any["hp.energy.bubble"].firstMatch
        XCTAssertTrue(bubble.waitForExistence(timeout: 5), "a tapped bar shows no value")
        XCTAssertTrue(bubble.label.contains("kWh"), "bubble says \(bubble.label)")
        settle()
        try save(app, "energy-bubble-de-light")
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.6)).tap()
        XCTAssertTrue(waitFor { !bubble.exists }, "a second tap does not hide the value")
        app.terminate()

        app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", "dark"]
        app.launch()
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        settle(4)
        try save(app, "energy-day-de-dark")
        app.terminate()

        // the longest state beside the charge: one line, up to the card's edge (Jannick, 30.12.2026: it broke in two)
        let reserve = ["-hp-states", "sensor.demo_battery_soc=31,sensor.demo_battery_power=0,number.demo_battery_discharge_limit=30"]
        app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", "light"] + reserve
        app.launch()
        XCTAssertTrue(battery.waitForExistence(timeout: 20), "no battery line")
        XCTAssertTrue(waitFor { battery.label.contains("Reserve erreicht") }, "battery line says \(battery.label)")
        XCTAssertLessThan(battery.frame.height, 56, "the battery line breaks in two")
        reveal(battery, app)
        settle()
        try save(app, "energy-reserve-de-light")
        app.terminate()
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(battery.waitForExistence(timeout: 20), "no battery line")
        reveal(battery, app)
        settle()
        try save(app, "energy-reserve-de-xxxl")
        app.terminate()
        app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", "light",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(card.waitForExistence(timeout: 20))
        app.buttons["Woche"].firstMatch.tap()
        XCTAssertTrue(waitFor { chart.label.contains("letzte 7 Tage") })
        reveal(chart, app)
        settle()
        try save(app, "energy-week-de-xxxl")
        app.terminate()
    }

    /// The energy page (German): the tafel with the period, the battery, consumption by origin, solar by destination,
    /// devices and water; each period; the overview card's "Details" leads here. Light, dark and the largest text.
    @MainActor
    func testEnergyPage() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        let any = app.descendants(matching: .any)
        let details = any["hp.energy.details"].firstMatch
        XCTAssertTrue(details.waitForExistence(timeout: 20), "no Details on the energy card")
        details.buttons.firstMatch.tap()
        let home = any["hp.energyPage.home"].firstMatch
        XCTAssertTrue(home.waitForExistence(timeout: 20), "Details did not open the energy page")
        XCTAssertTrue(waitFor { home.label.contains("kWh") }, "the tafel says \(home.label)")
        for id in ["hp.energyPage.battery", "hp.energyPage.usage", "hp.energyPage.figure.cost"] {
            XCTAssertTrue(any[id].firstMatch.waitForExistence(timeout: 10), "no \(id)")
        }
        let chart = any["hp.energyPage.chart"].firstMatch
        XCTAssertTrue(chart.label.contains("Verbrauch nach Herkunft"), "chart says \(chart.label)")
        settle()
        try save(app, "energy-page-today-de-light")
        let usageCard = any["hp.energyPage.usage"].firstMatch
        for _ in 0..<6 where !usageCard.isHittable || usageCard.frame.maxY > app.frame.maxY - 120 { app.swipeUp() }
        settle()
        try save(app, "energy-page-usage-de-light")
        for _ in 0..<6 where !any["hp.energyPage.period"].firstMatch.isHittable { app.swipeDown() }
        for (title, scope, name) in [("Woche", "Diese Woche", "energy-page-week-de-light"), ("Monat", "Dieser Monat", "energy-page-month-de-light"),
                                     ("Jahr", "Dieses Jahr", "energy-page-year-de-light")] {
            app.buttons[title].firstMatch.tap()
            XCTAssertTrue(app.staticTexts[scope].firstMatch.waitForExistence(timeout: 20), "\(title): the cards did not follow")
            XCTAssertTrue(waitFor { !any["hp.energyPage.note"].firstMatch.exists })
            settle(4)
            try save(app, name)
        }
        for id in ["hp.energyPage.solar", "hp.energyPage.devices", "hp.energyPage.water"] {
            let card = any[id].firstMatch
            XCTAssertTrue(card.waitForExistence(timeout: 10), "no \(id)")
            for _ in 0..<8 where !card.isHittable { app.swipeUp() }
        }
        settle()
        try save(app, "energy-page-cards-de-light")
        app.terminate()

        app.launchArguments = ["-hp-scene", "energy", "-hp-locale", "de", "-hp-scheme", "dark"]
        app.launch()
        XCTAssertTrue(home.waitForExistence(timeout: 20), "the energy scene shows no page")
        settle(4)
        try save(app, "energy-page-today-de-dark")
        app.terminate()
        app.launchArguments = ["-hp-scene", "energy", "-hp-locale", "de", "-hp-scheme", "light",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(home.waitForExistence(timeout: 20))
        let usage = any["hp.energyPage.usage"].firstMatch
        XCTAssertTrue(usage.waitForExistence(timeout: 10))
        for _ in 0..<6 where !usage.isHittable { app.swipeUp() }
        settle()
        try save(app, "energy-page-usage-de-xxxl")
        app.terminate()
    }

    /// The battery's window from the energy page's battery card: the charge now, its history over 24 hours and 7 days
    /// with the phases, the mode and the range.
    @MainActor
    func testBatteryWindow() throws {
        let app = XCUIApplication()
        for scheme in ["light", "dark"] {
            app.launchArguments = ["-hp-scene", "energy", "-hp-locale", "de", "-hp-scheme", scheme]
            app.launch()
            let any = app.descendants(matching: .any)
            let head = any["hp.energyPage.battery.head"].firstMatch
            XCTAssertTrue(head.waitForExistence(timeout: 20), "no battery card")
            for _ in 0..<4 where !head.isHittable { app.swipeUp() }
            XCTAssertTrue(any["hp.energyPage.battery.now"].firstMatch.label.contains("71"), "the card says \(any["hp.energyPage.battery.now"].firstMatch.label)")
            if scheme == "light" {
                settle(4)
                try save(app, "energy-page-battery-de-light")
            }
            head.buttons.firstMatch.tap()
            let now = any["hp.battery.now"].firstMatch
            XCTAssertTrue(now.waitForExistence(timeout: 10), "the battery's window did not open")
            XCTAssertTrue(now.label.contains("71"), "the window says \(now.label)")
            XCTAssertTrue(now.label.contains("Lädt"), "the window says \(now.label)")
            let phase = any["hp.battery.phase"].firstMatch
            XCTAssertTrue(phase.waitForExistence(timeout: 10), "no phases in the history")
            settle()
            try save(app, "battery-window-de-\(scheme)")
            guard scheme == "light" else { break }
            app.buttons["7 Tage"].firstMatch.tap()
            XCTAssertTrue(waitFor { any.matching(identifier: "hp.battery.phase").count > 3 }, "the week shows no more phases")
            // yesterday's jump that the counters do not explain: a row of its own and one note under the list
            let fixes = any.matching(NSPredicate(format: "identifier == 'hp.battery.phase' AND label BEGINSWITH 'Korrigiert von'"))
            XCTAssertTrue(waitFor { fixes.count == 1 }, "\(fixes.count) corrected charges in the week")
            XCTAssertTrue(any["hp.battery.correctedNote"].firstMatch.exists, "no note for the corrected charge")
            settle()
            try save(app, "battery-week-de-light")
            let range = any["hp.battery.range"].firstMatch
            XCTAssertTrue(range.waitForExistence(timeout: 5), "no range")
            let note = any["hp.battery.rangeNote"].firstMatch
            for _ in 0..<6 where !note.isHittable { any["hp.battery.window"].firstMatch.swipeUp() }
            XCTAssertTrue(any["hp.battery.mode.auto"].firstMatch.isSelected, "the automatic mode is not the one chosen")
            settle()
            try save(app, "battery-range-de-light")
            app.terminate()
        }
    }

    /// Setting the battery (web `EnergyBatteryWindow`): Manual chosen, the reserve raised, ✓ asks first, "Ändern" saves
    /// and closes; opened again it shows what Home Assistant took over, with the steering of the manual mode. German, light.
    @MainActor
    func testBatterySettings() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-hp-scene", "energy", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        let any = app.descendants(matching: .any)
        let head = any["hp.energyPage.battery.head"].firstMatch
        XCTAssertTrue(head.waitForExistence(timeout: 20), "no battery card")
        for _ in 0..<4 where !head.isHittable { app.swipeUp() }
        head.buttons.firstMatch.tap()
        let window = any["hp.battery.window"].firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10), "the battery's window did not open")
        let manual = any["hp.battery.mode.manual"].firstMatch
        XCTAssertTrue(manual.waitForExistence(timeout: 5), "no manual mode")
        settle() // while the window still opens, asking for `isHittable` fails instead of answering no
        for _ in 0..<6 where !manual.isHittable { window.swipeUp() }
        // on the iPad the row can peek out at the window's lower edge: hittable for XCTest, but the tap does nothing
        for _ in 0..<3 {
            manual.tap()
            if waitFor(timeout: 3, { manual.isSelected }) { break }
            window.swipeUp()
        }
        XCTAssertTrue(waitFor { manual.isSelected }, "Manual is not chosen")
        // with Manual the steering shows (editable since part 2): permanent, resting, as the demo's setpoint is 0
        let control = any["hp.battery.how"].firstMatch
        XCTAssertTrue(control.waitForExistence(timeout: 5), "no steering with the manual mode")
        let rest = app.segmentedControls["hp.battery.command"].buttons["Ruhen"]
        XCTAssertTrue(rest.waitForExistence(timeout: 5) && rest.isSelected, "the steering does not rest")
        let reserve = app.sliders["hp.battery.reserve"].firstMatch
        for _ in 0..<6 where !reserve.isHittable { window.swipeUp() }
        // aim at 20 % (the demo starts at 10). With the Mac busy a drag lands a stop or two off and a correction can jump
        // over 20 for good (seen 24.12: 15, 25, 15 …), so: nudge while it moves, read it only once it is still, and take
        // what it settled on if that is not 20 (a changed reserve is what this test saves; the picture then shows it)
        let reading = { (reserve.value as? String).flatMap { Int($0.filter(\.isNumber)) } }
        func settled() -> Int? {
            var still: Int?
            for _ in 0..<10 {
                RunLoop.current.run(until: Date().addingTimeInterval(0.3))
                let now = reading()
                if now != nil, now == still { return now }
                still = now
            }
            return still
        }
        var position: CGFloat = 0.3
        reserve.adjust(toNormalizedSliderPosition: position)
        var chosen = settled()
        for _ in 0..<20 {
            guard let value = chosen, value != 20 else { break }
            position += value < 20 ? 0.01 : -0.01
            reserve.adjust(toNormalizedSliderPosition: position)
            chosen = settled()
        }
        let reserveSet = try XCTUnwrap(chosen, "the reserve says \(reserve.value ?? "-")")
        XCTAssertTrue(reserveSet != 10 && reserveSet % 5 == 0, "the reserve did not move: \(reserveSet) %")
        for _ in 0..<6 where !manual.isHittable { window.swipeDown() }
        settle()
        try save(app, "battery-edit-de-light")
        any["hp.battery.save"].firstMatch.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "a new mode does not ask")
        settle()
        try save(app, "battery-confirm-de-light")
        alert.buttons["Ändern"].tap()
        XCTAssertTrue(waitFor(timeout: 15) { !window.exists }, "the window did not close after saving")
        head.buttons.firstMatch.tap()
        XCTAssertTrue(window.waitForExistence(timeout: 10), "the battery's window did not open again")
        XCTAssertTrue(waitFor { manual.isSelected }, "Home Assistant did not take Manual over")
        XCTAssertTrue(waitFor { (app.sliders["hp.battery.reserve"].firstMatch.value as? String)?.contains("\(reserveSet)") == true }, "the reserve was not saved")
        for _ in 0..<6 where !control.isHittable { window.swipeUp() }
        settle()
        try save(app, "battery-saved-de-light")
        app.terminate()
    }

    /// Steering the battery (web `BatteryControlSection`, `EnergyBatteryTimesPage`): Manual, "Laden" with its power;
    /// then "Zeitplan", a first time on the times page (discharging in the evening), ✓ there and in the window, the
    /// question; opened again the window shows the plan Home Assistant runs. German, light.
    @MainActor
    func testBatterySteering() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-hp-scene", "energy", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        let any = app.descendants(matching: .any)
        let head = any["hp.energyPage.battery.head"].firstMatch
        XCTAssertTrue(head.waitForExistence(timeout: 20), "no battery card")
        for _ in 0..<4 where !head.isHittable { app.swipeUp() }
        head.buttons.firstMatch.tap()
        let window = any["hp.battery.window"].firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: 10), "the battery's window did not open")
        let manual = any["hp.battery.mode.manual"].firstMatch
        settle() // while the window still opens, asking for `isHittable` fails instead of answering no
        for _ in 0..<6 where !manual.isHittable { window.swipeUp() }
        manual.tap()
        let how = any["hp.battery.how"].firstMatch
        XCTAssertTrue(how.waitForExistence(timeout: 5), "no steering with the manual mode")
        for _ in 0..<4 where !how.isHittable { window.swipeUp() }
        app.segmentedControls["hp.battery.command"].buttons["Laden"].tap()
        let power = app.sliders["hp.battery.power"].firstMatch
        XCTAssertTrue(power.waitForExistence(timeout: 5), "no power for charging")
        XCTAssertTrue((power.value as? String)?.contains("200") == true, "a new command starts at \(power.value ?? "-")")
        for _ in 0..<4 where !power.isHittable { window.swipeUp() }
        sleep(1)
        try save(app, "battery-steer-command-de-light")
        how.buttons["Zeitplan"].tap()
        let times = any["hp.battery.times"].firstMatch
        XCTAssertTrue(times.waitForExistence(timeout: 5), "no times row")
        XCTAssertTrue(times.label.contains("Keine Zeiten"), "the times say \(times.label)")
        times.tap()
        let add = any["hp.battery.times.add"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 5), "the times page did not open")
        add.tap()
        XCTAssertTrue(any["hp.battery.times.power.0"].firstMatch.waitForExistence(timeout: 5), "no first time")
        sleep(1)
        try save(app, "battery-times-de-light")
        // a second time that charges, green on the ring, and gone again
        reveal(add, app)
        add.tap()
        let way = app.segmentedControls.matching(NSPredicate(format: "identifier BEGINSWITH 'hp.battery.times.way.'")).firstMatch
        XCTAssertTrue(way.waitForExistence(timeout: 5), "the second time has no way")
        reveal(way, app)
        way.buttons["Laden"].tap()
        for _ in 0..<4 where !any["hp.ring.to"].firstMatch.isHittable { any["hp.battery.timesPage"].firstMatch.swipeDown(velocity: .slow) }
        settle()
        try save(app, "battery-times-two-de-light")
        let remove = any["hp.battery.times.remove"].firstMatch
        reveal(remove, app)
        remove.tap()
        XCTAssertTrue(waitFor { !remove.exists }, "the second time stayed")
        any["hp.battery.times.done"].firstMatch.tap()
        XCTAssertTrue(waitFor { times.label.contains("1 Zeit") }, "the window took no time: \(times.label)")
        XCTAssertTrue(any["hp.battery.day"].firstMatch.exists, "no bar of the day")
        sleep(1)
        try save(app, "battery-steer-plan-de-light")
        for _ in 0..<8 where !any["hp.battery.save"].firstMatch.isHittable { window.swipeDown() }
        any["hp.battery.save"].firstMatch.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "a new mode does not ask")
        alert.buttons["Ändern"].tap()
        XCTAssertTrue(waitFor(timeout: 20) { !window.exists }, "the window did not close after saving")
        head.buttons.firstMatch.tap()
        XCTAssertTrue(window.waitForExistence(timeout: 10), "the battery's window did not open again")
        XCTAssertTrue(waitFor { any["hp.battery.times"].firstMatch.label.contains("1 Zeit") }, "Home Assistant does not run the plan")
        app.terminate()
    }

    /// Editing the energy page (the demo user is an admin, the demo home not managed): "Bearbeiten" shows a bar on
    /// every card; a card moves one place, another one hides; "Fertig" shows the new page.
    @MainActor
    func testEnergyPageEdit() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-hp-scene", "energy", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["hp.energyPage.home"].firstMatch.waitForExistence(timeout: 20), "no energy page")
        let edit = any["hp.energyPage.edit"].firstMatch
        tapEdit(app, edit)
        let heroBar = any["hp.energyPage.edit.hero"].firstMatch
        XCTAssertTrue(heroBar.waitForExistence(timeout: 10), "edit mode shows no bars")
        XCTAssertFalse(any["hp.energyPage.edit.hero.back"].firstMatch.isEnabled, "the first card can move back")
        let wide = app.windows.firstMatch.frame.width > 700
        if wide {
            // two equal columns
            let tafel = editedWidth(any["hp.energyPage.hero"].firstMatch, bar: heroBar)
            let battery = editedWidth(any["hp.energyPage.battery"].firstMatch, bar: any["hp.energyPage.edit.battery"].firstMatch)
            XCTAssertEqual(tafel, battery, accuracy: 2, "the columns are not equally wide")
            XCTAssertLessThan(tafel, app.windows.firstMatch.frame.width * 0.55, "the tafel is wider than its column")
        }
        settle()
        try save(app, "energy-page-edit-de-light")
        // the battery one place later: after the consumption
        let forward = any["hp.energyPage.edit.battery.forward"].firstMatch
        for _ in 0..<4 where !forward.isHittable { app.swipeUp() }
        forward.tap()
        let usageBar = any["hp.energyPage.edit.usage"].firstMatch, batteryBar = any["hp.energyPage.edit.battery"].firstMatch
        XCTAssertTrue(waitFor { usageBar.frame.minY < batteryBar.frame.minY || usageBar.frame.minX < batteryBar.frame.minX && usageBar.frame.minY == batteryBar.frame.minY },
                      "the battery did not move after the consumption")
        // the devices hidden: still there while editing, faded, the eye pressed
        let hide = any["hp.energyPage.edit.devices.hide"].firstMatch
        for _ in 0..<6 where !hide.isHittable { app.swipeUp() }
        hide.tap()
        XCTAssertTrue(waitFor { hide.isSelected }, "the eye is not pressed")
        XCTAssertTrue(any["hp.energyPage.devices"].firstMatch.exists, "a hidden card left edit mode")
        settle()
        try save(app, "energy-page-edit-hidden-de-light")
        for _ in 0..<8 where !edit.isHittable { app.swipeDown() }
        edit.tap()
        XCTAssertTrue(waitFor { !heroBar.exists }, "Fertig left the bars")
        XCTAssertTrue(waitFor { !any["hp.energyPage.devices"].firstMatch.exists }, "the hidden card is still shown")
        let usage = any["hp.energyPage.usage"].firstMatch, battery = any["hp.energyPage.battery"].firstMatch
        XCTAssertTrue(usage.exists && battery.exists, "a card is gone")
        if !wide { XCTAssertLessThan(usage.frame.minY, battery.frame.minY, "the order did not stay") }
        settle()
        try save(app, "energy-page-edited-de-light")
        app.terminate()
    }

    /// The security page in the demo home (German, light and dark): the tafel with the alarm, the people and the
    /// protections, then the cards. There is no "Alle entriegeln" (removed 22.12.2026); a lock's "Entriegeln" asks, wants Face ID (a matching face of the simulator) and
    /// unlocks, and the tafel says so; "Alle verriegeln" locks at once; "Alle öffnen" of the garage asks and opens; the
    /// alarm's "Abwesend scharf" asks for the code and arms. On iPhone and iPad.
    @MainActor
    func testSecurityPage() throws {
        Self.faceID(enrolled: true)
        defer { Self.faceID(enrolled: false) }
        let app = XCUIApplication()
        for scheme in ["light", "dark"] {
            app.launchArguments = ["-hp-scene", "security", "-hp-locale", "de", "-hp-scheme", scheme]
            app.launch()
            let any = app.descendants(matching: .any)
            XCTAssertTrue(any["hp.securityPage.security_hero"].firstMatch.waitForExistence(timeout: 20), "no tafel")
            XCTAssertTrue(any["hp.securityPage.figure.locks"].firstMatch.exists, "no locks on the tafel")
            settle()
            try save(app, "security-de-\(scheme)")
            if scheme == "dark" { app.terminate(); break }
            let locks = any["hp.securityPage.figure.locks"].firstMatch
            XCTAssertTrue(locks.label.contains("Alle verriegelt"), "the demo's lock is not locked: \(locks.label)")
            XCTAssertFalse(any["hp.securityPage.locks.unlockAll"].firstMatch.exists, "there is an \"Alle entriegeln\" again")
            let unlockOne = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Entriegeln, ")).firstMatch
            for _ in 0..<6 where !unlockOne.isHittable { app.swipeUp() }
            unlockOne.tap()
            let confirm = app.alerts.buttons["Entriegeln"]
            XCTAssertTrue(confirm.waitForExistence(timeout: 5), "unlocking a lock does not ask")
            settle()
            try save(app, "security-unlock-ask-de-light")
            confirm.tap()
            XCTAssertTrue(withMatchingFace { any["hp.securityPage.figure.locks"].firstMatch.label.contains("1 entriegelt") }, "the tafel does not say unlocked")
            settle()
            let lockAll = any["hp.securityPage.locks.lockAll"].firstMatch
            XCTAssertTrue(waitFor { lockAll.isEnabled }, "lock all is not enabled")
            lockAll.tap()
            XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 1), "locking without a code asks")
            XCTAssertTrue(waitFor { any["hp.securityPage.figure.locks"].firstMatch.label.contains("Alle verriegelt") }, "locking all did not lock")
            let openAll = any["hp.securityPage.garage.openAll"].firstMatch
            for _ in 0..<6 where !openAll.isHittable { app.swipeUp() }
            openAll.tap()
            let open = app.alerts.buttons["Öffnen"]
            XCTAssertTrue(open.waitForExistence(timeout: 5), "opening all does not ask")
            open.tap()
            XCTAssertTrue(withMatchingFace { any["hp.securityPage.figure.garage"].firstMatch.label.contains("1 Tor offen") }, "the garage did not open")
            // the Face ID mark fades over the middle of the screen (on iPad over the alarm's buttons) and takes a tap
            settle()
            // the alarm: the demo's panel wants a number code → the pad, "1234", confirm → armed away
            let away = any["hp.securityPage.alarm.arm_away"].firstMatch
            for _ in 0..<6 where !away.isHittable { app.swipeUp() }
            away.tap()
            XCTAssertTrue(any["hp.alarmPad"].firstMatch.waitForExistence(timeout: 5), "no code pad")
            for d in ["1", "2", "3", "4"] { any["hp.alarmPad.key.\(d)"].firstMatch.tap() }
            settle()
            try save(app, "security-alarm-code-de-light")
            any["hp.alarmPad.key.confirm"].firstMatch.tap()
            XCTAssertTrue(waitFor { !any["hp.alarmPad"].firstMatch.exists }, "the pad stays open")
            XCTAssertTrue(waitFor { any["hp.securityPage.alarm"].firstMatch.label.lowercased().contains("abwesend") }, "the tafel does not say armed away")
            XCTAssertFalse(any["hp.securityPage.alarm.arm_away"].firstMatch.isEnabled, "armed away is still offered")
            settle()
            try save(app, "security-cards-de-light")
            app.terminate()
        }
    }

    /// The scenes page in the demo home: the tafel, the rooms with their scenes, a tap (the ring, then "Aktiv", the tafel
    /// follows and counts up), the menu, a room's heading and back, the activity's detail. On iPhone and iPad.
    @MainActor
    func testScenesPage() throws {
        let app = XCUIApplication()
        for scheme in ["light", "dark"] {
            app.launchArguments = ["-hp-scene", "scenes", "-hp-locale", "de", "-hp-scheme", scheme, "-hp-drag", "off"]
            app.launch()
            let any = app.descendants(matching: .any)
            let last = any["hp.scenesPage.last"].firstMatch
            XCTAssertTrue(last.waitForExistence(timeout: 20), "no tafel")
            XCTAssertTrue(waitFor { last.label.contains("Kochen") && last.label.contains("Küche") }, "the tafel does not name the last scene: \(last.label)")
            XCTAssertTrue(last.label.contains("Aktiv"), "the last scene is not active: \(last.label)")
            settle()
            try save(app, "scenes-de-\(scheme)")
            // "Entspannen" never ran: one more used today, the tafel names it
            let today = any["hp.scenesPage.figure.today"].firstMatch
            let before = Int(today.label.filter(\.isNumber)) ?? -1
            let relax = app.buttons["hp.scenesPage.tile.scene.living_room_relax"].firstMatch
            for _ in 0..<6 where !relax.isHittable { app.swipeUp() }
            XCTAssertEqual(relax.value as? String, "2 Geräte")
            relax.tap()
            try save(app, "scenes-ring-de-\(scheme)")
            XCTAssertTrue(waitFor { relax.value as? String == "Aktiv" }, "the scene does not say active")
            settle()
            try save(app, "scenes-active-de-\(scheme)")
            let activity = any["hp.scenesPage.activity.scene.living_room_relax"].firstMatch
            for _ in 0..<6 where !activity.isHittable { app.swipeUp() }
            XCTAssertTrue(activity.label.contains("Gerade eben"), "the scene did not move into the list: \(activity.label)")
            settle()
            try save(app, "scenes-activity-de-\(scheme)")
            for _ in 0..<6 where !last.isHittable { app.swipeDown() }
            XCTAssertTrue(waitFor { last.label.contains("Entspannen") && last.label.contains("Wohnzimmer") }, "the tafel does not follow: \(last.label)")
            XCTAssertEqual(Int(today.label.filter(\.isNumber)) ?? -1, before + 1, "used today does not count up")
            if scheme == "dark" { app.terminate(); break }
            settle()
            let focus = app.buttons["hp.scenesPage.tile.scene.office_focus"].firstMatch
            focus.press(forDuration: 1)
            XCTAssertTrue(app.buttons["Aktivieren"].waitForExistence(timeout: 5), "no menu on a scene")
            settle()
            try save(app, "scenes-menu-de-light")
            app.buttons["Details"].firstMatch.tap()
            XCTAssertTrue(any["hp.scene.sheet"].firstMatch.waitForExistence(timeout: 5), "the menu does not open the detail")
            app.terminate()
        }
        // a room's heading opens the room; back leads to the scenes again
        app.launchArguments = ["-hp-scene", "scenes", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        let any = app.descendants(matching: .any)
        let office = app.buttons["hp.scenesPage.room.office"].firstMatch
        XCTAssertTrue(office.waitForExistence(timeout: 20), "no heading for the office")
        office.tap()
        XCTAssertTrue(any["hp.scene.room"].firstMatch.waitForExistence(timeout: 5), "the heading does not open the room")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(any["hp.scenesPage.last"].firstMatch.waitForExistence(timeout: 5), "back does not lead to the scenes")
        app.terminate()
    }

    /// The looks of the scenes page the draft shows beside the tap (German): a scene without a connection, which cannot
    /// be run, the largest text, and on the iPad landscape in light and dark.
    @MainActor
    func testScenesPageLooks() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        func start(_ scheme: String, _ more: [String] = []) {
            app.launchArguments = ["-hp-scene", "scenes", "-hp-locale", "de", "-hp-scheme", scheme] + more
            app.launch()
            XCTAssertTrue(any["hp.scenesPage.last"].firstMatch.waitForExistence(timeout: 20), "no tafel")
        }
        start("light", ["-hp-unavailable", "scene.office_focus"])
        let focus = any["hp.scenesPage.tile.scene.office_focus"].firstMatch
        for _ in 0..<6 where !focus.exists { app.swipeUp() }
        XCTAssertTrue(waitFor { focus.value as? String == "Nicht verfügbar" }, "the scene says: \(String(describing: focus.value))")
        XCTAssertFalse(focus.isEnabled, "a scene without a connection can be run")
        settle()
        try save(app, "scenes-unavailable-de-light")
        app.terminate()

        start("light", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        settle()
        try save(app, "scenes-de-xxxl")
        app.swipeUp(velocity: .slow)
        settle()
        try save(app, "scenes-rooms-de-xxxl")
        app.terminate()

        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        for scheme in ["light", "dark"] {
            start(scheme)
            settle(4) // the sidebar settles after the rotation
            try save(app, "scenes-landscape-de-\(scheme)")
            app.terminate()
        }
    }

    /// A window and the lock without a connection (German): nobody knows whether they are open, so chip, window, notice
    /// and the security page say "nicht erreichbar" in amber, never closed or locked. On iPhone and iPad.
    @MainActor
    func testUnreachableContacts() throws {
        let app = XCUIApplication()
        let gone = ["-hp-unavailable", "binary_sensor.bedroom_window,lock.front_door"]
        let any = app.descendants(matching: .any)
        for scheme in ["light", "dark"] {
            app.launchArguments = ["-hp-scene", "security", "-hp-locale", "de", "-hp-scheme", scheme] + gone
            app.launch()
            let locks = any["hp.securityPage.figure.locks"].firstMatch
            XCTAssertTrue(locks.waitForExistence(timeout: 20), "no locks on the tafel")
            XCTAssertTrue(waitFor { locks.label.contains("1 nicht erreichbar") }, "the tafel says: \(locks.label)")
            settle()
            try save(app, "security-unreachable-de-\(scheme)")
            for _ in 0..<3 { app.swipeUp() }
            settle()
            try save(app, "security-unreachable-cards-de-\(scheme)")
            app.terminate()
        }
        app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", "light"] + gone
        app.launch()
        XCTAssertTrue(any["hp.scene.shell"].waitForExistence(timeout: 20), "overview did not appear")
        let hint = app.buttons["hp.hint.lock-fault"].firstMatch
        XCTAssertTrue(hint.waitForExistence(timeout: 10), "no notice about the lock")
        XCTAssertTrue(hint.label.contains("Schloss nicht erreichbar"), "the notice says: \(hint.label)")
        settle()
        try save(app, "overview-unreachable-de-light")
        // by its id: the rows of the security card say the same words
        let chip = app.buttons["hp.chip.doors"].firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "no chip for the doors")
        XCTAssertTrue(chip.label.contains("1 nicht erreichbar"), "the chip says: \(chip.label)")
        chip.tap()
        let state = any.matching(NSPredicate(format: "label CONTAINS %@", "Nicht erreichbar")).firstMatch
        XCTAssertTrue(state.waitForExistence(timeout: 10), "the window does not say so")
        settle()
        try save(app, "chip-doors-unreachable-de-light")
        app.terminate()
    }

    /// Editing the energy page by dragging (iOS 27 `reorderable`, the app's addition to the web's arrows): the battery
    /// held and dragged onto the tafel lands before it and stays after "Fertig". On iPhone and iPad.
    @MainActor
    func testEnergyPageDrag() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-hp-scene", "energy", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["hp.energyPage.home"].firstMatch.waitForExistence(timeout: 20), "no energy page")
        let edit = any["hp.energyPage.edit"].firstMatch
        tapEdit(app, edit)
        let heroBar = any["hp.energyPage.edit.hero"].firstMatch, batteryBar = any["hp.energyPage.edit.battery"].firstMatch
        XCTAssertTrue(heroBar.waitForExistence(timeout: 10) && batteryBar.waitForExistence(timeout: 5), "edit mode shows no bars")
        func before(_ a: XCUIElement, _ b: XCUIElement) -> Bool {
            a.frame.minY < b.frame.minY - 1 || abs(a.frame.minY - b.frame.minY) <= 1 && a.frame.minX < b.frame.minX
        }
        XCTAssertTrue(before(heroBar, batteryBar), "the demo's order changed")
        // in edit mode a card is moved, not used: its head's "Details" is off, a tap on it opens nothing
        let batteryHead = any["hp.energyPage.battery.head"].firstMatch
        XCTAssertTrue(batteryHead.isHittable, "the battery's head is not on screen")
        XCTAssertFalse(batteryHead.buttons.firstMatch.exists, "the head still has a button while editing")
        batteryHead.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertFalse(any["hp.battery.window"].firstMatch.waitForExistence(timeout: 2), "a tap on the head opened the window while editing")
        // held on the head, as a person grabs a card (the card's own middle lies under the tab bar on iPhone, where a
        // drag springs the tab open), dropped on the tafel's upper part and held there a second, so the cards make
        // room before the finger lifts (on iPad a drop on the tafel's bar went back, 22.12.2026)
        let from = batteryHead.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
        let to = any["hp.energyPage.hero"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        from.press(forDuration: 1, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 1)
        // `frame` of an element that is not there fails the test at once; while the drop settles the bars may be
        // missing for a moment, so ask for them first
        XCTAssertTrue(waitFor { batteryBar.exists && heroBar.exists && before(batteryBar, heroBar) }, "the battery did not land before the tafel")
        settle()
        try save(app, "energy-page-drag-de-light")
        for _ in 0..<8 where !edit.isHittable { app.swipeDown() }
        edit.tap()
        XCTAssertTrue(waitFor { !heroBar.exists }, "Fertig left the bars")
        let hero = any["hp.energyPage.hero"].firstMatch, battery = any["hp.energyPage.battery"].firstMatch
        XCTAssertTrue(hero.exists && battery.exists, "a card is gone")
        XCTAssertTrue(before(battery, hero), "the order did not stay")
        app.terminate()
    }

    /// The pool page in the demo home (it runs by hand): tafel, filter time, countdown, figures, runtimes; the windows
    /// "Filterzeit" with the schedule and its ring, "Wie lange?"; German, light and dark, the largest type. On iPhone and iPad.
    @MainActor
    func testPoolPage() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-hp-scene", "pool", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        let any = app.descendants(matching: .any)
        let state = any["hp.pool.state"].firstMatch
        XCTAssertTrue(state.waitForExistence(timeout: 20), "no pool page")
        for id in ["hp.pool.mode", "hp.pool.target.ring", "hp.pool.details"] {
            XCTAssertTrue(any[id].firstMatch.waitForExistence(timeout: 10), "no \(id)")
        }
        settle(4)
        try save(app, "pool-page-de-light")
        let chart = any["hp.pool.chart"].firstMatch
        if chart.waitForExistence(timeout: 10) {
            reveal(chart, app)
            settle()
            try save(app, "pool-page-chart-de-light")
        }
        scrollUp(to: any["hp.pool.details"].firstMatch, app)

        // the filter time's window, the schedule's page and its ring
        any["hp.pool.details"].firstMatch.buttons.firstMatch.tap()
        let edit = any["hp.pool.schedule.edit"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 10), "Details did not open the window")
        settle()
        try save(app, "pool-details-de-light")
        reveal(edit, app)
        edit.tap()
        let ring = any["hp.pool.times.ring"].firstMatch
        XCTAssertTrue(ring.waitForExistence(timeout: 10), "no ring")
        settle()
        try save(app, "pool-times-de-light")
        let end = any["hp.ring.to"].firstMatch
        XCTAssertTrue(end.waitForExistence(timeout: 5), "no knob for the end")
        let before = end.value as? String
        end.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: ring.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)))
        XCTAssertTrue(waitFor { (end.value as? String) != before }, "the knob did not move from \(before ?? "-")")
        settle()
        try save(app, "pool-times-dragged-de-light")
        // all times gone: the ring says so, a new one can be added, both can be saved
        let clear = any["hp.pool.times.clear"].firstMatch
        reveal(clear, app)
        clear.tap()
        XCTAssertTrue(waitFor { !end.exists }, "a cleared ring keeps its knob")
        settle()
        try save(app, "pool-times-empty-de-light")
        any["hp.pool.times.save"].firstMatch.tap()
        XCTAssertTrue(waitFor { edit.exists && edit.label.contains("Keine Zeiten festgelegt") }, "the empty schedule was not saved")
        settle()
        try save(app, "pool-details-empty-de-light")
        reveal(edit, app)
        edit.tap()
        let add = any["hp.pool.times.add"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 10), "nothing can be added to an empty schedule")
        reveal(add, app)
        add.tap()
        any["hp.pool.times.save"].firstMatch.tap()
        XCTAssertTrue(waitFor { edit.exists && !edit.label.contains("Keine Zeiten festgelegt") }, "the new time was not saved")
        app.terminate()

        app.launchArguments = ["-hp-scene", "pool", "-hp-locale", "de", "-hp-scheme", "dark"]
        app.launch()
        XCTAssertTrue(state.waitForExistence(timeout: 20))
        settle(4)
        try save(app, "pool-page-de-dark")
        any["hp.pool.details"].firstMatch.buttons.firstMatch.tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        reveal(edit, app)
        edit.tap()
        XCTAssertTrue(ring.waitForExistence(timeout: 10))
        settle()
        try save(app, "pool-times-de-dark")
        app.terminate()

        app.launchArguments = ["-hp-scene", "pool", "-hp-locale", "de", "-hp-scheme", "light",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        XCTAssertTrue(state.waitForExistence(timeout: 20))
        settle(4)
        try save(app, "pool-page-de-xxxl")
        app.terminate()
    }

    /// A manual run in the demo home: stop, choose a length, start; then the pool chip's window, which leads to the page.
    @MainActor
    func testPoolManual() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-hp-scene", "pool", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        let any = app.descendants(matching: .any)
        let stop = any["hp.pool.stop"].firstMatch, start = any["hp.pool.start"].firstMatch
        XCTAssertTrue(stop.waitForExistence(timeout: 20), "the demo's manual run cannot be stopped")
        reveal(stop, app)
        stop.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 10), "a stopped run cannot be started again")
        settle()
        reveal(start, app)
        start.tap()
        let go = any["hp.pool.start.go"].firstMatch
        XCTAssertTrue(go.waitForExistence(timeout: 10), "no window for the length")
        settle()
        try save(app, "pool-start-de-light")
        go.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 10), "the run did not start")
        app.terminate()

        app.launchArguments = ["-hp-scene", "poolchip", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        let page = any["hp.pool.openPage"].firstMatch
        XCTAssertTrue(page.waitForExistence(timeout: 20), "no pool window")
        settle(4)
        try save(app, "pool-chip-de-light")
        reveal(page, app)
        page.tap()
        XCTAssertTrue(any["hp.pool.details"].firstMatch.waitForExistence(timeout: 10), "the window did not lead to the page")
        app.terminate()
    }

    /// The pump's controller off the mains, as over the winter: the page says "Nicht verfügbar", a manual run cannot be
    /// started and the note says why; the page in English too. On iPhone and iPad.
    @MainActor
    func testPoolUnreachable() throws {
        let app = XCUIApplication()
        let gone = ["-hp-unavailable", "switch.esppoolpumpe_poolpumpe,switch.esppoolpumpe_schalter_uberbrucken,button.poolpumpe_esppoolpumpe_geraeteneustart"]
        let any = app.descendants(matching: .any)
        let state = any["hp.pool.state"].firstMatch
        for scheme in ["light", "dark"] {
            app.launchArguments = ["-hp-scene", "pool", "-hp-locale", "de", "-hp-scheme", scheme] + gone
            app.launch()
            XCTAssertTrue(state.waitForExistence(timeout: 20), "no pool page")
            XCTAssertTrue(waitFor { state.label.contains("Nicht verfügbar") }, "the head card says: \(state.label)")
            app.buttons["Aus"].firstMatch.tap()
            let start = any["hp.pool.start"].firstMatch
            XCTAssertTrue(start.waitForExistence(timeout: 10), "the demo's manual run did not end")
            XCTAssertFalse(start.isEnabled, "a pump without a connection can be started")
            let manual = app.buttons["Manuell"].firstMatch
            XCTAssertTrue(manual.exists, "no mode Manuell")
            XCTAssertFalse(manual.isEnabled, "Manuell is not greyed out without the pump")
            XCTAssertTrue(app.buttons["Automatik"].firstMatch.isEnabled, "Automatik is locked too")
            settle()
            try save(app, "pool-unreachable-de-\(scheme)")
            if scheme == "light" {
                app.swipeUp()
                app.swipeUp()
                settle()
                try save(app, "pool-unreachable-end-de-light")
            }
            app.terminate()
        }
        app.launchArguments = ["-hp-scene", "pool", "-hp-locale", "en", "-hp-scheme", "light"]
        app.launch()
        XCTAssertTrue(state.waitForExistence(timeout: 20), "no pool page in English")
        XCTAssertTrue(app.buttons["Automatic"].firstMatch.waitForExistence(timeout: 5), "the modes are not in English")
        settle(4)
        try save(app, "pool-page-en-light")
        app.terminate()
    }

    /// The house assistant: in the demo home without `-hp-assistant` it is not set up (as in the web); with the scripted
    /// one an example question gets an answer, a question about the light a proposal, and "Freigeben" runs it (German,
    /// light and dark). On iPhone and iPad.
    @MainActor
    func testAssistant() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-hp-scene", "assistant", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["hp.assistant.unavailable"].firstMatch.waitForExistence(timeout: 20), "the demo's assistant is not 'not set up'")
        app.terminate()
        for scheme in ["light", "dark"] {
            app.launchArguments = ["-hp-scene", "assistant", "-hp-locale", "de", "-hp-scheme", scheme, "-hp-assistant", "on"]
            app.launch()
            let intro = any["hp.assistant.intro"].firstMatch
            XCTAssertTrue(intro.waitForExistence(timeout: 20), "no intro")
            XCTAssertTrue(app.staticTexts["Hallo Demo!"].firstMatch.waitForExistence(timeout: 10), "no greeting")
            settle()
            try save(app, "assistant-intro-de-\(scheme)")
            app.buttons["Wie voll ist der Akku gerade?"].firstMatch.tap()
            let answer = any["hp.assistant.answer"].firstMatch
            XCTAssertTrue(answer.waitForExistence(timeout: 10), "no answer")
            XCTAssertTrue(waitFor { app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "82 %")).firstMatch.exists },
                          "the answer is not there")
            let input = any["hp.assistant.input"].firstMatch
            input.tap()
            input.typeText("Mach das Licht im Wohnzimmer aus")
            // the keyboard can go and come back while typing: the arrow moves with it, and the tap would hit a key
            let send = any["hp.assistant.send"].firstMatch
            func tapSend() {
                var place = CGRect.null
                var still = 0
                XCTAssertTrue(waitFor {
                    let now = send.frame
                    still = now == place ? still + 1 : 0
                    place = now
                    // four alike readings: three quarters of a second at rest
                    return still >= 3 && send.isEnabled && send.isHittable
                }, "the send button does not come to rest")
                send.tap()
            }
            tapSend()
            let approve = any["hp.assistant.proposal.approve"].firstMatch
            XCTAssertTrue(approve.waitForExistence(timeout: 15), "no proposal")
            settle()
            try save(app, "assistant-proposal-de-\(scheme)")
            guard scheme == "light" else {
                app.terminate()
                break
            }
            approve.tap()
            let state = any["hp.assistant.proposal.state"].firstMatch
            XCTAssertTrue(state.waitForExistence(timeout: 10), "no state after approving")
            XCTAssertTrue(waitFor { state.label.contains("Ausgeführt") }, "the proposal says \(state.label)")
            settle()
            try save(app, "assistant-done-de-light")
            // a message to Jannick: a quote without its marks, the words on the card, "Senden"
            input.tap()
            input.typeText("Sag Jannick Bescheid")
            tapSend()
            let words = any["hp.assistant.message.text"].firstMatch
            XCTAssertTrue(words.waitForExistence(timeout: 15), "no message card")
            XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "Keine Antwort vom Akku.")).firstMatch.exists,
                          "the quote is missing or still has its marks")
            settle()
            try save(app, "assistant-message-de-light")
            // by its identifier: the arrow beside the input is called "Senden" too. The first card is done and has no button.
            XCTAssertEqual(approve.label, "Senden", "the card's button has another name")
            approve.tap()
            XCTAssertTrue(waitFor { app.staticTexts["Gesendet."].firstMatch.exists }, "the message was not sent")
            // a new conversation starts with the intro again
            any["hp.assistant.new"].firstMatch.tap()
            XCTAssertTrue(intro.waitForExistence(timeout: 10), "a new conversation shows no intro")
            app.terminate()
        }
    }

    /// The overview's cards (German): security opens the window of its row; opening the garage door asks, wants Face ID
    /// (a matching face of the simulator), and the open door becomes a notice, which
    /// opens the garage window again; closing it there removes the notice and leaves the window open. A bin's row opens
    /// its window. On iPhone and iPad.
    @MainActor
    func testOverviewCards() throws {
        Self.faceID(enrolled: true)
        defer { Self.faceID(enrolled: false) }
        let app = XCUIApplication()
        app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["hp.scene.shell"].waitForExistence(timeout: 20), "overview did not appear")
        XCTAssertFalse(any["hp.hints"].exists, "a notice although nothing deviates")
        let garage = app.buttons["hp.security.garage"].firstMatch
        settle() // a card that loads a second later moves the ones below it, the tap would meet another row
        reveal(garage, app)
        garage.tap()
        let open = app.buttons["Öffnen: Garagentor"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 10), "the garage window did not open from the security card")
        let confirm = app.alerts.buttons["Öffnen"].firstMatch
        let close = app.buttons["Schließen: Garagentor"].firstMatch
        var asked = false
        XCTAssertTrue(askWithMatchingFace({
            guard open.isEnabled else { return } // a late answer opened it after all
            open.tap()
            if confirm.waitForExistence(timeout: 5) { asked = true; confirm.tap() }
        }, { close.isEnabled }), "the door did not open")
        XCTAssertTrue(asked, "opening does not ask")
        settle() // the Face ID mark fades first
        app.buttons["Schließen"].firstMatch.tap() // the window's ✕
        XCTAssertTrue(waitFor { !close.exists }, "the window stayed")
        let hint = app.buttons["hp.hint.garage-open"].firstMatch
        XCTAssertTrue(hint.waitForExistence(timeout: 10), "no notice about the open garage")
        scrollUp(to: hint, app)
        settle()
        try save(app, "overview-hint-de-light")
        hint.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 10), "the notice did not open the garage window")
        close.tap()
        XCTAssertTrue(waitFor { !close.isEnabled }, "the door did not close")
        XCTAssertTrue(open.exists, "the window went away with its notice")
        app.buttons["Schließen"].firstMatch.tap()
        XCTAssertTrue(waitFor { !hint.exists }, "the notice stayed")
        settle() // the cards move up into the notice's place
        let bin = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'hp.waste.'")).firstMatch
        reveal(bin, app)
        bin.tap()
        let dates = app.staticTexts["Nächste Termine"].firstMatch
        XCTAssertTrue(dates.waitForExistence(timeout: 10), "the bin window did not open")
        settle()
        try save(app, "overview-bin-de-light")
        // the title: all bins, and from there a bin's dates on top
        app.buttons["Schließen"].firstMatch.tap()
        XCTAssertTrue(waitFor { !dates.exists }, "the bin window stayed")
        let head = any["hp.waste.head"].firstMatch.buttons.firstMatch
        pullClear(head, app)
        head.tap()
        let all = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'hp.wasteAll.'"))
        XCTAssertTrue(all.firstMatch.waitForExistence(timeout: 10), "the window with all bins did not open")
        settle()
        try save(app, "overview-bins-de-light")
        all.element(boundBy: all.count - 1).tap()
        XCTAssertTrue(dates.waitForExistence(timeout: 10), "the last bin's dates did not open")
        app.terminate()
    }

    /// The overview's weather, climate and blinds in a home with several of each (`-hp-overview`): pictures of
    /// the cards, then the ring's + and a room of the strip, the blind pulled down by its grip, and both "Alle anzeigen". (German, light and dark). On iPhone and iPad.
    @MainActor
    func testOverviewClimateAndBlinds() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        for scheme in ["dark", "light"] {
            app.launchArguments = ["-hp-scene", "shell", "-hp-overview", "on", "-hp-locale", "de", "-hp-scheme", scheme]
            app.launch()
            XCTAssertTrue(any["hp.scene.shell"].waitForExistence(timeout: 20), "overview did not appear")
            XCTAssertTrue(app.buttons["hp.weather.line"].firstMatch.waitForExistence(timeout: 10), "no weather under the name")
            settle()
            try save(app, "overview-top-de-\(scheme)")
            reveal(any["hp.climate.raise"].firstMatch, app)
            settle()
            try save(app, "overview-climate-de-\(scheme)")
            reveal(any["hp.blinds.state"].firstMatch, app)
            let living = app.buttons["hp.blinds.room.living_room"].firstMatch
            slide(to: living, in: any["hp.blinds"].firstMatch, app)
            living.tap()
            XCTAssertTrue(waitFor { living.isSelected }, "the living room is not chosen")
            settle()
            try save(app, "overview-blinds-de-\(scheme)")
            if scheme == "dark" { app.terminate() }
        }
        let state = any["hp.blinds.state"].firstMatch
        // two of the living room's three are up, one at 60 %
        XCTAssertTrue(state.label.contains("87") && state.label.contains("3 Rollläden"), "the blinds say \(state.label)")
        let picture = any["hp.blinds"].firstMatch
        let open = app.buttons["Rollläden öffnen"].firstMatch
        open.tap()
        XCTAssertTrue(waitFor { state.label.hasPrefix("Offen") }, "Auf did not open: \(state.label)")
        XCTAssertTrue(waitFor { !open.isEnabled }, "open blinds can be opened")
        settle()
        // the grip hangs under the open blind's rail, in the middle of the picture (its left edge: the card's inset)
        let card = picture.frame, name = app.buttons["hp.blinds.name"].firstMatch.frame
        let wide: CGFloat = card.width < 340 ? 100 : 128, high: CGFloat = card.width < 340 ? 132 : 148
        let buttons = open.frame
        let top = (name.minY + buttons.maxY) / 2 - high / 2
        let origin = app.coordinate(withNormalizedOffset: .zero)
        origin.withOffset(CGVector(dx: card.minX + 16 + wide / 2, dy: top + 18))
            .press(forDuration: 0.1, thenDragTo: origin.withOffset(CGVector(dx: card.minX + 16 + wide / 2, dy: top + 18 + high / 2)))
        XCTAssertTrue(waitFor { state.label.contains("% offen") }, "the blind did not follow the finger: \(state.label)")
        settle()
        try save(app, "overview-blinds-pulled-de-light")
        any["hp.blinds.all"].firstMatch.buttons.firstMatch.tap()
        XCTAssertTrue(any["hp.scene.blinds"].waitForExistence(timeout: 10), "the blinds window did not open")
        app.buttons["Schließen"].firstMatch.tap()
        XCTAssertTrue(waitFor { !any["hp.scene.blinds"].exists }, "the blinds window stayed")

        let ring = any["hp.climate.ring"].firstMatch, raise = app.buttons["hp.climate.raise"].firstMatch
        scrollUp(to: raise, app)
        let kitchen = app.buttons.matching(NSPredicate(format: "identifier == 'hp.climate.room.kitchen'")).firstMatch
        XCTAssertTrue(kitchen.exists, "no kitchen in the strip")
        slide(to: kitchen, in: any["hp.climate"].firstMatch, app)
        kitchen.tap()
        XCTAssertTrue(waitFor { ring.label.hasPrefix("Küche: Soll 21,0°") }, "the ring says \(ring.label)")
        XCTAssertTrue(kitchen.isSelected, "the kitchen is not chosen")
        raise.tap()
        raise.tap()
        XCTAssertTrue(waitFor { ring.label.hasPrefix("Küche: Soll 22,0°") }, "+ twice says \(ring.label)")
        settle()
        try save(app, "overview-climate-kitchen-de-light")
        // longer than the value sent is held: Home Assistant has it too
        XCTAssertFalse(waitFor(timeout: 6) { !ring.label.hasPrefix("Küche: Soll 22,0°") }, "the target went back: \(ring.label)")

        app.terminate()
    }

    /// The windows of the overview, light and dark (German): weather, climate, blinds, alarm; the thermostat of the
    /// climate window leads to its detail, another weather source shows at once, arming asks for the code. On iPhone and iPad.
    @MainActor
    func testOverviewWindows() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        for scene in ["weather", "climate", "blinds", "alarmchip"] {
            for scheme in ["dark", "light"] {
                app.launchArguments = ["-hp-scene", scene, "-hp-overview", "on", "-hp-locale", "de", "-hp-scheme", scheme]
                app.launch()
                XCTAssertTrue(any[scene == "alarmchip" ? "hp.window.alarm" : "hp.scene.\(scene)"].firstMatch.waitForExistence(timeout: 20), "no window \(scene)")
                settle(4)
                try save(app, "window-\(scene)-de-\(scheme)")
                if scheme == "dark" { app.terminate() }
            }
            switch scene {
            case "weather":
                let sun = any["hp.weather.sun"].firstMatch
                for _ in 0..<6 where !(sun.exists && sun.isHittable && sun.frame.maxY < app.frame.height - 60) { app.swipeUp(velocity: .slow) }
                settle()
                try save(app, "window-weather-sun-de-light")
                for _ in 0..<3 { app.swipeUp() }
                settle()
                try save(app, "window-weather-end-de-light")
                any["hp.weather.more"].firstMatch.tap()
                let other = app.buttons["Forecast Zuhause"].firstMatch
                XCTAssertTrue(other.waitForExistence(timeout: 5), "the menu does not offer the second source")
                settle()
                try save(app, "window-weather-source-de-light")
                other.tap()
                XCTAssertTrue(waitFor { any["hp.weather.source"].firstMatch.label.contains("Forecast Zuhause") }, "the source did not change")
            case "climate":
                // the room's temperature as on the card, not the thermostat's own 22,4
                XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Badezimmer' AND label CONTAINS '20,5'")).firstMatch.exists, "not the room's temperature")
                app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Küche'")).firstMatch.tap()
                XCTAssertTrue(any["hp.scene.sheet"].firstMatch.waitForExistence(timeout: 10), "the thermostat's detail did not open")
                XCTAssertFalse(any["hp.scene.climate"].exists, "the window stayed over the detail")
            case "blinds":
                XCTAssertTrue(any["hp.blinds.row.cover.demo_office"].firstMatch.label.contains("Büro"), "a room's only blind is not called like the room")
                app.buttons["hp.blinds.closeAll"].firstMatch.tap()
                XCTAssertTrue(waitFor { any.matching(NSPredicate(format: "label CONTAINS '0 von 6 offen'")).firstMatch.exists }, "not all blinds closed")
                settle()
                try save(app, "window-blinds-closed-de-light")
            default:
                any["hp.securityPage.alarm.arm_away"].firstMatch.tap()
                XCTAssertTrue(any["hp.alarmPad"].firstMatch.waitForExistence(timeout: 5), "arming does not ask for the code")
                for d in ["1", "2", "3", "4"] { any["hp.alarmPad.key.\(d)"].firstMatch.tap() }
                any["hp.alarmPad.key.confirm"].firstMatch.tap()
                XCTAssertTrue(waitFor { !any["hp.alarmPad"].firstMatch.exists }, "the pad stays open")
                XCTAssertTrue(waitFor { any["hp.securityPage.alarm_panel.state"].firstMatch.label.lowercased().contains("abwesend") }, "not armed")
                settle()
                try save(app, "window-alarm-armed-de-light")
            }
            app.terminate()
        }
    }

    /// The alarm window while the panel arms, once it has gone off, and with two panels (German); the security page with
    /// two panels, where the one that has gone off stands with its name. Disarming is what is left to do and asks for the code. On iPhone and iPad.
    @MainActor
    func testAlarmStates() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        for (state, scheme) in [("arming", "light"), ("triggered", "light"), ("triggered", "dark"), ("two", "light")] {
            app.launchArguments = ["-hp-scene", "alarmchip", "-hp-alarm", state, "-hp-locale", "de", "-hp-scheme", scheme]
            app.launch()
            XCTAssertTrue(any["hp.window.alarm"].firstMatch.waitForExistence(timeout: 20), "no alarm window")
            settle(4)
            try save(app, "window-alarm-\(state)-de-\(scheme)")
            let off = any["hp.securityPage.alarm.disarm"].firstMatch
            XCTAssertTrue(off.isEnabled && off.isHittable, "\(state): cannot be disarmed")
            XCTAssertEqual(any["hp.securityPage.alarm.arm_away"].firstMatch.isEnabled, state != "arming", state)
            if state == "arming" {
                off.tap()
                XCTAssertTrue(any["hp.alarmPad"].firstMatch.waitForExistence(timeout: 5), "disarming does not ask for the code")
                for d in ["1", "2", "3", "4"] { any["hp.alarmPad.key.\(d)"].firstMatch.tap() }
                any["hp.alarmPad.key.confirm"].firstMatch.tap()
                XCTAssertTrue(waitFor { !any["hp.alarmPad"].firstMatch.exists }, "the pad stays open")
                XCTAssertTrue(waitFor { any["hp.securityPage.alarm_panel.state"].firstMatch.label.lowercased().contains("unscharf") }, "not disarmed")
            }
            if state == "two" { XCTAssertEqual(any.matching(identifier: "hp.securityPage.alarm_panel.state").count, 2, "not both panels") }
            app.terminate()
        }
        app.launchArguments = ["-hp-scene", "security", "-hp-alarm", "two", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        let off = any["hp.securityPage.alarm.disarm"].firstMatch
        XCTAssertTrue(off.waitForExistence(timeout: 20), "no alarm on the security page")
        reveal(off, app)
        settle(2)
        try save(app, "security-alarm-triggered-de-light")
    }

    /// The overview's new cards and windows with the largest text size (German, light): nothing cut, nothing above another.
    @MainActor
    func testOverviewLargeText() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        let large = ["-hp-overview", "on", "-hp-locale", "de", "-hp-scheme", "light", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launchArguments = ["-hp-scene", "shell"] + large
        app.launch()
        XCTAssertTrue(any["hp.scene.shell"].waitForExistence(timeout: 20), "overview did not appear")
        for (id, name) in [("hp.climate.raise", "climate"), ("hp.blinds.state", "blinds")] {
            reveal(any[id].firstMatch, app, swipes: 24)
            settle()
            try save(app, "overview-\(name)-de-light-a11y")
        }
        app.terminate()
        for scene in ["weather", "climate", "blinds", "alarmchip"] {
            app.launchArguments = ["-hp-scene", scene] + large
            app.launch()
            XCTAssertTrue(any[scene == "alarmchip" ? "hp.window.alarm" : "hp.scene.\(scene)"].firstMatch.waitForExistence(timeout: 20), "no window \(scene)")
            settle()
            try save(app, "window-\(scene)-de-light-a11y")
            app.terminate()
        }
    }

    /// The pages the other large text tests do not open, with the largest text size (German, light): symbols and their
    /// circles grow with the text, nothing cut, nothing above another. The top of each page and one or two screens further.
    @MainActor
    func testPagesLargeText() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        for (scene, extra, id, screens) in [
            ("room", ["-hp-room", "living_room"], "hp.scene.room", 3),
            ("security", [], "hp.securityPage.security_hero", 3),
            ("music", [], "hp.musicPage.play", 2),
            ("nvr", ["-hp-nvr", "busy"], "hp.nvr.camera.1", 2),
            ("settings", ["-hp-doorbell", "on"], "hp.scene.settings", 3),
            ("assistant", ["-hp-assistant", "on"], "hp.assistant.intro", 1),
        ] as [(String, [String], String, Int)] {
            app.launchArguments = ["-hp-scene", scene, "-hp-locale", "de", "-hp-scheme", "light",
                                   "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] + extra
            app.launch()
            // a lazy page makes a row only when it comes near
            for _ in 0..<4 where !any[id].firstMatch.waitForExistence(timeout: 10) { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(any[id].firstMatch.exists, "\(scene) did not appear")
            for screen in 1...screens {
                if screen > 1 { app.swipeUp(velocity: .slow) }
                settle()
                try save(app, "large-\(scene)-\(screen)-de-light-a11y")
            }
            app.terminate()
        }
    }

    /// The detail's one head: its switch turns the light off and the head says so; the lights window's "Alle
    /// ausschalten" in the head turns the rest off and then goes away (German, light). On iPhone and iPad.
    @MainActor
    func testDetailSwitchAndLightsOff() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-hp-scene", "sheet", "-hp-managed", "on", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        var any = app.descendants(matching: .any)
        XCTAssertTrue(any["hp.scene.sheet"].waitForExistence(timeout: 20), "detail did not appear")
        let toggle = app.switches["hp.detail.switch"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), "switch missing beside the state")
        // the star right in the head (the admin manages the settings): in, and out again
        let star = app.buttons["hp.detail.favorite"].firstMatch
        XCTAssertTrue(star.waitForExistence(timeout: 5), "no star in the head")
        XCTAssertEqual(star.label, "Zu Favoriten hinzufügen")
        star.tap()
        XCTAssertTrue(waitFor { star.label == "Aus Favoriten entfernen" }, "not a favourite")
        settle()
        try save(app, "detail-favorite-de-light")
        star.tap()
        XCTAssertTrue(waitFor { star.label == "Zu Favoriten hinzufügen" }, "still a favourite")
        XCTAssertEqual(toggle.value as? String, "1")
        // the switch itself: its element may be wider than the control
        let control = toggle.switches.firstMatch
        (control.exists ? control : toggle).tap()
        XCTAssertTrue(waitFor { toggle.value as? String == "0" }, "the switch did not turn the light off")
        XCTAssertTrue(waitFor { any["hp.detail.state"].firstMatch.label.hasPrefix("Aus") }, "the state does not say Aus")
        app.terminate()

        app.launchArguments = ["-hp-scene", "chip", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        any = app.descendants(matching: .any)
        let off = app.buttons["hp.lights.allOff"].firstMatch
        XCTAssertTrue(off.waitForExistence(timeout: 20), "Alle ausschalten missing under the head")
        off.tap()
        XCTAssertTrue(waitFor { !off.exists }, "Alle ausschalten stayed although no light is on")
        try save(app, "chip-alloff-de-light")
        app.terminate()
    }

    /// The menus on a long press (German, light and dark pictures), in the web's order: a light in the lights window
    /// opens its room (the window closes first; back leads to the overview), a room's heading turns its lights off, the
    /// lights chip turns all off. On iPhone and iPad.
    @MainActor
    func testContextMenus() throws {
        let app = XCUIApplication()
        for scheme in ["light", "dark"] {
            app.launchArguments = ["-hp-scene", "chip", "-hp-locale", "de", "-hp-scheme", scheme]
            app.launch()
            let any = app.descendants(matching: .any)
            XCTAssertTrue(any["hp.scene.chip"].waitForExistence(timeout: 20), "lights window did not appear")
            let row = any.matching(NSPredicate(format: "label CONTAINS 'Nachttischlampe, an'")).firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 10), "light missing in the window")
            row.press(forDuration: 1.2)
            for title in ["Details", "Ausschalten", "Zu Favoriten", "Raum öffnen"] {
                XCTAssertTrue(app.buttons[title].firstMatch.waitForExistence(timeout: 5), "\(title) missing in the light's menu")
            }
            XCTAssertFalse(app.buttons["Ausblenden"].firstMatch.exists, "a window's row offers to hide")
            settle()
            try save(app, "menu-light-de-\(scheme)")
            app.buttons["Raum öffnen"].firstMatch.tap()
            XCTAssertTrue(any["hp.scene.room"].waitForExistence(timeout: 10), "the room did not open")
            XCTAssertFalse(any["hp.scene.chip"].exists, "the window stayed over the room")
            app.navigationBars.buttons.element(boundBy: 0).tap()
            XCTAssertTrue(any["hp.scene.shell"].waitForExistence(timeout: 10), "back does not lead to the overview")
            app.terminate()
        }
        app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["hp.scene.shell"].waitForExistence(timeout: 20), "overview did not appear")
        let chip = app.buttons["hp.chip.lights"].firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "lights chip missing")
        // a room's menu, on the page of the rooms
        app.buttons["Räume"].firstMatch.tap()
        XCTAssertTrue(any["hp.scene.rooms"].waitForExistence(timeout: 10), "the rooms did not open")
        let bedroom = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Schlafzimmer'")).firstMatch
        let roomOff = app.buttons["Licht ausschalten"].firstMatch
        longPress(bedroom, until: roomOff, app)
        XCTAssertTrue(roomOff.exists, "the room's menu does not turn its lights off")
        try save(app, "menu-room-de-light")
        roomOff.tap()
        app.buttons["Übersicht"].firstMatch.tap()
        XCTAssertTrue(waitFor { chip.exists && chip.label.hasSuffix("5 an") }, "the room's light stayed on")
        scrollUp(to: chip, app)
        chip.press(forDuration: 1.2)
        let allOff = app.buttons["Alle ausschalten"].firstMatch
        XCTAssertTrue(allOff.waitForExistence(timeout: 5), "the lights chip has no menu")
        allOff.tap()
        XCTAssertTrue(waitFor { !chip.exists || !chip.label.hasSuffix("5 an") }, "the lights stayed on")
        app.terminate()
    }

    /// The room page with climate (German, light and dark pictures): the target counts up with two taps, the heating plan
    /// asks before it goes off, its window saves the eco temperature and new comfort times. Times on the pictures follow
    /// the clock, so nothing here reads them. On iPhone and iPad.
    @MainActor
    func testRoomClimateAndHeatingPlan() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-hp-scene", "room", "-hp-room", "living_room", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        let any = app.descendants(matching: .any)
        XCTAssertTrue(any["hp.scene.room"].waitForExistence(timeout: 20), "room did not appear")
        XCTAssertTrue(any["hp.room.glance"].waitForExistence(timeout: 5), "temperature and humidity missing")
        try save(app, "room-living-de-light")

        // thermostat: 22 → 23 with two quick taps (they add up), in the demo's steps of 0.5
        let target = any["hp.setpoint.climate.living_room"].firstMatch
        reveal(target, app)
        XCTAssertTrue((target.value as? String ?? "").hasPrefix("22"), "target \(String(describing: target.value))")
        target.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        target.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(waitFor { (target.value as? String ?? "").hasPrefix("23") }, "two taps did not add up: \(String(describing: target.value))")

        let plan = app.switches["hp.heating.switch"].firstMatch
        reveal(any["hp.heating.open"].firstMatch, app)
        settle()
        try save(app, "room-heating-de-light")
        XCTAssertEqual(plan.value as? String, "1")
        let knob = plan.switches.firstMatch
        (knob.exists ? knob : plan).tap()
        let off = app.alerts.buttons["Ausschalten"].firstMatch
        XCTAssertTrue(off.waitForExistence(timeout: 5), "switching off did not ask")
        XCTAssertEqual(plan.value as? String, "1", "off before the answer")
        try save(app, "room-heating-ask-de-light")
        app.alerts.buttons["Abbrechen"].firstMatch.tap()
        XCTAssertTrue(waitFor { !off.exists && plan.value as? String == "1" }, "cancel switched the plan off")

        // the window: eco one step down, then ✓
        any["hp.heating.open"].firstMatch.tap()
        XCTAssertTrue(any["hp.heating.window"].waitForExistence(timeout: 5), "the plan's window did not open")
        settle()
        try save(app, "heating-window-de-light")
        let group = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Wochenende'")).firstMatch
        reveal(group, app)
        group.tap()
        XCTAssertTrue(app.navigationBars["Wochenende"].waitForExistence(timeout: 5), "the times did not open")
        settle()
        try save(app, "heating-times-de-light")
        // an end before the start is not possible: the field ends on the nearest time it can be, and shows that one
        func setEnd(_ hour: String, _ minute: String, picture: String? = nil, confirm: Bool = false) throws {
            let field = app.buttons["hp.heating.times.to.0"].firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 5), "no time field")
            field.tap()
            let wheels = app.pickerWheels
            XCTAssertTrue(wheels.firstMatch.waitForExistence(timeout: 5), "the clock did not open")
            wheels.element(boundBy: 1).adjust(toPickerWheelValue: minute)
            wheels.element(boundBy: 0).adjust(toPickerWheelValue: hour)
            if let picture { try save(app, picture) }
            // beside the open wheel; at a point, because what lies behind it counts as covered
            (confirm ? app.buttons["hp.heating.times.save"].firstMatch : app.navigationBars.firstMatch)
                .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            XCTAssertTrue(waitFor { !wheels.firstMatch.exists }, "the clock stayed open")
        }
        // the length in the ring's middle, hours and minutes on lines of their own
        func length(_ hours: String?, _ minutes: String?) -> Bool {
            let start = NSPredicate(format: "label BEGINSWITH %@", hours ?? minutes ?? "")
            let parts = [start, NSPredicate(format: "label CONTAINS 'Komfort'")] + (minutes.map { [NSPredicate(format: "label CONTAINS %@", $0)] } ?? [])
            return any.matching(NSCompoundPredicate(andPredicateWithSubpredicates: parts)).firstMatch.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(any["hp.heating.times.ring"].firstMatch.exists, "the times have no ring")
        try setEnd("07", "30", picture: "heating-clock-de-light")
        XCTAssertTrue(length(nil, "5 Min."), "07:30 is before 08:00: 08:05 expected")
        try save(app, "heating-clock-after-de-light")
        // midnight is the end of the day
        try setEnd("00", "00")
        XCTAssertTrue(length("16 Std.", nil), "08:00 to midnight expected")
        // ✓ while the clock shows an impossible time only closes it: nothing is saved that was not shown
        try setEnd("07", "30", confirm: true)
        XCTAssertTrue(length(nil, "5 Min."), "the tap on ✓ went through the open clock")
        try setEnd("22", "30")
        XCTAssertTrue(length("14 Std.", "30 Min."), "08:00 to 22:30 expected")
        // something to lose: a swipe down does not close the window
        app.buttons["Samstag"].firstMatch.tap()
        app.navigationBars.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        XCTAssertTrue(any["hp.heating.times"].waitForExistence(timeout: 3), "a swipe closed the window with unsaved times")
        app.buttons["Samstag"].firstMatch.tap()
        let second = app.buttons["Zweite Zeit am Tag"].firstMatch
        reveal(second, app)
        second.tap()
        // the ring moves the chosen time as its fields do
        let end = any["hp.ring.to"].firstMatch
        let ring = any["hp.heating.times.ring"].firstMatch
        for _ in 0..<4 where !end.isHittable { any["hp.heating.times"].firstMatch.swipeDown(velocity: .slow) }
        XCTAssertTrue(end.waitForExistence(timeout: 5), "no knob for the end")
        settle()
        try save(app, "heating-times-two-de-light")
        let before = end.value as? String
        // from the evening's end a little back towards 18:00
        end.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: ring.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.35)))
        XCTAssertTrue(waitFor { (end.value as? String) != before }, "the knob did not move from \(before ?? "-")")
        settle()
        try save(app, "heating-times-dragged-de-light")
        app.buttons["hp.heating.times.save"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Heizplan"].waitForExistence(timeout: 10), "saving the times did not lead back")
        XCTAssertFalse(app.staticTexts["Nicht gespeichert. Home Assistant hat die Änderung nicht übernommen."].exists)
        // days without times get the proposed one, also when it is taken as it is
        let workdays = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Werktags'")).firstMatch
        reveal(workdays, app)
        workdays.tap()
        let clear = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Zeiten für' AND label ENDSWITH 'löschen'")).firstMatch
        XCTAssertTrue(app.navigationBars["Werktags"].waitForExistence(timeout: 5), "the weekdays did not open")
        // never wait for a row of the form: in the iPad's small window it can be below the fold, where none is built yet
        reveal(clear, app)
        clear.tap()
        app.buttons["hp.heating.times.save"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Heizplan"].waitForExistence(timeout: 10), "clearing the times did not lead back")
        let more = app.buttons["Zeiten für weitere Tage"].firstMatch
        reveal(more, app)
        more.tap()
        XCTAssertTrue(app.buttons["hp.heating.times.save"].firstMatch.waitForExistence(timeout: 5))
        settle()
        app.buttons["hp.heating.times.save"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Heizplan"].waitForExistence(timeout: 10), "saving the proposal did not lead back")
        reveal(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Werktags, 06:00 bis 22:00'")).firstMatch, app)
        app.buttons["hp.heating.save"].firstMatch.tap()
        XCTAssertTrue(waitFor { !any["hp.heating.window"].exists }, "the window stayed")
        app.terminate()

        app.launchArguments = ["-hp-scene", "room", "-hp-room", "living_room", "-hp-locale", "de", "-hp-scheme", "dark"]
        app.launch()
        reveal(any["hp.heating.open"].firstMatch, app)
        any["hp.heating.open"].firstMatch.tap()
        XCTAssertTrue(any["hp.heating.window"].waitForExistence(timeout: 5), "the plan's window did not open")
        reveal(workdays, app)
        workdays.tap()
        XCTAssertTrue(any["hp.heating.times.ring"].waitForExistence(timeout: 5), "the times have no ring")
        settle()
        try save(app, "heating-times-de-dark")
        app.terminate()
    }

    /// A blind in its room (window, position, buttons) and the finger drawn over a detail's history and over the energy
    /// bars, as pictures (German, light). In a scene the finger's value stays after it lifts. On iPhone and iPad.
    @MainActor
    func testBlindAndHistoryFinger() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        app.launchArguments = ["-hp-scene", "room", "-hp-room", "bedroom", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        let blind = app.buttons["hp.cover.cover.bedroom_blinds"].firstMatch
        // on the phone the blind can stand below the screen's edge (the card about the heating plan comes first), and a
        // list builds only what is on screen: wait for the page, then scroll to it
        XCTAssertTrue(waitFor(timeout: 20) { blind.exists || any["hp.heating.setup.card"].exists }, "the bedroom did not open")
        settle()
        reveal(blind, app)
        XCTAssertTrue(blind.exists, "the bedroom shows no blind")
        XCTAssertTrue(blind.label.contains("Geschlossen"), "the blind says \(blind.label)")
        settle()
        try save(app, "blind-closed-de-light")
        let open = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Öffnen: '")).firstMatch
        XCTAssertTrue(open.exists, "the blind has no button to open it")
        open.tap()
        XCTAssertTrue(waitFor { blind.label.contains("Offen") }, "the opened blind says \(blind.label)")
        settle()
        try save(app, "blind-open-de-light")
        app.terminate()

        for (room, id, name) in [("bedroom", "cover.bedroom_blinds", "bar"), ("living_room", "sensor.living_room_temperature", "line")] {
            app.launchArguments = ["-hp-scene", "room", "-hp-room", room, "-hp-detail", id, "-hp-locale", "de", "-hp-scheme", "light"]
            app.launch()
            let history = any["hp.detail.history"].firstMatch
            XCTAssertTrue(history.waitForExistence(timeout: 20), "\(id) shows no history")
            settle()
            drag(history)
            XCTAssertTrue(any["hp.scrub.bubble"].firstMatch.waitForExistence(timeout: 5), "no value under the finger in \(id)")
            settle()
            try save(app, "history-finger-\(name)-de-light")
            app.terminate()
        }

        app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        let chart = any["hp.energy.chart"].firstMatch
        XCTAssertTrue(chart.waitForExistence(timeout: 20), "the overview shows no energy chart")
        // the range first: the swipe that brings up the whole chart can push the buttons above it under the title
        let week = app.buttons["Woche"].firstMatch
        reveal(week, app)
        week.tap()
        XCTAssertTrue(waitFor { chart.label.contains("letzte 7 Tage") }, "after the tap on the week the chart says \(chart.label)")
        reveal(chart, app)
        pullClear(chart, app)
        settle()
        drag(chart)
        XCTAssertTrue(any["hp.energy.bubble"].firstMatch.waitForExistence(timeout: 5), "no value under the finger on the bars")
        settle()
        try save(app, "energy-finger-de-light")
        app.terminate()
    }

    /// The finger sideways over a chart.
    @MainActor
    private func drag(_ chart: XCUIElement) {
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.4))
            .press(forDuration: 0.05, thenDragTo: chart.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42)))
    }

    /// What a device's detail offers by its kind, as pictures, and that opening a garage door and unlocking ask first
    /// (German, light). On iPhone and iPad.
    @MainActor
    func testDetailControls() throws {
        let app = XCUIApplication()
        for (room, id, text) in [("living_room", "climate.living_room", "Ziel"), ("living_room", "light.living_room_ceiling", "Farbtemperatur"),
                                 ("living_room", "media_player.living_room_tv", "Lautstärke"), ("bedroom", "cover.bedroom_blinds", "Stopp"),
                                 ("bathroom", "humidifier.bathroom_dehumidifier", "Ziel")] {
            app.launchArguments = ["-hp-scene", "room", "-hp-room", room, "-hp-detail", id, "-hp-locale", "de", "-hp-scheme", "light"]
            app.launch()
            // the blind's tile in the room below says "Stopp: Name", its detail "Stopp"
            let words = id.hasPrefix("cover.") ? "label == %@" : "label CONTAINS %@"
            let found = app.descendants(matching: .any).matching(NSPredicate(format: words, text)).firstMatch
            XCTAssertTrue(found.waitForExistence(timeout: 20), "\(text) missing in \(id)")
            settle()
            try save(app, "detail-\(id.split(separator: ".")[0])-de-light")
            app.terminate()
        }
        for (id, action, question) in [("cover.garage_door", "Öffnen", "Öffnen"), ("lock.front_door", "Entriegeln", "Entriegeln")] {
            app.launchArguments = ["-hp-scene", "sheet", "-hp-detail", id, "-hp-locale", "de", "-hp-scheme", "light"]
            app.launch()
            let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", action)).firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 20), "\(action) missing in \(id)")
            button.tap()
            XCTAssertTrue(app.alerts.buttons[question].firstMatch.waitForExistence(timeout: 5), "\(action) did not ask")
            settle()
            try save(app, "detail-\(id.split(separator: ".")[0])-ask-de-light")
            app.alerts.buttons["Abbrechen"].firstMatch.tap()
            app.terminate()
        }
    }

    /// History and activity of a device: the time is switched, a change made here is there at once, the attributes open.
    @MainActor
    func testDetailHistory() throws {
        let app = XCUIApplication()
        func open(_ id: String) {
            app.launchArguments = ["-hp-scene", "room", "-hp-room", "living_room", "-hp-detail", id, "-hp-locale", "de", "-hp-scheme", "light"]
            app.launch()
            XCTAssertTrue(app.descendants(matching: .any)["hp.detail.range"].waitForExistence(timeout: 20), "no history in \(id)")
            drawn()
        }
        func drawn() {
            XCTAssertTrue(waitFor { !app.descendants(matching: .any)["hp.detail.history.waits"].firstMatch.exists }, "the history does not come")
        }
        open("sensor.living_room_temperature")
        try save(app, "history-sensor-de-light")
        let month = app.buttons["30D"].firstMatch
        month.tap()
        XCTAssertTrue(waitFor { month.isSelected }, "30D not chosen")
        drawn()
        try save(app, "history-sensor-30d-de-light")
        // measured values have no activity
        XCTAssertFalse(app.staticTexts["Aktivität"].exists)

        open("light.living_room_shelf")
        let toggle = app.switches["hp.detail.switch"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        let control = toggle.switches.firstMatch
        (control.exists ? control : toggle).tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Gerade eben'")).firstMatch.waitForExistence(timeout: 10), "the change is not in the history")
        try save(app, "history-light-de-light")
    }

    /// The devices page (German): the tafel, rooms as lists and as tiles, search with and without hits, the filter by room,
    /// the page of the devices without a room; then a device's window with a switch, a number, a choice and the detail of
    /// one entity on top, and the lock that asks before it unlocks. Light, dark, the largest text, the iPad also in landscape.
    @MainActor
    func testDevicesPage() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        let page = any["hp.scene.page.devices"].firstMatch
        func start(_ scheme: String = "light", _ more: [String] = []) {
            app.launchArguments = ["-hp-scene", "devices", "-hp-airfilter", "on", "-hp-locale", "de", "-hp-scheme", scheme] + more
            app.launch()
            XCTAssertTrue(page.waitForExistence(timeout: 20), "no devices page")
        }
        func device(_ id: String) -> XCUIElement { any["hp.devices.device.\(id)"].firstMatch }
        let filter = app.buttons["hp.devices.filter"].firstMatch
        let head = any["hp.device.head"].firstMatch

        // the page, the tiles and back
        start()
        let count = any["hp.devices.figure.devices"].firstMatch
        XCTAssertTrue(count.label.contains("27"), "the tafel says \(count.label)")
        settle()
        try save(app, "devices-list-de-light")
        filter.tap()
        XCTAssertTrue(app.buttons["Kacheln"].firstMatch.waitForExistence(timeout: 5), "no choice of the view")
        settle()
        try save(app, "devices-menu-de-light")
        app.buttons["Kacheln"].firstMatch.tap()
        settle()
        try save(app, "devices-tiles-de-light")
        // the living room is the last one; its tiles and rows are only there once they are near the screen
        reveal(device("dev_air_filter"), app, swipes: 16)
        filter.tap()
        app.buttons["Liste"].firstMatch.tap()
        settle()

        // one room
        let unfiltered = filter.frame
        filter.tap()
        let room = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Raum'")).firstMatch
        XCTAssertTrue(room.waitForExistence(timeout: 5), "no filter by room")
        room.tap()
        let kitchen = app.buttons["Küche"].firstMatch
        XCTAssertTrue(kitchen.waitForExistence(timeout: 5), "no kitchen to choose")
        kitchen.tap()
        XCTAssertTrue(any["hp.devices.results"].firstMatch.waitForExistence(timeout: 5), "the filter shows no results")
        XCTAssertTrue(device("dev_kt_switch").exists && !device("dev_air_filter").exists, "the filter shows the wrong room")
        settle()
        try save(app, "devices-filter-de-light")
        // the filled button stands where the plain one stood and takes taps up to its edge
        XCTAssertEqual(filter.frame.midX, unfiltered.midX, accuracy: 2, "the filter button jumps when a filter is on")
        filter.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: 18, dy: 0)).tap()
        XCTAssertTrue(room.waitForExistence(timeout: 5), "the filled filter button takes no tap at its edge")

        // without a room
        start()
        let rootBar = app.navigationBars["Geräte"].firstMatch
        let rootTop = rootBar.waitForExistence(timeout: 5) ? rootBar.frame.minY : nil
        let rest = any["hp.devices.unassigned.open"].firstMatch
        for _ in 0..<12 where !(rest.exists && rest.isHittable && rest.frame.maxY < app.frame.height - 100) { app.swipeUp() }
        rest.tap()
        XCTAssertTrue(any["hp.devices.unassigned"].firstMatch.waitForExistence(timeout: 5), "no page of the devices without a room")
        XCTAssertTrue(device("dev_alarm").waitForExistence(timeout: 5))
        settle()
        // iPad: a pushed page's bar stands where the root page's stands (iOS 27.2 once gave it the tab bar's row twice,
        // 44 pt of empty band below the tabs)
        let pushedBar = app.navigationBars["Nicht zugewiesen"].firstMatch
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCTAssertNotNil(rootTop, "no bar of the devices page")
            XCTAssertTrue(pushedBar.exists, "no bar of the page without a room")
            if let rootTop, pushedBar.exists {
                XCTAssertEqual(pushedBar.frame.minY, rootTop, accuracy: 2, "the pushed page's bar sits lower than the root page's")
            }
        }
        try save(app, "devices-unassigned-de-light")

        // search
        start()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "no search field")
        field.tap()
        field.typeText("demo_filter_rssi")
        XCTAssertTrue(waitFor { device("dev_air_filter").exists && !device("dev_kt_switch").exists }, "the search does not find an entity's device")
        settle()
        try save(app, "devices-search-de-light")
        field.typeText("x")
        XCTAssertTrue(any["hp.devices.none"].firstMatch.waitForExistence(timeout: 5), "no word about no hits")
        settle()
        try save(app, "devices-nohits-de-light")
        app.buttons["hp.devices.reset"].firstMatch.tap()
        XCTAssertTrue(page.waitForExistence(timeout: 5), "resetting does not lead back to the page")

        // a device's window
        start()
        reveal(device("dev_air_filter"), app, swipes: 16)
        device("dev_air_filter").tap()
        XCTAssertTrue(head.waitForExistence(timeout: 5), "no window")
        settle()
        try save(app, "device-window-de-light")
        func row(_ id: String) -> XCUIElement { any["hp.device.row.\(id)"].firstMatch }
        let light = row("switch.demo_filter_backlight").switches.firstMatch
        XCTAssertEqual(light.value as? String, "1")
        let inner = light.switches.firstMatch
        (inner.exists ? inner : light).tap()
        XCTAssertTrue(waitFor { light.value as? String == "0" }, "the switch does not switch")
        let choice = row("select.demo_filter_index").buttons.matching(NSPredicate(format: "value == 'PM2.5'")).firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 5), "no choice")
        choice.tap()
        app.buttons["Allergene"].firstMatch.tap()
        XCTAssertTrue(row("select.demo_filter_index").buttons.matching(NSPredicate(format: "value == 'Allergene'")).firstMatch.waitForExistence(timeout: 5),
                      "the choice does not arrive")
        let number = row("number.demo_filter_brightness").descendants(matching: .any)
        let stepper = number.matching(NSPredicate(format: "value BEGINSWITH '50'")).firstMatch
        reveal(stepper, app)
        stepper.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        XCTAssertTrue(number.matching(NSPredicate(format: "value BEGINSWITH '75'")).firstMatch.waitForExistence(timeout: 5), "the number does not change")
        settle()
        try save(app, "device-window-changed-de-light")
        // the detail of one entity on top; closing it leads back to the window
        reveal(row("sensor.demo_filter_rssi"), app)
        row("sensor.demo_filter_rssi").buttons.firstMatch.tap()
        let range = any["hp.detail.range"].firstMatch
        XCTAssertTrue(range.waitForExistence(timeout: 10), "no detail out of the window")
        settle()
        try save(app, "device-window-detail-de-light")
        app.buttons.matching(NSPredicate(format: "label == 'Schließen'")).allElementsBoundByIndex.last { $0.isHittable }?.tap()
        XCTAssertTrue(waitFor { !range.exists }, "the detail does not close")
        XCTAssertTrue(row("sensor.demo_filter_rssi").exists, "the window closed with the detail")

        // editing: a favourite, one entity hidden, then the whole device, and back through "Ausgeblendete zeigen"
        start()
        reveal(device("dev_air_filter"), app, swipes: 16)
        device("dev_air_filter").tap()
        let more = app.buttons["hp.device.more"].firstMatch, done = app.buttons["hp.device.done"].firstMatch
        func edit() {
            XCTAssertTrue(more.waitForExistence(timeout: 5), "no menu in the window")
            more.tap()
            let entry = app.buttons["Bearbeiten"].firstMatch
            XCTAssertTrue(entry.waitForExistence(timeout: 5), "nothing to edit with")
            entry.tap()
            XCTAssertTrue(done.waitForExistence(timeout: 5), "no edit mode")
        }
        func part(_ id: String, _ kind: String) -> XCUIElement {
            any["hp.device.edit.\(id)"].firstMatch.descendants(matching: .button)["hp.device.edit.\(kind)"].firstMatch
        }
        edit()
        part("switch.demo_filter_backlight", "favorite").tap()
        part("select.demo_filter_index", "hide").tap()
        XCTAssertTrue(waitFor { part("select.demo_filter_index", "hide").label.hasSuffix("einblenden") }, "hiding does not arrive")
        XCTAssertTrue(part("switch.demo_filter_backlight", "favorite").label.contains("entfernen"), "no favourite")
        settle()
        try save(app, "device-edit-de-light")
        done.tap()
        XCTAssertTrue(row("switch.demo_filter_backlight").waitForExistence(timeout: 5), "editing does not end")
        XCTAssertFalse(row("select.demo_filter_index").exists, "a hidden entity is still there")
        settle()
        try save(app, "device-edited-de-light")
        edit()
        app.buttons["hp.device.hideall"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Alle Entitäten anzeigen"].firstMatch.waitForExistence(timeout: 5), "not all are hidden")
        settle()
        try save(app, "device-edit-hidden-de-light")
        done.tap()
        XCTAssertTrue(waitFor { !head.exists && !device("dev_air_filter").exists }, "the hidden device is still there")
        filter.tap()
        let showHidden = app.buttons["Ausgeblendete zeigen"].firstMatch
        XCTAssertTrue(showHidden.waitForExistence(timeout: 5), "no way back to the hidden devices")
        settle()
        try save(app, "devices-menu-hidden-de-light")
        showHidden.tap()
        XCTAssertTrue(device("dev_air_filter").waitForExistence(timeout: 5), "the hidden device does not come back")
        settle()
        reveal(device("dev_air_filter"), app, swipes: 16)
        settle()
        try save(app, "devices-hidden-de-light")
        device("dev_air_filter").tap()
        XCTAssertTrue(done.waitForExistence(timeout: 5), "a hidden device does not open for editing")
        app.buttons["hp.device.hideall"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Alle Entitäten ausblenden"].firstMatch.waitForExistence(timeout: 5), "showing all does not arrive")
        done.tap()
        XCTAssertTrue(row("select.demo_filter_index").waitForExistence(timeout: 5), "the entities are not back")

        // the lock asks
        start()
        reveal(device("dev_ha_lock"), app, swipes: 16)
        device("dev_ha_lock").tap()
        let unlock = row("lock.front_door").buttons.matching(NSPredicate(format: "label BEGINSWITH 'Entriegeln'")).firstMatch
        XCTAssertTrue(unlock.waitForExistence(timeout: 5), "no button to unlock")
        unlock.tap()
        XCTAssertTrue(app.alerts.buttons["Entriegeln"].firstMatch.waitForExistence(timeout: 5), "unlocking did not ask")
        settle()
        try save(app, "device-window-lock-de-light")
        app.alerts.buttons["Abbrechen"].firstMatch.tap()

        for (scheme, more, name) in [("dark", [], "dark"),
                                     ("light", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"], "xxxl")] as [(String, [String], String)] {
            start(scheme, more)
            settle()
            try save(app, "devices-list-de-\(name)")
            app.swipeUp(velocity: .slow)
            settle()
            try save(app, "devices-scrolled-de-\(name)")
            if name == "xxxl", UIDevice.current.userInterfaceIdiom == .phone {
                // several rows high it must not stay over the list; pulling the page down brings it back
                let field = app.searchFields.firstMatch
                XCTAssertFalse(field.exists && field.isHittable, "the large search field stays over the list")
                for _ in 0..<4 where !(field.exists && field.isHittable) { app.swipeDown() }
                XCTAssertTrue(field.exists && field.isHittable, "the search field does not come back")
                settle()
                try save(app, "devices-pulled-de-\(name)")
            }
            for _ in 0..<40 where !(device("dev_air_filter").exists && device("dev_air_filter").isHittable) { app.swipeUp(velocity: .slow) }
            device("dev_air_filter").tap()
            XCTAssertTrue(head.waitForExistence(timeout: 5))
            settle()
            try save(app, "device-window-de-\(name)")
        }

        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        start()
        settle()
        try save(app, "devices-list-landscape-de-light")
        reveal(device("dev_air_filter"), app, swipes: 16)
        device("dev_air_filter").tap()
        XCTAssertTrue(head.waitForExistence(timeout: 5))
        settle()
        try save(app, "device-window-landscape-de-light")
    }

    /// The system page (German): the tafel with its rings, the cards, the pages behind them (all batteries, what does not
    /// answer, all changes), a battery's window with its half year and the device behind it; then with warnings, dark, with
    /// the largest text, the iPad also in landscape. The page only shows: nothing here is sent to Home Assistant.
    @MainActor
    func testSystemPage() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        let page = any["hp.scene.page.system"].firstMatch
        func start(_ demo: String = "on", _ scheme: String = "light", _ more: [String] = []) {
            app.launchArguments = ["-hp-scene", "system", "-hp-system", demo, "-hp-locale", "de", "-hp-scheme", scheme] + more
            app.launch()
            XCTAssertTrue(page.waitForExistence(timeout: 20), "no system page")
            settle()
        }
        func battery(_ id: String) -> XCUIElement { any["hp.system.battery.sensor.\(id)"].firstMatch }
        func back() { app.navigationBars.buttons.firstMatch.tap() }
        let window = any["hp.system.battery.value"].firstMatch

        start()
        XCTAssertTrue(any["hp.system.ring.cpu"].firstMatch.exists, "no ring for the processor")
        XCTAssertFalse(any["hp.system.low"].firstMatch.exists, "a weak battery in the healthy demo")
        try save(app, "system-de-light")

        // what does not answer: the room's device opens its window
        let out = any["hp.system.unavailable"].firstMatch
        reveal(out, app)
        out.tap()
        let gone = any["hp.system.unavailable.device.dev_demo_window"].firstMatch
        XCTAssertTrue(gone.waitForExistence(timeout: 5), "the device that is gone is not listed")
        settle()
        try save(app, "system-unavailable-de-light")
        any["hp.system.unavailable.integration.demo_car"].firstMatch.tap()
        XCTAssertTrue(any["hp.system.unavailable.entity.sensor.demo_car_range"].firstMatch.waitForExistence(timeout: 5), "no list of the integration")
        settle()
        try save(app, "system-integration-de-light")
        back()
        XCTAssertTrue(waitFor { gone.isHittable }, "no way back from the integration")
        gone.tap()
        XCTAssertTrue(any["hp.device.head"].firstMatch.waitForExistence(timeout: 5), "the device does not open")

        // the changes
        start()
        let activity = any["hp.activity.head"].firstMatch.buttons.firstMatch
        reveal(activity, app)
        activity.tap()
        XCTAssertTrue(any["hp.system.activity"].firstMatch.waitForExistence(timeout: 5), "no page of all changes")
        settle()
        try save(app, "system-activity-de-light")

        // the batteries: a window, its device on top and back
        start()
        let batteries = any["hp.system.batteries.head"].firstMatch.buttons.firstMatch
        reveal(batteries, app)
        reveal(battery("hallway_motion_battery"), app)
        try save(app, "system-cards-de-light")
        batteries.tap()
        XCTAssertTrue(any["hp.system.batteriesPage"].firstMatch.waitForExistence(timeout: 5), "no page of all batteries")
        XCTAssertTrue(any["hp.system.batteries.silent"].firstMatch.exists, "batteries without a value are not listed")
        settle()
        try save(app, "system-batteries-de-light")
        reveal(battery("hallway_motion_battery"), app)
        battery("hallway_motion_battery").tap()
        XCTAssertTrue(any["hp.system.battery.chart"].firstMatch.waitForExistence(timeout: 10), "no half year")
        XCTAssertTrue(any["hp.system.battery.drop"].firstMatch.exists, "the fast drop is not named")
        settle()
        try save(app, "system-battery-de-light")
        let device = any["hp.system.battery.device"].firstMatch
        reveal(device, app)
        device.tap()
        XCTAssertTrue(any["hp.device.head"].firstMatch.waitForExistence(timeout: 5), "the battery's device does not open")
        app.buttons.matching(NSPredicate(format: "label == 'Schließen'")).allElementsBoundByIndex.last { $0.isHittable }?.tap()
        XCTAssertTrue(waitFor { !any["hp.device.head"].firstMatch.exists && window.exists }, "closing the device does not lead back to the battery")
        any["hp.system.battery.head"].firstMatch.buttons.firstMatch.tap()
        XCTAssertTrue(waitFor { !window.exists }, "the battery's window does not close")

        for (demo, scheme, more, name) in [("busy", "light", [], "warning-de-light"), ("on", "dark", [], "de-dark"),
                                           ("on", "light", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"], "de-xxxl")]
            as [(String, String, [String], String)] {
            start(demo, scheme, more)
            if demo == "busy" { XCTAssertTrue(any["hp.system.low"].firstMatch.exists, "the tafel does not count the weak batteries") }
            try save(app, "system-\(name)")
            if name == "de-xxxl" {
                reveal(battery("hallway_motion_battery"), app, swipes: 16)
                try save(app, "system-cards-de-xxxl")
            }
            guard scheme == "dark" else { continue }
            reveal(battery("hallway_motion_battery"), app)
            try save(app, "system-cards-de-dark")
            battery("hallway_motion_battery").tap()
            XCTAssertTrue(any["hp.system.battery.chart"].firstMatch.waitForExistence(timeout: 10), "no half year")
            settle()
            try save(app, "system-battery-de-dark")
        }

        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        start()
        try save(app, "system-landscape-de-light")
        reveal(battery("hallway_motion_battery"), app)
        battery("hallway_motion_battery").tap()
        XCTAssertTrue(any["hp.system.battery.chart"].firstMatch.waitForExistence(timeout: 10), "no half year")
        settle()
        try save(app, "system-battery-landscape-de-light")

        // no or only two changes: the columns still end on one line (`OverviewGrid.sparse`)
        let cards = ["hp.system.tafel", "hp.activity", "hp.system.monitor", "hp.system.batteries"].map { any[$0].firstMatch }
        for orientation in [UIDeviceOrientation.landscapeLeft, .portrait] {
            XCUIDevice.shared.orientation = orientation
            for demo in ["quiet", "few"] {
                start(demo)
                XCTAssertEqual(cards[1].exists, demo == "few", "\(demo): an activity card without a change, or none with two")
                let frames = cards.filter(\.exists).map(\.frame), line = frames.map(\.maxY).max() ?? 0
                for f in frames where !frames.contains(where: { $0.minY > f.minY + 1 && $0.minX < f.maxX && $0.maxX > f.minX }) {
                    XCTAssertEqual(f.maxY, line, accuracy: 1.5, "\(demo): a column does not end on the line: \(frames)")
                }
                try save(app, "system-\(demo)-\(orientation == .portrait ? "portrait" : "landscape")-de-light")
            }
        }
    }

    /// The automations page (German): the tafel with a chosen hour, the lists by category, search and filter, all runs of
    /// the day, an automation's window with its switch. Light, dark, the largest text and the iPad in landscape. Only the
    /// demo home: nothing is switched anywhere. (No counts of runs: the demo home's day is as long as the clock says.)
    @MainActor
    func testAutomationsPage() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        let page = any["hp.scene.page.automations"].firstMatch
        func start(_ scheme: String = "light", _ more: [String] = []) {
            app.launchArguments = ["-hp-scene", "automations", "-hp-locale", "de", "-hp-scheme", scheme] + more
            app.launch()
            XCTAssertTrue(page.waitForExistence(timeout: 20), "no automations page")
        }
        func row(_ id: String) -> XCUIElement { app.buttons["hp.automations.open.automation.\(id)"].firstMatch }
        func toggle(_ element: XCUIElement) {
            let inner = element.switches.firstMatch
            (inner.exists ? inner : element).tap()
        }
        let head = any["hp.automation.head"].firstMatch

        // the head: 15 automations, 13 on, 2 off, 5 categories; an hour chosen and let go
        start()
        for (id, n) in [("total", "15"), ("active", "13"), ("disabled", "2"), ("categories", "5")] {
            let figure = any["hp.automations.figure.\(id)"].firstMatch
            XCTAssertTrue(figure.label.contains(n), "the tafel says \(figure.label)")
        }
        XCTAssertTrue(app.navigationBars.staticTexts["Automationen"].firstMatch.exists, "the bar's buttons leave no room for the title")
        settle()
        try save(app, "automations-de-light")
        let day = any["hp.automations.day"].firstMatch
        XCTAssertTrue(waitFor { (day.value as? String)?.contains("ausgeführt") == true }, "no runs of today: \(String(describing: day.value))")
        // the hour before: the running one may have no runs yet
        let hour = CGFloat(max(Calendar.current.component(.hour, from: .now) - 1, 0))
        let bar = day.coordinate(withNormalizedOffset: CGVector(dx: (hour + 0.5) / 24, dy: 0.4))
        bar.tap()
        XCTAssertTrue(waitFor { (day.value as? String)?.contains("Uhr") == true }, "a tap chooses no hour: \(String(describing: day.value))")
        settle()
        try save(app, "automations-hour-de-light")
        bar.tap()
        XCTAssertTrue(waitFor { (day.value as? String)?.hasPrefix("Heute") == true }, "a second tap does not let the hour go")

        // a switch in its row, and back
        reveal(row("security_alarm"), app)
        settle()
        try save(app, "automations-groups-de-light")
        let alarm = app.switches["hp.automations.switch.automation.security_alarm"].firstMatch
        XCTAssertEqual(alarm.value as? String, "0")
        toggle(alarm)
        XCTAssertTrue(waitFor { alarm.value as? String == "1" }, "the switch does not switch on")
        toggle(alarm)
        XCTAssertTrue(waitFor { alarm.value as? String == "0" }, "the switch does not switch off")

        // all runs of the day
        start()
        let all = any["hp.automations.activity"].firstMatch.buttons.matching(NSPredicate(format: "label CONTAINS 'Alle'")).firstMatch
        reveal(all, app)
        all.tap()
        XCTAssertTrue(any["hp.automations.all"].firstMatch.waitForExistence(timeout: 5), "no page of all runs")
        settle()
        try save(app, "automations-all-de-light")

        // one category, then a search with and without hits
        start()
        let filter = app.buttons["hp.automations.filter"].firstMatch
        // on the iPad "Bearbeiten" joins the bar once registries and categories are read, and the filter moves left:
        // measure it after that
        if app.windows.firstMatch.frame.width > 700 {
            XCTAssertTrue(any["hp.automations.edit"].firstMatch.waitForExistence(timeout: 10), "no edit button on the iPad")
        }
        XCTAssertTrue(filter.waitForExistence(timeout: 5), "no filter button")
        settle()
        let unfiltered = filter.frame
        filter.tap()
        let category = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Kategorie'")).firstMatch
        XCTAssertTrue(category.waitForExistence(timeout: 5), "no filter by category")
        settle()
        try save(app, "automations-menu-de-light")
        category.tap()
        // ("Sicherheit" is a page too, in the iPad's bar)
        let comfort = app.buttons["Komfort"].firstMatch
        XCTAssertTrue(comfort.waitForExistence(timeout: 5), "no category to choose")
        comfort.tap()
        XCTAssertTrue(any["hp.automations.results"].firstMatch.waitForExistence(timeout: 5), "the filter shows no results")
        XCTAssertTrue(row("comfort_temperature").exists && !row("morning_coffee").exists, "the filter shows the wrong category")
        settle()
        try save(app, "automations-filter-de-light")
        XCTAssertEqual(filter.frame.midX, unfiltered.midX, accuracy: 2, "the filter button jumps when a filter is on")
        start()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "no search field")
        field.tap()
        field.typeText("security_mot")
        XCTAssertTrue(waitFor { row("security_motion").exists && !row("morning_coffee").exists }, "the search does not find an entity id")
        field.typeText("x")
        XCTAssertTrue(any["hp.automations.none"].firstMatch.waitForExistence(timeout: 5), "no word about no hits")
        settle()
        try save(app, "automations-nohits-de-light")
        app.buttons["hp.automations.reset"].firstMatch.tap()
        XCTAssertTrue(page.waitForExistence(timeout: 5), "resetting does not lead back to the page")

        // an automation's window: its switch acts, the row follows
        start()
        reveal(row("security_motion"), app)
        row("security_motion").tap()
        XCTAssertTrue(head.waitForExistence(timeout: 5), "no window")
        settle()
        try save(app, "automation-window-de-light")
        // the window's switch is the last one with this identifier: the row's lies behind it or beside it
        func switches() -> [XCUIElement] {
            app.switches.matching(identifier: "hp.automations.switch.automation.security_motion").allElementsBoundByIndex
        }
        let shown = switches().last { $0.isHittable }
        XCTAssertEqual(shown?.value as? String, "1")
        shown.map(toggle)
        XCTAssertTrue(waitFor { switches().last { $0.isHittable }?.value as? String == "0" }, "the window's switch does not switch")
        switches().last { $0.isHittable }.map(toggle)
        XCTAssertTrue(waitFor { switches().last { $0.isHittable }?.value as? String == "1" }, "the window's switch does not switch back")
        app.buttons.matching(NSPredicate(format: "label == 'Schließen'")).allElementsBoundByIndex.last { $0.isHittable }?.tap()
        XCTAssertTrue(waitFor { !head.exists }, "the window does not close")

        for (scheme, more, name) in [("dark", [], "dark"),
                                     ("light", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"], "xxxl")] as [(String, [String], String)] {
            start(scheme, more)
            settle()
            try save(app, "automations-de-\(name)")
            // the card keeps the page's margin (16, iPad 20): a line that may not wrap pushes it to the screen's edge (0)
            XCTAssertGreaterThan(any["hp.automations.tafel"].firstMatch.frame.minX, 15, "the page runs to the screen's edge")
            for _ in 0..<14 where !(row("security_motion").exists && row("security_motion").isHittable) { app.swipeUp(velocity: .slow) }
            settle()
            try save(app, "automations-groups-de-\(name)")
            row("security_motion").tap()
            XCTAssertTrue(head.waitForExistence(timeout: 5), "no window")
            settle()
            try save(app, "automation-window-de-\(name)")
        }

        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        start()
        settle()
        try save(app, "automations-landscape-de-light")
        reveal(row("security_motion"), app)
        row("security_motion").tap()
        XCTAssertTrue(head.waitForExistence(timeout: 5))
        settle()
        try save(app, "automation-window-landscape-de-light")
    }

    /// Back up the page until `element` can be tapped below the title.
    @MainActor
    private func scrollUp(to element: XCUIElement, _ app: XCUIApplication) {
        for _ in 0..<12 where !(element.isHittable && element.frame.minY > 100) { app.swipeDown(velocity: .slow) }
    }

    /// A room by its name, from the bar.
    @MainActor
    private func openRoom(_ name: String, _ app: XCUIApplication) {
        let any = app.descendants(matching: .any)
        app.buttons["Räume"].firstMatch.tap()
        XCTAssertTrue(any["hp.scene.rooms"].waitForExistence(timeout: 10), "the rooms did not open")
        let room = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        reveal(room, app)
        room.tap()
        XCTAssertTrue(any["hp.scene.room"].waitForExistence(timeout: 10), "\(name) did not open")
        settle() // the page grows out of its card
    }

    /// Editing the system page (the demo user is an admin): "Bearbeiten" shows a bar on every card; a card moves one place,
    /// another one hides and stays, faded; a tap on a card opens nothing; "Fertig" shows the new page.
    /// (German, light and dark)
    @MainActor
    func testSystemPageEdit() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        app.launchArguments = ["-hp-scene", "system", "-hp-system", "on", "-hp-locale", "de", "-hp-scheme", "dark"]
        app.launch()
        try startEditing(app, scope: "hp.system", first: "system_hero", picture: "system-edit-de-dark")
        app.terminate()

        app.launchArguments = ["-hp-scene", "system", "-hp-system", "on", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        let edit = try startEditing(app, scope: "hp.system", first: "system_hero", picture: "system-edit-de-light")
        // a card is moved, not used: the tafel's note leads nowhere
        any["hp.system.unavailable"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertFalse(any["hp.system.unavailable.device.dev_demo_window"].firstMatch.waitForExistence(timeout: 2), "a tap opened a page while editing")
        // the activity one place earlier: before the tafel on the phone and with three columns, before the batteries with two
        let back = any["hp.system.edit.activity.back"].firstMatch
        reveal(back, app)
        back.tap()
        let activity = any["hp.system.edit.activity"].firstMatch, tafel = any["hp.system.edit.system_hero"].firstMatch
        if app.windows.firstMatch.frame.width <= 700 {
            XCTAssertTrue(waitFor { activity.exists && tafel.exists && activity.frame.minY < tafel.frame.minY }, "the activity did not move before the tafel")
        }
        // the batteries hidden: still there while editing, faded, the eye pressed
        let hide = any["hp.system.edit.batteries.hide"].firstMatch
        reveal(hide, app)
        hide.tap()
        XCTAssertTrue(waitFor { hide.isSelected }, "the eye is not pressed")
        XCTAssertTrue(any["hp.system.batteries"].firstMatch.exists, "a hidden card left edit mode")
        settle()
        try save(app, "system-edit-hidden-de-light")
        for _ in 0..<8 where !edit.isHittable { app.swipeDown() }
        edit.tap()
        XCTAssertTrue(waitFor { !tafel.exists }, "Fertig left the bars")
        XCTAssertTrue(waitFor { !any["hp.system.batteries"].firstMatch.exists }, "the hidden card is still shown")
        XCTAssertTrue(any["hp.activity"].firstMatch.exists && any["hp.system.tafel"].firstMatch.exists, "a card is gone")
        settle()
        try save(app, "system-edited-de-light")
        app.terminate()
    }

    /// Editing the overview (the demo user is an admin): on the phone "Bearbeiten" is in the avatar's menu, on the iPad in
    /// the bar. Every card has a bar, those without content say so; security moves before
    /// the energy, the activity hides; nothing opens or switches meanwhile; "Fertig" shows the new page. (German, light and dark)
    @MainActor
    func testOverviewEdit() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", "dark"]
        app.launch()
        try startEditing(app, scope: "hp.home", first: "hints", picture: "overview-edit-de-dark")
        app.terminate()

        app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        let edit = try startEditing(app, scope: "hp.home", first: "hints", picture: "overview-edit-de-light")
        XCTAssertTrue(app.staticTexts["Gerade weicht nichts ab."].firstMatch.exists, "the card without a notice does not say so")
        let security = any["hp.security"].firstMatch, energy = any["hp.energy"].firstMatch
        let back = any["hp.home.edit.security.back"].firstMatch
        reveal(back, app)
        // a card is moved, not used
        let garage = any["hp.security.garage"].firstMatch
        reveal(garage, app)
        garage.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertFalse(app.buttons["Öffnen: Garagentor"].firstMatch.waitForExistence(timeout: 2), "a tap opened a window while editing")
        // before the energy and the climate
        for _ in 0..<2 {
            for _ in 0..<4 where !(back.exists && back.isHittable && back.frame.minY > 120) { app.swipeDown(velocity: .slow) }
            back.tap()
            settle()
        }
        XCTAssertTrue(waitFor { security.exists && (!energy.exists || security.frame.minY < energy.frame.minY || security.frame.minX < energy.frame.minX) },
                      "security did not move before the energy")
        let hide = any["hp.home.edit.activity.hide"].firstMatch
        reveal(hide, app, swipes: 16)
        hide.tap()
        XCTAssertTrue(waitFor { hide.isSelected }, "the eye is not pressed")
        XCTAssertTrue(any["hp.activity"].firstMatch.exists, "a hidden card left edit mode")
        settle()
        try save(app, "overview-edit-hidden-de-light")
        XCTAssertFalse(any["hp.home.edit.rooms"].firstMatch.exists, "the rooms are back on the overview")
        for _ in 0..<16 where !edit.isHittable { app.swipeDown() }
        edit.tap()
        XCTAssertTrue(waitFor { !any["hp.home.edit.security"].firstMatch.exists }, "Fertig left the bars")
        for _ in 0..<10 { app.swipeDown() }
        XCTAssertTrue(waitFor { security.exists && !app.staticTexts["Gerade weicht nichts ab."].firstMatch.exists }, "an empty card stayed")
        settle()
        try save(app, "overview-edited-de-light")
        for _ in 0..<6 { app.swipeUp() }
        XCTAssertFalse(any["hp.activity"].firstMatch.exists, "the hidden card is still shown")

        // another page ends it
        for _ in 0..<10 { app.swipeDown() }
        tapEdit(app, edit)
        XCTAssertTrue(any["hp.home.edit.hints"].firstMatch.waitForExistence(timeout: 10), "edit mode does not start again")
        app.buttons["Räume"].firstMatch.tap()
        XCTAssertTrue(any["hp.scene.rooms"].waitForExistence(timeout: 10), "the rooms did not open")
        app.buttons["Übersicht"].firstMatch.tap()
        XCTAssertTrue(any["hp.scene.shell"].waitForExistence(timeout: 10), "the overview did not come back")
        XCTAssertFalse(any["hp.home.edit.hints"].firstMatch.waitForExistence(timeout: 2), "edit mode stayed on")
        app.terminate()
    }

    /// Nobody sets a card's size (F148): the bar has its arrows, the eye and the phone on the iPad, too, and the pages fix the widths.
    /// On the security page a narrow card fills the gap beside the wide ones on top, while editing the cards keep their order.
    /// (German, light)
    @MainActor
    func testCardSizesAreFixed() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        try startEditing(app, scope: "hp.home", first: "hints", picture: "card-bar-de-light")
        let pad = app.windows.firstMatch.frame.width > 700
        reveal(any["hp.home.edit.energy.mobile"].firstMatch, app)
        for name in ["S", "M", "L"] { XCTAssertFalse(app.buttons[name].firstMatch.exists, "there is a size \(name)") }
        XCTAssertFalse(any["hp.home.edit.energy.more"].firstMatch.exists, "there is a window for the size")
        if pad {
            let energy = editedWidth(any["hp.energy"].firstMatch, bar: any["hp.home.edit.energy"].firstMatch)
            XCTAssertLessThan(energy, app.windows.firstMatch.frame.width * 0.55, "the energy is wider than its column")
        }
        let phones = any["hp.home.edit.energy.mobile"].firstMatch
        phones.tap()
        XCTAssertTrue(waitFor { phones.isSelected }, "\"hide on phones\" is not pressed")
        settle()
        try save(app, "card-bar-phones-de-light")
        app.terminate()

        app.launchArguments = ["-hp-scene", "security", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        let tafel = any["hp.securityPage.security_hero"].firstMatch
        XCTAssertTrue(tafel.waitForExistence(timeout: 20), "no tafel")
        settle()
        if pad {
            // two columns that begin and end on one line
            let cards = ["security_hero", "alarm_panel", "people", "locks", "garage", "doors", "windows", "motion"]
                .map { any["hp.securityPage.\($0)"].firstMatch }.filter(\.exists).map(\.frame)
            let left = cards.filter { $0.midX < tafel.frame.maxX }, right = cards.filter { $0.midX >= tafel.frame.maxX }
            XCTAssertFalse(left.isEmpty || right.isEmpty, "the cards do not stand in two columns")
            XCTAssertEqual(left.map(\.maxY).max() ?? 0, right.map(\.maxY).max() ?? 0, accuracy: 9, "the columns do not end on one line")
        }
        try save(app, "security-filled-de-light")
        guard pad else { return app.terminate() }
        tapEdit(app, any["hp.securityPage.edit"].firstMatch)
        let alarm = any["hp.securityPage.edit.alarm_panel"].firstMatch, bar = any["hp.securityPage.edit.people"].firstMatch
        XCTAssertTrue(waitFor { alarm.exists && bar.exists && bar.frame.minY >= alarm.frame.minY - 1 }, "the cards are not in their order while editing")
        app.terminate()
    }

    /// Where a tile, chip or row stands: by its eye, at (or near) its right end.
    @MainActor
    private func placeOf(_ eye: XCUIElement) -> CGPoint { CGPoint(x: eye.frame.midX, y: eye.frame.midY) }

    /// Reading order: a row further down, or in the same row further right.
    private func isBefore(_ a: CGPoint, _ b: CGPoint) -> Bool { abs(a.y - b.y) > 20 ? a.y < b.y : a.x < b.x }

    /// Editing a room (the demo user is an admin): on the phone "Bearbeiten" is in the avatar's menu, on the iPad in the bar.
    /// Every device has an eye and does not act; a hidden one stays, pale; a light is dragged to the front of its section; the
    /// sections move with their arrows; the row on top chooses the source of the
    /// temperature; "Fertig" shows the room as it now is. (German, light and dark)
    @MainActor
    func testRoomEdit() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        app.launchArguments = ["-hp-scene", "room", "-hp-room", "living_room", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        XCTAssertTrue(any["hp.scene.room"].waitForExistence(timeout: 20), "the room did not appear")
        let edit = try startEditing(app, scope: "hp.room", first: "scene", picture: "room-edit-de-light")
        switchScheme(to: "dark")
        try save(app, "room-edit-de-dark")
        switchScheme(to: "light")

        // the source of the temperature
        let source = any["hp.room.temperature"].firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 5), "no row for the room's temperature")
        XCTAssertTrue(source.label.contains("Automatisch"), "not automatic at first: \(source.label)")
        source.tap()
        let climate = any["hp.room.temperature.climate.living_room"].firstMatch
        XCTAssertTrue(climate.waitForExistence(timeout: 10), "the thermostat is no source")
        settle()
        try save(app, "room-edit-temperature-de-light")
        climate.tap()
        XCTAssertTrue(waitFor { climate.isSelected }, "the thermostat is not chosen")
        app.buttons["Schließen"].firstMatch.tap()
        XCTAssertTrue(waitFor { source.exists && source.isHittable && !source.label.contains("Automatisch") }, "the row still says automatic")

        // a light to the front of its section, held and dragged
        let lights = ["ceiling", "floor_lamp", "shelf"].map { any["hp.room.eye.light.living_room_\($0)"].firstMatch }
        for eye in lights { reveal(eye, app) }
        settle()
        let ordered = lights.sorted { isBefore(placeOf($0), placeOf($1)) }
        let first = ordered[0], last = ordered[2]
        // its tile does not switch: the clear layer over it takes the tap
        last.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: -70, dy: 40)).tap()
        XCTAssertFalse(any["hp.detail.switch"].firstMatch.waitForExistence(timeout: 1), "a tap opened a device while editing")
        last.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: -70, dy: 40))
            .press(forDuration: 1, thenDragTo: first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: -110, dy: 40)),
                   withVelocity: .slow, thenHoldForDuration: 1)
        XCTAssertTrue(waitFor { first.exists && last.exists && isBefore(placeOf(last), placeOf(first)) }, "the light did not land at the front")
        settle()
        try save(app, "room-edit-dragged-de-light")

        // hidden it stays, until "Fertig"
        last.tap()
        XCTAssertTrue(waitFor { last.exists && last.isSelected }, "the eye is not pressed")
        settle()
        try save(app, "room-edit-hidden-de-light")

        // the lights before the scenes
        let up = any["hp.room.edit.light.back"].firstMatch
        for _ in 0..<4 where !(up.exists && up.isHittable && up.frame.minY > 120) { app.swipeDown(velocity: .slow) }
        up.tap()
        XCTAssertTrue(waitFor { any["hp.room.edit.light"].firstMatch.exists && !up.isEnabled }, "the lights are not first")
        for _ in 0..<6 where !edit.isHittable { app.swipeDown() }
        edit.tap()
        XCTAssertTrue(waitFor { !any["hp.room.edit.light"].firstMatch.exists }, "Fertig left the bars")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'hp.room.eye.'")).firstMatch.exists, "Fertig left the eyes")
        settle()
        try save(app, "room-edited-de-light")
        app.terminate()
    }

    /// Editing the overview's chips: all in rows, each with an eye; a hidden one stays, pale, and is gone after "Fertig"; one is
    /// dragged to the front. (German, light and dark)
    @MainActor
    func testChipsEdit() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        let edit = try startEditing(app, scope: "hp.home", first: "hints", picture: "chips-edit-de-light")
        let people = any["hp.chip.people.eye"].firstMatch, media = any["hp.chip.media.eye"].firstMatch, lights = any["hp.chip.lights.eye"].firstMatch
        XCTAssertTrue(media.waitForExistence(timeout: 5) && media.isHittable, "the last chip is out of sight")
        media.tap()
        XCTAssertTrue(waitFor { media.isSelected }, "the eye is not pressed")
        // by its words, left of the eye
        lights.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: -45, dy: 0))
            .press(forDuration: 1, thenDragTo: people.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: -110, dy: 0)),
                   withVelocity: .slow, thenHoldForDuration: 1)
        XCTAssertTrue(waitFor { lights.exists && people.exists && isBefore(placeOf(lights), placeOf(people)) }, "the chip did not land at the front")
        settle()
        try save(app, "chips-edit-changed-de-light")
        switchScheme(to: "dark")
        try save(app, "chips-edit-changed-de-dark")
        switchScheme(to: "light")
        edit.tap()
        XCTAssertTrue(waitFor { !people.exists }, "Fertig left the eyes")
        XCTAssertFalse(any["hp.chip.media"].firstMatch.exists, "the hidden chip is still shown")
        settle()
        try save(app, "chips-edited-de-light")
        app.terminate()
    }

    /// Settings → "Seiten": a page hidden and shown again, one dragged from "Mehr" into the bar; with five pages left the
    /// settings are in the bar themselves and the page stays open. (German, light and dark)
    @MainActor
    func testNavigationPages() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        app.launchArguments = ["-hp-scene", "settings", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        let row = any["hp.settings.row.pages"].firstMatch
        XCTAssertTrue(any["hp.scene.settings"].waitForExistence(timeout: 20) && row.waitForExistence(timeout: 10), "no row \"Seiten\" for the admin")
        reveal(row, app)
        settle()
        try save(app, "settings-list-admin-de-light")
        row.tap()
        XCTAssertTrue(any["hp.settings.page.pages"].waitForExistence(timeout: 10), "the page did not open")
        settle()
        try save(app, "settings-pages-de-light")
        switchScheme(to: "dark")
        try save(app, "settings-pages-de-dark")
        switchScheme(to: "light")
        func eye(_ page: String) -> XCUIElement { any["hp.settings.pages.\(page).eye"].firstMatch }
        XCTAssertFalse(eye("overview").exists, "the overview can be hidden")
        let bar = any["hp.settings.pages.bar"].firstMatch
        func inBar(_ page: String) -> Bool { bar.exists && any["hp.settings.pages.\(page)"].firstMatch.exists && bar.frame.contains(placeOf(any["hp.settings.pages.\(page)"].firstMatch)) }
        XCTAssertTrue(inBar("rooms") && !inBar("devices"), "the bar's pages are not on top")

        // from "Mehr" onto the bar's second page
        eye("devices").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: -120, dy: 0))
            .press(forDuration: 1, thenDragTo: eye("rooms").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).withOffset(CGVector(dx: -120, dy: 0)),
                   withVelocity: .slow, thenHoldForDuration: 1)
        XCTAssertTrue(waitFor { inBar("devices") }, "the page did not move into the bar")
        settle()
        try save(app, "settings-pages-dragged-de-light")

        // five pages left: no "Mehr"
        for page in ["automations", "energy", "security", "music", "scenes", "assistant", "system", "pool"] {
            let button = eye(page)
            if button.exists, button.isSelected { continue }
            reveal(button, app)
            button.tap()
            XCTAssertTrue(waitFor { button.exists && button.isSelected }, "\(page) is not hidden")
        }
        XCTAssertTrue(waitFor { !any["hp.settings.pages.more"].firstMatch.exists }, "\"Mehr\" is still listed")
        XCTAssertTrue(any["hp.settings.page.pages"].waitForExistence(timeout: 5), "the page closed when the settings moved into the bar")
        settle()
        try save(app, "settings-pages-few-de-light")
        app.terminate()
    }

    /// "Ausblenden", the last entry of a device's menu: the tile leaves its room. (German, light)
    @MainActor
    func testHideFromMenu() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["hp.scene.shell"].waitForExistence(timeout: 20), "overview did not appear")
        openRoom("Badezimmer", app)
        let tile = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Spiegellicht'")).firstMatch
        reveal(tile, app)
        tile.press(forDuration: 1.2)
        let hide = app.buttons["Ausblenden"].firstMatch
        XCTAssertTrue(hide.waitForExistence(timeout: 10), "the admin's menu does not offer to hide")
        settle()
        try save(app, "menu-hide-de-light")
        hide.tap()
        // a tap in the very moment the minute changes can get lost (`testFavorites`)
        if !waitFor(timeout: 3, { !hide.exists }) { hide.tap() }
        XCTAssertTrue(waitFor { !tile.exists }, "the device is still in its room")
        app.terminate()
    }

    /// Editing the security page: as on the system page, and its cards do not act meanwhile: neither a tap on "Entriegeln"
    /// nor on "Alle öffnen" asks. (German, light)
    @MainActor
    func testSecurityPageEdit() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        app.launchArguments = ["-hp-scene", "security", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        let edit = try startEditing(app, scope: "hp.securityPage", first: "security_hero", picture: "security-edit-de-light")
        if app.windows.firstMatch.frame.width > 700 {
            let tafel = editedWidth(any["hp.securityPage.security_hero"].firstMatch, bar: any["hp.securityPage.edit.security_hero"].firstMatch)
            let people = editedWidth(any["hp.securityPage.people"].firstMatch, bar: any["hp.securityPage.edit.people"].firstMatch)
            XCTAssertEqual(tafel, people, accuracy: 2, "the columns are not equally wide")
            XCTAssertLessThan(tafel, app.windows.firstMatch.frame.width * 0.55, "the tafel is wider than its column")
        }
        let unlock = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Entriegeln, ")).firstMatch
        let openAll = any["hp.securityPage.garage.openAll"].firstMatch
        for button in [unlock, openAll] {
            // the layer over the card takes the tap, so the button is there but not hittable: scroll by where it stands
            for _ in 0..<8 where !button.exists || button.frame.maxY > app.frame.height - 120 { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(button.exists, "the card is gone while editing")
            XCTAssertFalse(button.isEnabled, "\(button.label) can act while editing")
            button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 2), "\(button.label) asks while editing")
        }
        // nor what acts without asking: locking, closing, the alarm (it would do so for VoiceOver, too)
        for id in ["locks.lockAll", "garage.closeAll", "alarm.arm_away"] {
            XCTAssertFalse(any["hp.securityPage.\(id)"].firstMatch.isEnabled, "\(id) can act while editing")
        }
        let hide = any["hp.securityPage.edit.motion.hide"].firstMatch
        reveal(hide, app)
        hide.tap()
        XCTAssertTrue(waitFor { hide.isSelected }, "the eye is not pressed")
        settle()
        try save(app, "security-edit-hidden-de-light")
        for _ in 0..<10 where !edit.isHittable { app.swipeDown() }
        edit.tap()
        XCTAssertTrue(waitFor { !any["hp.securityPage.edit.security_hero"].firstMatch.exists }, "Fertig left the bars")
        for _ in 0..<8 where !openAll.isHittable { app.swipeUp() }
        XCTAssertTrue(openAll.isEnabled, "the cards stay off after Fertig")
        XCTAssertFalse(any["hp.securityPage.motion"].firstMatch.exists, "the hidden card is still shown")
        app.terminate()

        // with Sentinel its card has a bar like the others, and its cameras do not open; so does the front door
        app.launchArguments += ["-hp-nvr", "busy", "-hp-door", "on"]
        app.launch()
        try startEditing(app, scope: "hp.securityPage", first: "security_hero", picture: "security-edit-sentinel-top-de-light")
        XCTAssertTrue(any["hp.securityPage.edit.door.hide"].firstMatch.exists, "no bar above the front door")
        XCTAssertFalse(any["hp.securityPage.door.open"].firstMatch.isEnabled, "the front door can open while editing")
        let hideCameras = any["hp.securityPage.edit.nvr.hide"].firstMatch
        reveal(hideCameras, app)
        for _ in 0..<4 where hideCameras.frame.minY > app.frame.height * 0.45 { app.swipeUp(velocity: .slow) }
        let cameras = any["hp.nvr.security"].firstMatch
        XCTAssertTrue(cameras.exists, "no card of Sentinel while editing")
        settle()
        try save(app, "security-edit-sentinel-de-light")
        // a camera's picture below the bar and the card's title
        hideCameras.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: -60, dy: 130)).tap()
        settle()
        XCTAssertTrue(hideCameras.exists, "a tap on a camera leaves the page while editing")
        app.terminate()
    }

    /// Editing the scenes page: as on the system page; meanwhile no scene runs, neither by a tap nor for VoiceOver, and a
    /// heading opens no room. (German, light and dark)
    @MainActor
    func testScenesPageEdit() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        app.launchArguments = ["-hp-scene", "scenes", "-hp-locale", "de", "-hp-scheme", "dark"]
        app.launch()
        try startEditing(app, scope: "hp.scenesPage", first: "hero", picture: "scenes-edit-de-dark")
        app.terminate()

        app.launchArguments = ["-hp-scene", "scenes", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        let edit = try startEditing(app, scope: "hp.scenesPage", first: "hero", picture: "scenes-edit-de-light")
        let wide = app.windows.firstMatch.frame.width > 700
        // the layer over the card takes the tap: neither a scene nor a room's heading does anything
        let focus = app.buttons["hp.scenesPage.tile.scene.office_focus"].firstMatch, office = any["hp.scenesPage.room.office"].firstMatch
        let today = any["hp.scenesPage.figure.today"].firstMatch, before = today.label
        for button in [focus, office] {
            XCTAssertTrue(button.exists, "\(button) is gone while editing")
            XCTAssertFalse(button.isEnabled, "\(button.label) can act while editing")
            button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertFalse(any["hp.scene.room"].firstMatch.waitForExistence(timeout: 2), "a tap opened the room while editing")
        XCTAssertEqual(today.label, before, "a tap ran a scene while editing")
        // a long press lifts the card, it opens no menu
        focus.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 1.2)
        XCTAssertFalse(app.buttons["Aktivieren"].waitForExistence(timeout: 2), "a scene has its menu while editing")
        if wide {
            // the room's name is the bar's
            XCTAssertEqual(any["hp.scenesPage.edit.room_office"].firstMatch.label, "Büro")
        }
        // the kitchen before the hall
        let kitchen = any["hp.scenesPage.edit.room_kitchen"].firstMatch, hall = any["hp.scenesPage.edit.room_hallway"].firstMatch
        let back = any["hp.scenesPage.edit.room_kitchen.back"].firstMatch
        reveal(back, app)
        XCTAssertTrue(hall.exists && kitchen.exists, "the rooms have no bars")
        back.tap()
        XCTAssertTrue(waitFor { hall.exists && kitchen.exists && (kitchen.frame.minY < hall.frame.minY || kitchen.frame.minX < hall.frame.minX) },
                      "the kitchen did not move before the hall")
        // the bedroom hidden: still there while editing, faded, the eye pressed
        let hide = any["hp.scenesPage.edit.room_bedroom.hide"].firstMatch
        reveal(hide, app)
        XCTAssertEqual(hide.label, "Schlafzimmer ausblenden")
        hide.tap()
        XCTAssertTrue(waitFor { hide.isSelected }, "the eye is not pressed")
        XCTAssertTrue(any["hp.scenesPage.section.bedroom"].firstMatch.exists, "a hidden room left edit mode")
        settle()
        try save(app, "scenes-edit-hidden-de-light")
        for _ in 0..<10 where !edit.isHittable { app.swipeDown() }
        edit.tap()
        // the room next to it is on the screen, so a bedroom would be as well
        XCTAssertTrue(waitFor { !any["hp.scenesPage.edit.room_living_room"].firstMatch.exists }, "Fertig left the bars")
        XCTAssertTrue(any["hp.scenesPage.section.living_room"].firstMatch.waitForExistence(timeout: 5), "the living room is gone")
        XCTAssertTrue(waitFor { !any["hp.scenesPage.section.bedroom"].firstMatch.exists }, "the hidden room is still shown")
        // on the iPhone the page is still scrolled down: the study lies above the screen
        for _ in 0..<6 where !(focus.exists && focus.isHittable) { app.swipeDown(velocity: .slow) }
        XCTAssertTrue(focus.exists, "the study is gone after Fertig")
        XCTAssertTrue(waitFor { focus.isEnabled }, "the scenes stay off after Fertig")
        settle()
        try save(app, "scenes-edited-de-light")
        app.terminate()
    }

    /// Editing the automations page: as on the system page, with a card per category; its switches do not act meanwhile, and a
    /// search ends it. (German, light and dark)
    @MainActor
    func testAutomationsPageEdit() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        func start(_ scheme: String) {
            app.launchArguments = ["-hp-scene", "automations", "-hp-locale", "de", "-hp-scheme", scheme]
            app.launch()
        }
        start("dark")
        try startEditing(app, scope: "hp.automations", first: "hero", picture: "automations-edit-de-dark")
        app.terminate()

        start("light")
        let edit = try startEditing(app, scope: "hp.automations", first: "hero", picture: "automations-edit-de-light")
        XCTAssertFalse(app.buttons["hp.automations.filter"].firstMatch.exists, "the filter stays while editing")
        let tafel = any["hp.automations.tafel"].firstMatch, activity = any["hp.automations.activity"].firstMatch
        if app.windows.firstMatch.frame.width > 700 {
            XCTAssertTrue(tafel.frame.width > activity.frame.width * 1.5, "the head does not take the whole row")
        }
        // "Komfort" one place earlier, before "Abwesenheit"; its bar speaks of it
        let bar = any["hp.automations.edit.cat_komfort"].firstMatch, before = any["hp.automations.edit.cat_abwesenheit"].firstMatch
        let back = any["hp.automations.edit.cat_komfort.back"].firstMatch
        reveal(back, app)
        XCTAssertEqual(any["hp.automations.edit.cat_komfort.hide"].firstMatch.label, "Komfort ausblenden")
        // a card is moved, not used: neither a row nor its switch
        let row = app.buttons["hp.automations.open.automation.comfort_temperature"].firstMatch
        let toggle = app.switches["hp.automations.switch.automation.comfort_temperature"].firstMatch
        // the layer over the card takes the tap, so the row is there but not hittable: scroll by where it stands
        for _ in 0..<6 where !row.exists || row.frame.maxY > app.frame.height - 120 { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(row.exists && toggle.exists && row.frame.minY > 120 && row.frame.maxY < app.frame.height - 100, "the row is not on screen")
        XCTAssertFalse(toggle.isEnabled, "a switch can act while editing")
        let on = toggle.value as? String
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertFalse(any["hp.automation.head"].firstMatch.waitForExistence(timeout: 2), "a tap opened a window while editing")
        XCTAssertEqual(toggle.value as? String, on, "a tap switched while editing")
        if !back.isHittable { scrollUp(to: back, app) }
        back.tap()
        XCTAssertTrue(waitFor {
            guard bar.exists, before.exists else { return false }
            let a = bar.frame, b = before.frame
            return a.minY < b.minY - 1 || (abs(a.minY - b.minY) <= 1 && a.minX < b.minX)
        }, "Komfort did not move before Abwesenheit")
        // hidden: still there while editing, faded, the eye pressed
        let hide = any["hp.automations.edit.cat_komfort.hide"].firstMatch
        if !hide.isHittable { scrollUp(to: hide, app) }
        hide.tap()
        XCTAssertTrue(waitFor { hide.isSelected }, "the eye is not pressed")
        XCTAssertTrue(row.exists, "a hidden card left edit mode")
        settle()
        try save(app, "automations-edit-hidden-de-light")
        for _ in 0..<10 where !edit.isHittable { app.swipeDown() }
        edit.tap()
        XCTAssertTrue(waitFor { !any["hp.automations.edit.hero"].firstMatch.exists }, "Fertig left the bars")
        XCTAssertTrue(waitFor { !any["hp.automations.section.cat_komfort"].firstMatch.exists }, "the hidden card is still shown")
        XCTAssertTrue(tafel.exists && activity.exists, "a card is gone")
        XCTAssertTrue(app.buttons["hp.automations.filter"].firstMatch.exists, "the filter did not come back")
        settle()
        try save(app, "automations-edited-de-light")

        // a search shows its hits, also hidden cards', and is not edited
        tapEdit(app, edit)
        XCTAssertTrue(any["hp.automations.edit.hero"].firstMatch.waitForExistence(timeout: 5), "edit mode does not start again")
        for _ in 0..<4 where !app.searchFields.firstMatch.isHittable { app.swipeDown() }
        app.searchFields.firstMatch.tap()
        app.typeText("comfort_temp")
        XCTAssertTrue(waitFor { any["hp.automations.results"].firstMatch.exists && row.exists }, "the search finds nothing")
        app.searchFields.firstMatch.buttons.firstMatch.tap() // the field's ×
        XCTAssertTrue(waitFor { tafel.exists }, "clearing the search does not lead back to the page")
        XCTAssertFalse(any["hp.automations.edit.hero"].firstMatch.exists, "a search did not end editing")
        app.terminate()
    }

    /// The avatar stands in the same corner on every page, whatever else is in the bar (a filter, "⋯", the search, "Bearbeiten").
    @MainActor
    func testAvatarCorner() throws {
        let app = XCUIApplication()
        var corner: CGPoint?
        for scene in ["system", "energy", "devices", "automations", "music", "nvr", "settings", "shell"] {
            app.launchArguments = ["-hp-scene", scene, "-hp-locale", "de", "-hp-scheme", "light"]
            app.launch()
            let avatar = app.buttons["hp.avatar"].firstMatch
            XCTAssertTrue(avatar.waitForExistence(timeout: 20), "no avatar on \(scene)")
            settle()
            try save(app, "corner-\(scene)-de-light")
            let here = CGPoint(x: avatar.frame.maxX, y: avatar.frame.midY)
            XCTAssertEqual(here.x, corner?.x ?? here.x, accuracy: 1, "the avatar stands elsewhere on \(scene)")
            XCTAssertEqual(here.y, corner?.y ?? here.y, accuracy: 1, "the avatar stands higher or lower on \(scene)")
            corner = corner ?? here
        }
        // the iPad builds a page anew on its second visit: it must stand where it stood on its first
        if UIDevice.current.userInterfaceIdiom == .pad, let corner {
            let any = app.descendants(matching: .any), avatar = app.buttons["hp.avatar"].firstMatch
            for visit in 1...2 {
                app.buttons["Räume"].firstMatch.tap()
                XCTAssertTrue(any["hp.scene.rooms"].waitForExistence(timeout: 10), "the rooms did not open")
                settle()
                XCTAssertEqual(avatar.frame.midY, corner.y, accuracy: 1, "the avatar stands higher or lower on the rooms, visit \(visit)")
                app.buttons["Übersicht"].firstMatch.tap()
                XCTAssertTrue(any["hp.scene.shell"].waitForExistence(timeout: 10), "the overview did not come back")
                settle()
                XCTAssertEqual(avatar.frame.midY, corner.y, accuracy: 1, "the avatar stands higher or lower on the overview, visit \(visit)")
            }
        }
        app.terminate()
    }

    /// The iPad turned and turned back: the overview's avatar stands where the page System has it, and beside the sidebar the
    /// greeting is not covered.
    @MainActor
    func testOverviewTurned() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        defer { XCUIDevice.shared.orientation = .portrait }
        func corners(_ scene: String) throws -> [CGPoint] {
            XCUIDevice.shared.orientation = .portrait
            let app = XCUIApplication()
            app.launchArguments = ["-hp-scene", scene, "-hp-locale", "de", "-hp-scheme", "light"]
            app.launch()
            let avatar = app.buttons["hp.avatar"].firstMatch
            XCTAssertTrue(avatar.waitForExistence(timeout: 20), "no avatar on \(scene)")
            var all: [CGPoint] = []
            for (turn, to) in [("landscape", UIDeviceOrientation.landscapeLeft), ("back", .portrait)] {
                XCUIDevice.shared.orientation = to
                settle(4) // the sidebar settles after the turn
                XCTAssertTrue(avatar.waitForExistence(timeout: 10), "no avatar on \(scene), \(turn)")
                try save(app, "turned-\(turn)-\(scene)-de-light")
                all.append(CGPoint(x: avatar.frame.maxX, y: avatar.frame.midY))
                if scene == "shell", turn == "landscape" {
                    let greeting = app.staticTexts["hp.greeting"].firstMatch
                    XCTAssertTrue(greeting.exists && greeting.frame.minX > 200, "the greeting lies under the sidebar")
                }
            }
            app.terminate()
            return all
        }
        for (a, b) in zip(try corners("shell"), try corners("system")) {
            XCTAssertEqual(a.x, b.x, accuracy: 1, "the avatar stands elsewhere once turned")
            XCTAssertEqual(a.y, b.y, accuracy: 1, "the avatar stands higher or lower once turned")
        }
    }

    /// The iPad turned and turned back builds the pages anew: the open bin window and a question half typed stay.
    @MainActor
    func testTurningKeeps() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        defer { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        let bin = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'hp.waste.'")).firstMatch
        XCTAssertTrue(bin.waitForExistence(timeout: 20), "no bins")
        reveal(bin, app)
        bin.tap()
        let dates = app.staticTexts["Nächste Termine"].firstMatch
        XCTAssertTrue(dates.waitForExistence(timeout: 10), "the bin window did not open")
        for (turn, to) in [("landscape", UIDeviceOrientation.landscapeLeft), ("portrait", .portrait)] {
            XCUIDevice.shared.orientation = to
            settle(4)
            XCTAssertTrue(dates.waitForExistence(timeout: 5) && dates.isHittable, "the bin window went away in \(turn)")
            try save(app, "turned-bin-\(turn)-de-light")
        }
        app.terminate()
        app.launchArguments = ["-hp-scene", "assistant", "-hp-locale", "de", "-hp-scheme", "light", "-hp-assistant", "on"]
        app.launch()
        let input = any["hp.assistant.input"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 20), "no assistant")
        input.tap()
        input.typeText("Wie warm ist")
        XCUIDevice.shared.orientation = .landscapeLeft
        settle(4)
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        XCTAssertEqual(input.value as? String, "Wie warm ist", "the question went away")
        app.terminate()
    }

    /// Taps "Bearbeiten": in the bar, or on the phone in the avatar's menu.
    @MainActor
    private func tapEdit(_ app: XCUIApplication, _ edit: XCUIElement) {
        var button = edit
        if app.windows.firstMatch.frame.width <= 700 {
            let opener = app.buttons["hp.avatar"].firstMatch
            XCTAssertTrue(opener.waitForExistence(timeout: 20), "no menu with Bearbeiten")
            settle()
            opener.tap()
            button = app.buttons.matching(NSPredicate(format: "label == 'Bearbeiten'")).firstMatch
        }
        XCTAssertTrue(button.waitForExistence(timeout: 20), "no Bearbeiten for the admin")
        settle()
        button.tap()
    }

    /// Taps "Bearbeiten" and waits for the bars; `picture` of the page then. The button, for "Fertig".
    @MainActor @discardableResult
    private func startEditing(_ app: XCUIApplication, scope: String, first: String, picture: String) throws -> XCUIElement {
        let any = app.descendants(matching: .any)
        let edit = any["\(scope).edit"].firstMatch
        let avatar = app.buttons["hp.avatar"].firstMatch
        XCTAssertTrue(avatar.waitForExistence(timeout: 20), "no avatar")
        settle()
        let corner = avatar.frame.maxX
        tapEdit(app, edit)
        XCTAssertTrue(any["\(scope).edit.\(first)"].firstMatch.waitForExistence(timeout: 10), "edit mode shows no bars")
        XCTAssertFalse(any["\(scope).edit.\(first).back"].firstMatch.isEnabled, "the first card can move back")
        settle()
        XCTAssertEqual(avatar.frame.maxX, corner, accuracy: 1, "the avatar left its corner")
        try save(app, picture)
        return edit
    }

    /// How wide a card is while editing: from its left edge to the end of the bar above it. The bar's own frame spans only its
    /// buttons, which stand at the right end and are the same on every card (29.12.2026: three tests measured it and were red).
    @MainActor
    private func editedWidth(_ card: XCUIElement, bar: XCUIElement) -> CGFloat {
        XCTAssertTrue(card.exists && bar.exists, "no card with a bar: \(card)")
        return bar.frame.maxX - card.frame.minX
    }

    /// A long press that waits for `menu`. On a slow iPad it once arrived as a tap (24.12.2026: the light's detail opened
    /// instead of the menu): then that window is closed and the press tried again, up to three times.
    @MainActor
    private func longPress(_ element: XCUIElement, until menu: XCUIElement, _ app: XCUIApplication) {
        let sheet = app.descendants(matching: .any)["hp.scene.sheet"]
        for _ in 0..<3 {
            reveal(element, app)
            element.press(forDuration: 1.2)
            if menu.waitForExistence(timeout: 5) { return }
            if sheet.exists {
                app.buttons["Schließen"].firstMatch.tap()
                _ = waitFor(timeout: 5) { !sheet.exists }
            }
        }
    }

    /// Scrolls up until `element` can be tapped above the tab bar.
    @MainActor
    private func reveal(_ element: XCUIElement, _ app: XCUIApplication, swipes: Int = 12) {
        for _ in 0..<swipes {
            if element.exists, element.isHittable, element.frame.maxY < app.frame.height - 120 { return }
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(element.exists && element.isHittable, "\(element) cannot be reached")
    }

    /// Pulls the page down until `element` stands whole below the title: `reveal` swipes until its lower edge shows, and
    /// how far a swipe rolls differs from run to run. Held at the end, so that nothing rolls on.
    private func pullClear(_ element: XCUIElement, _ app: XCUIApplication, top: CGFloat = 140) {
        let origin = app.coordinate(withNormalizedOffset: .zero)
        for _ in 0..<4 where element.frame.minY < top {
            let far = min(top - element.frame.minY + 30, 200)
            origin.withOffset(CGVector(dx: 6, dy: app.frame.midY - 100))
                .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: 6, dy: app.frame.midY - 100 + far)), withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        XCTAssertGreaterThanOrEqual(element.frame.minY, top, "\(element) stands under the title")
    }

    /// Slides a card's strip until `chip` stands whole in it.
    private func slide(to chip: XCUIElement, in card: XCUIElement, _ app: XCUIApplication) {
        let origin = app.coordinate(withNormalizedOffset: .zero)
        // not at the very bottom, where the tab bar takes the finger; only as far as needed (a swipe would push the card's
        // picture under the title), beside the cards and held at the end, so that nothing rolls on
        for _ in 0..<4 where chip.exists && chip.frame.maxY > app.frame.height - 120 {
            let far = min(chip.frame.maxY - (app.frame.height - 120) + 30, 200)
            origin.withOffset(CGVector(dx: 6, dy: app.frame.midY + 100))
                .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: 6, dy: app.frame.midY + 100 - far)), withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        for _ in 0..<6 where chip.exists && !(chip.isHittable && chip.frame.maxX <= card.frame.maxX) {
            let y = chip.frame.midY
            origin.withOffset(CGVector(dx: card.frame.maxX - 40, dy: y))
                .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: card.frame.minX + 60, dy: y)))
        }
        XCTAssertTrue(chip.exists && chip.isHittable, "\(chip) is not in the strip")
    }

    /// Pulling the overview and the rooms down loads anew and leaves the page as it was (German, light). On iPhone and
    /// iPad. (A room has none: pulling its zoomed page down is iOS's way back.)
    @MainActor
    func testPullToRefresh() throws {
        for scene in ["shell", "rooms"] {
            let app = XCUIApplication()
            app.launchArguments = ["-hp-scene", scene, "-hp-locale", "de", "-hp-scheme", "light"]
            app.launch()
            let page = app.descendants(matching: .any)["hp.scene.\(scene)"]
            XCTAssertTrue(page.waitForExistence(timeout: 20), "\(scene) did not appear")
            settle()
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
            sleep(1) // a fixed time: the page must still be there after it (no state to wait for)
            XCTAssertTrue(page.exists, "\(scene) went away")
            app.terminate()
        }
    }

    /// The keyboard on the iPad (German, light): ⌘1 and ⌘2 change between overview and rooms, ⌘, opens the settings,
    /// ⌘R stays on the page, ⌘. closes the detail, a window and the notifications (the same action as Esc, which
    /// `typeKey` does not bring to the app in the simulator). Skipped on the phone. The pointer effects have no test:
    /// the simulator draws none, not even on iPadOS's own buttons.
    @MainActor
    func testKeyboard() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        let app = XCUIApplication()
        app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        var any = app.descendants(matching: .any)
        XCTAssertTrue(any["hp.scene.shell"].waitForExistence(timeout: 20), "overview did not appear")
        app.typeKey("2", modifierFlags: .command)
        XCTAssertTrue(any["hp.scene.rooms"].waitForExistence(timeout: 10), "⌘2 does not open the rooms")
        app.typeKey("1", modifierFlags: .command)
        XCTAssertTrue(waitFor { any["hp.scene.shell"].isHittable }, "⌘1 does not open the overview")
        app.typeKey(",", modifierFlags: .command)
        XCTAssertTrue(any["hp.scene.settings"].waitForExistence(timeout: 10), "⌘, does not open the settings")
        app.typeKey("r", modifierFlags: .command)
        XCTAssertTrue(any["hp.scene.settings"].exists, "⌘R left the page")
        app.terminate()

        // the detail beside the page, a window over it, the notifications at the avatar
        for scene in ["sheet", "chip", "notifications"] {
            app.launchArguments = ["-hp-scene", scene, "-hp-locale", "de", "-hp-scheme", "light"]
            app.launch()
            any = app.descendants(matching: .any)
            XCTAssertTrue(any["hp.scene.\(scene)"].waitForExistence(timeout: 20), "\(scene) did not appear")
            settle()
            app.typeKey(".", modifierFlags: .command)
            XCTAssertTrue(waitFor { !any["hp.scene.\(scene)"].exists }, "⌘. does not close \(scene)")
            app.terminate()
        }
    }

    /// The iPad navigation (German, light and dark). Portrait: the pages themselves in the top bar (Übersicht,
    /// Räume, …), no groups. Landscape: the sidebar with the app mark and the groups "Zuhause", "Bereiche",
    /// "System". Skipped on the phone.
    @MainActor
    func testIPadSidebar() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("iPad only") }
        defer { XCUIDevice.shared.orientation = .portrait }
        for scheme in ["light", "dark"] {
            XCUIDevice.shared.orientation = .portrait
            let app = XCUIApplication()
            app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", scheme]
            app.launch()
            let any = app.descendants(matching: .any)
            let labelled = { (text: String) in any.matching(NSPredicate(format: "label == %@", text)).firstMatch }
            XCTAssertTrue(any["hp.scene.shell"].waitForExistence(timeout: 20), "overview did not appear")
            // portrait: the pages in the bar, no groups
            for page in ["Übersicht", "Räume"] {
                XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label == %@", page)).firstMatch.waitForExistence(timeout: 10),
                              "page \(page) missing in the portrait bar")
            }
            for group in ["Zuhause", "Bereiche", "System"] {
                XCTAssertFalse(labelled(group).exists, "group \(group) shown in portrait")
            }
            settle()
            try save(app, "sidebar-de-\(scheme)")
            // landscape: the grouped sidebar with the app mark
            XCUIDevice.shared.orientation = .landscapeLeft
            settle(4) // the bar turns into the sidebar
            let toggle = app.buttons["ToggleSideBar"].firstMatch
            if !any["hp.appmark"].waitForExistence(timeout: 5), toggle.exists { toggle.tap() }
            XCTAssertTrue(any["hp.appmark"].waitForExistence(timeout: 10), "app mark missing in the sidebar")
            for group in ["Zuhause", "Bereiche", "System"] {
                XCTAssertTrue(labelled(group).waitForExistence(timeout: 5), "group \(group) missing in landscape")
            }
            settle()
            try save(app, "sidebar-landscape-de-\(scheme)")
            app.terminate()
        }
    }

    /// The page "Musik" on the demo home: head, rooms, speakers, queue, library, "Wo soll es spielen?", the whole queue,
    /// all albums, a search, and the window behind the chip "Medien". Nothing makes a sound: the demo only changes its
    /// own states.
    @MainActor
    func testMusicPage() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        for scheme in ["light", "dark"] {
            app.launchArguments = ["-hp-scene", "music", "-hp-locale", "de", "-hp-scheme", scheme]
            app.launch()
            XCTAssertTrue(any["hp.musicPage.head"].firstMatch.waitForExistence(timeout: 20), "no head")
            settle()
            try save(app, "music-de-\(scheme)")
            app.buttons["hp.musicPage.place"].firstMatch.tap()
            XCTAssertTrue(any["hp.music.places"].firstMatch.waitForExistence(timeout: 5), "no window \"Wo soll es spielen?\"")
            settle()
            try save(app, "music-place-de-\(scheme)")
            any["hp.music.places"].firstMatch.buttons.firstMatch.tap()
            XCTAssertTrue(waitFor { !any["hp.music.places"].firstMatch.exists }, "the window stays open")
            settle()
            for (name, id) in [("speakers", "hp.musicPage.players"), ("library", "hp.musicPage.shelf.album")] {
                for _ in 0..<8 where !any[id].firstMatch.isHittable { app.swipeUp(velocity: .slow) }
                settle()
                try save(app, "music-\(name)-de-\(scheme)")
            }
            app.terminate()
        }

        app.launchArguments = ["-hp-scene", "music", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        let play = app.buttons["hp.musicPage.play"].firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 20), "no play button")
        XCTAssertEqual(play.label, "Pause", "the demo's television does not play")
        play.tap()
        XCTAssertTrue(waitFor { play.label == "Wiedergabe" }, "it does not pause")
        settle()
        try save(app, "music-paused-de-light")
        play.tap()
        XCTAssertTrue(waitFor { play.label == "Pause" }, "it does not go on")

        let queue = app.buttons["hp.musicPage.queue.all"].firstMatch
        for _ in 0..<8 where !queue.isHittable { app.swipeUp(velocity: .slow) }
        queue.tap()
        XCTAssertTrue(any["hp.music.queue"].firstMatch.waitForExistence(timeout: 5), "the queue does not open")
        settle()
        try save(app, "music-queue-de-light")
        any["hp.music.queue"].firstMatch.buttons.firstMatch.tap()
        XCTAssertTrue(waitFor { !any["hp.music.queue"].firstMatch.exists }, "the queue stays open")

        let all = app.buttons["hp.musicPage.all.album"].firstMatch
        for _ in 0..<10 where !all.isHittable { app.swipeUp(velocity: .slow) }
        if all.exists {
            all.tap()
            XCTAssertTrue(app.buttons["Favoriten"].firstMatch.waitForExistence(timeout: 5), "all albums do not open")
            settle()
            try save(app, "music-albums-de-light")
            let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "hp.music.item.")).firstMatch
            first.press(forDuration: 1)
            let next = app.buttons["Als Nächstes"].firstMatch
            XCTAssertTrue(next.waitForExistence(timeout: 5), "no menu on an album")
            settle()
            try save(app, "music-menu-de-light")
            next.tap()
            XCTAssertTrue(any["hp.music.toast"].firstMatch.waitForExistence(timeout: 5), "no confirmation")
            try save(app, "music-toast-de-light")
        }
        app.terminate()

        app.launch()
        let own = app.textFields["hp.musicPage.search"].firstMatch
        let field = UIDevice.current.userInterfaceIdiom == .pad ? app.searchFields.firstMatch : own
        XCTAssertTrue(any["hp.musicPage.head"].firstMatch.waitForExistence(timeout: 20), "no head")
        for _ in 0..<10 where !field.isHittable { app.swipeUp(velocity: .slow) }
        field.tap()
        field.typeText("a")
        XCTAssertTrue(waitFor { !any["hp.musicPage.head"].firstMatch.exists }, "the search does not take the page")
        XCTAssertTrue(any.matching(NSPredicate(format: "identifier BEGINSWITH %@", "hp.musicPage.shelf.")).firstMatch.waitForExistence(timeout: 5), "nothing found")
        settle()
        try save(app, "music-search-de-light")
        app.terminate()

        app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        XCTAssertTrue(any["hp.scene.shell"].firstMatch.waitForExistence(timeout: 20), "no overview")
        let chip = app.buttons["hp.chip.media"].firstMatch
        for _ in 0..<6 where !chip.isHittable { app.scrollViews.scrollViews.firstMatch.swipeLeft(velocity: .slow) }
        chip.tap()
        XCTAssertTrue(app.buttons["hp.media.openPage"].firstMatch.waitForExistence(timeout: 5), "the window \"Medien\" does not open")
        settle()
        try save(app, "music-window-de-light")
        app.buttons["hp.media.openPage"].firstMatch.tap()
        XCTAssertTrue(any["hp.musicPage.head"].firstMatch.waitForExistence(timeout: 10), "the window does not lead to the page")
        app.terminate()

        // a speaker at rest in the head, then one that can play together with another
        app.launchArguments = ["-hp-scene", "music", "-hp-locale", "de", "-hp-scheme", "light"]
        app.launch()
        let place = app.buttons["hp.musicPage.place"].firstMatch
        XCTAssertTrue(place.waitForExistence(timeout: 20), "no head")
        func choose(_ id: String) {
            let row = app.buttons["hp.music.player.media_player.\(id)"].firstMatch
            for _ in 0..<8 where !row.isHittable { app.swipeUp(velocity: .slow) }
            row.tap()
            scrollUp(to: place, app)
        }
        choose("kitchen_speaker")
        settle()
        try save(app, "music-idle-de-light")
        choose("bedroom_speaker")
        place.tap()
        let companion = app.buttons["hp.music.place.media_player.kitchen_speaker"].firstMatch
        XCTAssertTrue(companion.waitForExistence(timeout: 5), "nothing to play together with")
        companion.tap()
        XCTAssertTrue(waitFor { companion.isSelected }, "the kitchen does not join")
        settle()
        try save(app, "music-group-de-light")
        app.terminate()

        guard UIDevice.current.userInterfaceIdiom == .pad else { return }
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        for scheme in ["light", "dark"] {
            app.launchArguments = ["-hp-scene", "music", "-hp-locale", "de", "-hp-scheme", scheme]
            app.launch()
            XCTAssertTrue(any["hp.musicPage.head"].firstMatch.waitForExistence(timeout: 20), "no head in landscape")
            settle()
            try save(app, "music-landscape-de-\(scheme)")
            app.terminate()
        }
    }

    /// The queue over the demo's own Music Assistant: a title held and dragged, one swiped away. The next title is
    /// already lined up at the player and stays where it is.
    @MainActor
    func testMusicQueue() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        func row(_ n: Int) -> XCUIElement { any["hp.music.queue.row.\(n)"].firstMatch }
        for scheme in ["dark", "light"] {
            app.launchArguments = ["-hp-scene", "music", "-hp-locale", "de", "-hp-scheme", scheme]
            app.launch()
            let queue = app.buttons["hp.musicPage.queue.all"].firstMatch
            XCTAssertTrue(any["hp.musicPage.head"].firstMatch.waitForExistence(timeout: 20), "no head")
            for _ in 0..<8 where !queue.isHittable { app.swipeUp(velocity: .slow) }
            queue.tap()
            XCTAssertTrue(row(3).waitForExistence(timeout: 5), "the queue shows no titles")
            settle()
            try save(app, "music-queue-edit-de-\(scheme)")
            if scheme == "dark" { app.terminate() }
        }
        let before = (0..<4).map { row($0).label }
        // as a finger does it: slowly, and still for a moment before it lets go
        row(3).press(forDuration: 1, thenDragTo: row(1), withVelocity: .slow, thenHoldForDuration: 1)
        XCTAssertTrue(waitFor { row(1).label == before[3] }, "the title is not where it was dragged: \((0..<5).map { row($0).label })")
        XCTAssertEqual(row(0).label, before[0], "the title that is lined up has moved")
        settle()
        try save(app, "music-queue-moved-de-light")
        row(1).swipeLeft()
        let remove = app.buttons["Entfernen"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5), "nothing behind the title")
        settle()
        try save(app, "music-queue-remove-de-light")
        remove.tap()
        XCTAssertTrue(waitFor { row(1).label == before[1] }, "the title is still there: \(row(1).label)")
        // read again from the server it is still so
        settle()
        XCTAssertEqual([row(0).label, row(1).label, row(2).label], Array(before.prefix(3)))
        app.terminate()
    }

    /// Editing the music page: its cards are only hidden, they keep their places as in the web, and nothing plays or
    /// pauses meanwhile. (German)
    @MainActor
    func testMusicEdit() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        func start(_ scheme: String) -> XCUIElement {
            app.launchArguments = ["-hp-scene", "music", "-hp-locale", "de", "-hp-scheme", scheme]
            app.launch()
            XCTAssertTrue(any["hp.musicPage.head"].firstMatch.waitForExistence(timeout: 20), "no head")
            let edit = any["hp.musicPage.edit"].firstMatch
            tapEdit(app, edit)
            XCTAssertTrue(any["hp.musicPage.edit.now_playing"].firstMatch.waitForExistence(timeout: 10), "edit mode shows no bars")
            settle()
            return edit
        }
        _ = start("dark")
        try save(app, "music-edit-de-dark")
        app.terminate()

        let edit = start("light")
        XCTAssertFalse(any["hp.musicPage.edit.now_playing.back"].firstMatch.exists, "a card can be moved")
        try save(app, "music-edit-de-light")
        // the middle of the head, where "Pause" is: nothing happens
        let play = any["hp.musicPage.play"].firstMatch
        let before = play.label
        any["hp.musicPage.head"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).tap()
        let hide = any["hp.musicPage.edit.zones.hide"].firstMatch
        reveal(hide, app)
        hide.tap()
        XCTAssertTrue(waitFor { hide.isSelected }, "the eye is not pressed")
        XCTAssertTrue(any["hp.musicPage.zones"].firstMatch.exists, "a hidden card left edit mode")
        settle()
        try save(app, "music-edit-hidden-de-light")
        reveal(any["hp.musicPage.edit.library.hide"].firstMatch, app, swipes: 12)
        settle()
        try save(app, "music-edit-library-de-light")
        for _ in 0..<12 where !edit.isHittable || !play.isHittable { app.swipeDown() }
        edit.tap()
        XCTAssertTrue(waitFor { !any["hp.musicPage.edit.now_playing"].firstMatch.exists }, "Fertig left the bars")
        XCTAssertTrue(waitFor { !any["hp.musicPage.zones"].firstMatch.exists }, "the hidden card is still shown")
        XCTAssertEqual(play.label, before, "a tap while editing paused the music")
        settle()
        try save(app, "music-edited-de-light")
        app.terminate()
    }

    /// The page "NVR" with a drawn Sentinel: tafel, cameras, events, chart and storage; a camera live, back, an event in
    /// the recording and back to live; nothing happened; no answer; not set up.
    @MainActor
    func testNvr() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        func start(_ look: String?, _ scheme: String?) {
            // on a busy Mac the wait after the turn takes longer than the full screen's buttons show
            app.launchArguments = ["-hp-scene", "nvr", "-hp-locale", "de", "-hp-buttons", "stay"] + (scheme.map { ["-hp-scheme", $0] } ?? []) + (look.map { ["-hp-nvr", $0] } ?? [])
            app.launch()
        }
        for scheme in ["light", "dark"] {
            start("busy", scheme)
            XCTAssertTrue(any["hp.nvr.tafel"].firstMatch.waitForExistence(timeout: 20), "no tafel")
            XCTAssertTrue(any["hp.nvr.state"].firstMatch.label.contains("1 Kamera offline"), any["hp.nvr.state"].firstMatch.label)
            settle()
            try save(app, "nvr-de-\(scheme)")
            let storage = any["hp.nvr.storage"].firstMatch
            for _ in 0..<8 where !storage.isHittable { app.swipeUp() }
            XCTAssertTrue(any["hp.nvr.histogram"].firstMatch.exists, "no events per hour")
            app.swipeUp()
            settle()
            try save(app, "nvr-end-de-\(scheme)")
            app.terminate()
        }
        // as on a real device: the system's own light, not one fixed by the app, which would keep the status bar black
        // over the camera page
        XCUIDevice.shared.appearance = .light
        start("busy", nil)
        let tile = any["hp.nvr.camera.1"].firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 20), "no camera tile")
        for _ in 0..<4 where !tile.isHittable { app.swipeUp() }
        tile.tap()
        let status = any["hp.nvr.cam.status"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 10), "the camera page did not open")
        XCTAssertTrue(waitFor(timeout: 25) { status.staticTexts["Live"].exists }, "no live picture")
        XCTAssertFalse(app.buttons["hp.nvr.cam.pause"].isEnabled, "live can be paused")
        // the date as low as a bar of iOS: the hidden tab bar must not keep its place below it
        if UIDevice.current.userInterfaceIdiom == .phone {
            let date = app.buttons["hp.nvr.cam.date"]
            XCTAssertTrue(date.waitForExistence(timeout: 5), "no date")
            XCTAssertLessThan(app.frame.maxY - date.frame.maxY, 40, "the date stands too far up: \(date.frame) in \(app.frame)")
        }
        try save(app, "nvr-camera-live")
        // the timeline runs into the past under the finger, and the recording with it
        let line = any["hp.nvr.timeline"].firstMatch, golive = app.buttons["hp.nvr.cam.golive"]
        XCTAssertTrue(line.waitForExistence(timeout: 5), "no timeline")
        XCTAssertTrue(any["hp.nvr.timeline.event"].firstMatch.waitForExistence(timeout: 15), "no event on the timeline")
        line.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.8)).press(forDuration: 0.05, thenDragTo: line.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.3)))
        XCTAssertTrue(waitFor(timeout: 25) { golive.exists && status.staticTexts["Wiedergabe"].exists }, "scrolling back does not play the recording")
        try save(app, "nvr-camera-timeline")
        let filter = app.buttons["hp.nvr.filter.person"]
        XCTAssertTrue(filter.isSelected, "the filter hides people from the start")
        filter.tap()
        XCTAssertTrue(waitFor { !filter.isSelected }, "the filter does nothing")
        filter.tap()
        app.buttons["hp.nvr.cam.date"].tap()
        let go = app.buttons["hp.nvr.date.go"]
        XCTAssertTrue(go.waitForExistence(timeout: 5), "no calendar")
        settle()
        try save(app, "nvr-camera-date")
        // the time opens its wheel right there
        app.buttons["hp.nvr.date.time"].tap()
        XCTAssertTrue(app.pickerWheels.firstMatch.waitForExistence(timeout: 5), "the time opens no wheel")
        settle()
        try save(app, "nvr-camera-date-time")
        // beside the open wheel (not the status bar, iOS keeps a tap there); at a point, because what lies behind it counts
        // as covered
        go.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertTrue(waitFor { !app.pickerWheels.firstMatch.exists }, "the wheel stays")
        XCTAssertTrue(go.exists, "the tap beside the wheel went through it")
        go.tap()
        XCTAssertTrue(waitFor(timeout: 25) { !go.exists && status.staticTexts["Wiedergabe"].exists }, "the date does not play")
        golive.tap()
        XCTAssertTrue(waitFor(timeout: 25) { status.staticTexts["Live"].exists }, "not live after the date")
        // upright iPads show the events beside the timeline, all others behind a tab
        let tab = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Ereignisse ('")).firstMatch
        if tab.exists { tab.tap() }
        let event = any.matching(identifier: "hp.nvr.cam.event").element(boundBy: 1)
        XCTAssertTrue(event.waitForExistence(timeout: 10), "no events")
        event.tap()
        XCTAssertTrue(waitFor(timeout: 25) { status.staticTexts["Wiedergabe"].exists }, "the event does not play")
        try save(app, "nvr-camera-recording")
        app.buttons["hp.nvr.cam.pause"].tap()
        XCTAssertTrue(waitFor { status.staticTexts["Pausiert"].exists }, "not paused")
        // an event as a clip: its range, an edge on the line, the file for the share sheet
        any.matching(identifier: "hp.nvr.cam.eventClip").element(boundBy: 1).tap()
        let clip = any["hp.nvr.clip"].firstMatch
        XCTAssertTrue(clip.waitForExistence(timeout: 5), "no clip bar")
        app.buttons["hp.nvr.clip.from"].tap()
        XCTAssertTrue(waitFor { app.buttons["hp.nvr.clip.from"].isSelected }, "the edge is not chosen")
        settle()
        try save(app, "nvr-camera-clip")
        app.buttons["hp.nvr.clip.create"].tap()
        XCTAssertTrue(app.buttons["hp.nvr.clip.share"].waitForExistence(timeout: 20), "the clip does not get ready")
        try save(app, "nvr-camera-clip-ready")
        app.buttons["hp.nvr.clip.close"].tap()
        XCTAssertTrue(waitFor { !clip.exists }, "the clip bar stays")
        // the button: it begins at the picture, and pulling the timeline sets the end at once
        app.buttons["hp.nvr.cam.clip"].tap()
        XCTAssertTrue(waitFor { app.buttons["hp.nvr.clip.to"].isSelected }, "the end is not ready to be pulled")
        XCTAssertFalse(app.buttons["hp.nvr.clip.create"].isEnabled, "a clip without a length can be made")
        settle()
        try save(app, "nvr-camera-clip-begin")
        line.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)).press(forDuration: 0.05, thenDragTo: line.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.8)))
        XCTAssertTrue(waitFor { app.buttons["hp.nvr.clip.create"].isEnabled }, "pulling the timeline sets no end")
        XCTAssertTrue(app.buttons["hp.nvr.clip.to"].isSelected, "the end is not on the line any more")
        settle()
        try save(app, "nvr-camera-clip-pulled")
        app.buttons["hp.nvr.clip.close"].tap()
        XCTAssertTrue(waitFor { !clip.exists }, "the clip bar stays")
        app.buttons["hp.nvr.cam.snapshot"].tap()
        XCTAssertTrue(any["hp.nvr.shot"].firstMatch.waitForExistence(timeout: 3), "no snapshot")
        try save(app, "nvr-camera-snapshot")
        // the iPhone turns by itself, the iPad fills the window
        app.buttons["hp.nvr.cam.full"].tap()
        let exit = app.buttons["hp.nvr.cam.exit"]
        XCTAssertTrue(exit.waitForExistence(timeout: 5), "no full screen")
        settle() // the iPhone is still turning
        try save(app, "nvr-camera-full")
        exit.tap()
        XCTAssertTrue(waitFor(timeout: 5) { !exit.exists && golive.exists }, "full screen does not end")
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        if pad {
            // turning keeps the page and its place in the recording; the clip left it playing
            XCTAssertTrue(waitFor(timeout: 25) { status.staticTexts["Wiedergabe"].exists }, "the clip does not play")
            app.buttons["hp.nvr.cam.pause"].tap()
            XCTAssertTrue(waitFor { status.staticTexts["Pausiert"].exists }, "not paused after the clip")
            XCUIDevice.shared.orientation = .landscapeLeft
            settle()
            XCTAssertTrue(status.staticTexts["Pausiert"].exists, "turning loses the place in the recording")
        }
        golive.tap()
        XCTAssertTrue(waitFor(timeout: 25) { status.staticTexts["Live"].exists }, "not live again")
        if pad {
            // the camera has the whole window: no sidebar beside it, and it is back once the page is left
            let mark = any["hp.appmark"].firstMatch
            XCTAssertTrue(waitFor { !mark.exists || mark.frame.maxX <= 0 }, "the sidebar stays beside the camera")
            settle()
            try save(app, "nvr-camera-landscape")
        }
        app.navigationBars.buttons.element(boundBy: 0).tap()
        if pad {
            XCTAssertTrue(any["hp.nvr.tafel"].firstMatch.waitForExistence(timeout: 10), "no way back in landscape")
            XCTAssertTrue(any["hp.appmark"].firstMatch.waitForExistence(timeout: 10), "the sidebar does not come back")
            settle()
            try save(app, "nvr-back-landscape")
            XCUIDevice.shared.orientation = .portrait
            settle()
        }
        XCTAssertTrue(any["hp.nvr.tafel"].firstMatch.waitForExistence(timeout: 10), "no way back")
        settle()
        try save(app, "nvr-back")
        app.terminate()
        // an event of the overview opens its recording
        start("busy", "dark")
        let first = any["hp.nvr.event"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 20), "no events on the overview")
        for _ in 0..<8 where !first.isHittable { app.swipeUp() }
        first.tap()
        XCTAssertTrue(waitFor(timeout: 30) { status.staticTexts["Wiedergabe"].exists }, "the event of the overview does not play")
        app.terminate()
        start("calm", "light")
        XCTAssertTrue(any["hp.nvr.tafel"].firstMatch.waitForExistence(timeout: 20), "no tafel")
        XCTAssertFalse(any["hp.nvr.events"].firstMatch.exists, "a strip without events")
        settle()
        try save(app, "nvr-calm-de")
        app.terminate()
        start("offline", "light")
        XCTAssertTrue(any["hp.nvr.retry"].firstMatch.waitForExistence(timeout: 30), "no way to try again")
        try save(app, "nvr-offline-de")
        app.terminate()
        start(nil, "light")
        XCTAssertTrue(any["hp.nvr.welcome"].firstMatch.waitForExistence(timeout: 20), "does not say it is not set up")
        try save(app, "nvr-not-set-up-de")
        app.terminate()
    }

    /// Cameras on the other pages: the overview's card and its notice, the security page, a ring's recording; Sentinel
    /// set up from nothing (refused, then connected), a camera given to a room and shown there.
    @MainActor
    func testCameraPlaces() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        func start(_ scene: String, _ look: String, _ scheme: String = "light", _ more: [String] = []) {
            app.launchArguments = ["-hp-scene", scene, "-hp-locale", "de", "-hp-scheme", scheme, "-hp-nvr", look] + more
            app.launch()
        }
        let camera = any["hp.nvr.cam.status"].firstMatch
        for scheme in ["light", "dark"] {
            start("shell", "busy", scheme)
            let card = any["hp.nvr.home"].firstMatch, hint = app.buttons["hp.hint.camera-not-recording"].firstMatch
            XCTAssertTrue(hint.waitForExistence(timeout: 25), "no notice about the cameras that do not record")
            XCTAssertTrue(hint.label.contains("2 Kameras") && hint.label.contains("Carport"), "wrong notice: \(hint.label)")
            settle()
            try save(app, "cameras-hint-de-\(scheme)")
            let tile = card.buttons["hp.nvr.camera.1"].firstMatch
            reveal(tile, app)
            settle()
            try save(app, "cameras-overview-de-\(scheme)")
            if scheme == "light" {
                tile.tap()
                XCTAssertTrue(camera.waitForExistence(timeout: 10), "the overview's camera did not open")
                app.navigationBars.buttons.element(boundBy: 0).tap()
                XCTAssertTrue(waitFor { tile.exists && !camera.exists }, "back does not lead to the overview")
                scrollUp(to: hint, app)
                hint.tap()
                XCTAssertTrue(any["hp.nvr.tafel"].firstMatch.waitForExistence(timeout: 15), "the notice did not open the page NVR")
            }
            app.terminate()

            start("security", "busy", scheme)
            let small = any["hp.nvr.security"].firstMatch.buttons["hp.nvr.camera.2"].firstMatch
            XCTAssertTrue(any["hp.securityPage.security_hero"].firstMatch.waitForExistence(timeout: 20), "no tafel")
            reveal(small, app)
            settle()
            try save(app, "cameras-security-de-\(scheme)")
            app.terminate()
        }

        // a ring's row opens the recording from shortly before it
        start("shell", "busy", "light", ["-hp-doorbell", "on"])
        let missed = app.buttons["hp.hint.doorbell-missed"].firstMatch
        XCTAssertTrue(missed.waitForExistence(timeout: 25), "no notice about the missed rings")
        scrollUp(to: missed, app)
        missed.tap()
        let ring = app.buttons["hp.doorbell.history.open"].firstMatch
        XCTAssertTrue(ring.waitForExistence(timeout: 15), "the rings lead nowhere")
        settle()
        try save(app, "cameras-rings-de")
        ring.tap()
        XCTAssertTrue(waitFor(timeout: 30) { camera.staticTexts["Wiedergabe"].exists }, "the ring's recording does not play")
        app.terminate()

        start("nvr", "setup")
        let begin = app.buttons["hp.nvr.setup.start"].firstMatch
        XCTAssertTrue(begin.waitForExistence(timeout: 20), "no way to set Sentinel up")
        settle()
        try save(app, "cameras-setup-start-de")
        // an admin gets to the connections, where everything is set up
        begin.tap()
        let setUp = app.buttons["hp.connections.cameras.setup"].firstMatch
        XCTAssertTrue(setUp.waitForExistence(timeout: 10), "the connections did not open")
        setUp.tap()
        let address = app.textFields["hp.nvr.setup.address"].firstMatch, connect = app.buttons["hp.nvr.setup.save"].firstMatch
        XCTAssertTrue(address.waitForExistence(timeout: 10), "the window did not open")
        XCTAssertFalse(connect.isEnabled, "an empty form can be saved")
        address.tap()
        address.typeText("https://192.0.2.7:10443")
        app.buttons["Scrypted-Konto"].firstMatch.tap()
        let user = app.textFields["hp.nvr.setup.user"].firstMatch, password = app.secureTextFields["hp.nvr.setup.password"].firstMatch
        XCTAssertTrue(user.waitForExistence(timeout: 5), "no field for the account")
        user.tap()
        user.typeText("alice")
        password.tap()
        password.typeText("falsch")
        let test = app.buttons["hp.nvr.setup.test"].firstMatch
        test.tap()
        XCTAssertTrue(waitFor { test.label.contains("Abgelehnt") }, "a wrong password is not refused: \(test.label)")
        settle()
        try save(app, "cameras-setup-refused-de")
        app.buttons["Zugriffs-Token"].firstMatch.tap()
        let token = app.secureTextFields["hp.nvr.setup.token"].firstMatch
        XCTAssertTrue(token.waitForExistence(timeout: 5), "no field for the token")
        token.tap()
        token.typeText("demo")
        test.tap()
        XCTAssertTrue(waitFor { test.label.contains("4 Kameras") }, "the test finds no cameras: \(test.label)")
        settle()
        try save(app, "cameras-setup-ok-de")
        connect.tap()
        let cameras = app.buttons["hp.connections.cameras"].firstMatch
        XCTAssertTrue(waitFor { cameras.exists && cameras.label.contains("4 Kameras") }, "saved, but not connected")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(any["hp.nvr.tafel"].firstMatch.waitForExistence(timeout: 20), "saved, but no cameras")

        app.buttons["hp.nvr.menu"].firstMatch.tap()
        app.buttons["Räume"].firstMatch.tap()
        let suggest = app.buttons["hp.nvr.rooms.suggest"].firstMatch, assign = app.buttons["hp.nvr.rooms.save"].firstMatch
        XCTAssertTrue(suggest.waitForExistence(timeout: 10), "the rooms did not open")
        XCTAssertFalse(assign.isEnabled, "nothing changed, yet it can be saved")
        suggest.tap()
        XCTAssertTrue(waitFor { assign.isEnabled }, "no room by the camera's name")
        any["hp.nvr.rooms.1"].firstMatch.tap()
        let living = app.buttons["Wohnzimmer"].firstMatch
        XCTAssertTrue(living.waitForExistence(timeout: 5), "no rooms to choose from")
        living.tap()
        settle()
        try save(app, "cameras-rooms-de")
        assign.tap()
        XCTAssertTrue(waitFor { !suggest.exists }, "the rooms were not saved")
        app.terminate()

        for scheme in ["light", "dark"] {
            start("room", "busy", scheme, ["-hp-room", "garage"])
            let tile = any["hp.scene.room"].firstMatch.buttons["hp.nvr.camera.2"].firstMatch
            XCTAssertTrue(any["hp.scene.room"].firstMatch.waitForExistence(timeout: 20), "the room did not open")
            reveal(tile, app)
            settle()
            try save(app, "cameras-room-de-\(scheme)")
            app.terminate()
        }
    }

    /// Settings → "Mitteilungen" (draft picture 6): the choices, "Klingel" with sound and quick replies, the way when iOS
    /// does not let the app notify, and the admins' part under "Verbindungen" with the devices.
    @MainActor
    func testNotificationSettings() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        let page = any["hp.settings.page.notifications"].firstMatch
        func start(_ scheme: String, _ more: [String] = []) {
            app.launchArguments = ["-hp-scene", "settings", "-hp-locale", "de", "-hp-scheme", scheme, "-hp-doorbell", "on", "-hp-sensors", "on"] + more
            app.launch()
            let row = app.buttons["hp.settings.row.notifications"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 20), "no way to the notifications")
            settle()
            row.tap()
            XCTAssertTrue(page.waitForExistence(timeout: 10), "the page did not open")
            settle()
        }
        func flip(_ id: String) {
            let s = app.switches[id].firstMatch
            XCTAssertTrue(s.waitForExistence(timeout: 10), "\(id) is missing")
            let before = s.value as? String
            s.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -40, dy: 0)).tap()
            XCTAssertTrue(waitFor { s.value as? String != before }, "\(id) did not change")
        }

        start("light")
        XCTAssertFalse(any["hp.notify.state"].exists, "something stands in the way")
        XCTAssertTrue(any["hp.notify.danger"].firstMatch.label.contains("Immer an"), "danger says \(any["hp.notify.danger"].firstMatch.label)")
        try save(app, "notifications-de-light")
        switchScheme(to: "dark")
        try save(app, "notifications-de-dark")
        switchScheme(to: "light")
        flip("hp.notify.person")
        flip("hp.notify.person")

        flip("hp.notify.live")
        flip("hp.notify.live")
        let ring = app.buttons["hp.notify.ring"].firstMatch
        XCTAssertTrue(ring.label.contains("Mit Bild"), "the doorbell's row says \(ring.label)")
        ring.tap()
        XCTAssertTrue(any["hp.notify.ring.page"].firstMatch.waitForExistence(timeout: 10), "the doorbell's page did not open")
        XCTAssertTrue(app.switches["hp.notify.reply.0"].firstMatch.exists, "no quick replies")
        settle()
        try save(app, "notifications-ring-de-light")
        app.buttons["hp.notify.ring.sound"].firstMatch.tap()
        let standard = app.buttons["Standard"].firstMatch
        XCTAssertTrue(standard.waitForExistence(timeout: 10), "the sounds did not open")
        standard.tap()
        XCTAssertTrue(waitFor { app.buttons["hp.notify.ring.sound"].firstMatch.value as? String == "Standard" }, "the sound was not taken")
        flip("hp.notify.ring.on")
        XCTAssertTrue(waitFor { !app.switches["hp.notify.ring.picture"].exists }, "a doorbell that is off still offers its picture")
        app.terminate()

        start("light", ["-hp-push", "denied"])
        XCTAssertTrue(any["hp.notify.state"].firstMatch.waitForExistence(timeout: 10), "it does not say that iOS stands in the way")
        XCTAssertFalse(app.switches["hp.notify.faults"].firstMatch.isEnabled, "a choice without effect can be made")
        try save(app, "notifications-denied-de-light")
        app.terminate()

        start("light", ["-hp-push", "unasked", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXL"])
        try save(app, "notifications-unasked-large-de-light")
        app.terminate()

        app.launchArguments = ["-hp-scene", "settings", "-hp-locale", "de", "-hp-scheme", "light", "-hp-doorbell", "on", "-hp-sensors", "on"]
        app.launch()
        let connections = app.buttons["hp.settings.row.connections"].firstMatch
        XCTAssertTrue(connections.waitForExistence(timeout: 20), "no way to the connections")
        for _ in 0..<4 where !connections.isHittable { app.swipeUp() }
        settle()
        connections.tap()
        let part = app.buttons["hp.connections.push"].firstMatch
        XCTAssertTrue(part.waitForExistence(timeout: 10), "the notifications are not among the connections")
        settle()
        part.tap()
        let device = app.buttons["hp.notify.device.demo-other"].firstMatch
        XCTAssertTrue(device.waitForExistence(timeout: 10), "no devices")
        settle()
        try save(app, "notifications-connection-de-light")
        device.tap()
        let remove = app.buttons["hp.notify.device.remove"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 10), "the device did not open")
        settle()
        try save(app, "notifications-device-de-light")
        remove.tap()
        let sure = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != %@", "Gerät entfernen", "hp.notify.device.remove")).firstMatch
        XCTAssertTrue(sure.waitForExistence(timeout: 10), "removing does not ask")
        sure.tap()
        XCTAssertTrue(waitFor { !device.exists && any["hp.notify.admin.service"].exists }, "the device is still there")
    }

    /// The notifications themselves, shown by the demo home (draft pictures 1 and 2): the banner on the home screen, held
    /// for the large view with its buttons (iPad: pulled down), and "Öffnen", which leads into the ring window.
    @MainActor
    func testNotifications() throws {
        let app = XCUIApplication()
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        // The first picture after the simulator has started takes seconds, longer than the banner stays: one goes ahead.
        _ = Self.png(XCUIScreen.main.screenshot())
        for (kind, title, button) in [("ring", "Haustür", "Öffnen"), ("leak", "Wasser", "Ich kümmere mich"), ("rain", "Regen", "Heute nicht mehr"),
                                      ("smoke", "Rauch", "Ich kümmere mich")] {
            app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", "light", "-hp-doorbell", "on", "-hp-sensors", "on", "-hp-nvr", "busy", "-hp-notify", kind]
            app.launch()
            XCTAssertTrue(app.descendants(matching: .any)["hp.scene.shell"].waitForExistence(timeout: 20), "the overview did not appear")
            // iOS asks once, at the first; the button that allows is the last one in every language. After that only the
            // time until the app has handed the notification over: it comes 6 s later, and as a banner of iOS only if the
            // app is not in front.
            let question = board.alerts.firstMatch
            if kind != "ring" {
                Thread.sleep(forTimeInterval: 3)
            } else if question.waitForExistence(timeout: 4) {
                question.buttons.element(boundBy: question.buttons.count - 1).tap()
            }
            XCUIDevice.shared.press(.home)
            let banner = board.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "NotificationShortLookView", title)).firstMatch
            // right after a start of the simulator iOS took up to 28 s to show its first one
            XCTAssertTrue(banner.waitForExistence(timeout: 45), "no notification for \(kind)")
            Thread.sleep(forTimeInterval: 0.8) // it fades in
            let shot = XCUIScreen.main.screenshot() // stored after the finger: the banner goes after some 5 s
            let action = board.buttons[button].firstMatch
            // on the iPad holding never opened it, pulling does
            if !pad { banner.press(forDuration: 2) }
            if pad || (!action.waitForExistence(timeout: 1.5) && banner.exists) {
                let from = banner.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 350)))
            }
            try keep(shot, "notification-\(kind)-de-light")
            XCTAssertTrue(action.waitForExistence(timeout: 10), "\(kind) has no \"\(button)\"")
            settle(5)
            try save(app, "notification-\(kind)-large-de-light")
            if kind == "ring" {
                action.tap()
                XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10), "the app did not open")
                XCTAssertTrue(app.descendants(matching: .any)["hp.doorbell.ring"].firstMatch.waitForExistence(timeout: 15), "the ring window did not open")
                settle()
                try save(app, "notification-ring-opened-de-light")
            }
            app.terminate()
        }
    }

    /// A tap on the notification of a message opens the notifications at that message, also at an old one that is behind
    /// "Alle 4 anzeigen", from any page.
    @MainActor
    func testMessageNotification() throws {
        let app = XCUIApplication()
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        app.launchArguments = ["-hp-scene", "scenes", "-hp-locale", "de", "-hp-scheme", "light", "-hp-notify", "message"]
        app.launch()
        let any = app.descendants(matching: .any)
        XCTAssertTrue(app.buttons["hp.avatar"].firstMatch.waitForExistence(timeout: 20), "the page did not appear")
        let question = board.alerts.firstMatch
        if question.waitForExistence(timeout: 4) { question.buttons.element(boundBy: question.buttons.count - 1).tap() }
        XCUIDevice.shared.press(.home)
        let banner = board.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "NotificationShortLookView", "Bob")).firstMatch
        XCTAssertTrue(banner.waitForExistence(timeout: 45), "no notification") // as in `testNotifications`
        banner.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10), "the app did not open")
        XCTAssertTrue(any["hp.scene.notifications"].firstMatch.waitForExistence(timeout: 10), "the notifications did not open")
        let message = any.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "hp.message", "Licht im Flur")).firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 10), "the message is not in the list")
        settle() // while the list still rolls, asking for `isHittable` fails instead of answering no
        XCTAssertTrue(waitFor { message.isHittable }, "the message is not in sight")
        XCTAssertTrue(any["hp.scene.notifications"].firstMatch.buttons.firstMatch.isHittable, "the window's × is not in sight")
        try save(app, "notification-message-opened-de-light")
        app.terminate()
    }

    /// The cards for the oven and the garage door: in the Dynamic Island (iPhone), held, and on the Lock Screen, which lies
    /// behind the notifications pulled down from the top. "Schließen" there closes the door without opening the app.
    @MainActor
    func testLiveCards() throws {
        let app = XCUIApplication()
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let phone = UIDevice.current.userInterfaceIdiom == .phone
        func labelled(_ text: String) -> XCUIElement {
            board.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        }
        for (live, words, scheme) in [("heating", "Heizt vor", "light"), ("ready", "Vorgeheizt", "light"), ("open", "Offen", "dark"), ("closed", "Geschlossen", "dark"),
                                      ("both", "Offen", "light")] {
            app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", scheme, "-hp-live", live]
            app.launch()
            XCTAssertTrue(app.descendants(matching: .any)["hp.scene.shell"].waitForExistence(timeout: 20), "the overview did not appear")
            Thread.sleep(forTimeInterval: 2)
            XCUIDevice.shared.press(.home)
            // the very first card takes iOS longer, the Dynamic Island was still empty after 2 s
            Thread.sleep(forTimeInterval: live == "heating" ? 6 : 2)
            let top = board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: 30))
            if phone, live != "closed" {
                try save(app, "live-\(live)-island-de")
                if live != "both" {
                    top.press(forDuration: 1.2)
                    Thread.sleep(forTimeInterval: 1)
                    try save(app, "live-\(live)-island-large-de")
                    // beside it: it folds up again
                    board.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)).tap()
                    Thread.sleep(forTimeInterval: 1)
                    XCUIDevice.shared.press(.home)
                }
            }
            board.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0)).press(forDuration: 0.05, thenDragTo: board.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.8)))
            XCTAssertTrue(labelled(words).waitForExistence(timeout: 10), "\(live): no card")
            // iOS asks once below the first card whether the app may go on with them
            for allow in ["Immer erlauben", "Always Allow", "Erlauben", "Allow"] where board.buttons[allow].firstMatch.exists { board.buttons[allow].firstMatch.tap() }
            settle()
            try save(app, "live-\(live)-de")
            if live == "open" {
                let close = board.buttons["Schließen"].firstMatch
                XCTAssertTrue(close.exists, "the card has no button")
                close.tap()
                XCTAssertTrue(labelled("Geschlossen").waitForExistence(timeout: 15), "the door did not close")
                XCTAssertFalse(app.state == .runningForeground, "the button opened the app")
                settle()
                try save(app, "live-open-pressed-de")
            }
            XCUIDevice.shared.press(.home)
            app.terminate()
        }
    }

    /// "Verbindungen" in the settings, for admins: everything connected, one part missing, the switch for the whole house,
    /// each part's page and the window for a Music Assistant of one's own.
    @MainActor
    func testConnections() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        let head = any["hp.connections.head"].firstMatch
        func start(_ scheme: String, _ more: [String]) {
            app.launchArguments = ["-hp-scene", "settings", "-hp-locale", "de", "-hp-scheme", scheme] + more
            app.launch()
            let row = app.buttons["hp.settings.row.connections"].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 20), "no way to the connections")
            for _ in 0..<4 where !row.isHittable { app.swipeUp() }
            settle()
        }
        func open() {
            app.buttons["hp.settings.row.connections"].firstMatch.tap()
            XCTAssertTrue(head.waitForExistence(timeout: 10), "the connections did not open")
        }
        func back() { app.navigationBars.buttons.firstMatch.tap() }
        let all = ["-hp-managed", "on", "-hp-nvr", "busy", "-hp-assistant", "on"]

        for scheme in ["light", "dark"] {
            start(scheme, all)
            XCTAssertTrue(waitFor { app.buttons["hp.settings.row.connections"].firstMatch.label.contains("Alle aktiv") }, "the row does not say how they are")
            try save(app, "connections-settings-de-\(scheme)")
            open()
            XCTAssertTrue(waitFor { head.label.contains("Alles verbunden") }, "the head says \(head.label)")
            settle()
            try save(app, "connections-de-\(scheme)")
            if scheme == "light" { app.terminate() }
        }
        let share = app.switches["hp.connections.share"].firstMatch
        XCTAssertTrue(share.exists, "an admin cannot share the connections")
        let before = share.value as? String
        for tap in 1...2 {
            // the element is the whole row with its label; only the switch at its right end (64 pt) takes a tap
            share.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -32, dy: 0)).tap()
            XCTAssertTrue(waitFor { (share.value as? String == before) == (tap == 2) && share.isEnabled },
                          "tap \(tap) was not saved: value \(share.value ?? "-"), enabled \(share.isEnabled), problem \(any["hp.connections.share.problem"].exists)")
        }
        for part in ["home", "cameras", "music", "assistant"] {
            app.buttons["hp.connections.\(part)"].firstMatch.tap()
            let tafel = any["hp.connections.tafel"].firstMatch
            XCTAssertTrue(tafel.waitForExistence(timeout: 10), "no page for \(part)")
            XCTAssertTrue(tafel.label.contains("Verbunden"), "\(part) says \(tafel.label)")
            settle()
            try save(app, "connections-\(part)-de-dark")
            if part == "music" {
                app.buttons["hp.connections.change"].firstMatch.tap()
                let address = app.textFields["hp.music.setup.address"].firstMatch
                XCTAssertTrue(address.waitForExistence(timeout: 10), "the window did not open")
                XCTAssertFalse(app.buttons["hp.music.setup.save"].firstMatch.isEnabled, "an empty form can be saved")
                settle()
                try save(app, "connections-music-own-de-dark")
                app.buttons["Schließen"].firstMatch.tap()
                XCTAssertTrue(waitFor { !address.exists }, "the window did not close")
            }
            back()
            XCTAssertTrue(head.waitForExistence(timeout: 10), "no way back from \(part)")
        }
        app.terminate()

        // Sentinel is not set up yet: its line is dotted and only it has a button
        for (scheme, more) in [("light", []), ("dark", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXL"])] {
            start(scheme, ["-hp-managed", "on", "-hp-nvr", "setup", "-hp-assistant", "on"] + more)
            open()
            XCTAssertTrue(app.buttons["hp.connections.cameras.setup"].firstMatch.waitForExistence(timeout: 10), "nothing to set the cameras up")
            XCTAssertFalse(app.buttons["hp.connections.music.setup"].firstMatch.exists, "the music connects by itself")
            XCTAssertTrue(waitFor { !head.label.contains("Verbinde") }, "the head says \(head.label)")
            settle()
            try save(app, more.isEmpty ? "connections-missing-de-light" : "connections-missing-large-de-dark")
            if !more.isEmpty {
                // the rows, at the largest text
                app.swipeUp(velocity: .slow)
                settle()
                try save(app, "connections-missing-large-rows-de-dark")
            }
            app.terminate()
        }
    }

    /// Opens a page of the settings list.
    @MainActor
    private func openSettings(_ page: String, _ app: XCUIApplication, scheme: String = "light", _ more: [String] = []) {
        app.launchArguments = ["-hp-scene", "settings", "-hp-locale", "de", "-hp-scheme", scheme] + more
        app.launch()
        let row = app.buttons["hp.settings.row.\(page)"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "no row \"\(page)\" for the admin")
        reveal(row, app)
        settle()
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["hp.settings.page.\(page)"].waitForExistence(timeout: 10), "the page \"\(page)\" did not open")
        settle()
    }

    /// Back from a page inside a settings page: the bar's button on the iPhone, the column's own on the iPad.
    @MainActor
    private func settingsBack(_ app: XCUIApplication) {
        let own = app.buttons["hp.settings.back"].firstMatch
        (own.exists ? own : app.navigationBars.buttons.element(boundBy: 0)).tap()
    }

    /// Settings → "Räume" and "Geräte", for admins: a room hidden and one dragged; the search over all devices, a room's
    /// devices, one hidden, one renamed and made a favourite. (German, light and dark)
    @MainActor
    func testManageRoomsAndDevices() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        openSettings("rooms", app)
        func eye(_ id: String) -> XCUIElement { any["hp.manage.room.\(id).eye"].firstMatch }
        reveal(eye("garage"), app)
        eye("garage").tap()
        XCTAssertTrue(waitFor { any["hp.manage.rooms.hidden"].firstMatch.exists && eye("garage").isSelected }, "the garage is not hidden")
        app.swipeDown()
        settle()
        try save(app, "manage-rooms-de-light")
        switchScheme(to: "dark")
        try save(app, "manage-rooms-de-dark")
        switchScheme(to: "light")
        func above(_ a: String, _ b: String) -> Bool { isBefore(placeOf(eye(a)), placeOf(eye(b))) }
        let ids = ["living_room", "kitchen", "bedroom", "office", "bathroom", "hallway"].filter { eye($0).exists && eye($0).isHittable }.sorted(by: above)
        XCTAssertGreaterThan(ids.count, 2, "too few rooms to drag")
        eye(ids[2]).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: -140, dy: 0))
            .press(forDuration: 1, thenDragTo: eye(ids[0]).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).withOffset(CGVector(dx: -140, dy: 0)),
                   withVelocity: .slow, thenHoldForDuration: 1)
        XCTAssertTrue(waitFor { above(ids[2], ids[1]) }, "the room did not move up")
        app.terminate()

        openSettings("devices", app)
        try save(app, "manage-devices-de-light")
        let search = app.textFields["hp.manage.devices.search"].firstMatch
        XCTAssertTrue(search.exists, "no search")
        search.tap()
        search.typeText("climate.")
        XCTAssertTrue(any["hp.manage.device.climate.bedroom"].firstMatch.waitForExistence(timeout: 10), "the search does not find an id")
        settle()
        try save(app, "manage-devices-search-de-light")
        app.buttons["Suche beenden"].firstMatch.tap()
        search.typeText("xyzxyz")
        XCTAssertTrue(any["hp.manage.devices.none"].firstMatch.waitForExistence(timeout: 10), "no 'Nichts gefunden'")
        app.buttons["Suche beenden"].firstMatch.tap()
        search.typeText("\n") // the keyboard goes

        let room = any["hp.manage.devices.room.living_room"].firstMatch
        reveal(room, app)
        room.tap()
        XCTAssertTrue(any["hp.manage.devices.page.room.living_room"].waitForExistence(timeout: 10), "the room's devices did not open")
        let device = "light.living_room_floor_lamp"
        let own = any["hp.manage.device.\(device).eye"].firstMatch
        reveal(own, app)
        own.tap()
        // it moves to "Ausgeblendet" at the end of the list, whose rows exist only while they are seen
        XCTAssertTrue(waitFor { !own.exists || own.isSelected }, "the device is not hidden")
        reveal(own, app)
        XCTAssertTrue(own.isSelected, "the device is not hidden")
        settle()
        try save(app, "manage-room-devices-de-light")
        switchScheme(to: "dark")
        try save(app, "manage-room-devices-de-dark")
        switchScheme(to: "light")

        // the window: another name, a favourite, shown again
        reveal(own, app)
        own.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: -140, dy: 0)).tap()
        let name = app.textFields["hp.manage.edit.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10), "the window did not open")
        for id in ["favorite", "show"] {
            let toggle = app.switches["hp.manage.edit.\(id)"].firstMatch
            XCTAssertEqual(toggle.value as? String, "0", "\(id) is on already")
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap() // the track, at the row's end
            XCTAssertTrue(waitFor { toggle.value as? String == "1" }, "\(id) did not switch")
        }
        settle()
        try save(app, "manage-device-de-light")
        switchScheme(to: "dark")
        try save(app, "manage-device-de-dark")
        switchScheme(to: "light")
        app.buttons["Eigenen Namen löschen"].firstMatch.tap()
        name.typeText("Leselampe")
        let done = app.buttons["hp.manage.edit.save"].firstMatch
        done.tap()
        XCTAssertTrue(waitFor { !name.exists }, "the window did not close")
        for _ in 0..<8 where !(own.exists && own.isHittable && !own.isSelected) { app.swipeDown(velocity: .slow) } // back among the shown
        XCTAssertTrue(waitFor { own.exists && !own.isSelected }, "the device is still hidden")
        XCTAssertTrue(app.staticTexts["Leselampe"].firstMatch.exists || any.matching(NSPredicate(format: "label CONTAINS 'Leselampe'")).firstMatch.exists, "the new name does not show")
        settle()
        try save(app, "manage-room-devices-renamed-de-light")
        settingsBack(app)
        XCTAssertTrue(any["hp.settings.page.devices"].waitForExistence(timeout: 10), "no way back to the devices")
        app.terminate()
    }

    /// Settings → "Einstellungen für alle", for admins: switched on after a question; a backup says what it would change,
    /// is loaded and taken back. (German, light and dark)
    @MainActor
    func testManageEveryone() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        openSettings("everyone", app)
        let head = any["hp.manage.all.head"].firstMatch
        try save(app, "manage-everyone-off-de-light")
        app.buttons["hp.manage.all.activate"].firstMatch.tap()
        let ok = app.buttons["hp.manage.activate.ok"].firstMatch
        XCTAssertTrue(ok.waitForExistence(timeout: 10), "switching on does not ask")
        settle()
        try save(app, "manage-everyone-ask-de-light")
        ok.tap()
        XCTAssertTrue(waitFor { !ok.exists && head.staticTexts["Gilt für alle"].exists }, "the settings do not hold for everybody")
        XCTAssertFalse(app.buttons["hp.manage.all.activate"].exists, "it can be switched on twice")
        app.terminate()

        openSettings("everyone", app, ["-hp-managed", "on", "-hp-backup", "sample"])
        try save(app, "manage-everyone-de-light")
        switchScheme(to: "dark")
        try save(app, "manage-everyone-de-dark")
        switchScheme(to: "light")
        let defaults = app.buttons["hp.manage.all.defaults"].firstMatch
        reveal(defaults, app)
        defaults.tap()
        XCTAssertTrue(waitFor { defaults.label.contains("Vorgabe aktualisiert") }, "the defaults were not saved: \(defaults.label)")
        let load = app.buttons["hp.manage.backup.load"].firstMatch
        reveal(load, app)
        load.tap()
        let sure = app.buttons["hp.manage.load.ok"].firstMatch
        XCTAssertTrue(sure.waitForExistence(timeout: 10), "the backup does not say what it changes")
        settle()
        try save(app, "manage-backup-ask-de-light")
        switchScheme(to: "dark")
        try save(app, "manage-backup-ask-de-dark")
        switchScheme(to: "light")
        sure.tap()
        let undo = app.buttons["hp.manage.backup.undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 10), "no way back after loading")
        reveal(undo, app)
        settle()
        try save(app, "manage-backup-loaded-de-light")
        undo.tap()
        XCTAssertTrue(waitFor { !undo.exists && any["hp.manage.backup.note"].firstMatch.exists }, "the backup was not taken back")
        app.terminate()
    }

    /// Settings → "Name und Farbe", for admins: another name, colour and symbol, which the small window and the app take on
    /// at once. (German, light and dark)
    @MainActor
    func testManageLook() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        openSettings("look", app)
        try save(app, "manage-look-de-light")
        let blue = app.buttons["hp.manage.look.color.blue"].firstMatch, star = app.buttons["hp.manage.look.symbol.star"].firstMatch
        reveal(blue, app)
        blue.tap()
        XCTAssertTrue(waitFor { blue.isSelected }, "the colour was not taken")
        reveal(star, app)
        star.tap()
        XCTAssertTrue(waitFor { star.isSelected }, "the symbol was not taken")
        app.swipeDown()
        let name = app.textFields["hp.manage.look.name"].firstMatch
        name.tap()
        if app.buttons["Eigenen Namen löschen"].firstMatch.exists { app.buttons["Eigenen Namen löschen"].firstMatch.tap() }
        name.typeText("Zuhause\n")
        settle()
        try save(app, "manage-look-chosen-de-light")
        switchScheme(to: "dark")
        try save(app, "manage-look-chosen-de-dark")
        if UIDevice.current.userInterfaceIdiom == .phone {
            app.navigationBars.buttons.element(boundBy: 0).tap()
        }
        XCTAssertTrue(waitFor { any["hp.settings.row.look"].firstMatch.label.contains("Zuhause") }, "the list does not say the new name")
        app.terminate()
    }

    /// A doorbell that is off while its speakers go on ringing says so, also when the page is opened again, and "Ausschalten"
    /// there ends it.
    @MainActor
    func testDoorbellKeepsRinging() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        func isOn(_ id: String) -> Bool { app.switches[id].firstMatch.value as? String == "1" }
        /// only the track switches, not the words beside it
        func flip(_ id: String) {
            app.switches[id].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5)).withOffset(CGVector(dx: -42, dy: 0)).tap()
        }
        openSettings("doorbell", app, ["-hp-doorbell", "stuck", "-hp-nvr", "busy"])
        let speaker = app.switches.matching(NSPredicate(format: "identifier BEGINSWITH 'hp.settings.doorbell.speaker.'")).firstMatch
        let status = any["hp.settings.doorbell.speakerStatus"].firstMatch, off = app.buttons["hp.settings.doorbell.setup"].firstMatch
        reveal(speaker, app)
        let id = speaker.identifier
        flip(id)
        XCTAssertTrue(waitFor(timeout: 20) { isOn(id) && status.exists && status.label.hasPrefix("In Home Assistant eingerichtet") }, "the speaker was not set up")
        let bell = "hp.settings.doorbell.enabled"
        for _ in 0..<12 where !app.switches[bell].firstMatch.isHittable { app.swipeDown(velocity: .slow) }
        settle()
        flip(bell)
        XCTAssertTrue(waitFor(timeout: 20) { !isOn(bell) && off.exists && status.label.hasPrefix("Hier klingelt es: Lautsprecher\nHome Assistant") },
                      "nothing says that the speakers go on ringing: \(status.exists ? status.label : "no status")")
        settle()
        try save(app, "doorbell-keeps-ringing-failed-de")

        openAgain("doorbell", app)
        XCTAssertTrue(waitFor(timeout: 20) { off.exists }, "the page forgot it")
        XCTAssertEqual(off.label, "Ausschalten")
        XCTAssertEqual(status.label, "Hier klingelt es: Lautsprecher")
        settle()
        try save(app, "doorbell-keeps-ringing-de-light")
        off.tap()
        XCTAssertTrue(waitFor(timeout: 20) { !off.exists && !status.exists }, "the message stayed")
        XCTAssertFalse(isOn(bell), "the doorbell is on again")
        app.terminate()

        // the same with the doorbell on and its last speaker switched off
        openSettings("doorbell", app, ["-hp-doorbell", "stuck", "-hp-nvr", "busy"])
        reveal(speaker, app)
        flip(id)
        XCTAssertTrue(waitFor(timeout: 20) { isOn(id) && status.exists && status.label.hasPrefix("In Home Assistant eingerichtet") }, "the speaker was not set up")
        settle()
        flip(id)
        XCTAssertTrue(waitFor(timeout: 20) { !isOn(id) && off.exists && off.label == "Ausschalten" && status.label.hasPrefix("Hier klingelt es: Lautsprecher\n") },
                      "nothing says that the speaker goes on ringing: \(status.exists ? status.label : "no status")")
        reveal(off, app)
        settle()
        try save(app, "doorbell-speaker-keeps-ringing-de")
        off.tap()
        XCTAssertTrue(waitFor(timeout: 20) { !off.exists }, "the message stayed")
        app.terminate()
    }

    /// Leaves a settings page and opens it again: on the iPad through another row of the column beside it.
    @MainActor
    private func openAgain(_ page: String, _ app: XCUIApplication) {
        let any = app.descendants(matching: .any), row = any["hp.settings.row.\(page)"].firstMatch
        if UIDevice.current.userInterfaceIdiom == .pad {
            any["hp.settings.row.device"].firstMatch.tap()
        } else {
            settingsBack(app)
        }
        XCTAssertTrue(waitFor { !any["hp.settings.page.\(page)"].firstMatch.exists && row.isHittable }, "the page \"\(page)\" stayed")
        row.tap()
        XCTAssertTrue(any["hp.settings.page.\(page)"].firstMatch.waitForExistence(timeout: 10))
    }

    /// The icon on the Home Screen follows colour and symbol, once the choice has rested; iOS says so in its own message.
    /// At the end the standard icon is back, so that no other test meets the message.
    @MainActor
    func testHomeIcon() throws {
        let app = XCUIApplication(), home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        /// iOS's message, whichever process shows it
        func confirm(_ what: String) {
            let here = app.alerts.firstMatch, there = home.alerts.firstMatch
            XCTAssertTrue(waitFor(timeout: 20) { here.exists || there.exists }, "iOS does not say that \(what)")
            (here.exists ? here : there).buttons.firstMatch.tap()
            // a tap while the message is still leaving can be lost
            XCTAssertTrue(waitFor { !here.exists && !there.exists }, "the message that \(what) stays")
            settle()
        }
        func choose(_ button: XCUIElement, _ what: String) {
            reveal(button, app)
            button.tap()
            XCTAssertTrue(waitFor(timeout: 5) { button.isSelected }, "\(what) was not taken")
        }
        openSettings("look", app, ["-hp-icon", "follow"])
        let blue = app.buttons["hp.manage.look.color.blue"].firstMatch, pulse = app.buttons["hp.manage.look.symbol.pulse"].firstMatch
        // each tap rests on its own here: a second one right behind it would meet the message of the first
        choose(blue, "blue")
        confirm("the icon is blue")
        choose(pulse, "the pulse")
        confirm("the icon is the pulse")
        XCTAssertTrue(blue.isSelected && pulse.isSelected, "the choice was not taken")
        settle()
        try save(app, "home-icon-page-de-light")
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(home.icons["HAPulse"].firstMatch.waitForExistence(timeout: 10), "no icon on the Home Screen")
        settle()
        try save(app, "home-icon-de-light")
        app.activate()
        let orange = app.buttons["hp.manage.look.color.orange"].firstMatch, house = app.buttons["hp.manage.look.symbol.home"].firstMatch
        XCTAssertTrue(orange.waitForExistence(timeout: 10))
        settle() // the app is still growing out of its icon; a tap on its way is lost
        choose(orange, "orange")
        confirm("the icon is orange")
        choose(house, "the house")
        confirm("the standard icon is back")
        app.terminate()
    }

    /// Setting up a room's heating plan, for admins: the notice on the overview, the card under the thermostat, "Nicht
    /// nötig" and back, the window with its steps, then the times. Then with a step that fails, and with a part of Home
    /// Assistant missing. (German, light and dark)
    @MainActor
    func testHeatingSetup() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        app.launchArguments = ["-hp-scene", "shell", "-hp-locale", "de", "-hp-scheme", "light", "-hp-heating", "open"]
        app.launch()
        let hint = app.buttons["hp.hint.heating-missing"].firstMatch
        XCTAssertTrue(hint.waitForExistence(timeout: 20), "no notice about the missing heating plan")
        settle()
        try save(app, "heating-missing-de-light")
        hint.tap()
        XCTAssertTrue(any["hp.scene.room"].waitForExistence(timeout: 10), "the notice does not lead to the room")
        app.terminate()

        func room(_ scheme: String, _ demo: String) {
            app.launchArguments = ["-hp-scene", "room", "-hp-room", "bedroom", "-hp-locale", "de", "-hp-scheme", scheme, "-hp-heating", demo]
            app.launch()
            let card = any["hp.heating.setup.card"].firstMatch
            XCTAssertTrue(card.waitForExistence(timeout: 20), "no card under the thermostat")
            reveal(card, app)
            settle()
        }
        let open = app.buttons["hp.heating.setup.open"].firstMatch, run = app.buttons["hp.heating.setup.run"].firstMatch
        func window() {
            open.tap()
            XCTAssertTrue(run.waitForExistence(timeout: 10), "the window did not open")
        }
        room("light", "open")
        try save(app, "heating-setup-card-de-light")
        app.buttons["hp.heating.setup.skip"].firstMatch.tap()
        let unskip = app.buttons["hp.heating.setup.unskip"].firstMatch
        XCTAssertTrue(unskip.waitForExistence(timeout: 10), "\"Nicht nötig\" was not taken")
        settle()
        try save(app, "heating-setup-skipped-de-light")
        unskip.tap()
        XCTAssertTrue(open.waitForExistence(timeout: 10), "no way back from \"Nicht nötig\"")
        settle()
        window()
        XCTAssertTrue(waitFor { run.isEnabled }, "the button stays off")
        settle()
        try save(app, "heating-setup-de-light")
        switchScheme(to: "dark")
        try save(app, "heating-setup-de-dark")
        switchScheme(to: "light")
        reveal(run, app)
        run.tap()
        let times = app.buttons["hp.heating.setup.times"].firstMatch
        XCTAssertTrue(times.waitForExistence(timeout: 30), "the plan was not set up")
        settle()
        try save(app, "heating-setup-done-de-light")
        times.tap()
        XCTAssertTrue(any["hp.heating.times"].firstMatch.waitForExistence(timeout: 15), "the times did not open")
        settle()
        try save(app, "heating-setup-times-de-light")
        app.buttons["Schließen"].firstMatch.tap()
        XCTAssertTrue(any["hp.heating.card"].firstMatch.waitForExistence(timeout: 10), "the room does not show its plan")
        XCTAssertFalse(any["hp.heating.setup.card"].firstMatch.exists, "the setup's card stayed")
        app.terminate()

        // one step takes long: its ring, and × is off
        room("dark", "slow")
        window()
        XCTAssertTrue(waitFor { run.isEnabled }, "the button stays off")
        reveal(run, app)
        run.tap()
        XCTAssertTrue(any["hp.heating.setup.progress"].firstMatch.waitForExistence(timeout: 10), "no progress")
        settle()
        XCTAssertFalse(app.buttons["Schließen"].firstMatch.isEnabled, "the window can be closed halfway")
        try save(app, "heating-setup-running-de-dark")
        app.terminate()

        // a step is refused, the second try goes on there
        room("light", "fails")
        window()
        XCTAssertTrue(waitFor { run.isEnabled }, "the button stays off")
        reveal(run, app)
        run.tap()
        let again = app.buttons["hp.heating.setup.again"].firstMatch
        XCTAssertTrue(again.waitForExistence(timeout: 30), "a refused step does not show")
        settle()
        try save(app, "heating-setup-failed-de-light")
        again.tap()
        XCTAssertTrue(times.waitForExistence(timeout: 30), "the second try did not finish")
        app.buttons["hp.heating.setup.later"].firstMatch.tap()
        XCTAssertTrue(waitFor { !times.exists }, "\"Später\" does not close")
        app.terminate()

        room("light", "blocked")
        window()
        XCTAssertTrue(any["hp.heating.setup.problem"].firstMatch.waitForExistence(timeout: 10), "the missing blueprint is not named")
        XCTAssertFalse(run.isEnabled, "it can be set up without the blueprint")
        settle()
        try save(app, "heating-setup-blocked-de-light")
        app.terminate()
    }

    /// The code for the account, page by page: the question with "Später", getting the code, inserting it (what is no code is
    /// named), help, the key for another app, a wrong code, the right one, "Alles fertig"; then the notice, the row in the
    /// settings and switching it off. "Passwords" itself needs a real iPhone: the scenes go on without opening it.
    @MainActor
    func testTwoFactor() throws {
        let app = XCUIApplication()
        let any = app.descendants(matching: .any)
        let later = app.buttons["hp.twofactor.later"].firstMatch, setUp = app.buttons["hp.twofactor.setup"].firstMatch
        let open = app.buttons["hp.twofactor.open"].firstMatch, field = app.textFields["hp.twofactor.code"].firstMatch
        let paste = any["hp.twofactor.paste"].firstMatch, help = app.buttons["hp.twofactor.help"].firstMatch
        let problem = any["hp.twofactor.problem"].firstMatch, finish = app.buttons["hp.twofactor.finish"].firstMatch
        let hint = app.buttons["hp.hint.two-factor"].firstMatch
        func start(_ mfa: String, _ more: [String] = [], scene: String = "shell") {
            app.launchArguments = ["-hp-scene", scene, "-hp-locale", "de", "-hp-scheme", "light", "-hp-mfa", mfa] + more
            app.launch()
        }
        func both(_ name: String) throws {
            settle()
            try save(app, "\(name)-de-light")
            switchScheme(to: "dark")
            try save(app, "\(name)-de-dark")
            switchScheme(to: "light")
        }

        // it asks by itself, "Später" leaves the notice, and the same day it does not ask again
        start("off")
        XCTAssertTrue(later.waitForExistence(timeout: 25), "no reminder on the overview")
        try both("twofactor-ask")
        checkGuide(app, "hp.twofactor.ask", setUp)
        later.tap()
        XCTAssertTrue(waitFor { !later.exists }, "\"Später\" does not close")
        XCTAssertTrue(hint.waitForExistence(timeout: 10), "no notice after \"Später\"")
        settle()
        try save(app, "twofactor-hint-de-light")
        XCTAssertFalse(later.waitForExistence(timeout: 6), "it asks twice a day")

        // the notice leads to the first step, that one to the second
        hint.tap()
        XCTAssertTrue(open.waitForExistence(timeout: 10), "the setup did not open")
        try both("twofactor-get")
        checkGuide(app, "hp.twofactor.get", open)
        open.tap()
        XCTAssertTrue(paste.waitForExistence(timeout: 10), "the second step did not open")
        try both("twofactor-put")
        checkGuide(app, "hp.twofactor.put", paste)

        // help: a password that was never saved, a refused code, another app with its key
        help.tap()
        let other = app.buttons["hp.twofactor.other"].firstMatch, back = app.navigationBars.buttons.element(boundBy: 0)
        XCTAssertTrue(other.waitForExistence(timeout: 10), "no help")
        settle()
        try save(app, "twofactor-help-de-light")
        checkGuide(app, "hp.twofactor.helppage", app.buttons["hp.twofactor.helplater"].firstMatch)
        app.buttons["hp.twofactor.noname"].firstMatch.tap()
        XCTAssertTrue(app.buttons["hp.twofactor.signinagain"].firstMatch.waitForExistence(timeout: 10), "no help for a missing name")
        settle()
        try save(app, "twofactor-noname-de-light")
        checkGuide(app, "hp.twofactor.nonamepage", app.buttons["hp.twofactor.signinagain"].firstMatch)
        back.tap()
        XCTAssertTrue(other.waitForExistence(timeout: 10), "no way back to the help")
        settle()
        other.tap()
        let copy = app.buttons["hp.twofactor.copy"].firstMatch
        XCTAssertTrue(copy.waitForExistence(timeout: 10), "the key did not open")
        settle()
        try save(app, "twofactor-key-de-light")
        checkGuide(app, "hp.twofactor.key", app.buttons["hp.twofactor.keynext"].firstMatch)
        copy.tap()
        app.buttons["hp.twofactor.keynext"].firstMatch.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 10), "no way from the key to the code")
        // the keyboard comes only once the page stands: at rest before that is not at rest (none with a hardware keyboard)
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 5)
        settle()

        checkGuide(app, "hp.twofactor.put", paste)

        // the key was copied, not a code: no wrong digits
        paste.tap()
        XCTAssertTrue(problem.waitForExistence(timeout: 10), "what is no code is not named")
        XCTAssertTrue(problem.label.contains("Code-App"), "another app was chosen, the help names \(problem.label)")
        settle()
        try save(app, "twofactor-nocode-de-light")
        XCTAssertLessThanOrEqual(problem.frame.maxY, paste.frame.minY, "the message runs behind the main button")

        // typed: the last digit switches it on; a wrong code is named and goes, the right one is through
        field.tap()
        // on the digit keys: `typeText` lets the keyboard go for a moment, which the picture then shows (31.12.2026)
        if app.keyboards.keys["4"].firstMatch.waitForExistence(timeout: 5) {
            for digit in ["4", "8", "2"] { app.keyboards.keys[digit].firstMatch.tap() }
        } else {
            field.typeText("482") // no keyboard on screen (hardware keyboard)
        }
        settle()
        try save(app, "twofactor-typing-de-light")
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3) + "000000")
        XCTAssertTrue(waitFor { problem.exists && problem.label.contains("passt nicht") }, "a wrong code is not named")
        XCTAssertTrue(waitFor { (field.value as? String)?.contains("0") != true }, "the wrong code stayed")
        try both("twofactor-wrong")
        field.tap()
        field.typeText("482913")
        XCTAssertTrue(finish.waitForExistence(timeout: 10), "the right code does not switch it on")
        try both("twofactor-done")
        checkGuide(app, "hp.twofactor.done", finish)
        finish.tap()
        XCTAssertTrue(waitFor { !finish.exists && !hint.exists }, "the notice stayed")
        app.terminate()

        // from the question straight to the first step
        start("off")
        XCTAssertTrue(setUp.waitForExistence(timeout: 25), "no reminder on the overview")
        settle()
        setUp.tap()
        XCTAssertTrue(open.waitForExistence(timeout: 10), "\"Jetzt einrichten\" does not lead on")
        app.terminate()

        // the settings: on, switched off with a question, set up again
        start("on", scene: "settings")
        let row = app.buttons["hp.settings.twofactor"].firstMatch
        if !row.waitForExistence(timeout: 5) { any["hp.settings.account"].firstMatch.tap() }
        XCTAssertTrue(row.waitForExistence(timeout: 20), "no row in the account")
        settle()
        try save(app, "twofactor-settings-de-light")
        row.tap()
        let off = app.buttons["hp.question.confirm"].firstMatch
        XCTAssertTrue(off.waitForExistence(timeout: 10), "switching off does not ask")
        settle()
        try save(app, "twofactor-off-de-light")
        off.tap()
        XCTAssertTrue(waitFor { row.exists && row.label.contains("Aus") }, "it is still on")
        row.tap()
        XCTAssertTrue(open.waitForExistence(timeout: 10), "the row does not lead to the setup")
        app.terminate()

        // a Wand-Display is never asked
        start("off", ["-hp-wall", "on"])
        XCTAssertTrue(any["hp.chip.lights"].firstMatch.waitForExistence(timeout: 25), "no overview")
        XCTAssertFalse(later.waitForExistence(timeout: 6), "a Wand-Display asks")
        XCTAssertFalse(hint.exists, "a Wand-Display has the notice")
        app.terminate()
    }

    /// The video package on a stream made inside the app: a decoded picture live, a recording, a cut and a fast run to
    /// a place. No network, no sound, not the real Sentinel.
    @MainActor
    func testVideo() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-hp-scene", "video", "-hp-locale", "de", "-hp-scheme", "dark"]
        app.launch()
        let label = app.staticTexts["hp.probe.label"]
        XCTAssertTrue(label.waitForExistence(timeout: 20), "no probe")
        func wait(_ text: String, _ seconds: TimeInterval) {
            let there = expectation(for: NSPredicate(format: "label == %@", text), evaluatedWith: label)
            let result = XCTWaiter().wait(for: [there], timeout: seconds)
            // the reasons of player and WebRTC, else lost with the simulator
            let log = result == .completed ? "" : app.staticTexts["hp.probe.log"].firstMatch.label
            XCTAssertEqual(result, .completed, "expected \(text), is \(label.label)\n\(log)")
        }
        wait("live", 25)
        try save(app, "video-live")
        app.buttons["Aufnahme"].tap()
        wait("playing", 25)
        app.buttons["läuft hin"].tap()
        // a cut arrives with a picture of another width, its marker
        let measure = app.staticTexts["hp.probe.measure"]
        let width = measure.label.components(separatedBy: " ").last ?? ""
        app.buttons["−15 s"].tap()
        let cut = expectation(for: NSPredicate(format: "NOT (label ENDSWITH %@)", width), evaluatedWith: measure)
        XCTAssertEqual(XCTWaiter().wait(for: [cut], timeout: 10), .completed, "the cut never showed its picture: \(measure.label)")
        wait("playing", 5)
        try save(app, "video-recording")
        app.buttons["springt"].tap()
        app.buttons["−5 min"].tap()
        wait("scrub", 3)
        wait("playing", 15)
        app.buttons["Pause"].tap()
        wait("paused", 3)
        app.buttons["Weiter"].tap()
        wait("playing", 25)
        app.terminate()
    }

    @MainActor
    private func save(_ app: XCUIApplication, _ name: String) throws { try keep(XCUIScreen.main.screenshot(), name) }

    @MainActor
    private static func png(_ shot: XCUIScreenshot) -> Data? { upright(shot.image).pngData() }

    @MainActor
    private func keep(_ shot: XCUIScreenshot, _ name: String) throws {
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"], !dir.isEmpty {
            let base = URL(fileURLWithPath: dir)
            try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            try Self.png(shot)?.write(to: base.appendingPathComponent("\(name).png"))
        }
    }

    /// The simulator's screenshot keeps the portrait frame buffer: in landscape the picture lay on its side. Turned
    /// here so that landscape pictures stand upright (landscape left: the top of the screen at the device's left edge,
    /// so a quarter turn clockwise; landscape right the other way).
    @MainActor
    static func upright(_ image: UIImage) -> UIImage {
        let turn: CGFloat
        switch XCUIDevice.shared.orientation {
        case .landscapeLeft: turn = .pi / 2
        case .landscapeRight: turn = -.pi / 2
        default: return image
        }
        // first drawn as it is meant to be seen: a picture that carries its turn only as a note (`imageOrientation`)
        // loses it in `pngData()` and lay on its side (765e511, 22.12.2026)
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        let image = image.imageOrientation == .up ? image
            : UIGraphicsImageRenderer(size: image.size, format: format).image { _ in image.draw(at: .zero) }
        // only a picture still in portrait needs a turn (a later runtime may hand it over upright)
        guard image.size.height > image.size.width else { return image }
        let size = CGSize(width: image.size.height, height: image.size.width)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            cg.translateBy(x: size.width / 2, y: size.height / 2)
            cg.rotate(by: turn)
            image.draw(in: CGRect(x: -image.size.width / 2, y: -image.size.height / 2, width: image.size.width, height: image.size.height))
        }
    }
}
