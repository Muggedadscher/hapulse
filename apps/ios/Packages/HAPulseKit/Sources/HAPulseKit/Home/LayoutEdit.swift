import Foundation

/// One step of editing a room page (`pages/Room.tsx`), the overview's chips (`SummaryChipsBar.tsx`) or the pages of the
/// navigation (`app/AppLayout.tsx`). Pure: `patch` gives the changed fields of the admin's `customization` it is handed, so
/// `HomeSession.updateLayout` can do the same step again on the document Home Assistant holds when it is written. The fields are
/// shared by all rooms; only the entry of the room named changes.
public enum LayoutEdit: Equatable, Sendable {
    /// A room's section one place up (`by: -1`) or down (`by: 1`) among `shown`, the sections of edit mode.
    case moveSection(area: String, section: RoomSectionKey, by: Int, shown: [RoomSectionKey])
    /// A room's section half as wide as the page (1) or as wide as it (2) (web `ROOM_MAX_COLS`).
    case sectionWidth(area: String, section: RoomSectionKey, span: Int)
    /// A tile of a section to just before `before` (nil: to the end). `ids`: the room's entities per section as edit mode
    /// shows them, hidden ones included (`RoomSections.build`'s snapshot).
    case moveTile(area: String, section: RoomSectionKey, id: String, before: String?, ids: [RoomSectionKey: [String]])
    /// Where a room's temperature comes from; nil = automatic.
    case temperatureSource(area: String, entityId: String?)
    /// A chip of the overview to just before `before` (nil: to the end) among `shown`.
    case moveChip(SummaryChips.Chip, before: SummaryChips.Chip?, shown: [SummaryChips.Chip])
    /// A chip on or off.
    case showChip(SummaryChips.Chip, Bool)
    /// A page of the navigation within or into a part of the list (`NavEdit`), just before `before` (nil: to its end).
    case movePage(String, to: NavEdit.Part, before: String?)
    /// A page shown or hidden.
    case showPage(String, Bool)

    /// The changed fields; empty when nothing changes.
    public func patch(_ c: JSONObject) -> JSONObject {
        let next = step(c)
        return next.allSatisfy { c[$0.key] == $0.value } ? [:] : next
    }

    private func step(_ c: JSONObject) -> JSONObject {
        switch self {
        case let .moveSection(area, section, dir, shown):
            let stored = Self.strings(c["roomSectionOrder"]?[area])
            guard let order = PageLayout.room.moved(section.rawValue, by: dir, shown: shown.map(\.rawValue), stored: stored) else { return [:] }
            return ["roomSectionOrder": Self.with(c["roomSectionOrder"], area, Self.list(order))]

        case let .sectionWidth(area, section, span):
            guard span == 1 || span == 2 else { return [:] }
            return ["roomSectionSpans": Self.with(c["roomSectionSpans"], RoomWidth.key(area: area, section), .number(Double(span)))]

        case let .moveTile(area, section, id, before, ids):
            let stored = Self.strings(c["entityOrder"]?[area]) ?? []
            // every section as the stored order has it now, then the one step
            let now = ids.mapValues { RoomSections.applyStoredOrder($0, stored) }
            guard let next = Self.moved(id, before: before, in: now[section] ?? []) else { return [:] }
            let room = RoomSections.combinedEntityOrder(section.rawValue, next, now)
            return ["entityOrder": Self.with(c["entityOrder"], area, Self.list(Self.keeping(room, from: stored)))]

        case let .temperatureSource(area, entityId):
            return ["roomTemperatureSource": Self.with(c["roomTemperatureSource"], area, entityId.map(JSONValue.string))]

        case let .moveChip(chip, before, shown):
            guard let next = Self.moved(chip.rawValue, before: before?.rawValue, in: shown.map(\.rawValue)) else { return [:] }
            let stored = Self.strings(c["entityOrder"]?[SummaryChips.orderKey]) ?? []
            return ["entityOrder": Self.with(c["entityOrder"], SummaryChips.orderKey, Self.list(Self.keeping(next, from: stored)))]

        case let .showChip(chip, show):
            // a list from before the newer chips gets them first, as when it is read; without their marks a chip hidden here
            // would come back with the next reading
            let x = SettingsRules.migrateChips(c)
            let stored = SummaryChips.enabled(Self.strings(x["homeChips"]) ?? [])
            let next = stored.filter { $0 != chip.rawValue } + (show ? [chip.rawValue] : [])
            // an empty list means "all"
            guard !next.isEmpty, stored.contains(chip.rawValue) != show else { return [:] }
            return SettingsRules.chipMarks.merging(["homeChips": Self.list(next)]) { $1 }

        case let .movePage(id, part, before):
            let x = SettingsRules.migrateNavOrderV2(c)
            let edit = NavEdit(navOrder: Self.strings(x["navOrder"]) ?? [], hiddenNav: Self.strings(x["hiddenNav"]) ?? [])
            guard let order = edit.moved(id, to: part, before: before) else { return [:] }
            return SettingsRules.navMarks.merging(["navOrder": Self.list(Self.keeping(order, from: Self.strings(x["navOrder"]) ?? []))]) { $1 }

        case let .showPage(id, show):
            guard show || NavEdit.canHide(id) else { return [:] }
            let hidden = Self.strings(c["hiddenNav"]) ?? []
            guard hidden.contains(id) == show else { return [:] }
            return ["hiddenNav": Self.list(hidden.filter { $0 != id } + (show ? [] : [id]))]
        }
    }

