import Foundation

/// Editing a page of cards: what the web's edit mode writes (`pages/Home.tsx`, `Energy.tsx`, `System.tsx`, `Security.tsx`,
/// `Scenes.tsx` with the Glas bar `glas/edit/useGlasSectionEdit.tsx`, core `sizePresets.ts`). Pure: each change is a patch of the admin's
/// layout fields, which `HomeSession.updateLayout` saves. Lists and maps are written whole, as the web does; a field
/// the patch does not name stays.
///
/// One value per page. A new page adds its own here and to `all`; without that nothing of it can be saved.
public struct PageLayout: Sendable {
    /// The page in `tallSections` (core `tallKey(page, id)`).
    public let page: String
    /// The page's settings: order, hidden, hidden on phones, columns, height caps.
    public let order, hidden, mobileHidden, spans, heights: String
    /// Cards newer than some stored orders and where they go then (`withDefaultSlot`), in this order.
    let slots: [(id: String, anchor: String)]
    /// The cards the web has on this page, shown by the app or not, in its order. For a page with a card per room or
    /// category only the fixed ones (`roomPrefix`).
    let cards: [String]
    /// Those of them the app does not draw, or not in every home (Sentinel's card only where this device has its token).
    var undrawn: Set<String> = []
    /// The web writes every card with each move, also those it does not show now (`Home.tsx`); the other pages only the shown ones.
    var writesAll = false
    /// How the ids of a card per room or category begin. One the app does not show now (another device gave its first scene
    /// the room a moment ago) keeps its stored place; the web drops it.
    var roomPrefix: String?
    /// A card's columns from the stored map (the page's own defaults).
    let span: @Sendable (String, JSONValue?) -> Int
    /// Cards the app shows in another width than the web while none is stored: then no size is chosen in the bar, so that
    /// S or M is a choice of its own and not taken for "as it was".
    var ownWidths: Set<String> = []
    /// Cards that always take the whole width (web `NO_SIZE_PRESETS`): the bar shows no size for them.
    var fullRows: Set<String> = []
    /// Cards without a title above their surface (the pages' heads).
    var untitled: Set<String> = []
    /// The web only hides cards on this page: no order, no size; it has no fields for them (`order`, `spans`, `heights` empty).
    public var hidesOnly = false
    /// The keys of a card's name and of the web's words "hide …" and "hide … on phones".
    public let nameKey, hideKey, hideMobileKey: @Sendable (String) -> String

    /// The overview. The main room, climate and blinds are not drawn yet, bins and Sentinel only where there are some. The card
    /// "devices" shows the favourites and is called so in the app.
    public static let home = PageLayout(
        page: "home", order: "homeSectionOrder", hidden: "hiddenSections", mobileHidden: "mobileHiddenSections",
        spans: "homeSectionSpans", heights: "homeSectionHeights",
        slots: [],
        cards: HomeSections.ids, undrawn: ["hero", "climate", "blinds", "waste", "nvr"], writesAll: true,
        span: { HomeGrid.span($0, stored: $1) }, ownWidths: ["scenes", "devices"], fullRows: ["hints", "rooms"],
        nameKey: { $0 == "devices" ? "home.favorites.title" : "glas.edit.card.\($0)" },
        hideKey: { $0 == "devices" ? "editBadge.hide" : "home.section.hide.\($0)" },
        hideMobileKey: { $0 == "devices" ? "scenes.section.hideMobileRoom" : "home.section.hideMobile.\($0)" })

    public static let energy = PageLayout(
        page: "energy", order: "energySectionOrder", hidden: "hiddenEnergySections", mobileHidden: "mobileHiddenEnergySections",
        spans: "energySectionSpans", heights: "energySectionHeights",
        slots: [("now", "hero"), ("battery", "now")],
        cards: ["hero", "now", "battery", "usage", "solar", "devices", "water", "gas"],
        span: { EnergyPage.span($0, stored: $1) }, untitled: ["hero"],
        nameKey: { $0 == "hero" ? "nav.overview" : "energy.\($0).title" },
        hideKey: { "energy.section.hide.\(consumption($0))" }, hideMobileKey: { "energy.section.hideMobile.\(consumption($0))" })

