import Foundation

/// The name of the home, as Home Assistant has it (its general settings; `zone.home` carries it as its name): small in
/// the overview's bar once its greeting (`DayPart`) has scrolled away.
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

    /// The app's icon on the Home Screen for a colour and a symbol, an icon set of the asset catalogue; nil = the standard
    /// icon, orange with the pulse. A home without a symbol shows the pulse.
    public static func homeIcon(hue: Double?, symbol: String?, hidden: Bool) -> String? {
        let color = HomeManagement.nearestAccent(to: hue), icon = iconId(symbol, hidden: hidden)
        return color == HomeManagement.accents[0].id && icon == "pulse" ? nil : "Icon-\(color)-\(icon)"
    }

    /// The name next to the symbol: the user's, "HAPulse" when there is none (web `appName || 'HAPulse'`).
    public static func name(_ appName: String?) -> String {
        guard let appName, !appName.isEmpty else { return "HAPulse" }
        return appName
    }
}