    // MARK: lists and maps

    /// `list` with `id` just before `before` (nil: at the end); nil when nothing moves or one of them is not in it.
    static func moved(_ id: String, before: String?, in list: [String]) -> [String]? {
        guard list.contains(id), before != id else { return nil }
        var rest = list.filter { $0 != id }
        if let before {
            guard let at = rest.firstIndex(of: before) else { return nil }
            rest.insert(id, at: at)
        } else {
            rest.append(id)
        }
        return rest == list ? nil : rest
    }

    /// `next`, and the stored ids it does not name (an entity that has no state right now, a chip without its devices, a page
    /// of a newer web), each after the one it stood behind.
    static func keeping(_ next: [String], from stored: [String]) -> [String] {
        var out = next
        var known = Set(next)
        for (i, id) in stored.enumerated() where !known.contains(id) {
            let at = stored[..<i].last(where: known.contains).flatMap(out.firstIndex)
            out.insert(id, at: at.map { $0 + 1 } ?? 0)
            known.insert(id)
        }
        return out
    }

    private static func strings(_ v: JSONValue?) -> [String]? { v?.array?.compactMap(\.string) }
    private static func list(_ ids: [String]) -> JSONValue { .array(ids.map(JSONValue.string)) }

    /// The map with one entry set, or without it (nil).
    private static func with(_ map: JSONValue?, _ key: String, _ value: JSONValue?) -> JSONValue {
        var m = map?.object ?? [:]
        m[key] = value
        return .object(m)
    }
}

/// How wide a room's section is (`customization.roomSectionSpans`, `<area>:<section>`): half the page or all of it. The web
/// takes the whole width while nothing is stored; the app then makes a section as wide as its tiles need.
public enum RoomWidth {
    static func key(area: String, _ section: RoomSectionKey) -> String { "\(area):\(section.rawValue)" }

    /// The stored width, 1 or 2 (web `getRoomSpan`); nil while none is.
    public static func stored(_ customization: JSONObject, area: String, _ section: RoomSectionKey) -> Int? {
        guard let n = customization["roomSectionSpans"]?[key(area: area, section)]?.number, n.isFinite else { return nil }
        return n >= 2 ? 2 : 1
    }

    /// The section's columns in a grid of twice the page's columns, so that half of three columns exists. `own`: the columns the
    /// app gives it while no width is stored.
    public static func units(stored: Int?, own: Int, columns: Int) -> Int {
        switch stored {
        case 1: columns
        case 2: columns * 2
        default: min(own, columns) * 2
        }
    }