    public static let system = PageLayout(
        page: "system", order: "systemSectionOrder", hidden: "hiddenSystemSections", mobileHidden: "mobileHiddenSystemSections",
        spans: "systemSectionSpans", heights: "systemSectionHeights",
        slots: [],
        cards: SystemPage.cards,
        span: { SystemPage.span($0, stored: $1) }, ownWidths: Set(SystemPage.cards), untitled: ["system_hero"],
        nameKey: { id in
            switch id {
            case "system_hero": "nav.overview"
            case "activity": "home.activity.title"
            case "system_monitor": "system.monitor.title"
            default: "system.\(id).title"
            }
        },
        hideKey: { "system.section.hide.\(camel($0))" }, hideMobileKey: { "system.section.hideMobile.\(camel($0))" })

    public static let security = PageLayout(
        page: "security", order: "securitySectionOrder", hidden: "hiddenSecuritySections", mobileHidden: "mobileHiddenSecuritySections",
        spans: "securitySectionSpans", heights: "securitySectionHeights",
        slots: [("garage", "locks"), ("door", "security_hero")],
        cards: SecurityPage.sectionIds, undrawn: ["nvr"],
        span: { SecurityPage.span($0, stored: $1) }, untitled: ["security_hero", "alarm_panel", "door"],
        nameKey: { id in
            switch id {
            case "security_hero": "nav.overview"
            case "alarm_panel": "security.alarmPanel.fallbackName"
            case "cameras": "home.security.camerasLabel"
            case "nvr": "glas.edit.card.nvr"
            case "garage": "garage.title"
            case "door": "door.title"
            case "people", "locks": "security.\(id).title"
            default: "security.section.label.\(id)"
            }
        },
        hideKey: { "security.section.hide.\(camel($0))" }, hideMobileKey: { "security.section.hideMobile.\(camel($0))" })

    /// A card per room besides the two fixed ones: its name is the room's (`PageEditCard(name:)`), "Allgemein" for the
    /// scenes without a room.
    public static let scenes = PageLayout(
        page: "scenes", order: "sceneSectionOrder", hidden: "hiddenSceneSections", mobileHidden: "mobileHiddenSceneSections",
        spans: "sceneSectionSpans", heights: "sceneSectionHeights",
        slots: [],
        cards: [ScenesPage.hero, ScenesPage.activity], roomPrefix: ScenesPage.sectionId(area: ""),
        span: { ScenesPage.span($0, stored: $1, columns: 2) }, ownWidths: [ScenesPage.hero, ScenesPage.activity], untitled: [ScenesPage.hero],
        nameKey: { id in
            switch id {
            case ScenesPage.hero: "nav.overview"
            case ScenesPage.activity: "scenes.activity.title"
            default: "scenes.section.generalLabel"
            }
        },
        hideKey: { ScenesPage.areaId(section: $0) == nil ? "scenes.section.hide.\($0)" : "scenes.section.hideRoom" },
        hideMobileKey: { ScenesPage.areaId(section: $0) == nil ? "scenes.section.hideMobile.\($0)" : "scenes.section.hideMobileRoom" })

    /// A card per category besides the two fixed ones; a category's name is not a text of the app, so the page hands it
    /// to the bar (`PageEditCard(name:)`), and the words around it take it as `label`.
    public static let automations = PageLayout(
        page: "automations", order: "automationSectionOrder", hidden: "hiddenAutomationSections", mobileHidden: "mobileHiddenAutomationSections",
        spans: "automationSectionSpans", heights: "automationSectionHeights",
        slots: [],
        cards: [Automations.hero, Automations.activity], undrawn: [Automations.activity], roomPrefix: "cat_",
        span: { Automations.span($0, stored: $1) }, ownWidths: [Automations.hero, Automations.activity], untitled: [Automations.hero],
        nameKey: { id in
            switch id {
            case Automations.hero: "nav.overview"
            case Automations.activity: "automations.activity.title"
            default: "automations.toolbar.category"
            }
        },
        hideKey: { isFixed($0) ? "automations.section.hide.\($0)" : "automations.section.hideCategory" },
        hideMobileKey: { isFixed($0) ? "automations.section.hideMobile.\($0)" : "automations.section.hideMobileCategory" })

