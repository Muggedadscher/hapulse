@testable import HAPulse
import UIKit
import XCTest

// The names of XCUITest, answered from inside the app. `UITests/ScreenshotTests.swift` is compiled a second time against
// these: a type of this target goes before one of the same name that a framework brings. The steps, pictures and
// expectations of a test are therefore one text for both ways.

enum XCUIKeyboardKey: String { case delete = "\u{8}", `return` = "\r" }

enum XCUIKeyModifier { case command }

struct XCUIGestureVelocity {
    let points: CGFloat
    static let `default` = XCUIGestureVelocity(points: 1500)
    static let slow = XCUIGestureVelocity(points: 500)
    static let fast = XCUIGestureVelocity(points: 2500)
}

@MainActor
class XCUIElement: NSObject {
    enum ElementType: UInt {
        case any = 0, other = 1, window = 4, alert = 7, button = 9, navigationBar = 21, slider = 33, pickerWheel = 39, switchType = 40,
             segmentedControl = 37, image = 43, searchField = 45, scrollView = 46, staticText = 48, textField = 49, secureTextField = 50
    }
    fileprivate let find: () -> Node?
    fileprivate let words: String

    fileprivate init(_ words: String, _ find: @escaping () -> Node?) {
        self.words = words
        self.find = find
        super.init()
    }

    /// As XCUITest does: an element that is not there ends the test.
    fileprivate var node: Node {
        if let n = find() { return n }
        // XCUITest looks again for a moment before it gives up
        Clock.until(2) { find() != nil }
        guard let n = find() else {
            XCTFail("No matches found for \(words)")
            Stop.now()
        }
        return n
    }

    var firstMatch: XCUIElement { self }
    var exists: Bool { find() != nil }
    @objc dynamic var label: String { node.label }
    @objc dynamic var identifier: String { node.identifier }
    @objc dynamic var value: Any? { node.value }
    @objc dynamic var frame: CGRect { node.frame }
    var isSelected: Bool { node.traits.contains(.selected) }
    var isEnabled: Bool { !node.traits.contains(.notEnabled) }
    var isHittable: Bool {
        guard let n = find() else { return false }
        return Kind.hittable(n)
    }
    override nonisolated var debugDescription: String { MainActor.assumeIsolated { dump() } }
    private func dump() -> String {
        guard let n = find() else { return "not there: \(words)" }
        var out = [n.line]
        n.walk { out.append($0.line) }
        return out.joined(separator: "\n")
    }

    func waitForExistence(timeout: TimeInterval) -> Bool {
        if exists { return true }
        guard Cost.of("wait for element", { Clock.until(timeout) { exists } }) else { return false }
        Still.wait() // it may still slide in
        return true
    }

    func waitForNonExistence(timeout: TimeInterval) -> Bool {
        if !exists { return true }
        guard Clock.until(timeout, { !exists }) else { return false }
        Still.wait()
        return true
    }

    // MARK: looking further

    func descendants(matching type: ElementType) -> XCUIElementQuery {
        XCUIElementQuery("\(words) > \(type)") { [find] in
            guard let top = find() else { return [] }
            var out: [Node] = []
            top.walk { if Kind.matches($0, type) { out.append($0) } }
            return out
        }
    }
    var buttons: XCUIElementQuery { descendants(matching: .button) }
    var staticTexts: XCUIElementQuery { descendants(matching: .staticText) }
    var textFields: XCUIElementQuery { descendants(matching: .textField) }
    var secureTextFields: XCUIElementQuery { descendants(matching: .secureTextField) }
    var searchFields: XCUIElementQuery { descendants(matching: .searchField) }
    var switches: XCUIElementQuery { descendants(matching: .switchType) }
    var sliders: XCUIElementQuery { descendants(matching: .slider) }
    var alerts: XCUIElementQuery { descendants(matching: .alert) }
    var navigationBars: XCUIElementQuery { descendants(matching: .navigationBar) }
    var windows: XCUIElementQuery { descendants(matching: .window) }
    var scrollViews: XCUIElementQuery { descendants(matching: .scrollView) }
    var segmentedControls: XCUIElementQuery { descendants(matching: .segmentedControl) }
    var pickerWheels: XCUIElementQuery { descendants(matching: .pickerWheel) }
    var images: XCUIElementQuery { descendants(matching: .image) }
    var icons: XCUIElementQuery { XCUIElementQuery("icons") { [] } }