    /// The tile columns inside; nil leaves them to the tiles' own width. As wide as the page: the page's columns, so tiles stand
    /// under each other from section to section; else one per tile while they fit.
    public static func tileColumns(stored: Int?, own: Int, columns: Int, tiles: Int) -> Int? {
        switch stored {
        case 2: columns
        case 1: tiles <= max(1, columns / 2) ? tiles : nil
        default: tiles <= min(own, columns) ? tiles : nil
        }
    }
}

/// The pages of the navigation as the settings list them ("Seiten"): what stands in the phone's tab bar and what behind
/// "Mehr". Hidden pages stay where they are in the order.
public struct NavEdit: Equatable, Sendable {
    public enum Part: String, CaseIterable, Sendable { case bar, more }

    /// Every page in order.
    let order: [String]
    public let hidden: Set<String>
    /// Up to and with the fourth visible page; all when at most five are visible.
    public let bar: [String]
    /// The rest. "Einstellungen" is not listed while it is the last one: it can not be hidden and everybody finds it there (one
    /// hidden all the same, by an older web, is listed: only so it can be shown again).
    public let more: [String]

    public init(navOrder: [String], hiddenNav: [String]) {
        let order = RoomSections.applyStoredOrder(Navigation.ids, navOrder)
        let hidden = Set(hiddenNav)
        self.order = order
        self.hidden = hidden
        let visible = order.filter { !hidden.contains($0) }
        guard visible.count > 5, let fourth = order.firstIndex(of: visible[3]) else {
            bar = order
            more = []
            return
        }
        bar = Array(order[...fourth])
        let rest = order[(fourth + 1)...]
        more = Array(rest.last == Self.settings && !hidden.contains(Self.settings) ? rest.dropLast() : rest)
    }

    static let settings = "settings"
    /// The web hides neither the overview nor the settings.
    public static func canHide(_ id: String) -> Bool { id != "overview" && id != settings }

    /// The whole order after a page was put into a part, just before `before` (nil: at the part's end); nil when nothing changes.
    func moved(_ id: String, to part: Part, before: String?) -> [String]? {
        guard order.contains(id), before != id else { return nil }
        let wasInBar = bar.contains(id)
        var rest = order.filter { $0 != id }
        let target: String?
        if let before {
            target = before
        } else if part == .bar {
            // the bar's last place is the fourth: who comes from "Mehr" takes it, the page there moves on; the bar ends with it, so
            // a hidden page stays before it
            target = more.isEmpty ? nil : wasInBar && !hidden.contains(id) ? more.first : bar.last
        } else {
            // "Einstellungen" stays last while it is not listed
            target = order.last == Self.settings && !more.contains(Self.settings) && id != Self.settings ? Self.settings : nil
        }
        if let target {
            guard let at = rest.firstIndex(of: target) else { return nil }
            rest.insert(id, at: at)
        } else {
            rest.append(id)
        }
        // from the bar to the top of "Mehr": the page now fourth is the one below, so it goes first
        if part == .more, wasInBar, !hidden.contains(id) {
            let visible = rest.filter { !hidden.contains($0) }
            if visible.count > 5, let i = visible.firstIndex(of: id), i < 4 {
                let next = visible[4]
                rest.removeAll { $0 == id }
                rest.insert(id, at: rest.firstIndex(of: next)! + 1)
            }
        }
        return rest == order ? nil : rest
    }

    /// Where one step up (`by: -1`) or down (`by: 1`) in the list puts a page; nil at its ends.
    public func step(_ id: String, by dir: Int) -> (part: Part, before: String?)? {
        let list = bar + more
        guard let i = list.firstIndex(of: id), dir == -1 || dir == 1, list.indices.contains(i + dir) else { return nil }
        let inBar = i < bar.count
        if dir < 0 {
            // the first of "Mehr" goes to the bar's last place
            return inBar ? (.bar, list[i - 1]) : i == bar.count ? (.bar, nil) : (.more, list[i - 1])
        }
        // a hidden page next to the bar's last one has no later place in the bar
        if inBar, i == bar.count - 1 || (i == bar.count - 2 && hidden.contains(id) && !more.isEmpty) { return (.more, more.first) }
        let after = list.indices.contains(i + 2) ? list[i + 2] : nil
        return inBar ? (.bar, i + 2 < bar.count ? after : nil) : (.more, after)
    }
}
