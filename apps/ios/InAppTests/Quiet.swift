import QuartzCore
import UIKit

/// Listens to the app's main run loop: how often it woke and how long it worked. When nothing wakes it and no layer moves,
/// nothing on the screen can change, so there is nothing to wait for.
@MainActor
enum Quiet {
    /// Goes up whenever the app had a chance to change something; what was read before is then out of date.
    private(set) static var turn = 0
    private static var wakes = 0
    private static var busy: CFTimeInterval = 0
    private static var since: CFTimeInterval = 0
    private static var observer: CFRunLoopObserver?

    static func listen() {
        guard observer == nil else { return }
        since = CACurrentMediaTime()
        // the very last in line: after Core Animation's own commit
        observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.allActivities.rawValue, true, CFIndex.max) { _, what in
            MainActor.assumeIsolated { heard(what) }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    private static func heard(_ what: CFRunLoopActivity) {
        turn &+= 1
        let now = CACurrentMediaTime()
        if what == .afterWaiting { wakes += 1; since = now }
        if what == .entry { since = now }
        if what == .beforeWaiting || what == .exit { busy += now - since; since = now }
    }

    /// The test itself did something to the app without running it.
    static func changed() { turn &+= 1 }

    /// To measure what the animations cost (HP_SPEED=10): Core Animation runs that much faster, as others do for their
    /// tests. Without it everything moves as on a phone.
    private static let speed = Float(ProcessInfo.processInfo.environment["HP_SPEED"] ?? "") ?? 1
    private static func hurry() {
        guard speed != 1 else { return }
        for w in Tree.windows where w.layer.speed != speed { w.layer.speed = speed }
    }

    /// What keeps the app from being at rest.
    enum Noise: String { case page, animation, work, wakes }

    /// Lets the app run for `seconds`; nil if it had nothing to do in that time and nothing is on its way.
    static func slice(_ seconds: TimeInterval) -> Noise? {
        listen()
        hurry()
        let (w, b) = (wakes, busy)
        Clock.run(seconds)
        Cost.add("(app at work while waiting)", busy - b)
        if moving { return .page }
        if Tree.windows.contains(where: { animated($0.layer) }) { return .animation }
        if busy - b >= 0.004 { return .work }
        // the end of the slice wakes the loop too
        return wakes - w <= 2 ? nil : .wakes
    }

    /// A page is being pushed or a window presented.
    static var moving: Bool {
        Tree.windows.contains { w in
            var c = w.rootViewController
            while let v = c {
                if v.isBeingPresented || v.isBeingDismissed || v.transitionCoordinator != nil { return true }
                c = v.presentedViewController
            }
            return false
        }
    }

    /// An animation that ends is on its way in this layer (the endless ones, a spinner's say, do not count).
    private static func animated(_ layer: CALayer) -> Bool {
        if layer.isHidden { return false }
        for key in layer.animationKeys() ?? [] {
            guard let a = layer.animation(forKey: key), a.repeatCount < 100, a.repeatDuration < 100, a.duration < 100 else { continue }
            // one that is over but was left in the layer moves nothing
            let long = max(a.duration * Double(max(a.repeatCount, 1)), a.repeatDuration) * (a.autoreverses ? 2 : 1) / Double(max(a.speed, 0.01))
            if a.beginTime == 0 || a.beginTime + long > layer.convertTime(CACurrentMediaTime(), from: nil) { return true }
        }
        return (layer.sublayers ?? []).contains { animated($0) }
    }
}

/// Where the time of a test goes: every part counts only its own time, not that of a part inside it.
@MainActor
enum Cost {
    private static var sums: [String: (seconds: Double, count: Int)] = [:]
    private static var open: [(name: String, start: Double, inside: Double)] = []

    static func of<T>(_ name: String, _ work: () throws -> T) rethrows -> T {
        open.append((name, CACurrentMediaTime(), 0))
        let depth = open.count
        defer {
            // a stopped test leaves its open parts behind
            if open.count >= depth {
                let part = open[depth - 1]
                open.removeSubrange((depth - 1)...)
                let all = CACurrentMediaTime() - part.start
                let old = sums[name] ?? (0, 0)
                sums[name] = (old.seconds + all - part.inside, old.count + 1)
                if let last = open.indices.last { open[last].inside += all }
            }
        }
        return try work()
    }
    static func note(_ name: String) {
        let old = sums[name] ?? (0, 0)
        sums[name] = (old.seconds, old.count + 1)
    }
    static func add(_ name: String, _ seconds: Double) {
        let old = sums[name] ?? (0, 0)
        sums[name] = (old.seconds + seconds, old.count + 1)
    }
    static func start() { (sums, open) = ([:], []) }
    static var line: String {
        sums.sorted { $0.value.seconds > $1.value.seconds }
            .map { String(format: "%@ %.2f s (%d)", $0.key, $0.value.seconds, $0.value.count) }.joined(separator: ", ")
    }
}