    /// Fixed places as in the web (`pages/Music.tsx`): a card can only be hidden, everywhere or on phones.
    public static let music = PageLayout(
        page: "music", order: "", hidden: "hiddenMusicSections", mobileHidden: "mobileHiddenMusicSections", spans: "", heights: "",
        slots: [],
        cards: Music.Section.allCases.map(\.rawValue),
        span: { _, _ in 1 }, hidesOnly: true,
        nameKey: { id in
            switch id {
            case "now_playing": "music.queue.nowLabel"
            case "other_players": "music.players.title"
            default: "music.\(id).title"
            }
        },
        hideKey: { "music.section.hide.\(camel($0))" }, hideMobileKey: { "music.section.hideMobile.\(camel($0))" })

    /// A room page's sections, for their order alone (`LayoutEdit.moveSection`; the web keeps one per room). The first change
    /// writes the sections the room does not have too, so one that comes later finds its usual place.
    static let room = PageLayout(
        page: "room", order: "", hidden: "", mobileHidden: "", spans: "", heights: "",
        slots: [(RoomSectionKey.garage.rawValue, RoomSectionKey.cover.rawValue)],
        cards: RoomSections.displayOrder.map(\.rawValue), undrawn: Set(RoomSections.displayOrder.map(\.rawValue)),
        span: { _, _ in 1 }, nameKey: { $0 }, hideKey: { $0 }, hideMobileKey: { $0 })

    public static let all: [PageLayout] = [.home, .energy, .system, .security, .scenes, .automations, .music]

    private static func isFixed(_ id: String) -> Bool { id == Automations.hero || id == Automations.activity }

    /// The card "usage" is "consumption" in the web's texts.
    private static func consumption(_ id: String) -> String { id == "usage" ? "consumption" : id }
    /// `alarm_panel` → `alarmPanel`, as the web's texts are named.
    private static func camel(_ id: String) -> String {
        let parts = id.split(separator: "_")
        return parts.dropFirst().reduce(String(parts.first ?? "")) { $0 + $1.prefix(1).uppercased() + $1.dropFirst() }
    }

    /// The height caps of the "⋯" window in points (web `HEIGHT_PX`), level 1 first; level 0 is none.
    public static let caps: [Double] = [180, 280, 400, 560]
    static var maxHeightLevel: Int { caps.count }
    /// Cards marked as taller, of all pages (`<page>:<id>`).
    static let tall = "tallSections"

    /// true for a patch of ONE page's layout fields, each of its type: lists of ids, maps of numbers (so a mistake never
    /// writes `null`, another type or another setting into the shared document).
    public static func isValid(_ patch: JSONObject) -> Bool {
        !patch.isEmpty && all.contains { page in
            patch.allSatisfy { key, value in
                switch key {
                case page.hidden, page.mobileHidden: value.array?.allSatisfy { $0.string != nil } ?? false
                case _ where page.hidesOnly: false
                case page.order, tall: value.array?.allSatisfy { $0.string != nil } ?? false
                case page.spans, page.heights: value.object?.values.allSatisfy { $0.number?.isFinite == true } ?? false
                default: false
                }
            }
        }
    }

    // MARK: order

