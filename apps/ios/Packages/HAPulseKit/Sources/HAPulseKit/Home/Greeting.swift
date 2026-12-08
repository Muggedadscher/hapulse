import Foundation

/// The overview's greeting (web components/home/greeting.ts and `GreetingBlock`): "Guten Morgen, Alice 👋" and the
/// line below it.
public enum Greeting {
    /// "Guten Morgen" before 12, "Guten Tag" before 17, else "Guten Abend" (local hour 0–23).
    public static func key(hour: Int) -> String {
        if hour < 12 { return "home.greeting.morning" }
        if hour < 17 { return "home.greeting.afternoon" }
        return "home.greeting.evening"
    }

    /// A person's name: its friendly name, else the part of the id after the domain.
    static func personName(_ e: HAEntity) -> String {
        if let v = e.attributes["friendly_name"], v != .null, let s = v.string { return s }
        let parts = e.entityId.components(separatedBy: ".")
        return parts.count > 1 ? parts[1] : ""
    }

    /// The name to greet (web `useDisplayName`): the user's own name from the settings, else the person linked to
    /// the account, else the account's name, else the first person. An empty name counts (then no name is shown).
    /// The web takes "the first person" in Home Assistant's order; the app's entities have none, so it takes them
    /// by id (stable from start to start).
    public static func displayName(userName: String?, user: HAUser?, entities: [String: HAEntity]) -> String? {
        if let userName { return userName }
        let persons = entities.keys.filter { $0.hasPrefix("person.") }.sorted().compactMap { entities[$0] }
        if let user, let linked = persons.first(where: { $0.attributes["user_id"]?.string == user.id }) {
            return personName(linked)
        }
        if let user { return user.name }
        return persons.first.map(personName)
    }

    /// The title: the greeting with the name (trimmed; none when empty) and the waving hand.
    public static func title(_ l: Localizer, hour: Int, name: String?) -> String {
        let greeting = l.t(key(hour: hour))
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let text = trimmed.isEmpty ? greeting : l.t("home.greeting.withName", ["greeting": .text(greeting), "name": .text(trimmed)])
        return text + " 👋"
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
