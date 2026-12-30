import Foundation

/// What a notification of the push service carries under `hp` (`apps/push/src/payload.ts`): what happened, where a tap
/// leads and what the large view draws. Language-neutral; the words stand in the alert. A package of its own without
/// anything else, because the extension that loads the picture may use only little memory.
public struct PushNote: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case ring, smoke, gas, leak, alarm, rain, waste, person, fault, camera, message, test

        /// Smoke, gas, water and alarm: nobody can switch these off.
        public var isDanger: Bool { [.smoke, .gas, .leak, .alarm].contains(self) }
    }

    public var kind: Kind
    /// The same notification on every device; a later one with it replaces it.
    public var id: String
    /// When it happened, ms since 1970.
    public var at: Double
    public var entityId: String?
    public var areaId: String?
    public var room: String?
    public var cameraId: String?
    public var lockEntity: String?
    /// The doorbell's `select` with its quick replies, and those that fit into the notification.
    public var replyEntity: String?
    public var replies: [String]?
    /// Water: rooms whose sensors are dry.
    public var dry: [String]?
    /// Rain: the first hour (ms), the amounts from there per hour (mm), the open windows.
    public var rainFrom: Double?
    public var rain: [Double]?
    public var windows: [String]?
    /// Over or taken care of: there is nothing left to press.
    public var done: Bool?
    /// Address of the picture in this house, `live`: with "/live" the current one.
    public var picture: String?
    public var live: Bool?
    /// The text in place of the alert's when the picture could not be loaded.
    public var noPicture: String?
    /// The language of the alert ("de-DE"): the large view speaks the same one, also where the app has its own.
    public var locale: String?

    public init(kind: Kind, id: String, at: Double) {
        self.kind = kind
        self.id = id
        self.at = at
    }

    public var date: Date { Date(timeIntervalSince1970: at / 1000) }

    /// `userInfo` of a notification; nil for one that is not from the service, or of a kind this app does not know yet
    /// (it is still shown, its words stand in the alert).
    public static func read(_ userInfo: [AnyHashable: Any]) -> PushNote? {
        guard let hp = userInfo["hp"] as? [String: Any], JSONSerialization.isValidJSONObject(hp),
              let data = try? JSONSerialization.data(withJSONObject: hp) else { return nil }
        return try? JSONDecoder().decode(PushNote.self, from: data)
    }

    /// The other way round, for the demo home's own notifications.
    public var userInfo: [AnyHashable: Any] {
        guard let data = try? JSONEncoder().encode(self), let hp = try? JSONSerialization.jsonObject(with: data) else { return [:] }
        return ["hp": hp]
    }

    /// Where the picture is, nil without one. Only http(s) addresses.
    public func pictureURL(live: Bool = false) -> URL? {
        guard let picture, let url = URL(string: picture), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              url.host()?.isEmpty == false else { return nil }
        guard live else { return url }
        return self.live == true ? url.appendingPathComponent("live") : nil
    }

    /// The category iOS finds the buttons and the large view by.
    public var category: String { done == true ? kind.rawValue + "-done" : kind.rawValue }
}

/// A button in a notification, as iOS hands its identifier back.
public enum PushAction: Hashable, Sendable {
    case open
    case live
    /// the quick reply at this place of `PushNote.replies`
    case reply(Int)
    /// "Ich kümmere mich"
    case take
    /// the room of a danger, or the open windows
    case show
    case notToday

    public var id: String {
        switch self {
        case .open: "open"
        case .live: "live"
        case .reply(let i): "reply.\(i)"
        case .take: "take"
        case .show: "show"
        case .notToday: "not-today"
        }
    }

    public init?(id: String) {
        switch id {
        case "open": self = .open
        case "live": self = .live
        case "take": self = .take
        case "show": self = .show
        case "not-today": self = .notToday
        default:
            guard id.hasPrefix("reply."), let i = Int(id.dropFirst(6).prefix { $0 != "." }), i >= 0 else { return nil }
            self = .reply(i)
        }
    }

    /// The identifier of a button that iOS shows: a quick reply's carries its words, because the buttons the app has
    /// registered may be older than the notification.
    public func buttonID(_ note: PushNote) -> String {
        guard case .reply(let i) = self, let replies = note.replies, replies.indices.contains(i) else { return id }
        return id + "." + replies[i]
    }

    /// What was pressed. A quick reply says at the door what stood on the button, not what is at that place by now.
    public static func pressed(_ buttonID: String, _ note: inout PushNote) -> PushAction? {
        guard let action = PushAction(id: buttonID) else { return nil }
        guard case .reply = action, buttonID.count > action.id.count + 1 else { return action }
        note.replies = [String(buttonID.dropFirst(action.id.count + 1))]
        return .reply(0)
    }

    /// Opens the app (which asks for the device to be unlocked); the others are done from the lock screen.
    public var opensApp: Bool {
        switch self {
        case .open, .live, .show: true
        case .reply, .take, .notToday: false
        }
    }

    /// The buttons of a notification, from the top. `replies`: how many quick replies there are.
    public static func of(_ note: PushNote) -> [PushAction] {
        guard note.done != true else { return note.kind == .ring && note.cameraId != nil ? [.live] : [] }
        switch note.kind {
        case .ring:
            let replies = note.replyEntity == nil ? 0 : min(2, note.replies?.count ?? 0)
            return (note.lockEntity == nil ? [] : [.open]) + (0..<replies).map(PushAction.reply) + (note.cameraId == nil ? [] : [.live])
        case .smoke, .gas, .leak: return [.take] + (note.areaId == nil ? [] : [.show])
        case .alarm: return [.take]
        case .rain: return [.show, .notToday]
        case .waste, .person, .fault, .camera, .message, .test: return []
        }
    }
}