    /// The stored order after ‹ › (web `handleMove`): `id` one place earlier (`by: -1`) or later (`by: 1`) among
    /// `shown`, the cards of edit mode. nil = nothing to move (an end, or not shown).
    ///
    /// The web writes the cards of edit mode alone. The app can show fewer (energy's "Now", Sentinel's card), so a card
    /// the web knows and the app does not show keeps its stored place instead of falling back to its default slot; with
    /// nothing stored yet, the first change writes the cards the app does not draw (`undrawn`) where the web has them by default
    /// (the web would put them at the end of an order without them), on the overview (`writesAll`) also with a part stored. On a page with fixed cards an id the app does not
    /// know stays too: a card of a newer web.
    public func moved(_ id: String, by dir: Int, shown: [String], stored: [String]?) -> [String]? {
        guard !hidesOnly, let from = shown.firstIndex(of: id), dir == -1 || dir == 1 else { return nil }
        let to = from + dir
        guard shown.indices.contains(to) else { return nil }
        let target = shown[to]
        let own = stored ?? []
        var slotted = slots.reduce(own) { RoomSections.withDefaultSlot($0, id: $1.id, anchor: $1.anchor) ?? $0 }
        // the web's order: what is stored, then the missing cards
        let fills = !undrawn.isEmpty && (own.isEmpty || writesAll)
        if fills {
            slotted = RoomSections.applyStoredOrder(
                cards.filter { shown.contains($0) || undrawn.contains($0) || own.contains($0) } + own.filter { !cards.contains($0) }, slotted)
        }
        // not a card that only a default slot put in
        let kept = slotted.filter { id in
            guard !shown.contains(id), own.contains(id) || (fills && undrawn.contains(id)) else { return false }
            return cards.contains(id) || roomPrefix.map(id.hasPrefix) ?? true
        }
        var full = RoomSections.applyStoredOrder(shown + kept, slotted)
        full.removeAll { $0 == id }
        guard let at = full.firstIndex(of: target) else { return nil }
        full.insert(id, at: dir < 0 ? at : at + 1)
        return full
    }

    /// The stored order after `id` was dragged in the app to just before `before` (nil: to the end) of the shown
    /// cards, built from the web's single moves (`moved`), so a drag ends where the same number of ‹ › would; nil when
    /// nothing moves.
    public func dragged(_ id: String, before: String?, shown: [String], stored: [String]?) -> [String]? {
        guard var at = shown.firstIndex(of: id) else { return nil }
        var rest = shown
        rest.remove(at: at)
        let to: Int
        if let before {
            guard let i = rest.firstIndex(of: before) else { return nil }
            to = i
        } else {
            to = rest.count
        }
        guard to != at else { return nil }
        let dir = to < at ? -1 : 1
        var shown = shown, stored = stored
        while at != to {
            guard let next = moved(id, by: dir, shown: shown, stored: stored) else { return nil }
            shown.swapAt(at, at + dir)
            at += dir
            stored = next
        }
        return stored
    }

    // MARK: hiding

    /// `hidden` or `mobileHidden` with `id` switched (web `handleToggleHidden`, `handleToggleMobileHidden`): removed
    /// when it is in, added at the end when not.
    public func toggled(_ field: String, _ id: String, in customization: JSONObject) -> JSONObject {
        let list = Self.strings(field, in: customization)
        let next = list.contains(id) ? list.filter { $0 != id } : list + [id]
        return [field: .array(next.map(JSONValue.string))]
    }

    /// The same for a wanted state, empty when it is so already: a card another admin hid meanwhile is not shown again.
    public func listed(_ field: String, _ id: String, _ on: Bool, in customization: JSONObject) -> JSONObject {
        Self.strings(field, in: customization).contains(id) == on ? [:] : toggled(field, id, in: customization)
    }

    // MARK: size

    /// Whether the bar offers a size for this card.
    public func hasSize(_ id: String) -> Bool { !hidesOnly && !fullRows.contains(id) }

    /// What the bar shows as chosen: nil for an own size, and for a card without a stored width where the web's differs.
    public func preset(_ id: String, in customization: JSONObject) -> Preset? {
        ownWidths.contains(id) && HomeGrid.span(customization[spans]?[id]) == nil ? nil : size(id, in: customization).preset
    }

    /// S, M and L of the Glas bar (core `SizePreset`).
    public enum Preset: String, CaseIterable, Sendable {
        case s = "S", m = "M", l = "L"
    }

    /// A card's stored size: columns, the height cap (0 = none) and whether it is listed as tall.
    public struct Size: Equatable, Sendable {
        public var span: Int
        public var height: Int
        public var tall: Bool
        public init(span: Int, height: Int, tall: Bool) {
            self.span = span
            self.height = height
            self.tall = tall
        }

        /// The size a preset stands for (core `sizeOfPreset`).
        public init(_ preset: Preset) {
            switch preset {
            case .s: self.init(span: 1, height: 0, tall: false)
            case .m: self.init(span: 2, height: 0, tall: false)
            case .l: self.init(span: 2, height: 0, tall: true)
            }
        }

