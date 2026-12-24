import Foundation

/// What the menu on a long press (or a right click) offers for an entity: the web's `contextActions.ts`, the same
/// actions in the same order. Locks, garage doors, covers, climate and media get no state action: their own controls
/// lead into the confirmations that guard them.
public enum ContextAction: String, Sendable, CaseIterable {
    case activate, details, turnOn, turnOff, run, press, favoriteAdd, favoriteRemove, room, hide

    private static let toggles: Set<String> = ["light", "switch", "fan", "input_boolean"]
    private static let presses: Set<String> = ["button", "input_button"]

    /// - Parameters:
    ///   - favorite: the entity is one of the user's favourites
    ///   - canFavorite: may change favourites (`canFavorite(managed:isAdmin:)`)
    ///   - canHide: may hide entities (an admin)
    ///   - roomId: the visible room the entity belongs to
    ///   - currentRoomId: the room page the menu is on
    public static func list(entityId: String, state: String, favorite: Bool, canFavorite: Bool, canHide: Bool,
                            roomId: String?, currentRoomId: String?) -> [ContextAction] {
        let domain = Rooms.domainOf(entityId)
        // an entity Home Assistant cannot reach gets no state action (the call would fail)
        let live = state != "unavailable"
        var out: [ContextAction] = []
        if domain == "scene", live { out.append(.activate) }
        out.append(.details)
        if toggles.contains(domain), live { out.append(state == "on" ? .turnOff : .turnOn) }
        if domain == "script", live { out.append(.run) }
        if presses.contains(domain), live { out.append(.press) }
        if canFavorite { out.append(favorite ? .favoriteRemove : .favoriteAdd) }
        if let roomId, roomId != currentRoomId { out.append(.room) }
        if canHide { out.append(.hide) }
        return out
    }

    /// The service a state action calls (`contextService`); nil for the others.
    public func service(_ entityId: String) -> (domain: String, service: String)? {
        let domain = Rooms.domainOf(entityId)
        switch self {
        case .activate: return ("scene", "turn_on")
        case .turnOn: return (domain, "turn_on")
        case .turnOff: return (domain, "turn_off")
        case .run: return ("script", "turn_on")
        case .press: return (domain, "press")
        case .details, .favoriteAdd, .favoriteRemove, .room, .hide: return nil
        }
    }

    /// Who may change favourites (`contextRights`): everybody under global management (they are per user there),
    /// otherwise only admins.
    public static func canFavorite(managed: Bool, isAdmin: Bool) -> Bool {
        managed || isAdmin
    }

    public var titleKey: String { "glas.context.\(rawValue)" }

    /// The SF Symbol in the menu (menus carry Apple's symbols, not the web's icons).
    public var symbol: String {
        switch self {
        case .activate: "sparkles"
        case .details: "info.circle"
        case .turnOn, .turnOff: "power" // "poweroff" is a bare circle, the word beside it says which
        case .run: "play"
        case .press: "hand.tap"
        case .favoriteAdd: "star"
        case .favoriteRemove: "star.slash"
        case .room: "door.left.hand.open"
        case .hide: "eye.slash"
        }
    }
}
