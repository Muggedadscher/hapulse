import XCTest

/// Trial, not for main: after a long press on some tiles XCTest waits the full 60 s for the app to come to rest
/// (testFavorites, testScenesPage since 24.12.2026), after others not at all. Which ones, and does it depend on what
/// happened before? Each case writes "Probe <case>: <seconds> s" into the log.
extension ScreenshotTests {
    @MainActor
    func testMenuProbe() throws {
        let app = XCUIApplication()

        func start(_ scene: String, _ more: [String] = [], mark: String? = nil) {
            app.launchArguments = ["-hp-scene", scene, "-hp-locale", "de", "-hp-scheme", "light"] + more
            app.launch()
            XCTAssertTrue(app.descendants(matching: .any)[mark ?? "hp.scene.\(scene)"].firstMatch.waitForExistence(timeout: 20), "\(scene) did not appear")
        }
        func reach(_ element: XCUIElement, up: Bool = false) {
            for _ in 0..<12 where !(element.exists && element.isHittable && element.frame.maxY < app.frame.height - 120) {
                if up { app.swipeDown(velocity: .slow) } else { app.swipeUp(velocity: .slow) }
            }
        }
        func press(_ name: String, _ element: XCUIElement, _ entry: String) {
            guard element.exists else {
                XCTContext.runActivity(named: "Probe \(name): no element") { _ in }
                return
            }
            let from = Date()
            element.press(forDuration: 1.2)
            let menu = app.buttons[entry].firstMatch.waitForExistence(timeout: 5)
            let text = String(format: "Probe %@: %.1f s, menu %@", name, Date().timeIntervalSince(from), menu ? "open" : "missing")
            XCTContext.runActivity(named: text) { _ in }
        }
        func tile(_ words: String...) -> XCUIElement {
            app.buttons.matching(NSCompoundPredicate(andPredicateWithSubpredicates: words.map { NSPredicate(format: "label CONTAINS %@", $0) })).firstMatch
        }

        // 1: a scene's tile on a fresh page, nothing ran before
        start("scenes", mark: "hp.scenesPage.last")
        let focus = app.buttons["hp.scenesPage.tile.scene.office_focus"].firstMatch
        reach(focus)
        press("scene tile, fresh page", focus, "Aktivieren")
        app.terminate()

        // 2: the same after a scene ran
        start("scenes", mark: "hp.scenesPage.last")
        let relax = app.buttons["hp.scenesPage.tile.scene.living_room_relax"].firstMatch
        reach(relax)
        relax.tap()
        reach(focus)
        press("scene tile, after a scene ran", focus, "Aktivieren")
        app.terminate()

        // 3: a room's tile on the overview, then the same tile again in the same run
        start("shell")
        let lamp = tile("Spiegellicht", "Badezimmer")
        reach(lamp)
        press("room tile, first menu", lamp, "Zu Favoriten")
        app.buttons["Zu Favoriten"].firstMatch.tap()
        _ = app.descendants(matching: .any)["hp.favorites"].waitForExistence(timeout: 10)
        // the first match is now the favourite, higher up; the last one is still the room's
        let both = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Spiegellicht' AND label CONTAINS 'Badezimmer'"))
        let inRoom = both.element(boundBy: max(both.count - 1, 0))
        reach(inRoom)
        press("room tile, second menu", inRoom, "Aus Favoriten")
        app.terminate()

        // 4: a scene's tile on the room page
        start("room", ["-hp-room", "living_room"])
        let inRoomPage = tile("Entspannen")
        reach(inRoomPage)
        press("scene tile, room page", inRoomPage, "Aktivieren")
        app.terminate()
    }
}
