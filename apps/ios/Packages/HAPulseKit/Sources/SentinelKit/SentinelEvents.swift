import Foundation
import HAPulseKit

/// Classes of an event, anything unknown counts as `motion`. `ring` = the doorbell was pressed (plugin with feature
/// `ring`). Port of the event helpers in `@sentinel-nvr/web/api` (`model.ts`).
public enum SentinelEventClass: String, CaseIterable, Sendable, Codable {
    case ring, person, car, bike, animal, package, motion

    /// Which class of a multi-class event matters most (a cyclist is a person first).
    public static let priority: [SentinelEventClass] = [.ring, .person, .animal, .bike, .car, .package, .motion]

    var rank: Int { Self.priority.firstIndex(of: self)! }

    /// Web `classLabel`.
    public func label(_ l: Localizer) -> String { l.t("nvr.class.\(rawValue)") }
}

/// Stretch of an event on the timeline.
public struct SentinelEventSpan: Equatable, Sendable {
    public var start: Double
    public var end: Double
    public var open: Bool
}

/// What the short form (`api/recent-events`) and the full event (`api/clips`) have in common.
public protocol SentinelTimedEvent {
    var classes: [String] { get }
    /// the trigger (ms): `timestamp` of the full event, `ts` of the short form
    var at: Double { get }
    /// first sighting
    var startTs: Double? { get }
    /// last movement of one of its objects (plugin ≥ 1.3.0)
    var endTs: Double? { get }
    /// still running (plugin ≥ 1.3.0)
    var open: Bool? { get }
}

/// Shorter spans are drawn as a plain marker.
public let sentinelMinSpanMs: Double = 3000

extension SentinelTimedEvent {
    /// Distinct classes by priority, never empty (`sentinelClassesOf`; older servers send them alphabetically).
    public var knownClasses: [SentinelEventClass] {
        let found = Set(classes.map { SentinelEventClass(rawValue: $0) ?? .motion })
        return found.isEmpty ? [.motion] : SentinelEventClass.priority.filter(found.contains)
    }

    /// The most important class (`sentinelClassOf`).
    public var mainClass: SentinelEventClass { knownClasses[0] }

    /// A class filter hides an event only when all of its classes are switched off (`sentinelEventHidden`).
    public func hidden(off: Set<SentinelEventClass>) -> Bool { knownClasses.allSatisfy(off.contains) }

    /// "Person, Fahrzeug" (web `eventLabel`).
    public func label(_ l: Localizer) -> String { knownClasses.map { $0.label(l) }.joined(separator: ", ") }

    /// First sighting to last movement, a running event up to `now`; nil for short events and older servers
    /// (`sentinelEventSpan`).
    public func span(now: Double) -> SentinelEventSpan? {
        let start = min(startTs ?? at, at)
        if open == true { return SentinelEventSpan(start: start, end: max(now, endTs ?? at), open: true) }
        guard let endTs, endTs - start >= sentinelMinSpanMs else { return nil }
        return SentinelEventSpan(start: start, end: endTs, open: false)
    }

    /// Where playback starts: 2 s before the first sighting, else 3 s before the trigger (`sentinelEventPlayTs`).
    public var playTs: Double {
        if let startTs, startTs != 0 { return startTs - 2000 }
        return at - 3000
    }
}

extension SentinelRecentEvent: SentinelTimedEvent {
    public var at: Double { ts }
}

public struct SentinelEventBox: Codable, Equatable, Sendable {
    /// class name as the detector reports it
    public var name: String
    public var score: Double?
    /// x, y, width, height in pixels of the analysed picture
    public var box: [Double]
    /// the same, relative to the picture (0 … 1)
    public var nbox: [Double]?
    /// picture time; later than the event's trigger = the object joined the running event
    public var ts: Double?

    enum CodingKeys: String, CodingKey { case name = "class", score, box, nbox, ts }
}

/// Full event (`api/clips` → `events`).
public struct SentinelEvent: Codable, Equatable, Sendable, Identifiable, SentinelTimedEvent {
    public var id: String
    public var timestamp: Double
    public var startTs: Double?
    public var endTs: Double?
    public var open: Bool?
    public var classes: [String]
    public var score: Double
    /// `object`, `motion` or `ring`
    public var source: String?
    public var boxes: [SentinelEventBox]?
    /// found afterwards in the recording
    public var backfill: Bool?

    public var at: Double { timestamp }

    public init(id: String, timestamp: Double, startTs: Double? = nil, endTs: Double? = nil, open: Bool? = nil,
                classes: [String], score: Double = 0, source: String? = nil, boxes: [SentinelEventBox]? = nil, backfill: Bool? = nil) {
        self.id = id
        self.timestamp = timestamp
        self.startTs = startTs
        self.endTs = endTs
        self.open = open
        self.classes = classes
        self.score = score
        self.source = source
        self.boxes = boxes
        self.backfill = backfill
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        timestamp = try c.decode(Double.self, forKey: .timestamp)
        // the web keys an event without id by its time
        let id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
        self.id = id.isEmpty ? SentinelClient.js(timestamp) : id
        startTs = try c.decodeIfPresent(Double.self, forKey: .startTs)
        endTs = try c.decodeIfPresent(Double.self, forKey: .endTs)
        open = try c.decodeIfPresent(Bool.self, forKey: .open)
        classes = try c.decodeIfPresent([String].self, forKey: .classes) ?? []
        score = try c.decodeIfPresent(Double.self, forKey: .score) ?? 0
        source = try c.decodeIfPresent(String.self, forKey: .source)
        boxes = try? c.decodeIfPresent([SentinelEventBox].self, forKey: .boxes) // display only: never costs the event
        backfill = try c.decodeIfPresent(Bool.self, forKey: .backfill)
    }
}

public enum SentinelEvents {
    /// Events per class for the filter chips: an event counts for each of its classes (`VerticalTimeline`, `EventList`).
    public static func counts(_ events: [some SentinelTimedEvent]) -> [SentinelEventClass: Int] {
        var out: [SentinelEventClass: Int] = [:]
        for e in events { for c in e.knownClasses { out[c, default: 0] += 1 } }
        return out
    }

    /// A span's length as m:ss, h:mm:ss from one hour on (`sentinelDuration`).
    public static func duration(_ ms: Double) -> String {
        let s = Int(min(max(0, (ms / 1000 + 0.5).rounded(.down)), 1e12)) // a broken time must not trap
        let two = { (n: Int) in n < 10 ? "0\(n)" : "\(n)" }
        return s >= 3600 ? "\(s / 3600):\(two(s % 3600 / 60)):\(two(s % 60))" : "\(s / 60):\(two(s % 60))"
    }
}
