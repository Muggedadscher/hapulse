import Foundation

/// The settings as a file, the same as the web's (`exportSettings`, `importSettings`, `BackupPage`): what one writes the
/// other reads. Tokens never go into it, and loading never takes one out of it.
///
/// Loading differs from the web in two ways, both so that an old file breaks nothing: the addresses of Sentinel, Music
/// Assistant and HAPulse stay as they are (the file has no token for them, and the assistant's address gets the Home
/// Assistant token), and a setting the file does not know yet stays, too, instead of going back to its default.
public enum SettingsBackup {
    public static let fileName = "hapulse-settings.json"
    /// Larger files are no settings.
    public static let maxBytes = 5_000_000
    /// The connections' addresses.
    static let connections: Set<String> = ["scryptedUrl", "maServerUrl", "hapulseUrl"]

    // MARK: saving

    /// The file's content.
    public static func file(_ settings: SettingsState) throws -> Data {
        var out = SettingsWrite.exportable(settings.raw)
        var c = out["customization"]?.object ?? [:]
        if let url = c["scryptedUrl"]?.string { c["scryptedUrl"] = .string(SettingsSecrets.splitUrlToken(url).url) }
        out["customization"] = .object(c)
        // JSON.stringify leaves out what is not set
        out = out.filter { $0.value != .null }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(JSONValue.object(out))
    }

    // MARK: reading

    /// Why a file cannot be loaded.
    public enum Problem: String, Error, Equatable, Sendable, CaseIterable {
        case unreadable, invalidJson, notObject, invalidTheme, invalidMode, invalidAccentHue, invalidRoomOrder, invalidHiddenRooms,
             invalidHiddenEntities, invalidEntityOverrides
    }

    /// The settings in a file (web `validateImport`); a file without `customization` is none, the web would reset
    /// everything with it.
    public static func read(_ data: Data) throws(Problem) -> JSONObject {
        guard data.count <= maxBytes else { throw .unreadable }
        guard let v = try? JSONDecoder().decode(JSONValue.self, from: data) else { throw .invalidJson }
        guard case .object(let d) = v, case .object(let c)? = d["customization"] else { throw .notObject }
        if let theme = d["theme"], SettingsRules.migrateTheme(theme) == nil { throw .invalidTheme }
        if let mode = d["mode"], !SettingsRules.isThemeMode(mode) { throw .invalidMode }
        if let hue = d["accentHue"], hue.number?.isFinite != true { throw .invalidAccentHue }
        func ids(_ key: String) -> Bool { c[key]?.array?.allSatisfy { $0.string != nil } ?? false }
        guard ids("roomOrder") else { throw .invalidRoomOrder }
        guard ids("hiddenRooms") else { throw .invalidHiddenRooms }
        guard ids("hiddenEntities") else { throw .invalidHiddenEntities }
        guard let o = c["entityOverrides"]?.object, o.values.allSatisfy({ $0.object != nil }) else { throw .invalidEntityOverrides }
        return d
    }

    // MARK: loading

    /// Fields to set; nil = the field goes.
    public typealias Patch = [String: JSONValue?]

    /// What loading writes: the shared settings (`top`, `custom`) and the user's own (`own`, their document's fields).
    public struct Change: Equatable, Sendable {
        var top: Patch = [:]
        var custom: Patch = [:]
        var own: Patch = [:]

        /// The file changes nothing.
        public var isEmpty: Bool { sharedIsEmpty && own.isEmpty }
        var sharedIsEmpty: Bool { top.isEmpty && custom.isEmpty }

        func apply(toShared s: inout JSONObject) {
            for (k, v) in top { s[k] = v }
            guard !custom.isEmpty else { return }
            var c = s["customization"]?.object ?? [:]
            for (k, v) in custom { c[k] = v }
            s["customization"] = .object(c)
        }

        /// In `hapulse:user-settings`.
        func apply(toUser d: inout JSONObject) { for (k, v) in own { d[k] = v } }

        /// In the full snapshot (no global management), where some of them are part of `customization`.
        func apply(toSnapshot d: inout JSONObject) {
            var c = d["customization"]?.object ?? [:]
            for (k, v) in own {
                if SettingsRules.userTopKeys.contains(k) { d[k] = v } else { c[k] = v }
            }
            d["customization"] = .object(c)
        }
    }

    /// The change `file` makes to `current`.
    public static func change(_ file: JSONObject, current: SettingsState) -> Change {
        var next = current
        next.applySnapshot(file)
        let given = file["customization"]?.object ?? [:]
        let (from, to) = (SettingsRules.extractGlobal(current.raw), SettingsRules.extractGlobal(next.raw))
        var out = Change()
        for k in SettingsRules.globalTopKeys where set(from[k]) != set(to[k]) {
            // a file leaves out what is not set: no accent and no name are the standard ones, the rest is just unknown
            if file[k] == nil, !["accentHue", "appName", "appIcon"].contains(k) { continue }
            out.top[k] = .some(set(to[k]))
        }
        let (a, b) = (from["customization"]?.object ?? [:], to["customization"]?.object ?? [:])
        for (k, v) in b where a[k] != v && !connections.contains(k) {
            // not in the file: only what a migration made of the file's other fields, never a plain default
            if given[k] == nil, v == SettingsRules.defaultCustomization[k] { continue }
            out.custom[k] = .some(v)
        }
        let (mine, theirs) = (SettingsRules.extractUser(current.raw), SettingsRules.extractUser(next.raw))
        for k in SettingsRules.userTopKeys where file[k] != nil && theirs[k] != mine[k] { out.own[k] = .some(set(theirs[k])) }
        for k in SettingsRules.userCustomizationKeys where given[k] != nil && theirs[k] != mine[k] { out.own[k] = .some(set(theirs[k])) }
        return out
    }

