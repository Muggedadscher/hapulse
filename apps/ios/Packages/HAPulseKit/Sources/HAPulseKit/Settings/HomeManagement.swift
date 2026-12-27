import Foundation

/// Rooms, names and look as an admin changes them in the settings (web `RoomsPage`, `EntitiesPage`, `NamePage`,
/// `AppearancePage`). Pure: the writers in `HomeSession` lay these over what Home Assistant holds.
public enum HomeManagement {
    /// Longest name of the home HAPulse takes (web `maxLength`, counted like there in UTF-16 units).
    public static let nameLimit = 40

    /// The symbols to choose from, in the web's order; the first is the standard one.
    public static let symbols = ["pulse", "home", "sparkles", "zap", "star", "heart", "flame", "leaf"]

    /// The accent colours to choose from (web `ACCENT_PRESETS`); nil = orange, the standard.
    public static let accents: [(id: String, hue: Double?)] = [
        ("orange", nil), ("red", 3), ("pink", 349), ("purple", 280), ("indigo", 241), ("blue", 211), ("teal", 189), ("green", 135),
    ]

    /// The colour a stored hue is; nil = one of the user's own from the web's former slider.
    public static func accent(of hue: Double?) -> String? { accents.first { $0.hue == hue }?.id }

    /// The colour closest to a hue, for what comes in these colours only (the icon on the Home Screen).
    public static func nearestAccent(to hue: Double?) -> String {
        guard let hue, hue.isFinite else { return accents[0].id }
        func way(_ to: Double) -> Double {
            let d = abs(hue - to).truncatingRemainder(dividingBy: 360)
            return min(d, 360 - d)
        }
        // orange has no hue of its own there: #FF9500
        return accents.min { way($0.hue ?? 35) < way($1.hue ?? 35) }!.id
    }

    /// The full order after the shown rooms were sorted: hidden rooms keep their places between them (web
    /// `withShownOrder`). `all` = every room in the stored order.
    public static func order(_ all: [String], shown: [String]) -> [String] {
        let known = Set(all)
        var seen = Set<String>()
        let moving = shown.filter { known.contains($0) && seen.insert($0).inserted }
        var next = moving.makeIterator()
        return all.map { seen.contains($0) ? next.next() ?? $0 : $0 }
    }

    /// The stored overrides after `id` got a name of its own; an empty one takes it away again. Other fields of the
    /// entity stay (web `handleRename`).
    public static func renaming(_ id: String, _ name: String, in overrides: JSONObject) -> JSONObject {
        var out = overrides
        var entry = overrides[id]?.object ?? [:]
        let name = JSString.trim(name)
        entry["name"] = name.isEmpty ? nil : .string(name)
        out[id] = entry.isEmpty ? nil : .object(entry)
        return out
    }

    /// The name of the home as it is stored: trimmed, at most `nameLimit`; nil = none of its own.
    public static func homeName(_ typed: String) -> String? {
        var name = JSString.trim(typed)
        while name.utf16.count > nameLimit { name.removeLast() }
        name = JSString.trim(name)
        return name.isEmpty ? nil : name
    }

    /// Who manages the settings for everybody, and since when.
    public struct Info: Equatable, Sendable {
        public var since: Date?
        public var by: String
        public var changed: Date?
        public var changedBy: String

        public init?(_ doc: JSONObject?) {
            guard let doc else { return nil }
            since = doc["activatedAt"]?.string.flatMap(ISO8601.parse)
            by = doc["activatedBy"]?["name"]?.string ?? ""
            changed = doc["updatedAt"]?.string.flatMap(ISO8601.parse)
            changedBy = doc["updatedBy"]?["name"]?.string ?? ""
        }
    }
}