    // MARK: fingers

    func coordinate(withNormalizedOffset o: CGVector) -> XCUICoordinate { XCUICoordinate(self, o, .zero) }

    fileprivate func ready() -> Node {
        let n = node
        if Kind.hittable(n) { return n }
        Kind.reveal(n)
        return node
    }

    func tap() {
        Still.wait()
        let n = ready()
        Touch.tap(Kind.point(n))
        Still.wait()
    }
    func press(forDuration d: TimeInterval) {
        Still.wait()
        Touch.tap(Kind.point(ready()), hold: d)
        Still.wait()
    }
    func press(forDuration d: TimeInterval, thenDragTo to: XCUIElement) { center.press(forDuration: d, thenDragTo: to.center) }
    func press(forDuration d: TimeInterval, thenDragTo to: XCUIElement, withVelocity v: XCUIGestureVelocity, thenHoldForDuration h: TimeInterval) {
        center.press(forDuration: d, thenDragTo: to.center, withVelocity: v, thenHoldForDuration: h)
    }
    private var center: XCUICoordinate { coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)) }

    func swipeUp(velocity v: XCUIGestureVelocity = .default) { swipe(0.5, 0.75, 0.5, 0.25, v) }
    func swipeDown(velocity v: XCUIGestureVelocity = .default) { swipe(0.5, 0.25, 0.5, 0.75, v) }
    func swipeLeft(velocity v: XCUIGestureVelocity = .default) { swipe(0.85, 0.5, 0.15, 0.5, v) }
    func swipeRight(velocity v: XCUIGestureVelocity = .default) { swipe(0.15, 0.5, 0.85, 0.5, v) }
    private func swipe(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ v: XCUIGestureVelocity) {
        Still.wait()
        let r = node.frame.intersection(UIScreen.main.bounds)
        guard !r.isNull, !r.isEmpty else { return }
        Touch.drag(CGPoint(x: r.minX + r.width * x0, y: r.minY + r.height * y0), CGPoint(x: r.minX + r.width * x1, y: r.minY + r.height * y1),
                   hold: 0, speed: v.points, rest: 0)
        Still.wait()
    }

    /// A slider is taken at its knob and moved; a wheel is turned as VoiceOver turns it.
    func adjust(toNormalizedSliderPosition to: CGFloat) {
        Still.wait()
        let n = ready(), r = n.frame
        let digits = (n.value ?? "").filter { $0.isNumber || $0 == "," || $0 == "." }.replacingOccurrences(of: ",", with: ".")
        let now = (n.value?.contains("%") == true ? Double(digits).map { $0 / 100 } : nil) ?? 0.5
        Touch.drag(CGPoint(x: r.minX + r.width * CGFloat(min(max(now, 0), 1)), y: r.midY), CGPoint(x: r.minX + r.width * to, y: r.midY), hold: 0.05, speed: 400, rest: 0.1)
        Still.wait()
    }
    func adjust(toPickerWheelValue to: String) {
        let first = node.value ?? ""
        for step in 0..<200 {
            let now = node.value ?? ""
            if now == to || now.hasPrefix(to + " ") || now.split(separator: " ").first.map(String.init) == to { return }
            if step > 0, now == first { break }
            node.object.accessibilityIncrement()
            Quiet.changed()
            Clock.run(0.02)
        }
        XCTFail("the wheel has no \(to)")
        Stop.now()
    }

    func typeKey(_ key: String, modifierFlags: XCUIKeyModifier) {
        XCTFail("keyboard shortcuts only through XCUITest")
        Stop.now()
    }

    func typeText(_ text: String) {
        Clock.until(3) { Keys.responder != nil }
        guard let input = Keys.responder else {
            XCTFail("Neither element nor any descendant has keyboard focus: \(words)")
            Stop.now()
        }
        for c in text {
            switch c {
            case "\u{8}": input.deleteBackward()
            case "\n", "\r": Keys.enter(input)
            default: input.insertText(String(c))
            }
            Clock.run(0.01)
        }
        Still.wait()
    }
}

