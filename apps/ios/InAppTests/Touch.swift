import CoreFoundation
import UIKit

/// Fingers on the glass, made inside the app: the same event a real touch brings to UIKit, handed to the app's own queue.
/// SwiftUI's gestures, scrolling and long presses see no difference. Private calls, so only ever in the test target.
@MainActor
enum Touch {
    private typealias MakeHand = @convention(c) (CFAllocator?, UInt64, UInt32, UInt32, UInt32, UInt32, UInt32, Double, Double, Double, Double, Double, Bool, Bool, UInt32) -> Unmanaged<CFTypeRef>?
    private typealias MakeFinger = @convention(c) (CFAllocator?, UInt64, UInt32, UInt32, UInt32, Double, Double, Double, Double, Double, Bool, Bool, UInt32) -> Unmanaged<CFTypeRef>?
    private typealias Append = @convention(c) (CFTypeRef, CFTypeRef, UInt32) -> Void
    private typealias SetInt = @convention(c) (CFTypeRef, UInt32, Int) -> Void
    private typealias SetSender = @convention(c) (CFTypeRef, UInt64) -> Void
    private typealias SetInfo = @convention(c) (CFTypeRef, UInt32, Bool, Bool, CFString?, Double, Float) -> Void

    private static let kit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW)
    private static let board = dlopen("/System/Library/PrivateFrameworks/BackBoardServices.framework/BackBoardServices", RTLD_NOW)
    private static func load<T>(_ lib: UnsafeMutableRawPointer?, _ name: String, _: T.Type) -> T {
        guard let f = dlsym(lib, name) else { fatalError("no \(name)") }
        return unsafeBitCast(f, to: T.self)
    }
    private static let hand = load(kit, "IOHIDEventCreateDigitizerEvent", MakeHand.self)
    private static let finger = load(kit, "IOHIDEventCreateDigitizerFingerEvent", MakeFinger.self)
    private static let append = load(kit, "IOHIDEventAppendEvent", Append.self)
    private static let setInt = load(kit, "IOHIDEventSetIntegerValue", SetInt.self)
    private static let setSender = load(kit, "IOHIDEventSetSenderID", SetSender.self)
    private static let setInfo = load(board, "BKSHIDEventSetDigitizerInfo", SetInfo.self)

    enum Phase { case down, move, up }

    /// One finger at a point of the screen (upright coordinates of the window).
    static func send(_ phase: Phase, _ at: CGPoint) {
        guard let window = hit(at) else { return }
        let touching = phase != .up
        // range 1, touch 2, position 4
        let mask: UInt32 = phase == .move ? 4 : 3
        let now = mach_absolute_time()
        guard let parent = hand(kCFAllocatorDefault, now, 3, 0, 0, mask, 0, 0, 0, 0, 0, 0, touching, touching, 0)?.takeRetainedValue(),
              let child = finger(kCFAllocatorDefault, now, 1, 2, mask, at.x, at.y, 0, touching ? 1 : 0, 0, touching, touching, 0)?.takeRetainedValue() else { return }
        setInt(parent, 0xB0019, 1) // the display's own glass
        setInt(child, 0xB0019, 1)
        append(parent, child, 0)
        setSender(parent, 0x0000_0001_2345_6789)
        let context = (window.value(forKey: "_contextId") as? NSNumber)?.uint32Value ?? 0
        setInfo(parent, context, false, false, nil, 0, 0)
        _ = UIApplication.shared.perform(NSSelectorFromString("_enqueueHIDEvent:"), with: parent)
        Quiet.changed()
    }

    /// The window a finger at this point meets: the topmost that has something there.
    static func hit(_ at: CGPoint) -> UIWindow? {
        Tree.windows.reversed().first { $0.hitTest($0.convert(at, from: nil), with: nil) != nil }
    }

    static func tap(_ at: CGPoint, hold: TimeInterval = 0.03) {
        Cost.of("tap") {
            send(.down, at)
            Clock.run(hold)
            send(.up, at)
            Clock.run(0.02)
        }
    }

    /// Down at `from`, held, then in even steps to `to`, held again.
    static func drag(_ from: CGPoint, _ to: CGPoint, hold: TimeInterval, speed: CGFloat, rest: TimeInterval) {
        Cost.of("drag") { move(from, to, hold, speed, rest) }
    }
    private static func move(_ from: CGPoint, _ to: CGPoint, _ hold: TimeInterval, _ speed: CGFloat, _ rest: TimeInterval) {
        send(.down, from)
        Clock.run(max(hold, 0.02))
        let way = hypot(to.x - from.x, to.y - from.y)
        let steps = max(4, Int(way / speed * 60))
        for i in 1...steps {
            let t = CGFloat(i) / CGFloat(steps)
            send(.move, CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t))
            Clock.run(1 / 60)
        }
        if rest > 0 { Clock.run(rest) }
        send(.up, to)
        Clock.run(0.02)
    }
}

/// Lets the app work while the test waits: both live on the main thread.
@MainActor
enum Clock {
    static func run(_ seconds: TimeInterval) {
        let end = CFAbsoluteTimeGetCurrent() + seconds
        repeat { CFRunLoopRunInMode(.defaultMode, max(0.001, end - CFAbsoluteTimeGetCurrent()), false) } while CFAbsoluteTimeGetCurrent() < end
    }

    @discardableResult
    static func until(_ timeout: TimeInterval, _ done: () -> Bool) -> Bool {
        let end = CFAbsoluteTimeGetCurrent() + timeout
        while !done() {
            if CFAbsoluteTimeGetCurrent() > end { return false }
            run(0.02)
        }
        return true
    }
}
