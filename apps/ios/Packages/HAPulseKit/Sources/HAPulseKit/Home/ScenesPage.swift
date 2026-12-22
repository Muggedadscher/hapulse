import Foundation

/// The scenes page (web `pages/Scenes.tsx`): the numbers of its head, the activity list and the rooms as sections, as
/// core `scenesPage.ts` counts them. The web keeps Home Assistant's order of the scenes; the app has none and goes by
/// entity id.
public enum ScenesPage {
    /// How many scenes the activity list shows (`SCENE_ACTIVITY_MAX`).
    public static let activityMax = 8
    /// The area id of the scenes without a room (`SCENE_GENERAL`).
    public static let general = "general"

    public static let hero = "hero"
    public static let activity = "activity"

    /// The section of a room, as the stored settings name it.
    public static func sectionId(area: String) -> String { "room_\(area)" }

    /// The area of a room's section, nil for the head and the activity.
    public static func areaId(section: String) -> String? {
        section.hasPrefix("room_") ? String(section.dropFirst("room_".count)) : nil
    }

    // MARK: usage

    /// When a scene was activated last; nil: never, unavailable or unreadable.
    public static func activatedAt(_ scene: HAEntity) -> Date? { JSDate.parse(scene.state) }

    public struct Usage: Equatable, Sendable {
        /// The scenes activated so far, the last one first.
        public var activated: [HAEntity]
        /// How many of them were activated today.
        public var today: Int
        public var last: HAEntity? { activated.first }
        public var recent: [HAEntity] { Array(activated.prefix(activityMax)) }
    }

    public static func usage(_ scenes: [HAEntity], now: Date, timeZone: TimeZone = .current) -> Usage {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        // JavaScript's sort is stable: the same time keeps the order of the scenes
        var used: [(offset: Int, scene: HAEntity, at: Date)] = []
        for (i, scene) in scenes.enumerated() {
            if let at = activatedAt(scene) { used.append((i, scene, at)) }
        }
        used.sort { a, b in a.at == b.at ? a.offset < b.offset : a.at > b.at }
        return Usage(activated: used.map { $0.scene }, today: used.filter { calendar.isDate($0.at, inSameDayAs: now) }.count)
    }

    // MARK: sections

    /// Each scene's area: its own, else its device's; `general` without one. The web takes every registry entry here,
    /// also the ones hidden in Home Assistant.
    public static func areas(_ scenes: [HAEntity], registries: Registries) -> [String: String] {
        var deviceAreas: [String: String?] = [:]
        for d in registries.devices { deviceAreas[d.id] = d.areaId }
        let ids = Set(scenes.map(\.entityId))
        var out: [String: String] = [:]
        for e in registries.entities where ids.contains(e.entityId) { out[e.entityId] = Rooms.areaId(of: e, deviceAreas: deviceAreas) }
        for id in ids where out[id] == nil { out[id] = general }
        return out
    }

    /// The areas that have scenes, by name; `general` last (`sceneAreaIds`).
    public static func areaIds(_ areas: [String], name: (String) -> String?, locale: Locale = .current) -> [String] {
        var seen = Set<String>()
        return areas.filter { seen.insert($0).inserted }.enumerated()
            .sorted { l, r in
                if l.element == general || r.element == general { return r.element == general && l.element != general }
                let c = JSCompare.locale(name(l.element) ?? l.element, name(r.element) ?? r.element, locale)
                return c == .orderedSame ? l.offset < r.offset : c == .orderedAscending
            }
            .map(\.element)
    }

    /// The page's sections in the user's order (`sceneSectionOrder`): hidden ones only in edit mode, the ones hidden on
    /// phones not on a phone.
    public static func sections(_ all: [String], order: [String]?, hidden: [String], mobileHidden: [String],
                                editing: Bool, compact: Bool) -> [String] {
        let ordered = RoomSections.applyStoredOrder(all, order)
        if editing { return ordered }
        let gone = Set(hidden).union(compact ? mobileHidden : [])
        return ordered.filter { !gone.contains($0) }
    }

    /// A section's columns (`sceneSectionSpans`, else the web's default), 1 to 4.
    public static func span(_ id: String, stored: JSONValue?) -> Int {
        if let own = stored?[id]?.number, own.isFinite { return min(HomeGrid.maxColumns, max(1, Int(own))) }
        return id == hero || id == activity ? 2 : 1
    }
}
