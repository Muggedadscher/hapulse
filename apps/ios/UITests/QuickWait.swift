import XCTest

extension XCUIElement {
    /// Looks at once, then after 0.1 s and ever longer pauses up to half a second. Takes the place of XCTest's method of
    /// the same name in this target: that one looks for the first time after a full second, also when the element is
    /// long there. With about 700 waits per device that was 11 to 12 of 88 minutes (PR 333, 27.12.2026).
    ///
    /// An element that was not there at the first look is given 0.6 s to finish sliding in: XCTest waits for the app to
    /// rest after a tap, but not for what the app shows by itself (a ring, a notification), and a tap into that movement
    /// is lost (testTalk, 28.12.2026). XCTest's own method came up to a second late as well, so nothing short is missed.
    @MainActor
    func waitForExistence(timeout: TimeInterval) -> Bool {
        if exists { return true }
        let end = Date().addingTimeInterval(timeout)
        var pause = 0.1
        repeat {
            let left = end.timeIntervalSinceNow
            if left <= 0 { return false }
            RunLoop.current.run(until: Date().addingTimeInterval(min(pause, left)))
            pause = min(pause * 1.5, 0.5)
        } while !exists
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        return true
    }
    /// `isHittable`, asked only once the element stands still: while it moves, XCTest cannot tell and fails the test
    /// ("Failed to determine hittability", two full runs on 31.12.2026). If it still moves after three seconds, it is not in reach.
    @MainActor
    var inReach: Bool {
        guard exists else { return false }
        let end = Date().addingTimeInterval(3)
        var last: CGRect?
        repeat {
            guard let now = try? snapshot().frame else { return false }
            if now == last { return isHittable }
            last = now
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        } while Date() < end
        return false
    }
}