@MainActor
struct XCUIElementQuery {
    fileprivate let find: () -> [Node]
    fileprivate let words: String

    fileprivate init(_ words: String, _ find: @escaping () -> [Node]) {
        self.words = words
        self.find = find
    }

    private func narrowed(_ how: String, _ keep: @escaping (Node) -> Bool) -> XCUIElementQuery {
        XCUIElementQuery("\(words) \(how)") { [find] in find().filter(keep) }
    }

    subscript(_ key: String) -> XCUIElement {
        XCUIElement("\(words)['\(key)']") { [find] in
            let all = find()
            return all.first { $0.identifier == key } ?? all.first { $0.label == key }
        }
    }
    func matching(_ p: NSPredicate) -> XCUIElementQuery { narrowed("where \(p)") { p.evaluate(with: Seen($0)) } }
    func matching(identifier key: String) -> XCUIElementQuery { narrowed("'\(key)'") { $0.identifier == key || $0.label == key } }
    /// XCUITest means elements that have such an element inside them; a text without children stands for itself there too.
    func containing(_ p: NSPredicate) -> XCUIElementQuery {
        narrowed("with \(p)") { n in
            var yes = p.evaluate(with: Seen(n))
            n.walk { if !yes, p.evaluate(with: Seen($0)) { yes = true } }
            return yes
        }
    }
    func descendants(matching type: XCUIElement.ElementType) -> XCUIElementQuery {
        XCUIElementQuery("\(words) > \(type)") { [find] in
            var out: [Node] = [], seen: Set<ObjectIdentifier> = []
            for top in find() { top.walk { if Kind.matches($0, type), seen.insert(ObjectIdentifier($0)).inserted { out.append($0) } } }
            return out
        }
    }
    var buttons: XCUIElementQuery { descendants(matching: .button) }
    var staticTexts: XCUIElementQuery { descendants(matching: .staticText) }
    var switches: XCUIElementQuery { descendants(matching: .switchType) }
    var scrollViews: XCUIElementQuery { descendants(matching: .scrollView) }

    var firstMatch: XCUIElement { XCUIElement("first of \(words)") { [find] in find().first } }
    func element(boundBy i: Int) -> XCUIElement {
        XCUIElement("\(words) #\(i)") { [find] in
            let all = find()
            return all.indices.contains(i) ? all[i] : nil
        }
    }
    var element: XCUIElement { firstMatch }
    var count: Int { find().count }
    var allElementsBoundByIndex: [XCUIElement] { (0..<count).map { element(boundBy: $0) } }
}

/// What a predicate can ask about an element.
@MainActor
private final class Seen: NSObject {
    @objc let label: String
    @objc let identifier: String
    @objc let value: String?
    init(_ n: Node) {
        label = n.label
        identifier = n.identifier
        value = n.value
        super.init()
    }
}

@MainActor
struct XCUICoordinate {
    private let element: XCUIElement
    private let part: CGVector
    private let more: CGVector

    fileprivate init(_ element: XCUIElement, _ part: CGVector, _ more: CGVector) { (self.element, self.part, self.more) = (element, part, more) }

    func withOffset(_ o: CGVector) -> XCUICoordinate { XCUICoordinate(element, part, CGVector(dx: more.dx + o.dx, dy: more.dy + o.dy)) }
    var screenPoint: CGPoint {
        let r = element.frame
        return CGPoint(x: r.minX + r.width * part.dx + more.dx, y: r.minY + r.height * part.dy + more.dy)
    }
    func tap() {
        Still.wait()
        Touch.tap(screenPoint)
        Still.wait()
    }
    func press(forDuration d: TimeInterval) {
        Still.wait()
        Touch.tap(screenPoint, hold: d)
        Still.wait()
    }
    func press(forDuration d: TimeInterval, thenDragTo to: XCUICoordinate) {
        press(forDuration: d, thenDragTo: to, withVelocity: .default, thenHoldForDuration: 0)
    }
    func press(forDuration d: TimeInterval, thenDragTo to: XCUICoordinate, withVelocity v: XCUIGestureVelocity, thenHoldForDuration h: TimeInterval) {
        Still.wait()
        Touch.drag(screenPoint, to.screenPoint, hold: d, speed: v.points, rest: h)
        Still.wait()
    }
}

