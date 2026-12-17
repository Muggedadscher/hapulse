import Foundation

/// How the app writes the user's own settings (the web: ha/userSettingsSync.ts and ha/settingsSync.ts). Pure, so the
/// documents can be tested without a connection.
public enum SettingsWrite {
    /// The user's first own document under global management: the admin's defaults for favourites and language, the
    /// user's old values from the full snapshot for the rest (`seed` of userSettingsSync.ts).
    public static func seedUser(defaults: JSONObject?, legacy: JSONObject?, own: JSONObject) -> JSONObject {
        let lc = legacy?["customization"]?.object ?? [:]
        func old(_ k: String, _ ok: (JSONValue) -> Bool) -> JSONValue {
            if let v = lc[k], ok(v) { return v }
            return own[k] ?? .null
        }
        var doc: JSONObject = [
            "v": 1,
            "language": defaults?["language"] ?? own["language"] ?? "auto",
            "favorites": defaults?["favorites"] ?? own["favorites"] ?? .array([]),
            "libraryPlayerId": old("libraryPlayerId") { $0.string != nil },
            "detailHistoryRange": old("detailHistoryRange") { $0.string != nil },
            "editingEnabled": old("editingEnabled") { $0.bool != nil },
        ]
        if let name = legacy?["userName"], name.string != nil { doc["userName"] = name } else if let n = own["userName"] { doc["userName"] = n }
        // JSON has no "undefined": a value the web would leave out is left out here too
        return doc.filter { $0.value != .null }
    }

    /// The change in the user's own document; every other field stays, also ones the app does not know.
    public static func apply(_ change: HomeSession.UserChange, toUser doc: inout JSONObject) {
        doc["v"] = 1
        if let language = change.language { doc["language"] = .string(language) }
        if let favorites = change.favorites { doc["favorites"] = .array(favorites.map(JSONValue.string)) }
        if let range = change.historyRange { doc["detailHistoryRange"] = .string(range.rawValue) }
    }

    /// The change in the full snapshot (no global management).
    public static func apply(_ change: HomeSession.UserChange, toSnapshot doc: inout JSONObject) {
        if let language = change.language { doc["language"] = .string(language) }
        if let favorites = change.favorites {
            var c = doc["customization"]?.object ?? [:]
            c["favorites"] = .array(favorites.map(JSONValue.string))
            doc["customization"] = .object(c)
        }
        if let range = change.historyRange {
            var c = doc["customization"]?.object ?? [:]
            c["detailHistoryRange"] = .string(range.rawValue)
            doc["customization"] = .object(c)
        }
        if let hue = change.accentHue {
            if let hue { doc["accentHue"] = .number(hue) } else { doc["accentHue"] = nil }
        }
        if change.glassStrength != nil || change.reduceTransparency != nil {
            var c = doc["customization"]?.object ?? [:]
            if let strength = change.glassStrength { c["glassStrength"] = .string(strength.rawValue) }
            if let reduce = change.reduceTransparency { c["reduceTransparency"] = .bool(reduce) }
            doc["customization"] = .object(c)
        }
    }

    /// A snapshot from the app's own state for a user who has none yet: what the web's `exportSettings` writes,
    /// without the tokens that stay on the device.
    public static func exportable(_ raw: JSONObject) -> JSONObject {
        var out = raw
        var c = raw["customization"]?.object ?? [:]
        c["scryptedToken"] = nil
        c["maToken"] = nil
        out["customization"] = .object(c)
        return out
    }
}
