@testable import HAPulse
import ObjectiveC
import UIKit
import XCTest

/// Can the app be read, touched and photographed from inside? First look, no real test. One step per test: a crash of one
/// leaves the others.
final class ProbeTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    private var dir: URL { URL(fileURLWithPath: ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory()) }

    /// Straight to a file: what a crashed process printed is lost.
    private func note(_ text: String) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("notes.txt")
        let line = Data("\(name) \(String(format: "%.3f", CFAbsoluteTimeGetCurrent().truncatingRemainder(dividingBy: 1000))) \(text)\n".utf8)
        if let h = try? FileHandle(forWritingTo: file) { h.seekToEndOfFile(); h.write(line); try? h.close() } else { try? line.write(to: file) }
    }

    @MainActor
    private func timed<T>(_ what: String, _ work: () -> T) -> T {
        note("> \(what)")
        let t = CFAbsoluteTimeGetCurrent()
        let r = work()
        note(String(format: "< %@ %.3f s", what, CFAbsoluteTimeGetCurrent() - t))
        return r
    }

    @MainActor
    func test1Restart() throws {
        timed("start pool") { TestRestart.start(["-hp-scene", "pool", "-hp-locale", "de", "-hp-scheme", "light"]) }
        timed("run") { Clock.run(3) }
        let shot = timed("shot") { Shot.take() }
        try shot.pngData()?.write(to: dir.appendingPathComponent("restart-pool.png"))
        for _ in 0..<5 { _ = timed("small") { Shot.small() } }
    }

    @MainActor
    func test2Wake() throws {
        timed("wake") { Tree.wake() }
        timed("run") { Clock.run(3) }
        var names: Set<String> = []
        for cls in [NSObject.self, UIView.self, UIWindow.self, UIApplication.self] as [AnyClass] {
            var n: UInt32 = 0
            guard let list = class_copyMethodList(cls, &n) else { continue }
            for i in 0..<Int(n) {
                let name = NSStringFromSelector(method_getName(list[i]))
                if ["usertesting", "automation", "hittest", "scrolltovisible"].contains(where: { name.lowercased().contains($0) }) { names.insert("\(cls) \(name)") }
            }
            free(list)
        }
        try names.sorted().joined(separator: "\n").write(to: dir.appendingPathComponent("methods.txt"), atomically: true, encoding: .utf8)
    }

    @MainActor
    func test3Windows() throws {
        Tree.wake()
        Clock.run(1)
        for w in Tree.windows {
            note("window \(type(of: w)) level \(w.windowLevel.rawValue) \(w.frame) elements \(w.accessibilityElements?.count ?? -1) count \(w.accessibilityElementCount()) sub \(w.subviews.count)")
            for v in w.subviews { note("  \(type(of: v)) hidden \(v.accessibilityElementsHidden) elements \(v.accessibilityElements?.count ?? -1) count \(v.accessibilityElementCount())") }
        }
    }

    @MainActor
    func test4Tree() throws {
        Tree.wake()
        for scene in ["catalog", "shell", "pool", "sheet", "chip", "room", "settings"] {
            timed("start \(scene)") { TestRestart.start(["-hp-scene", scene, "-hp-locale", "de", "-hp-scheme", "light"]) }
            timed("run") { Clock.run(2) }
            Tree.trace = scene == "catalog" ? { [self] in note($0) } : nil
            let text = timed("tree") { Tree.dump() }
            Tree.trace = nil
            try text.write(to: dir.appendingPathComponent("tree-\(scene).txt"), atomically: true, encoding: .utf8)
            let shot = timed("shot") { Shot.take() }
            try shot.pngData()?.write(to: dir.appendingPathComponent("inapp-\(scene).png"))
        }
    }

    @MainActor
    func test5Finger() throws {
        TestRestart.start(["-hp-scene", "pool", "-hp-locale", "de", "-hp-scheme", "light"])
        Clock.run(2)
        let mid = CGPoint(x: UIScreen.main.bounds.midX, y: UIScreen.main.bounds.midY)
        timed("swipe") { Touch.drag(CGPoint(x: mid.x, y: mid.y + 150), CGPoint(x: mid.x, y: mid.y - 150), hold: 0, speed: 800, rest: 0.1) }
        Clock.run(1)
        try Shot.take().pngData()?.write(to: dir.appendingPathComponent("finger-swiped.png"))
        Tree.wake()
        func find(_ id: String) -> Node? {
            var found: Node?
            for w in Tree.snapshot() { w.walk { if $0.identifier == id, found == nil { found = $0 } } }
            return found
        }
        note("stop \(find("hp.pool.stop")?.line ?? "missing")")
        if let stop = find("hp.pool.stop") {
            timed("tap") { Touch.tap(CGPoint(x: stop.frame.midX, y: stop.frame.midY)) }
            let there = timed("start there") { Clock.until(5) { find("hp.pool.start") != nil } }
            note("there \(there)")
        }
        try Shot.take().pngData()?.write(to: dir.appendingPathComponent("finger-tapped.png"))
    }
}
