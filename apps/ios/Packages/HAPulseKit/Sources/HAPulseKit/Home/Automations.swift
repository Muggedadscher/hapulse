import Foundation

/// One automation as the Automations page shows it.
public struct AutomationItem: Equatable, Sendable, Identifiable {
    public enum State: Equatable, Sendable { case on, off, unavailable }

    public var id: String
    public var name: String
    /// The group's name; `Automations.general` for the web's "General" (its label is translated when shown).
    public var category: String
    public var areaId: String?
    public var state: State
    public var lastRun: Date?
    /// It is working at this moment (`current` > 0).
    public var running: Bool
}

/// The rules of the Automations page (web `pages/Automations.tsx`, `ha/automationCategories.ts` and
/// `components/automation/*`): groups, order, search and filters.
public enum Automations {
    /// The group of an automation without any other; stored in the settings under this word, so never translated here.
    public static let general = "General"

    // MARK: the list

    /// All automations, the web's list: hidden ones too.
    public static func items(_ entities: [String: HAEntity], _ registries: Registries?, categoryNames: [String: String]) -> [AutomationItem] {
        let own = entities.values.filter { $0.domain == "automation" }.sorted { $0.entityId < $1.entityId }
        guard !own.isEmpty else { return [] }
        let ids = Set(own.map(\.entityId))
        var entries: [String: EntityEntry] = [:]
        for e in registries?.entities ?? [] where ids.contains(e.entityId) { entries[e.entityId] = e }
        var deviceAreas: [String: String] = [:]
        if entries.values.contains(where: { $0.areaId == nil && $0.deviceId != nil }) {
            for d in registries?.devices ?? [] { deviceAreas[d.id] = d.areaId }
        }
        return own.map { e in
            let entry = entries[e.entityId]
            return AutomationItem(
                id: e.entityId, name: name(e), category: category(e, entry, categoryNames),
                areaId: entry.flatMap { r in r.areaId ?? r.deviceId.flatMap { deviceAreas[$0] } },
                state: e.state == "on" ? .on : e.state == "off" ? .off : .unavailable,
                lastRun: e.attributes["last_triggered"]?.string.flatMap(ISO8601.parse),
                running: (e.attributes["current"]?.number ?? 0) > 0)
        }
    }

    static func name(_ e: HAEntity) -> String {
        e.friendlyName ?? e.entityId.dropFirst("automation.".count).replacingOccurrences(of: "_", with: " ")
    }

    /// Home Assistant's category, else the `category` attribute, else the first word of the entity id, else "General".
    static func category(_ e: HAEntity, _ entry: EntityEntry?, _ names: [String: String]) -> String {
        if let id = entry?.categories["automation"], let name = names[id].map(JSString.trim), !name.isEmpty { return name }
        if let own = e.attributes["category"]?.string, !own.isEmpty { return own }
        let first = String(e.entityId.dropFirst("automation.".count).prefix { $0 != "_" })
        return first.count > 1 ? first.prefix(1).uppercased() + first.dropFirst() : general
    }

