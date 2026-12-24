import Foundation

/// The settings as a short list of pages (draft 2, web `components/settings/settingsNav.ts`): which pages the app has,
/// in which group they stand, and what the search finds. The app keeps the web's tree and leaves out what iOS settles
/// (light/dark, glass, transparency; the language is a way into the iOS settings, not a page). Pages the app does not
/// have yet are not listed (an empty row would only lead nowhere).
public enum SettingsPageID: String, CaseIterable, Hashable, Identifiable, Sendable {
    /// who is signed in, the connection, signing out (web: the same page)
    case account
    /// whether this iPad is a Wand-Display (web: the same page, on every device)
    case device
    /// the doorbells and where they ring (admins; web: the same page)
    case doorbell
    /// the house assistant's address, for whoever is no admin (only the app: the web notes its own address)
    case assistant
    /// what HAPulse is connected to, for admins (`ConnectionsPage`)
    case connections
    /// version and source (web: the same page)
    case about

    public var id: String { rawValue }

    /// The page's title (web `SETTINGS_TITLES`, the assistant has its page name).
    public var titleKey: String {
        switch self {
        case .account: "settings.page.account"
        case .device: "device.settings.section"
        case .doorbell: "doorbell.settings.section"
        case .assistant: "nav.assistant"
        case .connections: "settings.page.connections"
        case .about: "settings.page.about"
        }
    }

    /// The texts on the page that the search also reads, so "Abmelden" finds the account (web `PAGE_TEXT`).
    public var textKeys: [String] {
        switch self {
        case .account:
            ["settings.connection.row.status", "settings.connection.row.url", "settings.connection.row.token",
             "settings.connection.row.data", "settings.connection.signOut", "settings.connection.disconnect"]
        case .device: ["device.settings.wallDisplay"]
        case .doorbell:
            ["doorbell.settings.chime", "doorbell.settings.lock", "doorbell.settings.walls", "doorbell.settings.phones",
             "doorbell.settings.speakers", "doorbell.settings.test"]
        case .assistant: ["assistant.address.label"]
        case .connections:
            ["cameraSource.room.title", "nav.music", "nav.assistant", "connections.share", "connections.ownServer", "assistant.address.label"]
        case .about: ["settings.tafel.version", "settings.about.source"]
        }
    }
}

/// A group of rows with its title (web `settingsGroups`).
public enum SettingsGroupID: String, CaseIterable, Sendable {
    case you, home, admin

    public var titleKey: String { "settings.group.\(rawValue)" }
}

/// A group as the list shows it.
public struct SettingsGroup: Identifiable, Equatable, Sendable {
    public let id: SettingsGroupID
    public let pages: [SettingsPageID]
}

/// One way into the search's results: the page, and the text on it that matched (its title when that did).
public struct SettingsHit: Hashable, Sendable {
    public let page: SettingsPageID
    public let key: String
}

public enum SettingsNav {
    /// The groups and their pages for this person. `assistant`: this person can enter the house assistant's address on
    /// this device (not in the demo, and not an admin, who has it with the connections); `admin`: Home Assistant admin;
    /// `pad`: an iPad, which can hang on a wall. "Für dich" holds the language row too, which is no page, so it stands
    /// even when it lists none; an empty group is left out.
    public static func groups(assistant: Bool, admin: Bool, pad: Bool) -> [SettingsGroup] {
        let home: [SettingsPageID] = (admin ? [.doorbell] : []) + (assistant ? [.assistant] : [])
        // the app's further admin pages follow here (rooms, devices, settings for everyone)
        let manage: [SettingsPageID] = admin ? [.connections] : []
        let all = [SettingsGroup(id: .you, pages: pad ? [.device] : []), SettingsGroup(id: .home, pages: home),
                   SettingsGroup(id: .admin, pages: manage)]
        return all.filter { $0.id == .you || !$0.pages.isEmpty }
    }

    /// Every page this person can open: the groups' pages, then the account (the head card leads there) and "About"
    /// (the version in the head card), the order the search lists them in.
    public static func pages(assistant: Bool, admin: Bool, pad: Bool) -> [SettingsPageID] {
        groups(assistant: assistant, admin: admin, pad: pad).flatMap(\.pages) + [.account, .about]
    }

    /// The search (web `searchSettings`): titles first in the order of the list, then texts on the pages; letters
    /// compared without case and accents, so "uber" finds "Über". An empty query finds nothing.
    public static func search(_ query: String, pages: [SettingsPageID], text: (String) -> String) -> [SettingsHit] {
        let q = fold(query)
        guard !q.isEmpty else { return [] }
        func matches(_ key: String) -> Bool { fold(text(key)).contains(q) }
        let titles = pages.filter { matches($0.titleKey) }.map { SettingsHit(page: $0, key: $0.titleKey) }
        let found = Set(titles.map(\.page))
        let inside = pages.filter { !found.contains($0) }.compactMap { page in
            page.textKeys.first(where: matches).map { SettingsHit(page: page, key: $0) }
        }
        return titles + inside
    }

    static func fold(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}
