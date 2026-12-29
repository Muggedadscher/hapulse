import Foundation

/// The sections of the overview (port of `SECTION_IDS` and the visibility rule of `Home.tsx`).
public enum HomeSections {
    /// Default order: the hints first (only what deviates from normal).
    public static let ids = ["hints", "scenes", "hero", "energy", "devices", "climate", "blinds", "security", "waste", "nvr",
                             "activity", "rooms"]

    /// The sections to show, in the user's order (`homeSectionOrder`). Hidden ones (`hiddenSections`) are left out, on
    /// the phone (`compact`, the web's < 900 px) also `mobileHiddenSections`; the rooms without a room with devices, the
    /// waste card without bins, the NVR card without a Sentinel connection, the hints card while nothing deviates. `editing`: every card, the hidden
    /// ones and those without content, too; only the waste card without bins and the NVR card without Sentinel stay out.
    public static func visible(order: [String], hidden: [String], mobileHidden: [String], compact: Bool,
                               hasRooms: Bool, hasWaste: Bool, hasNvr: Bool, hasHints: Bool, editing: Bool = false) -> [String] {
        let hiddenSet = Set(hidden), mobileSet = Set(mobileHidden)
        return RoomSections.applyStoredOrder(ids, order).filter { id in
            if !editing, hiddenSet.contains(id) || (compact && mobileSet.contains(id)) { return false }
            switch id {
            case "rooms": return hasRooms || editing
            case "waste": return hasWaste
            case "nvr": return hasNvr
            case "hints": return hasHints || editing
            default: return true
            }
        }
    }
}

/// A room tile of the overview in Glas (port of `GlasRoomTile.tsx` and `roomTone.ts`): its two lines, its tone and
/// what it says to VoiceOver. The rooms list uses the same status words and tone.
public enum RoomTile {
    public enum Tone: String, Sendable { case on, warn, alarm }

    /// How loud a status symbol is (`STATUS_TONE`); an unknown status warns.
    static let statusTone: [String: Tone] = ["grid-2x2": .warn, "door-open": .warn, "car": .alarm, "droplets": .alarm, "flame": .alarm]

    /// `roomTone`: the status first, then yellow while a light is on.
    public static func tone(iconName: String, isStatus: Bool, lightsOn: Int) -> Tone? {
        isStatus ? (statusTone[iconName] ?? .warn) : lightsOn > 0 ? .on : nil
    }

    /// `roomStatusText`: the status in words ("Window open"), nil without one.
    public static func statusText(_ l: Localizer, iconName: String, isStatus: Bool) -> String? {
        guard isStatus else { return nil }
        switch iconName {
        case "grid-2x2": return l.t("hints.windowOpen", ["count": 1])
        case "door-open": return l.t("hints.doorOpen", ["count": 1])
        case "car": return l.t("hints.garageOpen", ["count": 1])
        case "droplets": return l.t("hints.leak")
        case "flame": return l.t("hints.smoke")
        default: return nil
        }
    }

    public struct Lines: Equatable, Sendable {
        public var line1: String
        public var line2: String?
        /// line 2 is a status (shown in `label`, 600)
        public var isStatus: Bool
        public var accessibilityLabel: String
    }

    /// Line 1: temperature and humidity ("21.5° · 45%"), else how many devices. Line 2: the status, else the lights
    /// ("2 lights on", "Lights off"), else the devices when line 1 shows the climate.
    public static func lines(_ l: Localizer, name: String, iconName: String, isStatus: Bool, temperature: Double?,
                             humidity: Double?, lights: Int, lightsOn: Int, devices: Int) -> Lines {
        let locale = l.locale.rawValue
        var climate: [String] = []
        if let temperature { climate.append(NumberFormat.format(temperature, locale: locale, maxDecimals: 1, minDecimals: 1) + "°") }
        if let humidity { climate.append(percent(humidity, locale: locale)) }
        let climateLine = climate.joined(separator: " · ")
        let deviceLine = l.t("home.hero.deviceCount", ["count": .number(Double(devices))])
        let status = statusText(l, iconName: iconName, isStatus: isStatus)
        let lightLine = lights > 0
            ? (lightsOn > 0 ? l.t("glas.hero.lightsOn", ["count": .number(Double(lightsOn))]) : l.t("glas.hero.lightsOff"))
            : nil
        let line1 = climateLine.isEmpty ? deviceLine : climateLine
        let line2 = status ?? lightLine ?? (climateLine.isEmpty ? nil : deviceLine)
        let label = [l.t("home.roomsQuickAccess.roomAria", ["name": .text(name)]), line1, line2].compactMap { $0 }
            .filter { !$0.isEmpty }.joined(separator: ", ")
        return Lines(line1: line1, line2: line2, isStatus: status != nil, accessibilityLabel: label)
    }

