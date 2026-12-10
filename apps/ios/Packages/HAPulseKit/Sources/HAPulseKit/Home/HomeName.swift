import Foundation

/// The overview's title: the name of the home, as Home Assistant has it (its general settings; `zone.home` carries
/// it as its name). The web greets the user there ("Guten Morgen, Alice 👋").
public enum HomeName {
    static let zone = "zone.home"

    /// The home's name, else the app's (`AppBrand.name`): before the entities are in, or for an empty name.
    public static func title(entities: [String: HAEntity], appName: String?) -> String {
        let name = entities[zone]?.friendlyName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? AppBrand.name(appName) : name
    }
}

/// The app's mark in the sidebar (web `PulseLogo` with the settings `appName`, `appIcon`, `appIconHidden`).
public enum AppBrand {
    /// The symbols a user can choose; "pulse" is the default line, the others are Lucide symbols.
    public static let iconIds = ["pulse", "home", "sparkles", "zap", "star", "heart", "flame", "leaf"]

    /// The symbol to show (web `appIconId` in app/appIcon.ts): "pulse" for none, a hidden or an unknown one.
    public static func iconId(_ appIcon: String?, hidden: Bool) -> String {
        guard !hidden, let appIcon, !appIcon.isEmpty, iconIds.contains(appIcon) else { return "pulse" }
        return appIcon
    }

    /// The Lucide symbol of a chosen id, nil for "pulse" (drawn as the line).
    public static func lucide(_ id: String) -> String? {
        switch id {
        case "home": "lucide.house"
        case "sparkles", "zap", "star", "heart", "flame", "leaf": "lucide.\(id)"
        default: nil
        }
    }

    /// The name next to the symbol: the user's, "HAPulse" when there is none (web `appName || 'HAPulse'`).
    public static func name(_ appName: String?) -> String {
        guard let appName, !appName.isEmpty else { return "HAPulse" }
        return appName
    }
}
