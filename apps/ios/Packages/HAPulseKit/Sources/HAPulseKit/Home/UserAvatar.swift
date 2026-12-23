import Foundation

/// The signed-in user's avatar: name, initial and the picture of the person linked to the user (web
/// `useCurrentUserAvatar` in apps/dashboard/src/ha/hooks.ts).
public struct UserAvatar: Equatable, Sendable {
    public var name: String
    public var initial: String
    /// Absolute address of the picture, nil without one.
    public var picture: URL?

    public init(name: String, initial: String, picture: URL?) {
        self.name = name
        self.initial = initial
        self.picture = picture
    }

    /// `base` = the Home Assistant address a relative picture path hangs on (nil in the demo: no picture then).
    public static func make(user: HAUser, entities: [String: HAEntity], base: URL?) -> UserAvatar {
        // several persons can carry the same user: the first id in order, so the choice never flips
        let person = entities.keys.sorted().lazy.compactMap { entities[$0] }.first {
            $0.entityId.hasPrefix("person.") && $0.attributes["user_id"]?.string == user.id
        }
        let friendly = person.map { $0.friendlyName ?? String($0.entityId.dropFirst("person.".count)) }
        let name = !user.name.isEmpty ? user.name : (friendly.flatMap { $0.isEmpty ? nil : $0 } ?? "?")
        return UserAvatar(name: name, initial: initial(of: name), picture: pictureURL(person?.attributes["entity_picture"]?.string, base: base))
    }

    public static func initial(of name: String) -> String {
        name.first.map { String($0).uppercased() } ?? "?"
    }

    /// `resolveEntityPicture`: an absolute picture as it is, a path on the Home Assistant address; nil without either.
    public static func pictureURL(_ pic: String?, base: URL?) -> URL? {
        guard let pic, !pic.isEmpty else { return nil }
        if pic.hasPrefix("http://") || pic.hasPrefix("https://") { return URL(string: pic) }
        guard let base else { return nil }
        // the path carries its own query (`?token=…`), so it is joined as text like the web does
        var root = base.absoluteString
        while root.hasSuffix("/") { root.removeLast() }
        return URL(string: root + (pic.hasPrefix("/") ? pic : "/" + pic))
    }
}