    /// Latest run first, then those that never ran by name (web `sortAutomations`).
    public static func sorted(_ items: [AutomationItem], locale: Locale = .current) -> [AutomationItem] {
        items.sorted { a, b in
            switch (a.lastRun, b.lastRun) {
            case let (x?, y?): return x == y ? a.id < b.id : x > y
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil):
                let c = JSCompare.locale(a.name, b.name, locale)
                return c == .orderedSame ? a.id < b.id : c == .orderedAscending
            }
        }
    }

    /// The name inside its own group: "Pool – Automatik nachführen" is "Automatik nachführen" under "Pool". Only when the
    /// group's name stands in front with a separator; "Pool-Licht" and "Poolpumpe" stay.
    public static func shortName(_ name: String, in category: String) -> String {
        let full = JSString.trim(name), group = JSString.trim(category)
        guard !group.isEmpty, let head = full.range(of: group, options: [.anchored, .caseInsensitive]) else { return name }
        let rest = full[head.upperBound...]
        let gap = rest.prefix(while: \.isWhitespace)
        let tail = rest.dropFirst(gap.count)
        guard let mark = tail.first, "–—-:|".contains(mark), !gap.isEmpty || ":|".contains(mark) else { return name }
        let short = tail.dropFirst()
        guard short.first?.isWhitespace == true else { return name }
        let words = JSString.trim(String(short))
        return words.isEmpty ? name : words.prefix(1).uppercased() + words.dropFirst()
    }

    // MARK: the cards

    public static let hero = "hero", activity = "activity"

    public struct Group: Equatable, Sendable, Identifiable {
        /// The web's section id (`cat_pool`): what the order and the hidden cards are stored under.
        public var id: String
        public var category: String
        public var items: [AutomationItem]
        public var active: Int { items.count { $0.state == .on } }
    }

    /// The groups by name in the app's language.
    public static func groups(_ items: [AutomationItem], locale: Locale) -> [Group] {
        let byCategory = Dictionary(grouping: items, by: \.category)
        var used: Set<String> = []
        return byCategory.keys.sorted {
            let c = JSCompare.locale($0, $1, locale)
            return c == .orderedSame ? $0 < $1 : c == .orderedAscending
        }.map { category in
            let base = sectionId(category)
            var id = base, n = 2
            while used.contains(id) {
                id = "\(base)_\(n)"
                n += 1
            }
            used.insert(id)
            return Group(id: id, category: category, items: sorted(byCategory[category] ?? [], locale: locale))
        }
    }

    /// `cat_` + lower case, spaces as `_`, only a–z, 0–9 and `_`.
    static func sectionId(_ category: String) -> String {
        var out = "cat_", inSpace = false
        for u in category.lowercased().utf16 {
            if JSText.isSpace(u) {
                if !inSpace { out += "_" }
                inSpace = true
                continue
            }
            inSpace = false
            if u == 0x5F || (0x61...0x7A).contains(u) || (0x30...0x39).contains(u) { out.append(Character(UnicodeScalar(UInt8(u)))) }
        }
        return out
    }

    /// The cards in the user's order without the hidden ones; those hidden on phones not on a phone.
    public static func sections(_ groups: [Group], order: [String]?, hidden: [String], mobileHidden: [String], compact: Bool) -> [String] {
        let out = Set(compact ? hidden + mobileHidden : hidden)
        return RoomSections.applyStoredOrder([hero, activity] + groups.map(\.id), order).filter { !out.contains($0) }
    }

    /// The figures of the page's head. What Home Assistant could not load counts for neither (the web: as disabled).
    public struct Summary: Equatable, Sendable {
        public var total: Int
        public var active: Int
        public var disabled: Int
        public var categories: Int
        public var last: AutomationItem?
    }

    public static func summary(_ items: [AutomationItem]) -> Summary {
        Summary(total: items.count, active: items.count { $0.state == .on }, disabled: items.count { $0.state == .off },
                categories: Set(items.map(\.category)).count, last: recent(items, limit: 1).first)
    }

    /// The automations that ran last, latest first.
    public static func recent(_ items: [AutomationItem], limit: Int) -> [AutomationItem] {
        Array(sorted(items.filter { $0.lastRun != nil }).prefix(limit))
    }

    // MARK: search

    public struct Filter: Equatable, Sendable {
        public var text = ""
        public var room: String?
        public var category: String?

        public init(text: String = "", room: String? = nil, category: String? = nil) {
            self.text = text
            self.room = room
            self.category = category
        }

        /// A room or a category is chosen (the filter button shows it; the search field shows its own text).
        public var hasChoice: Bool { room != nil || category != nil }
        public var isEmpty: Bool { !hasChoice && JSString.trim(text).isEmpty }
    }

    public static func matches(_ items: [AutomationItem], _ f: Filter) -> [AutomationItem] {
        let q = JSString.trim(f.text).lowercased()
        return items.filter { a in
            if let c = f.category, a.category != c { return false }
            if let r = f.room, a.areaId != r { return false }
            return q.isEmpty || "\(a.name) \(a.id) \(a.category)".lowercased().contains(q)
        }
    }

    /// The rooms that have an automation, by name.
    public static func rooms(_ items: [AutomationItem], _ registries: Registries?, locale: Locale) -> [(id: String, name: String)] {
        let names = Dictionary((registries?.areas ?? []).map { ($0.areaId, $0.name) }, uniquingKeysWith: { _, last in last })
        return Set(items.compactMap(\.areaId)).map { (id: $0, name: names[$0] ?? $0) }.sorted {
            let c = JSCompare.locale($0.name, $1.name, locale)
            return c == .orderedSame ? $0.id < $1.id : c == .orderedAscending
        }
    }

    // MARK: the iPad's columns

    /// Cards in columns, each below the shortest one so far, so they read from left to right. `rows`: a card's height in
    /// rows without its head, which counts like one more and a bit.
    public static func columns(_ ids: [String], into count: Int, rows: (String) -> Int) -> [[String]] {
        var columns = Array(repeating: [String](), count: max(1, count))
        var heights = Array(repeating: 0, count: columns.count)
        for id in ids {
            let i = heights.indices.min { heights[$0] < heights[$1] } ?? 0
            columns[i].append(id)
            heights[i] += 70 + 58 * rows(id)
        }
        return columns
    }

    /// The page's cards from top to bottom: the head always takes the whole width, what stands between lies in columns.
    public static func blocks(_ ids: [String]) -> [[String]] {
        var out: [[String]] = []
        for id in ids {
            if id != hero, let last = out.last, last != [hero] { out[out.count - 1].append(id) } else { out.append([id]) }
        }
        return out
    }
}
