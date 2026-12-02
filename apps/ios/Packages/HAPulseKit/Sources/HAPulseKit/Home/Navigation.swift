import Foundation

/// The pages of the main navigation in the user's order, split for the phone's tab bar (`NAV_CONFIG`, `orderedIds`,
/// `allVisibleIds`, `showMore` in the web's app/AppLayout.tsx).
public struct NavLayout: Equatable, Sendable {
    /// Every visible page, in order (the iPad sidebar).
    public let visible: [String]
    /// The pages in the phone's tab bar: all when at most five are visible, else the first four.
    public let tabs: [String]
    /// The pages behind "More" on the phone; empty when all fit.
    public let more: [String]

    public var showMore: Bool { !more.isEmpty }
}

public enum Navigation {
    /// The pages in their natural order.
    public static let ids = ["overview", "rooms", "nvr", "pool", "devices", "automations", "energy", "security",
                             "music", "scenes", "system", "settings"]

    /// The stored order first, then pages it does not name; hidden pages left out. More than five visible pages:
    /// four tabs and "More".
    public static func layout(navOrder: [String], hiddenNav: [String]) -> NavLayout {
        let visible = RoomSections.applyStoredOrder(ids, navOrder).filter { !hiddenNav.contains($0) }
        let showMore = visible.count > 5
        return NavLayout(visible: visible, tabs: showMore ? Array(visible.prefix(4)) : visible,
                         more: showMore ? Array(visible.dropFirst(4)) : [])
    }
}
