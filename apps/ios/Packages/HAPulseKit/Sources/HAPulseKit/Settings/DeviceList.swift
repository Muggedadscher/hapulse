import Foundation

/// The entities as the settings list them for an admin (web `EntitiesPage`): by room, those without one, and across all
/// rooms the hidden ones and the favourites. Only what Home Assistant gives a state; hidden ones stay in the list, faded.
public struct DeviceList {
    /// What one page of the list shows.
    public enum Scope: Hashable, Sendable {
        case hidden, favorites, noRoom
        case room(String)

        /// Stable, for identifiers.
        public var id: String {
            switch self {
            case .hidden: "hidden"
            case .favorites: "favorites"
            case .noRoom: "noRoom"
            case .room(let id): "room.\(id)"
            }
        }
    }

    public struct Item: Equatable, Sendable, Identifiable {
        public var id: String
        /// The name in HAPulse.
        public var name: String
        /// Home Assistant's own name, where the one in HAPulse is another.
        public var original: String?
        public var hidden: Bool
        public var favorite: Bool
    }

    private let rooms: [Room]
    private let entities: [String: HAEntity]
    private let overrides: JSONObject
    private let hidden: Set<String>
    private let favorites: Set<String>
    private let locale: Locale

    public init(rooms: [Room], entities: [String: HAEntity], settings: SettingsState, locale: Locale) {
        self.rooms = rooms
        self.entities = entities
        overrides = settings.customization["entityOverrides"]?.object ?? [:]
        hidden = Set(settings.hiddenEntities)
        favorites = Set(settings.favorites)
        self.locale = locale
    }

    /// Home Assistant's name of an entity, its id without one.
    public static func original(_ e: HAEntity) -> String { e.friendlyName ?? e.entityId }

    private func ids(_ scope: Scope) -> [String] {
        switch scope {
        case .hidden: return hidden.filter { entities[$0] != nil }
        case .favorites: return favorites.filter { entities[$0] != nil }
        case .noRoom:
            let placed = Set(rooms.flatMap(\.entityIds))
            return entities.keys.filter { !placed.contains($0) }
        case .room(let id): return rooms.first { $0.id == id }?.entityIds.filter { entities[$0] != nil } ?? []
        }
    }

    public func count(_ scope: Scope) -> Int { ids(scope).count }

    /// The entities of a page by name, the hidden ones too (the page puts them below).
    public func items(_ scope: Scope) -> [Item] { sorted(ids(scope).compactMap(item)) }

    /// Every entity whose name (here or in Home Assistant) or id holds the words, case and accents aside.
    public func search(_ query: String) -> [Item] {
        let q = SettingsNav.fold(query)
        guard !q.isEmpty else { return [] }
        return sorted(entities.keys.compactMap(item).filter { i in
            SettingsNav.fold(i.name).contains(q) || i.id.lowercased().contains(q) || i.original.map { SettingsNav.fold($0).contains(q) } == true
        })
    }

    /// The room an entity stands in.
    public func room(of id: String) -> Room? { rooms.first { $0.entityIds.contains(id) } }

    public func item(_ id: String) -> Item? {
        guard let e = entities[id] else { return nil }
        let original = Self.original(e), own = overrides[id]?["name"]?.string ?? ""
        return Item(id: id, name: own.isEmpty ? original : own, original: own.isEmpty || own == original ? nil : original,
                    hidden: hidden.contains(id), favorite: favorites.contains(id))
    }

    private func sorted(_ items: [Item]) -> [Item] {
        items.sorted {
            let c = JSCompare.locale($0.name, $1.name, locale)
            return c == .orderedSame ? $0.id < $1.id : c == .orderedAscending
        }
    }
}