    private static func set(_ v: JSONValue?) -> JSONValue? { v == .null ? nil : v }

    /// The way back: the fields of `change` as they are in `current`.
    static func undo(_ change: Change, current: SettingsState) -> Change {
        let c = current.customization
        var out = Change()
        for k in change.top.keys { out.top[k] = .some(set(current.raw[k])) }
        for k in change.custom.keys { out.custom[k] = .some(c[k]) }
        for k in change.own.keys { out.own[k] = .some(set(SettingsRules.userTopKeys.contains(k) ? current.raw[k] : c[k])) }
        return out
    }

    /// `back` without the shared fields that no longer are what `loaded` wrote: another change came after it and stays.
    static func undoing(_ back: Change, of loaded: Change, in shared: JSONObject) -> Change {
        let c = shared["customization"]?.object ?? [:]
        var out = back
        out.top = back.top.filter { set(shared[$0.key]) == (loaded.top[$0.key] ?? nil) }
        out.custom = back.custom.filter { set(c[$0.key]) == set(loaded.custom[$0.key] ?? nil) }
        return out
    }

    /// The same for the user's own fields, in their document or in the full snapshot.
    static func undoing(_ back: Change, of loaded: Change, inOwn d: JSONObject, isSnapshot: Bool) -> Change {
        let c = d["customization"]?.object ?? [:]
        var out = Change()
        out.own = back.own.filter { k, _ in
            let now = isSnapshot && !SettingsRules.userTopKeys.contains(k) ? c[k] : d[k]
            return set(now) == set(loaded.own[k] ?? nil)
        }
        return out
    }

    // MARK: what changes, for the question before loading

    public enum Kind: String, CaseIterable, Sendable { case rooms, hidden, names, color, homeName, symbol, layout, rest, favorites }

    public struct Difference: Equatable, Sendable {
        public enum Detail: Equatable, Sendable {
            case count(Int, Int)
            /// The accent's hue; nil = the standard one.
            case hue(Double?, Double?)
            case text(String?, String?)
            /// Changed, with nothing to count: another order, or as many as before but others.
            case changed
        }
        public var kind: Kind
        public var detail: Detail
    }

    /// Migration marks and what Glas no longer shows: loaded, but nothing to tell about.
    private static func silent(_ key: String) -> Bool { key.hasSuffix("Migrated") || key == "uiStyle" }

    private static func isLayout(_ key: String) -> Bool {
        ["Order", "Spans", "Heights", "Sections"].contains(where: key.hasSuffix) || ["homeChips", "hiddenNav", "entityOrder"].contains(key)
    }

    /// The lines of the question, in `Kind`'s order. Empty = the file changes nothing anybody would see.
    public static func differences(_ change: Change, current: SettingsState) -> [Difference] {
        let c = current.customization
        func ids(_ v: JSONValue?) -> Int { v?.array?.count ?? 0 }
        func after(_ k: String) -> JSONValue? { change.custom[k] ?? c[k] }
        func count(_ a: Int, _ b: Int) -> Difference.Detail { a == b ? .changed : .count(a, b) }
        func names(_ v: JSONValue?) -> Int { (v?.object ?? [:]).values.filter { !($0["name"]?.string ?? "").isEmpty }.count }
        var out: [Difference] = []
        func add(_ kind: Kind, _ detail: Difference.Detail) { out.append(Difference(kind: kind, detail: detail)) }
        let hidden = ["hiddenEntities", "hiddenRooms"], named: Set = ["roomOrder", "hiddenEntities", "hiddenRooms", "entityOverrides"]
        if change.custom["roomOrder"] != nil { add(.rooms, .changed) }
        if hidden.contains(where: { change.custom[$0] != nil }) {
            add(.hidden, count(hidden.reduce(0) { $0 + ids(c[$1]) }, hidden.reduce(0) { $0 + ids(after($1)) }))
        }
        if change.custom["entityOverrides"] != nil { add(.names, count(names(c["entityOverrides"]), names(after("entityOverrides")))) }
        if let hue = change.top["accentHue"] { add(.color, .hue(current.accentHue, hue?.number)) }
        if let name = change.top["appName"] { add(.homeName, .text(current.appName, name?.string)) }
        if change.top["appIcon"] != nil || change.top["appIconHidden"] != nil { add(.symbol, .changed) }
        let rest = change.custom.keys.filter { !named.contains($0) && !silent($0) }
        if rest.contains(where: isLayout) { add(.layout, .changed) }
        // language, name, speaker and history range are only the user's own; `editingEnabled` does nothing any more
        let own = change.own.keys.contains { $0 != "favorites" && $0 != "editingEnabled" }
        if own || rest.contains(where: { !isLayout($0) }) { add(.rest, .changed) }
        if let f = change.own["favorites"] { add(.favorites, count(current.favorites.count, ids(f))) }
        return out
    }
}
