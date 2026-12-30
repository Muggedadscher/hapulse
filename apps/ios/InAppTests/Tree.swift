@testable import HAPulse
import ObjectiveC
import UIKit

/// What VoiceOver and XCUITest see of the app, read inside the app: accessibility elements with their containers.
@MainActor
final class Node {
    /// What holds an element, up to its window. Not the nodes themselves: a node that a query hands out outlives its tree.
    final class Up {
        let object: NSObject
        let next: Up?
        init(_ object: NSObject, _ next: Up?) { (self.object, self.next) = (object, next) }
    }
    let object: NSObject
    let up: Up?
    private(set) var children: [Node] = []
    // read only when a test asks: a tree has hundreds of elements, a question is about a few
    lazy var identifier: String = Tree.text(object, "accessibilityIdentifier") ?? ""
    lazy var label: String = Tree.text(object, "accessibilityLabel") ?? ""
    lazy var value: String? = Tree.text(object, "accessibilityValue")
    lazy var traits: UIAccessibilityTraits = object.accessibilityTraits
    lazy var automation: Int = Tree.number(object, "_accessibilityAutomationType") ?? 0
    lazy var frame: CGRect = {
        let r = (object as? UIView).flatMap { $0.isAccessibilityElement ? nil : $0.convert($0.bounds, to: nil) } ?? object.accessibilityFrame
        // elements out of sight say "nowhere": infinite or not a number
        return [r.minX, r.minY, r.width, r.height].allSatisfy({ $0.isFinite && abs($0) < 1e6 }) ? r : .zero
    }()
    let depth: Int

    init(_ object: NSObject, parent: Node?) {
        self.object = object
        up = parent.map { Up($0.object, $0.up) }
        depth = (parent?.depth ?? -1) + 1
    }

    func adopt(_ nodes: [Node]) { children = nodes }

    func grow(_ seen: inout Set<ObjectIdentifier>) {
        guard depth < 90 else { return }
        for child in Tree.children(object) where seen.insert(ObjectIdentifier(child)).inserted {
            let node = Node(child, parent: self)
            node.grow(&seen)
            children.append(node)
        }
        // a sheet that covers all others hides its siblings from VoiceOver; the dimmed ground beside a sheet says the same of
        // itself, but the sheet is its sibling and stays. What lies behind an alert or a popover XCUITest still finds.
        if let modal = children.last(where: { $0.object.accessibilityViewIsModal && !$0.kind.contains("DimmingView") }), !modal.floats {
            children = [modal]
        }
    }

    private var kind: String { String(describing: type(of: object)) }
    /// An alert, an action sheet or a popover lies in here.
    private var floats: Bool {
        kind.contains("AlertController") || kind.contains("PopoverDimmingView") || children.contains { $0.floats }
    }

    /// This element and everything in it, in the order of the tree.
    func walk(_ visit: (Node) -> Void) {
        for c in children {
            visit(c)
            c.walk(visit)
        }
    }

    var line: String {
        let name = String(describing: type(of: object)).prefix(60)
        return "\(String(repeating: " ", count: depth))\(name) t\(traits.rawValue) a\(automation) id='\(identifier)' label='\(label)' value='\(value ?? "-")' \(Tree.short(frame))"
    }
}

@MainActor
enum Tree {
    static var windows: [UIWindow] {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            .filter { !$0.isHidden && $0.alpha > 0.01 }.sorted { $0.windowLevel < $1.windowLevel }
    }

    /// The last tree is good until the app runs again: test and app share the main thread.
    private static var last: (turn: Int, windows: [Node])?

    static func snapshot() -> [Node] {
        Quiet.listen()
        if let last, last.turn == Quiet.turn { return last.windows }
        let fresh = Cost.of("tree") {
            var seen: Set<ObjectIdentifier> = []
            return windows.map { window in
                let node = Node(window, parent: nil)
                node.grow(&seen)
                return node
            }
        }
        last = (Quiet.turn, fresh)
        return fresh
    }

    static func dump() -> String {
        var out: [String] = []
        for window in snapshot() {
            out.append(window.line)
            window.walk { out.append($0.line) }
        }
        return out.joined(separator: "\n")
    }

    static func children(_ object: NSObject) -> [NSObject] {
        if object.accessibilityElementsHidden { return [] }
        if let view = object as? UIView, view.isHidden || view.alpha < 0.01 { return [] }
        if let list = object.accessibilityElements, !list.isEmpty { return list.compactMap { $0 as? NSObject } }
        let count = object.accessibilityElementCount()
        if count != NSNotFound, count > 0, count < 5000 {
            return (0..<count).compactMap { object.accessibilityElement(at: $0) as? NSObject }
        }
        return (object as? UIView)?.subviews ?? []
    }

    /// Attributed texts come back as their characters.
    static func text(_ object: NSObject, _ key: String) -> String? {
        guard object.responds(to: NSSelectorFromString(key)) else { return nil }
        let raw = object.value(forKey: key)
        return (raw as? String) ?? (raw as? NSAttributedString)?.string
    }

    static func number(_ object: NSObject, _ key: String) -> Int? {
        guard object.responds(to: NSSelectorFromString(key)) else { return nil }
        return (object.value(forKey: key) as? NSNumber)?.intValue
    }

    /// The element a finger or VoiceOver finds at a point of the window; nil when iOS does not say.
    static func at(_ p: CGPoint, _ window: UIWindow) -> NSObject? {
        let s = NSSelectorFromString("_accessibilityHitTest:withEvent:")
        guard let m = class_getInstanceMethod(type(of: window), s) else { return nil }
        typealias F = @convention(c) (AnyObject, Selector, CGPoint, AnyObject?) -> Unmanaged<AnyObject>?
        return unsafeBitCast(method_getImplementation(m), to: F.self)(window, s, window.convert(p, from: nil), nil)?.takeUnretainedValue() as? NSObject
    }

    static func short(_ r: CGRect) -> String { "(\(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))x\(Int(r.height)))" }

    /// Turns on what a test or VoiceOver turns on; without it SwiftUI builds no elements.
    static func wake() {
        for name in ["_AXSSetAutomationEnabled", "_AXSApplicationAccessibilitySetEnabled"] {
            guard let f = dlsym(library, name) else { print("no \(name)"); continue }
            unsafeBitCast(f, to: (@convention(c) (Int32) -> Void).self)(1)
        }
    }

    private static let library = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW)
}
