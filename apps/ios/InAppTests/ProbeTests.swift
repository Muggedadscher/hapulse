@testable import HAPulse
import ObjectiveC
import UIKit
import XCTest

/// Can the app be read, touched and photographed from inside? First look, no real test.
final class ProbeTests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    @MainActor
    func testProbe() throws {
        let dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] ?? NSTemporaryDirectory())
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        Tree.wake()
        // what iOS itself offers for this
        var names: Set<String> = []
        for cls in [NSObject.self, UIView.self, UIWindow.self, UIApplication.self, UIScreen.self, UIWindowScene.self] as [AnyClass] {
            var n: UInt32 = 0
            guard let list = class_copyMethodList(cls, &n) else { continue }
            for i in 0..<Int(n) {
                let name = NSStringFromSelector(method_getName(list[i]))
                if ["usertesting", "automation", "hidevent", "snapshot", "screenimage", "hittest", "scrolltovisible"].contains(where: { name.lowercased().contains($0) }) { names.insert("\(cls) \(name)") }
            }
            free(list)
        }
        try names.sorted().joined(separator: "\n").write(to: dir.appendingPathComponent("methods.txt"), atomically: true, encoding: .utf8)
        for scene in ["catalog", "shell", "pool", "sheet", "chip", "room", "settings"] {
            var t = CFAbsoluteTimeGetCurrent()
            TestRestart.start(["-hp-scene", scene, "-hp-locale", "de", "-hp-scheme", "light"])
            let there = Clock.until(10) { Tree.dump().contains("hp.scene.\(scene == "pool" ? "" : scene)") }
            print("PROBE \(scene) there=\(there) \(CFAbsoluteTimeGetCurrent() - t) s")
            Clock.run(1.5)
            t = CFAbsoluteTimeGetCurrent()
            let text = Tree.dump()
            print("PROBE tree \(text.split(separator: "\n").count) lines \(CFAbsoluteTimeGetCurrent() - t) s")
            try text.write(to: dir.appendingPathComponent("tree-\(scene).txt"), atomically: true, encoding: .utf8)
            t = CFAbsoluteTimeGetCurrent()
            let shot = Shot.take()
            print("PROBE shot \(CFAbsoluteTimeGetCurrent() - t) s")
            try shot.pngData()?.write(to: dir.appendingPathComponent("inapp-\(scene).png"))
        }
        // a finger: the pool's button to stop, on its page
        TestRestart.start(["-hp-scene", "pool", "-hp-locale", "de", "-hp-scheme", "light"])
        Clock.run(1.5)
        func find(_ id: String) -> Node? {
            var found: Node?
            for w in Tree.snapshot() { w.walk { if $0.identifier == id, found == nil { found = $0 } } }
            return found
        }
        print("PROBE stop \(find("hp.pool.stop")?.line ?? "missing")")
        for _ in 0..<4 where (find("hp.pool.stop")?.frame.maxY ?? 9999) > UIScreen.main.bounds.height - 130 {
            let mid = CGPoint(x: UIScreen.main.bounds.midX, y: UIScreen.main.bounds.midY)
            Touch.drag(CGPoint(x: mid.x, y: mid.y + 150), CGPoint(x: mid.x, y: mid.y - 150), hold: 0, speed: 800, rest: 0.1)
            Clock.run(0.6)
            print("PROBE after swipe \(find("hp.pool.stop")?.line ?? "missing")")
        }
        if let stop = find("hp.pool.stop") {
            Touch.tap(CGPoint(x: stop.frame.midX, y: stop.frame.midY))
            let t = CFAbsoluteTimeGetCurrent()
            print("PROBE tapped, start there=\(Clock.until(5) { find("hp.pool.start") != nil }) \(CFAbsoluteTimeGetCurrent() - t) s")
        }
        try Shot.take().pngData()?.write(to: dir.appendingPathComponent("inapp-pool-after.png"))
    }
}
