import Foundation
import HAPulsePush

/// The words and the drawing of the cards on the Lock Screen, in the Dynamic Island and on the watch.
public enum HouseWords {
    /// iOS takes a card away after eight hours; a running time needs an end.
    public static let longest: TimeInterval = 12 * 3600

    /// "Heizt vor", "Vorgeheizt", "Offen", "Geschlossen"
    public static func title(_ phase: HouseActivity.Phase, _ l: Localizer) -> String {
        switch phase {
        case .heating: l.t("live.oven.heating")
        case .ready: l.t("live.oven.ready")
        case .on: l.t("live.oven.on")
        case .open: l.t("live.garage.open")
        case .closing: l.t("live.garage.closing")
        case .closed: l.t("live.garage.closed")
        }
    }

    /// "Ober-/Unterhitze"; nil: no program is known, or one without a name here.
    public static func program(_ state: HouseActivity.ContentState, _ l: Localizer) -> String? {
        guard let program = state.program else { return nil }
        let key = "live.oven.program.\(program)", words = l.t(key)
        return words == key ? nil : words
    }

    /// "144°"
    public static func temperature(_ state: HouseActivity.ContentState, _ l: Localizer) -> String? {
        state.temp.map { l.number($0, maxDecimals: 0) + "°" }
    }

    /// The door was told to close from here and nothing came of it: iOS calls such a card old after a minute, and it
    /// shows the open door again.
    public static func shown(_ state: HouseActivity.ContentState, old: Bool) -> HouseActivity.ContentState {
        guard old, state.phase == .closing else { return state }
        var s = state
        s.phase = .open
        s.canClose = true
        return s
    }

    /// After the button: the door moves. Most drives report only open and closed.
    public static func closing(_ state: HouseActivity.ContentState) -> HouseActivity.ContentState {
        var s = state
        s.phase = .closing
        s.canClose = false
        return s
    }

    /// The language of a card: the service writes "de-DE".
    public static func localizer(_ card: HouseActivity) -> Localizer {
        Localizer(locale: AppLocale(rawValue: String(card.locale.prefix(2))) ?? .en)
    }
}

/// The oven's temperature as a line; everything in 0…1 of the drawing's width and height, y upwards.
public enum HouseCurve {
    /// How much of the width the line fills while heating up: it grows quickly at first and never arrives, because the oven
    /// does not say when it will be hot. Once it is, the line goes from edge to edge.
    public static func filled(_ phase: HouseActivity.Phase, elapsed: TimeInterval) -> Double {
        guard phase == .heating else { return 1 }
        let t = max(0, elapsed)
        return max(0.08, t / (t + 240))
    }

    public static func points(_ values: [Double], filled: Double) -> [(x: Double, y: Double)] {
        guard let low = values.min(), let high = values.max() else { return [] }
        let floor = low - 5, ceiling = max(high, floor + 180)
        let last = Double(max(1, values.count - 1))
        // a single value stands where the line has got to
        return values.enumerated().map { i, v in
            (x: values.count == 1 ? filled : Double(i) / last * filled, y: (v - floor) / (ceiling - floor))
        }
    }
}

/// The demo home's cards: the app starts and changes them itself.
public enum HouseDemo {
    public static let prefix = "demo-"
    static let way: [Double] = [20, 22, 25, 29, 36, 44, 52, 62, 73, 85, 93, 101, 108, 116, 124, 134, 144, 151, 157, 162, 168, 174, 179, 182, 185, 187, 188, 188]
    /// how far the oven is when the card starts
    static let begun = 17
    /// steps until it is hot
    public static let steps = way.count - begun

    public static func isDemo(_ card: HouseActivity) -> Bool { card.id.hasPrefix(prefix) }

    public static func oven(now: Date, _ l: Localizer) -> HouseActivity {
        make(.oven, entity: "", name: l.t("live.demo.oven"), since: now.addingTimeInterval(-386), now: now, l)
    }

    /// The oven after so many steps; at the last one it is hot.
    public static func oven(step: Int) -> HouseActivity.ContentState {
        let n = min(way.count, begun + max(0, step))
        return .init(phase: n == way.count ? .ready : .heating, temp: way[n - 1], curve: Array(way.prefix(n)), program: "top_bottom_heating")
    }

    public static func garage(_ door: HAEntity, name: String, now: Date, _ l: Localizer) -> HouseActivity {
        make(.garage, entity: door.entityId, name: name, since: now.addingTimeInterval(-724), now: now, l)
    }

    public static let open = HouseActivity.ContentState(phase: .open, canClose: true, nobody: true)

    private static func make(_ kind: HouseActivity.Kind, entity: String, name: String, since: Date, now: Date, _ l: Localizer) -> HouseActivity {
        .init(id: "\(prefix)\(kind.rawValue)-\(Int(now.timeIntervalSince1970))", kind: kind, entity: entity, name: name,
              since: since.timeIntervalSince1970.rounded(), locale: l.locale.rawValue)
    }
}