@MainActor
final class XCUIApplication: XCUIElement {
    enum State: Int { case unknown = 0, notRunning = 1, runningBackgroundSuspended = 2, runningBackground = 3, runningForeground = 4 }

    var launchArguments: [String] = []
    var state: State { UIApplication.shared.applicationState == .active ? .runningForeground : .runningBackground }

    init() {
        Witness.start()
        super.init("app") { Node.app() }
    }
    /// Another app cannot be read from here: such a test stays with XCUITest.
    init(bundleIdentifier: String) {
        super.init(bundleIdentifier) { nil }
        XCTFail("\(bundleIdentifier) only through XCUITest")
        Stop.now()
    }

    func launch() {
        Tree.wake()
        Cost.of("start") {
            textSize()
            TestRestart.start(launchArguments)
            Quiet.changed()
            Clock.run(0.05)
        }
        Still.wait()
    }
    /// iOS reads this option when a process starts; the app goes on in the same one, so it is set here, and taken back.
    private func textSize() {
        let at = launchArguments.firstIndex(of: "-UIPreferredContentSizeCategoryName").map { $0 + 1 }
        let size = at.flatMap { launchArguments.indices.contains($0) ? UIContentSizeCategory(rawValue: launchArguments[$0]) : nil }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            if let size { scene.traitOverrides.preferredContentSizeCategory = size } else { scene.traitOverrides.remove(UITraitPreferredContentSizeCategory.self) }
        }
    }
    func terminate() {}
    func activate() {}
    func wait(for state: State, timeout: TimeInterval) -> Bool { Clock.until(timeout) { self.state == state } }
}

@MainActor
final class XCUIScreenshot {
    let image: UIImage
    init(_ image: UIImage) { self.image = image }
    var pngRepresentation: Data { image.pngData() ?? Data() }
}

@MainActor
final class XCUIScreen {
    static let main = XCUIScreen()
    func screenshot() -> XCUIScreenshot { XCUIScreenshot(Shot.take()) }
}

@MainActor
final class XCUIDevice {
    static let shared = XCUIDevice()
    enum Appearance { case light, dark }
    enum Button { case home }
    var appearance: Appearance = .light
    var orientation: UIDeviceOrientation = .portrait {
        didSet {
            let mask: UIInterfaceOrientationMask = switch orientation {
            case .landscapeLeft: .landscapeRight
            case .landscapeRight: .landscapeLeft
            case .portraitUpsideDown: .portraitUpsideDown
            default: .portrait
            }
            for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask))
            }
            Clock.run(0.1)
            Still.wait()
        }
    }
    func press(_ button: Button) {
        XCTFail("the home button only through XCUITest")
        Stop.now()
    }
}

extension XCTAttachment {
    /// The pictures are files already where a folder is given; packing each a second time would only cost time.
    @MainActor convenience init(screenshot: XCUIScreenshot) {
        if ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] != nil {
            self.init(string: "see SCREENSHOT_DIR")
        } else {
            self.init(image: screenshot.image)
        }
    }
}

/// `Thread.sleep` in a test would hold the app as well: both share the main thread.
enum Thread {
    static func sleep(forTimeInterval t: TimeInterval) { MainActor.assumeIsolated { Clock.run(t) } }
}

/// Ends the running test the way XCUITest does (`continueAfterFailure == false` stops at the recorded failure).
enum Stop {
    static func now() -> Never {
        NSException(name: .init("HPTestStopped"), reason: "stopped after the recorded failure").raise()
        fatalError("not reached")
    }
}

/// Picture and tree of the app at the moment of every failure, and how long each test took.
final class Witness: NSObject, XCTestObservation {
    nonisolated(unsafe) private static let one = Witness() // holds nothing, registered from the main thread
    @MainActor private static var on = false
    @MainActor static func start() {
        guard !on else { return }
        on = true
        XCTestObservationCenter.shared.addTestObserver(one)
    }
    func testCaseWillStart(_ test: XCTestCase) { MainActor.assumeIsolated { Cost.start() } }
    func testCaseDidFinish(_ test: XCTestCase) {
        let (name, seconds) = (test.name, test.testRun?.testDuration ?? 0)
        MainActor.assumeIsolated { print(String(format: "COST %@ %.1f s: %@", name, seconds, Cost.line)) }
    }
    func testSuiteDidFinish(_ suite: XCTestSuite) { Shot.finish() }

