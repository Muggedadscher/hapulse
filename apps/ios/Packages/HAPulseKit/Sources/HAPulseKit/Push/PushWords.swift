import Foundation
import HAPulsePush

/// The words of the large view under a notification.
public enum PushWords {
    /// "40 Sekunden", "12 Minuten", "2 Stunden": how long it has been so.
    public static func elapsed(_ seconds: TimeInterval, _ l: Localizer) -> String {
        let s = max(1, Int(seconds))
        let unit: Duration.UnitsFormatStyle.Unit = s < 60 ? .seconds : s < 3600 ? .minutes : .hours
        return Duration.seconds(s).formatted(.units(allowed: [unit], width: .wide, maximumUnitCount: 1, fractionalPart: .init(lengthLimits: 0...0, roundingRule: .down))
            .locale(Locale(identifier: l.locale.rawValue)))
    }

    /// "Seit 40 Sekunden nass", for the other dangers "Seit 40 Sekunden".
    public static func since(_ note: PushNote, now: Date, _ l: Localizer) -> String {
        l.t(note.kind == .leak ? "notify.view.wet" : "notify.view.since", ["time": .text(elapsed(now.timeIntervalSince(note.date), l))])
    }

    /// "Neues Bad und Küche trocken"; with many rooms only the first ones.
    public static func dry(_ note: PushNote, _ l: Localizer) -> String? {
        guard let rooms = note.dry, !rooms.isEmpty else { return nil }
        return l.t("notify.view.dry", ["rooms": .text(PushText.list(Array(rooms.prefix(3)), l))])
    }

    public struct Bar: Equatable, Sendable {
        /// 0…1 of the highest bar
        public var height: Double
        /// under every third bar
        public var label: String?
    }

    /// The next hours' rain. A drizzle does not fill the picture: the scale reaches at least 2 mm.
    public static func rain(_ note: PushNote, now: Date, _ l: Localizer, timeZone: TimeZone = .current) -> [Bar] {
        guard let from = note.rainFrom, let amounts = note.rain, !amounts.isEmpty else { return [] }
        let top = max(2, amounts.max() ?? 0)
        let first = Date(timeIntervalSince1970: from / 1000)
        var style = Date.FormatStyle(locale: Locale(identifier: l.locale.rawValue)).hour()
        style.timeZone = timeZone
        return amounts.enumerated().map { i, mm in
            let at = first.addingTimeInterval(Double(i) * 3600)
            let label = i % 3 != 0 ? nil : i == 0 && at <= now ? l.t("notify.view.now") : at.formatted(style)
            return Bar(height: max(0, min(1, mm / top)), label: label)
        }
    }

    /// A button's words. `room`: the danger's.
    public static func action(_ a: PushAction, _ note: PushNote, _ l: Localizer) -> String {
        switch a {
        case .open: l.t("doorbell.openDoor")
        case .live: l.t("doorbell.watchLive")
        case .reply(let i): note.replies.flatMap { $0.indices.contains(i) ? $0[i] : nil } ?? l.t("doorbell.reply")
        case .take: l.t("push.danger.take")
        case .show:
            note.kind == .rain ? l.t("notify.action.windows")
                : note.room.map { l.t("notify.action.room", ["room": .text($0)]) } ?? l.t("notify.action.roomAny")
        case .notToday: l.t("notify.action.notToday")
        }
    }

    /// A quick reply about a parcel has a symbol of its own.
    public static func isParcel(_ text: String) -> Bool {
        parcel.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    private static let parcel = try! NSRegularExpression(pattern: "paket|p[äa]ckchen|liefer|parcel|package|deliver|abstell|vor die t|paquete|colis|pacco|encomenda", options: .caseInsensitive)

    /// The SF Symbol on a button.
    public static func symbol(_ a: PushAction, _ note: PushNote) -> String {
        switch a {
        case .open: return "lock.open"
        case .live: return "video"
        case .reply(let i):
            let text = note.replies.flatMap { $0.indices.contains(i) ? $0[i] : nil } ?? ""
            return isParcel(text) ? "shippingbox" : "text.bubble"
        case .take: return "hand.raised"
        case .show: return note.kind == .rain ? "window.vertical.open" : "house"
        case .notToday: return "bell.slash"
        }
    }
}
