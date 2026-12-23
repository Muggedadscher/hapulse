import Foundation

/// Editing the energy page: what the web's edit mode writes (`pages/Energy.tsx` with the Glas bar,
/// `glas/edit/useGlasSectionEdit.tsx`, core `sizePresets.ts`). Pure: each change is a patch of the admin's layout
/// fields, which `HomeSession.updateLayout` saves. Lists and maps are written whole, as the web does; a field the
/// patch does not name stays.
public enum EnergyLayout {
    /// The only fields the energy page's edit mode writes.
    public static let fields: Set<String> = ["energySectionOrder", "hiddenEnergySections", "mobileHiddenEnergySections",
                                             "energySectionSpans", "energySectionHeights", "tallSections"]
    /// true for a patch of layout fields only, each of its type: lists of ids, maps of numbers (so a mistake never
    /// writes `null` or another type into the shared document).
    public static func isValid(_ patch: JSONObject) -> Bool {
        guard !patch.isEmpty else { return false }
        for (k, v) in patch {
            switch k {
            case "energySectionOrder", "hiddenEnergySections", "mobileHiddenEnergySections", "tallSections":
                guard let a = v.array, a.allSatisfy({ $0.string != nil }) else { return false }
            case "energySectionSpans", "energySectionHeights":
                guard let o = v.object, o.values.allSatisfy({ $0.number?.isFinite == true }) else { return false }
            default:
                return false
            }
        }
        return true
    }

    /// Every card the web knows on this page (`SECTION_TOGGLE_KEYS`).
    public static let cards = ["hero", "now", "battery", "usage", "solar", "devices", "water", "gas"]
    /// Height levels of the classic "⋯" window (`MAX_HEIGHT_LEVEL`).
    public static let maxHeightLevel = 4

    /// The cards in edit mode: every available one in the stored order, hidden ones included (web `visibleIds` while
    /// editing). Same rules as `EnergyPage.sections` without the hiding.
    public static func editSections(_ d: EnergyDashboard, now: Bool, battery: Bool, order: [String]?) -> [String] {
        EnergyPage.sections(d, now: now, battery: battery, order: order, hidden: [], mobileHidden: [], compact: false)
    }

    // MARK: order

    /// The stored order after ‹ › (web `handleMove`): `id` one place earlier (`by: -1`) or later (`by: 1`) among
    /// `shown`, the cards of edit mode. nil = nothing to move (an end, or not shown).
    ///
    /// The web writes the cards of edit mode alone. The app shows fewer ("Now" is not built yet), so a card the web
    /// knows and the app does not show keeps its stored place instead of falling back to its default slot.
    public static func moved(_ id: String, by dir: Int, shown: [String], stored: [String]?) -> [String]? {
        guard let from = shown.firstIndex(of: id), dir == -1 || dir == 1 else { return nil }
        let to = from + dir
        guard shown.indices.contains(to) else { return nil }
        let target = shown[to]
        let slotted = RoomSections.withDefaultSlot(RoomSections.withDefaultSlot(stored, id: "now", anchor: "hero"), id: "battery", anchor: "now") ?? []
        // cards the user's stored order holds (not ones only a default slot put in)
        let kept = (stored ?? []).filter { cards.contains($0) && !shown.contains($0) }
        var full = RoomSections.applyStoredOrder(shown + kept.filter { !shown.contains($0) }, slotted)
        // keep only what the web would keep: the shown cards and known cards the app leaves out
        full = full.filter { shown.contains($0) || kept.contains($0) }
        full.removeAll { $0 == id }
        guard let at = full.firstIndex(of: target) else { return nil }
        full.insert(id, at: dir < 0 ? at : at + 1)
        return full
    }

    /// The stored order after `id` was dragged in the app to just before `before` (nil: to the end) of the shown
    /// cards, built from the web's single moves (`moved`), so a drag ends where the same number of ‹ › would; nil when
    /// nothing moves.
    public static func dragged(_ id: String, before: String?, shown: [String], stored: [String]?) -> [String]? {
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

    /// `hiddenEnergySections` or `mobileHiddenEnergySections` with `id` switched (web `handleToggleHidden`,
    /// `handleToggleMobileHidden`): removed when it is in, added at the end when not.
    public static func toggled(_ field: String, _ id: String, in customization: JSONObject) -> JSONObject {
        let list = customization[field]?.array?.compactMap(\.string) ?? []
        let next = list.contains(id) ? list.filter { $0 != id } : list + [id]
        return [field: .array(next.map(JSONValue.string))]
    }

    // MARK: size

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
    }

    /// The preset a stored size matches, nil for an own size (core `sizePresetOf`).
    public static func preset(of size: Size) -> Preset? {
        guard size.height == 0 else { return nil }
        if size.span == 1 { return size.tall ? nil : .s }
        if size.span == 2 { return size.tall ? .l : .m }
        return nil
    }

    /// The size a preset stands for (core `sizeOfPreset`).
    public static func size(of preset: Preset) -> Size {
        switch preset {
        case .s: Size(span: 1, height: 0, tall: false)
        case .m: Size(span: 2, height: 0, tall: false)
        case .l: Size(span: 2, height: 0, tall: true)
        }
    }

    /// A card's key in `tallSections` (core `tallKey("energy", id)`).
    public static func tallKey(_ id: String) -> String { "energy:\(id)" }

    /// `tallSections` with the key set or removed: order kept, no duplicates (core `withTall`).
    public static func withTall(_ list: [String], _ key: String, _ tall: Bool) -> [String] {
        let rest = list.filter { $0 != key }
        return tall ? rest + [key] : rest
    }

    /// The card's size as stored (web `getSpan`, `getHeightLevel`, `isTall`: tall only without a height cap).
    public static func size(_ id: String, in customization: JSONObject) -> Size {
        let span = EnergyPage.span(id, stored: customization["energySectionSpans"])
        let raw = customization["energySectionHeights"]?[id]?.number ?? 0
        let height = raw.isFinite ? max(0, min(maxHeightLevel, Int(raw))) : 0
        let tallList = customization["tallSections"]?.array?.compactMap(\.string) ?? []
        return Size(span: span, height: height, tall: height == 0 && tallList.contains(tallKey(id)))
    }

    /// The patch for S, M or L (web `handlePreset`): the span, no height cap and the tall mark, each map or list
    /// written whole with the other cards' values kept.
    public static func sizePatch(_ id: String, _ preset: Preset, in customization: JSONObject) -> JSONObject {
        let size = size(of: preset)
        var spans = customization["energySectionSpans"]?.object ?? [:]
        spans[id] = .number(Double(size.span))
        var heights = customization["energySectionHeights"]?.object ?? [:]
        heights[id] = .number(Double(size.height))
        let tallList = customization["tallSections"]?.array?.compactMap(\.string) ?? []
        return [
            "energySectionSpans": .object(spans),
            "energySectionHeights": .object(heights),
            "tallSections": .array(withTall(tallList, tallKey(id), size.tall).map(JSONValue.string)),
        ]
    }
}