    /// `Intl.NumberFormat(locale, { style: 'percent', maximumFractionDigits: 0 })` of a value in percent.
    /// Rounded first, half away from zero like `Intl` (`FormatStyle` alone rounds half to even, and 44.5 / 100
    /// is not exact as a binary number).
    public static func percent(_ value: Double, locale: String) -> String {
        (value.rounded(.toNearestOrAwayFromZero) / 100)
            .formatted(.percent.precision(.fractionLength(0)).rounded(rule: .toNearestOrAwayFromZero)
                .locale(Locale(identifier: locale)))
    }
}

/// The overview's cards in columns on a wide page (web: `.overview-grid` with `useGlasMasonry`): every card keeps its
/// own height and the next one closes up below; a card never moves above one that comes before it.
public enum HomeGrid {
    public static let gap = 20.0
    public static let maxColumns = 4
    /// Narrower, the energy figures and the security rows no longer fit on their line.
    public static let minColumnWidth = 290.0

    /// How many columns of at least `narrowest` fit into `width`.
    public static func columns(_ width: Double, narrowest: Double = minColumnWidth) -> Int {
        guard width.isFinite else { return 1 }
        return min(maxColumns, max(1, Int((width + gap) / (narrowest + gap))))
    }

    /// Columns a section takes: hints, scenes, favourites, cameras and rooms are full rows, the main room is two columns wide.
    public static func span(_ id: String) -> Int {
        if id == "hero" { return 2 }
        return ["hints", "scenes", "devices", "nvr", "rooms"].contains(id) ? maxColumns : 1
    }

    public struct Slot: Equatable, Sendable {
        public var column: Int
        public var span: Int
        public var y: Double
    }

    /// Where the cards go: each into the highest free place, from the left, not above the card before it.
    ///
    /// `fills`: also above it, so that a narrow card closes the gap beside the wide ones before it (security and energy, web
    /// `grid-auto-flow: row dense`).
    public static func place(_ cards: [(span: Int, height: Double)], columns: Int, fills: Bool = false) -> (slots: [Slot], height: Double) {
        guard !fills else { return filled(cards, columns: max(1, columns)) }
        var bottoms = Array(repeating: 0.0, count: max(1, columns))
        var slots: [Slot] = []
        var last = 0.0
        for card in cards {
            let span = min(max(1, card.span), bottoms.count)
            var best = (column: 0, y: Double.infinity)
            for column in 0...(bottoms.count - span) {
                let y = max(last, bottoms[column..<(column + span)].max() ?? 0)
                if y < best.y { best = (column, y) }
            }
            slots.append(Slot(column: best.column, span: span, y: best.y))
            for c in best.column..<(best.column + span) { bottoms[c] = best.y + card.height + gap }
            last = best.y
        }
        return (slots, max(0, (bottoms.max() ?? 0) - gap))
    }

    private static func filled(_ cards: [(span: Int, height: Double)], columns: Int) -> (slots: [Slot], height: Double) {
        var slots: [Slot] = []
        // where each card ends, the gap below it included
        var ends: [Double] = []
        for card in cards {
            let span = min(max(1, card.span), columns), height = card.height + gap
            func isFree(_ column: Int, _ y: Double) -> Bool {
                for (other, end) in zip(slots, ends) where other.column < column + span && column < other.column + other.span {
                    if other.y < y + height && y < end { return false }
                }
                return true
            }
            // the highest free place begins at the top or where a card ends; below all of them there always is one
            var slot = Slot(column: 0, span: span, y: ends.max() ?? 0)
            for y in ([0] + ends).sorted() {
                guard let column = (0...(columns - span)).first(where: { isFree($0, y) }) else { continue }
                slot = Slot(column: column, span: span, y: y)
                break
            }
            slots.append(slot)
            ends.append(slot.y + height)
        }
        return (slots, max(0, (ends.max() ?? 0) - gap))
    }

    /// The sections in rows: the rooms alone (a long, lazy list), everything between them as one block of cards.
    public static func blocks(_ ids: [String]) -> [[String]] {
        ids.reduce(into: [[String]]()) { out, id in
            if id == "rooms" || out.isEmpty || out.last == ["rooms"] { out.append([id]) } else { out[out.count - 1].append(id) }
        }
    }
}
