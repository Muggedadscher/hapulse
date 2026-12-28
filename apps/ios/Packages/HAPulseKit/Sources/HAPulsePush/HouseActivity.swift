import Foundation

/// A card on the Lock Screen that shows what is going on in the house just now: the oven heats up, the garage stands open.
/// The push service starts, changes and ends it (`apps/push/src/live.ts`, `livepost.ts`); Apple finds this type by its
/// name, and iOS decodes both halves itself, so names and types are exactly the service's.
public struct HouseActivity: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Hashable, Sendable { case oven, garage }

    /// One per run of the oven or opening of the door; a second card with the same id is a duplicate.
    public var id: String
    public var kind: Kind
    /// Home Assistant's entity: the oven's operation state, the garage door
    public var entity: String
    public var name: String
    /// Heating or open since, in seconds since 1970 (iOS would read a `Date` as seconds since 2001).
    public var since: Double
    /// The language of the cards ("de-DE"), the same one the app has.
    public var locale: String

    public init(id: String, kind: Kind, entity: String, name: String, since: Double, locale: String) {
        self.id = id
        self.kind = kind
        self.entity = entity
        self.name = name
        self.since = since
        self.locale = locale
    }

    public var start: Date { Date(timeIntervalSince1970: since) }

    public enum Phase: String, Codable, Hashable, Sendable {
        case heating, ready, on
        case open, closing, closed

        /// iOS's `relevanceScore`, as the service sends it (`livepost.ts`). With two cards iOS stacks them: an open door
        /// stays in front, its button within reach; closed, it goes behind the oven.
        public var rank: Double {
            switch self {
            case .open, .closing: 70
            case .heating, .ready, .on: 60
            case .closed: 50
            }
        }
    }

    /// What changes while the card stands.
    public struct ContentState: Codable, Hashable, Sendable {
        public var phase: Phase
        /// the oven's temperature as Home Assistant shows it, and its way since the start in even steps
        public var temp: Double?
        public var curve: [Double]?
        /// Home Connect's name of the program ("top_bottom_heating")
        public var program: String?
        /// the door can be closed from here
        public var canClose: Bool?
        /// certainly nobody is at home
        public var nobody: Bool?

        public init(phase: Phase, temp: Double? = nil, curve: [Double]? = nil, program: String? = nil, canClose: Bool? = nil, nobody: Bool? = nil) {
            self.phase = phase
            self.temp = temp
            self.curve = curve
            self.program = program
            self.canClose = canClose
            self.nobody = nobody
        }
    }

    // MARK: a tap on the card

    /// Opens the app at what the card shows.
    public var url: URL? {
        var c = URLComponents()
        c.scheme = "hapulse"
        c.host = "live"
        c.queryItems = [URLQueryItem(name: "entity", value: entity)]
        return c.url
    }

    /// The entity behind such an address; nil: it is another one.
    public static func entity(of url: URL) -> String? {
        guard url.scheme == "hapulse", url.host() == "live" else { return nil }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "entity" }?.value
    }
}

#if os(iOS)
import ActivityKit

extension HouseActivity: ActivityAttributes {}
#endif
