import Foundation

/// The attributes the detail lists (web `EntityDetailModal`: `SKIP_ATTRS`, `humanizeKey`, `formatValue`).
public enum EntityAttributes {
    public struct Row: Sendable, Hashable, Identifiable {
        public let key: String
        public let title: String
        public let value: String
        public var id: String { key }
    }

    private static let skipped: Set<String> = [
        "friendly_name", "icon", "entity_picture", "supported_features", "attribution", "hidden_by", "assumed_state", "editable", "restored", "entity_id",
    ]

    /// Sorted by name: the order Home Assistant sends them in is lost in a dictionary.
    public static func rows(_ e: HAEntity, _ l: Localizer) -> [Row] {
        e.attributes.filter { !skipped.contains($0.key) && !$0.key.hasPrefix("_") }.sorted { $0.key < $1.key }
            .map { Row(key: $0.key, title: title($0.key), value: text($0.value, l)) }
    }

    /// "current_temperature" → "Current temperature"
    static func title(_ key: String) -> String {
        let spaced = key.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
        return spaced.prefix(1).uppercased() + spaced.dropFirst()
    }

    static func text(_ v: JSONValue, _ l: Localizer) -> String {
        switch v {
        case .null: return "—"
        case .array(let a): return a.isEmpty ? "—" : a.map { text($0, l) }.joined(separator: ", ")
        case .object:
            let e = JSONEncoder()
            e.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            return (try? e.encode(v)).map { String(decoding: $0, as: UTF8.self) } ?? "—"
        // whole numbers stay ungrouped (ids, bit masks)
        case .number(let n): return n == n.rounded() ? JSString.jsNumber(n) : l.number(n, maxDecimals: 2)
        case .string(let s): return s
        case .bool(let b): return b ? "true" : "false"
        }
    }

    /// The members of a group (groups and light groups name them in `entity_id`).
    public static func members(_ e: HAEntity) -> [String] { e.attributes["entity_id"]?.array?.compactMap(\.string) ?? [] }
}