    func testCase(_ test: XCTestCase, didRecord issue: XCTIssue) {
        let name = test.name.filter { $0.isLetter || $0.isNumber }
        let said = issue.compactDescription + " " + String(describing: issue.sourceCodeContext.location)
        MainActor.assumeIsolated {
            guard let dir = ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] else { return }
            let base = URL(fileURLWithPath: dir).appendingPathComponent("fail-\(name)-\(Int(Date().timeIntervalSince1970))")
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? Shot.take().pngData()?.write(to: base.appendingPathExtension("png"))
            try? (said + "\n" + Tree.dump()).write(to: base.appendingPathExtension("txt"), atomically: true, encoding: .utf8)
        }
    }
}

// MARK: - reading and waiting

extension Node {
    /// One top over all windows, the frontmost first as XCUITest lists them.
    @MainActor static func app() -> Node {
        let top = Node(Top(), parent: nil)
        top.adopt(Tree.snapshot().reversed())
        return top
    }
    @MainActor private final class Top: NSObject {
        override var accessibilityFrame: CGRect {
            get { UIScreen.main.bounds }
            set { _ = newValue }
        }
    }
}

@MainActor
private enum Kind {
    static func matches(_ n: Node, _ type: XCUIElement.ElementType) -> Bool {
        if type == .any { return true }
        // iOS calls the alert's view a group (3); XCUITest tells alert and action sheet apart
        if type == .alert { return ((n.object as? UIView)?.next as? UIAlertController)?.preferredStyle == .alert }
        // a button with a menu says pop-up button (14), a SwiftUI switch says toggle (41): button and switch for XCUITest
        if type == .button, n.automation == 14 { return true }
        if type == .switchType, n.automation == 41 { return true }
        // iOS calls a window an application (2)
        if type == .window { return n.object is UIWindow }
        if n.automation > 1 { return n.automation == Int(type.rawValue) }
        let t = n.traits.rawValue
        let toggle = t & (1 << 53) != 0
        switch type {
        case .any: return true
        case .window: return false // above
        case .other: return false
        case .alert: return false // above
        case .navigationBar: return n.object is UINavigationBar
        case .scrollView: return n.object is UIScrollView
        case .segmentedControl: return n.object is UISegmentedControl
        case .switchType: return toggle || n.object is UISwitch
        case .searchField: return n.traits.contains(.searchField)
        case .secureTextField: return (n.object as? UITextField)?.isSecureTextEntry == true
        case .textField: return n.object is UITextField && (n.object as? UITextField)?.isSecureTextEntry == false
        case .button: return n.traits.contains(.button) && !toggle
        case .slider: return n.traits.contains(.adjustable)
        case .pickerWheel: return n.traits.contains(.adjustable) && String(describing: Swift.type(of: n.object)).contains("Picker")
        case .staticText: return n.traits.contains(.staticText) && !n.traits.contains(.button)
        case .image: return n.traits.contains(.image)
        }
    }

    /// Where a finger goes: the element's own point if it names one inside its frame, else the middle.
    static func point(_ n: Node) -> CGPoint {
        let middle = CGPoint(x: n.frame.midX, y: n.frame.midY)
        guard n.object.isAccessibilityElement else { return middle }
        let own = n.object.accessibilityActivationPoint
        return n.frame.insetBy(dx: -1, dy: -1).contains(own) ? own : middle
    }

    static func hittable(_ n: Node) -> Bool {
        let p = point(n)
        guard n.frame.width > 0, n.frame.height > 0, UIScreen.main.bounds.contains(p) else { return false }
        var up: Node.Up? = Node.Up(n.object, n.up)
        while let u = up, !(u.object is UIWindow) { up = u.next }
        guard let window = up?.object as? UIWindow, Touch.hit(p) === window else { return false }
        // iOS keeps a tap on the status bar
        if let bar = window.windowScene?.statusBarManager, !bar.isStatusBarHidden, bar.statusBarFrame.contains(p) { return false }
        // what lies there for VoiceOver: this element, something in it or what holds it
        let there = Tree.at(p, window)
        guard let there else { return true }
        if there === n.object { return true }
        var inside = false
        n.walk { if $0.object === there { inside = true } }
        if inside { return true }
        up = n.up
        while let u = up { if u.object === there { return true }; up = u.next }
        return false
    }

