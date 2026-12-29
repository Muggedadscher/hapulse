@testable import HAPulse
import ObjectiveC
import UIKit

/// What VoiceOver and XCUITest see of the app, read inside the app: accessibility elements with their containers.
@MainActor
final class Node {
    let object: NSObject
    weak var parent: Node?
    private(set) var children: [Node] = []
    let identifier: String
    let label: String
    let value: String?
    let traits: UIAccessibilityTraits
    let frame: CGRect
    let automation: Int
    let depth: Int

    init(_ object: NSObject, parent: Node?) {
        self.object = object
        self.parent = parent
        depth = (parent?.depth ?? -1) + 1
        identifier = Tree.text(object, "accessibilityIdentifier") ?? ""
        label = Tree.text(object, "accessibilityLabel") ?? ""
        value = Tree.text(object, "accessibilityValue")
        traits = object.accessibilityTraits
        automation = Tree.number(object, "_accessibilityAutomationType") ?? 0
        if let view = object as? UIView, !view.isAccessibilityElement {
            frame = view.convert(view.bounds, to: nil)
        } else {
            frame = object.accessibilityFrame
        }
    }

    func grow(_ seen: inout Set<ObjectIdentifier>) {
        guard depth < 90 else { return }
        for child in Tree.children(object) where seen.insert(ObjectIdentifier(child)).inserted {
            let node = Node(child, parent: self)
            node.grow(&seen)
            children.append(node)
        }
        // a window or sheet that covers all others hides its siblings from VoiceOver
        if let modal = children.last(where: { $0.object.accessibilityViewIsModal }) { children = [modal] }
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

    static func snapshot() -> [Node] {
        var seen: Set<ObjectIdentifier> = []
        return windows.map { window in
            let node = Node(window, parent: nil)
            node.grow(&seen)
            return node
        }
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