        /// The preset it matches, nil for an own size (core `sizePresetOf`).
        public var preset: Preset? {
            guard height == 0 else { return nil }
            if span == 1 { return tall ? nil : .s }
            if span == 2 { return tall ? .l : .m }
            return nil
        }
    }

    /// The card's size as stored (web `getSpan`, `getHeightLevel`, `isTall`: tall only without a height cap).
    public func size(_ id: String, in customization: JSONObject) -> Size {
        let raw = customization[heights]?[id]?.number ?? 0
        let height = raw.isFinite ? Int(max(0, min(Double(Self.maxHeightLevel), raw))) : 0
        return Size(span: span(id, customization[spans]), height: height,
                    tall: height == 0 && Self.strings(Self.tall, in: customization).contains("\(page):\(id)"))
    }

    /// The patch for S, M or L (web `handlePreset`): the span, no height cap and the tall mark, each map or list
    /// written whole with the other cards' values kept (one that is no number, which web and app read as none, goes).
    public func sizePatch(_ id: String, _ preset: Preset, in customization: JSONObject) -> JSONObject {
        guard hasSize(id) else { return [:] }
        let size = Size(preset), key = "\(page):\(id)"
        var spanMap = Self.numbers(spans, in: customization)
        spanMap[id] = .number(Double(size.span))
        var heightMap = Self.numbers(heights, in: customization)
        heightMap[id] = .number(Double(size.height))
        // core `withTall`: order kept, no duplicates
        let rest = Self.strings(Self.tall, in: customization).filter { $0 != key }
        return [
            spans: .object(spanMap),
            heights: .object(heightMap),
            Self.tall: .array((size.tall ? rest + [key] : rest).map(JSONValue.string)),
        ]
    }

    /// The patch for a number of columns from the "⋯" window (web `handleSpanChange`): the width alone, a height cap or the
    /// tall mark stays.
    public func columnsPatch(_ id: String, _ columns: Int, in customization: JSONObject) -> JSONObject {
        guard hasSize(id), (1...HomeGrid.maxColumns).contains(columns) else { return [:] }
        var map = Self.numbers(spans, in: customization)
        map[id] = .number(Double(columns))
        return [spans: .object(map)]
    }

    /// The patch for a height level from the "⋯" window (web `patch(id, null, level, …)`): a cap ends "L", none leaves it.
    public func capPatch(_ id: String, _ level: Int, in customization: JSONObject) -> JSONObject {
        guard hasSize(id), (0...Self.maxHeightLevel).contains(level) else { return [:] }
        var map = Self.numbers(heights, in: customization)
        map[id] = .number(Double(level))
        var patch: JSONObject = [heights: .object(map)]
        if level > 0 {
            let key = "\(page):\(id)"
            patch[Self.tall] = .array(Self.strings(Self.tall, in: customization).filter { $0 != key }.map(JSONValue.string))
        }
        return patch
    }

    /// Whether the card shows more than usual ("L"): on the phone never, as in the web below 900 px.
    public func isTall(_ id: String, in customization: JSONObject, compact: Bool) -> Bool {
        !compact && hasSize(id) && size(id, in: customization).tall
    }

    /// How high the card's surface may get: the cap without the title above it, which stays; nil without a cap and on the
    /// phone.
    public func surfaceCap(_ id: String, in customization: JSONObject, compact: Bool) -> Double? {
        guard !compact, hasSize(id) else { return nil }
        let level = size(id, in: customization).height
        return level == 0 ? nil : Self.caps[level - 1] - (untitled.contains(id) ? 0 : Self.titleHeight)
    }

    /// A card's title (44) and the gap below it.
    static let titleHeight = 50.0

    private static func numbers(_ field: String, in customization: JSONObject) -> JSONObject {
        (customization[field]?.object ?? [:]).filter { $0.value.number?.isFinite == true }
    }

    private static func strings(_ field: String, in customization: JSONObject) -> [String] {
        customization[field]?.array?.compactMap(\.string) ?? []
    }
}