    static func reveal(_ n: Node) {
        _ = n.object.bringIntoView()
        Still.wait()
    }
}

extension NSObject {
    /// iOS brings an element into view for VoiceOver; the same call as XCUITest's before a tap.
    func bringIntoView() -> Bool {
        let s = NSSelectorFromString("_accessibilityScrollToVisible")
        guard responds(to: s) else { return false }
        perform(s)
        MainActor.assumeIsolated { Quiet.changed() }
        return true
    }
}

/// The text field that has the keyboard.
@MainActor
enum Keys {
    static var responder: (any UIKeyInput)? {
        for w in Tree.windows.reversed() { if let r = first(w) { return r } }
        return nil
    }
    /// A search bar says it has the keyboard as well, but takes no letters: its field inside does.
    private static func first(_ v: UIView) -> (any UIKeyInput)? {
        if v.isFirstResponder, let input = v as? any UIKeyInput { return input }
        for s in v.subviews { if let f = first(s) { return f } }
        return nil
    }
    static func enter(_ input: any UIKeyInput) {
        if let field = input as? UITextField {
            if field.delegate?.textFieldShouldReturn?(field) ?? true { field.sendActions(for: .editingDidEndOnExit) }
        } else {
            input.insertText("\n")
        }
    }
}

/// The app is at rest. Takes the place of XCUITest's "wait for the app to idle": nothing wakes its main thread, no page is
/// being pushed or presented, no layer moves. An app that never sleeps (an endless animation) is at rest when several looks
/// in a row find the same elements at the same places.
@MainActor
enum Still {
    /// `Quiet.turn` when the app was last found at rest: with the run loop not run since then nothing can have moved.
    private static var rested = -1

    static func wait(_ limit: TimeInterval = 3) {
        if Quiet.turn == rested { return Cost.note("rest: still at rest") }
        Cost.of("rest") { settled(limit, calm: 0.08, alike: 2) { look() } }
        rested = Quiet.turn
    }
    /// The picture has come to rest: longer than for a tap, since a pause between two loads is no rest.
    static func picture(_ limit: TimeInterval) {
        Cost.of("rest of picture") { settled(limit, calm: 0.2, alike: 3) { Shot.small().hashValue } }
        rested = Quiet.turn
    }

    /// At rest is an app that slept for `calm` seconds or, as many pages never sleep, one that looked the same `alike`
    /// times more while nothing was on its way. A look that stays the same for long is enough even with an animation
    /// left in a layer.
    private static func settled(_ limit: TimeInterval, calm: TimeInterval, alike: Int, _ see: () -> Int) {
        let start = CFAbsoluteTimeGetCurrent()
        var last = see()
        var (slept, same, change) = (0.0, 0, 0.0)
        func done(_ how: String) {
            Cost.note("rest: \(how)")
            Cost.add("(rest after the last change)", CFAbsoluteTimeGetCurrent() - start - change)
        }
        while CFAbsoluteTimeGetCurrent() - start < limit {
            let noise = Quiet.slice(0.04)
            if let noise { slept = 0; Cost.note("noise: \(noise.rawValue)") } else { slept += 0.04 }
            if slept >= calm - 0.001 { return done("quiet") }
            // asleep: it looks as it did
            let now = noise == nil ? last : see()
            if now == last { same += 1 } else { (same, change) = (0, CFAbsoluteTimeGetCurrent() - start) }
            last = now
            if same >= alike, noise != .page, noise != .animation { return done("looks") }
            if same >= 3 * alike, noise != .page { return done("looks, animation left") }
        }
        done("limit")
    }

    private static func look() -> Int {
        var h = Hasher()
        for w in Tree.snapshot() {
            w.walk {
                h.combine($0.identifier)
                h.combine(Int($0.frame.minX))
                h.combine(Int($0.frame.minY))
                h.combine(Int($0.frame.height))
            }
        }
        return h.finalize()
    }
}
