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
                             "music", "scenes", "assistant", "system", "settings"]

    /// The stored order first, then pages it does not name; hidden pages left out. More than five visible pages:
    /// four tabs and "More".
    public static func layout(navOrder: [String], hiddenNav: [String]) -> NavLayout {
        let visible = RoomSections.applyStoredOrder(ids, navOrder).filter { !hiddenNav.contains($0) }
        let showMore = visible.count > 5
        return NavLayout(visible: visible, tabs: showMore ? Array(visible.prefix(4)) : visible,
                         more: showMore ? Array(visible.dropFirst(4)) : [])
    }
}

/// A group of the iPad sidebar (web `navGroups` in app/glas/navGroups.ts): "Zuhause", "Bereiche", "System".
public struct NavGroup: Equatable, Sendable, Identifiable {
    public enum Kind: String, CaseIterable, Sendable {
        case home, areas, system

        /// The group's title key (`glas.nav.group.*`).
        public var titleKey: String { "glas.nav.group.\(rawValue)" }
    }

    public let kind: Kind
    public let ids: [String]
    public var id: String { kind.rawValue }

    public init(kind: Kind, ids: [String]) {
        self.kind = kind
        self.ids = ids
    }
}

extension Navigation {
    static let groupOf: [String: NavGroup.Kind] = [
        "overview": .home, "rooms": .home, "scenes": .home, "automations": .home, "assistant": .home,
        "nvr": .areas, "pool": .areas, "security": .areas, "energy": .areas, "music": .areas, "devices": .areas,
        "system": .system, "settings": .system,
    ]

    /// The sidebar's groups in their fixed order; inside a group the pages keep the order given; hidden pages and
    /// empty groups are left out; a page the table does not know goes to "Bereiche".
    public static func groups(_ orderedIds: [String], hidden: [String]) -> [NavGroup] {
        let hiddenSet = Set(hidden)
        var byKind: [NavGroup.Kind: [String]] = [:]
        for id in orderedIds where !hiddenSet.contains(id) {
            byKind[groupOf[id] ?? .areas, default: []].append(id)
        }
        return NavGroup.Kind.allCases.compactMap { kind in
            guard let ids = byKind[kind], !ids.isEmpty else { return nil }
            return NavGroup(kind: kind, ids: ids)
        }
    }
}
