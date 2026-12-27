import XCTest

extension XCUIElement {
    /// Looks at once, then after 0.1 s and ever longer pauses up to half a second. Takes the place of XCTest's method of
    /// the same name in this target: that one looks for the first time after a full second, also when the element is
    /// long there. With about 700 waits per device that was 11 to 12 of 88 minutes (PR 333, 27.12.2026).
    @MainActor
    func waitForExistence(timeout: TimeInterval) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        var pause = 0.1
        while !exists {
            let left = end.timeIntervalSinceNow
            if left <= 0 { return false }
            RunLoop.current.run(until: Date().addingTimeInterval(min(pause, left)))
            pause = min(pause * 1.5, 0.5)
        }
        return true
    }
}
