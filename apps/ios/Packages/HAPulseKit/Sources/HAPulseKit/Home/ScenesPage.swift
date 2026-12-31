import Foundation

/// The scenes page (web `pages/Scenes.tsx`): the numbers of its head, the activity list and the rooms as sections, as
/// core `scenesPage.ts` counts them. The web keeps Home Assistant's order of the scenes; the app has none and goes by
/// entity id.
public enum ScenesPage {
    /// How many scenes the activity list shows (`SCENE_ACTIVITY_MAX`).
    public static let activityMax = 8
    /// In a column of its own beside the rooms: as many of these as fit.
    public static let recentBeside = 16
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

    /// A section's columns: the head takes the whole row, the activity one of three columns or both of two.
    public static func span(_ id: String, columns: Int) -> Int {
        switch id {
        case hero: HomeGrid.maxColumns
        case activity: columns == 2 ? 2 : 1
        default: 1
        }
    }

    /// At most so many: two for the rooms, one for the activity.
    public static let maxColumns = 3

    /// The rooms that stand across both of the rooms' columns, below the others, so that these two end on one line: as few as
    /// possible, those that fill their row best. A room's head with the gap above it is about as high as a row of tiles.
    /// - Parameters:
    ///   - rows: each room's rows of tiles in one column
    ///   - scenes: how many scenes each room has
    public static func wideRooms(rows: [Int], scenes: [Int]) -> Set<Int> {
        guard rows.count > 1 else { return [] }
        func even(without wide: Set<Int>) -> Bool {
            let units = rows.indices.filter { !wide.contains($0) }.map { rows[$0] + 1 }
            let total = units.reduce(0, +)
            guard total % 2 == 0 else { return false }
            return units.reduce(into: Set([0])) { sums, u in sums.formUnion(sums.map { $0 + u }) }.contains(total / 2)
        }
        func gaps(_ i: Int) -> Int { min(scenes[i] % 3 == 0 ? 0 : 3 - scenes[i] % 3, scenes[i] % 4 == 0 ? 0 : 4 - scenes[i] % 4) * 2 - scenes[i] % 2 }
        if even(without: []) { return [] }
        let one = rows.indices.map { Set([$0]) }.filter(even)
        let sets = one.isEmpty ? rows.indices.flatMap { a in rows.indices.filter { $0 > a }.map { Set([a, $0]) } }.filter(even) : one
        // among equals the last room: the wide ones stand at the end
        return sets.min { l, r in
            let a = l.reduce(0) { $0 + gaps($1) }, b = r.reduce(0) { $0 + gaps($1) }
            return a != b ? a < b : (l.max() ?? 0) > (r.max() ?? 0)
        } ?? []
    }

    /// The page's order with the wide rooms directly behind the last of the others.
    public static func wideLast(_ ids: [String], _ wide: Set<String>) -> [String] {
        guard let last = ids.lastIndex(where: { areaId(section: $0) != nil }) else { return ids }
        return ids[...last].filter { !wide.contains($0) } + ids[...last].filter(wide.contains) + ids[(last + 1)...]
    }

    /// Tiles side by side in a wide room: three where they fill their rows, else as `tileColumns` says.
    public static func wideTiles(_ scenes: Int, else columns: Int) -> Int { scenes % 3 == 0 && scenes % 4 != 0 ? 3 : columns }

    /// A column holds two tiles with their names at full size: two columns on an iPad in portrait, three in landscape.
    public static let minColumnWidth = 330.0

    /// How many tiles stand side by side in a room's section on the iPad: two per column of the page, half as many when
    /// the longest word of a name would not fit into the tile and break in the middle.
    /// - Parameters:
    ///   - width: the page's width
    ///   - letter: the width of a letter of the name at 90 %, so names side by side look alike
    public static func tileColumns(span: Int, columns: Int, width: Double, names: [String], letter: Double) -> Int {
        let span = max(1, min(span, columns))
        let column = (width - HomeGrid.gap * Double(columns - 1)) / Double(columns)
        let section = column * Double(span) + HomeGrid.gap * Double(span - 1)
        let wide = 2 * span
        // the tile without its padding, circle and spaces (`HPSceneTile`)
        let room = (section - 10 * Double(wide - 1)) / Double(wide) - 68
        let word = names.flatMap { $0.split(whereSeparator: \.isWhitespace) }.map(\.count).max() ?? 0
        return Double(word) * letter <= room ? wide : span
    }

    // MARK: texts

    /// The name a scene goes by next to its room: the user's own one as it is, else Home Assistant's without the
    /// room's name, as on the room's page.
    public static func name(_ scene: HAEntity, own: String?, room: String?) -> String {
        if let own { return own }
        let name = SceneLook.name(scene)
        guard let room else { return name }
        let short = RoomSections.stripRoomName(name, room)
        return short.isEmpty ? name : short
    }

    /// When a scene was used last ("Vor 1h"), after a week the date ("9. Juli 2025") instead of the web's many days.
    public static func timeText(_ l: Localizer, _ at: Date, now: Date, timeZone: TimeZone = .current) -> String {
        let s = now.timeIntervalSince(at)
        func t(_ key: String, _ unit: Double) -> String { l.t("scenes.time.\(key)", ["count": .number((s / unit).rounded(.down))]) }
        if s < 60 { return l.t("scenes.time.justNow") }
        if s < 3600 { return t("minutesAgo", 60) }
        if s < 86_400 { return t("hoursAgo", 3600) }
        if s < 2 * 86_400 { return l.t("scenes.time.yesterday") }
        if s < 7 * 86_400 { return t("daysAgo", 86_400) }
        var style = Date.FormatStyle.dateTime.day().month(.wide).year().locale(Locale(identifier: l.locale.rawValue))
        style.timeZone = timeZone
        return at.formatted(style)
    }
}
