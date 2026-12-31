import Foundation

/// A persistent notification of Home Assistant (`persistent_notification/subscribe`; web `HANotification` in
/// components/notifications/NotificationsPanel.tsx). Not an entity: it never comes with `subscribe_entities`.
public struct HANotification: Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var message: String
    /// As Home Assistant sent it (ISO 8601); nil without one.
    public var createdAt: String?

    public init(id: String, title: String, message: String, createdAt: String? = nil) {
        self.id = id
        self.title = title
        self.message = message
        self.createdAt = createdAt
    }

    /// From Home Assistant's object: without a title the id stands in, its `_` as spaces (like the web).
    public init(id: String, raw: JSONValue) {
        self.id = id
        title = raw["title"]?.string ?? id.replacingOccurrences(of: "_", with: " ")
        message = raw["message"]?.string ?? ""
        createdAt = raw["created_at"]?.string
    }
}

/// The notifications as the subscription delivers them: a snapshot (`current`), then `added`, `updated` and
/// `removed`. Kept in arrival order, which `newestFirst` uses for equal times.
public struct NotificationList: Equatable, Sendable {
    private var byId: [String: HANotification] = [:]
    private var order: [String] = []

    public init() {}

    /// All notifications in arrival order.
    public var all: [HANotification] { order.compactMap { byId[$0] } }

    /// Applies one event; false when it changed nothing. A `current` snapshot replaces the list: after a reconnect
    /// Home Assistant sends one again, and what was dismissed meanwhile must go (the web merges it into its old list
    /// and keeps those). Home Assistant's object has no order the app can see, so the ids of one event go in sorted.
    @discardableResult
    public mutating func apply(_ event: JSONValue) -> Bool {
        let type = event["type"]?.string ?? ""
        let items = event["notifications"]?.object ?? [:]
        let before = self
        switch type {
        case "current":
            byId = [:]
            order = []
            fallthrough
        case "added", "updated":
            for id in items.keys.sorted() {
                guard let raw = items[id] else { continue }
                if byId[id] == nil { order.append(id) }
                byId[id] = HANotification(id: id, raw: raw)
            }
        case "removed":
            for id in items.keys {
                if byId.removeValue(forKey: id) != nil { order.removeAll { $0 == id } }
            }
        default:
            return false
        }
        return self != before
    }
}

/// The order of the notifications sheet and its times (web components/glas/notificationOrder.ts and
/// `relativeTime` of components/security/roomUtils.ts).
public enum NotificationOrder {
    /// Milliseconds of an ISO 8601 time as JavaScript's `Date.parse` reads Home Assistant's forms (date only = UTC
    /// midnight, a time without zone = local, any number of fraction digits cut to milliseconds, a day past the month's
    /// end rolls over); nil otherwise.
    public static func createdMs(_ text: String?) -> Double? {
        guard let text, !text.isEmpty else { return nil }
        let pattern = #"^(\d{4})-(\d{2})-(\d{2})(?:T(\d{2}):(\d{2})(?::(\d{2})(?:\.(\d+))?)?(Z|[+-]\d{2}:\d{2})?)?$"#
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        func group(_ i: Int) -> String? {
            guard let r = Range(m.range(at: i), in: text) else { return nil }
            return String(text[r])
        }
        func int(_ i: Int) -> Int? { group(i).flatMap { Int($0) } }
        guard let year = int(1), let month = int(2), let day = int(3), (1...12).contains(month), (1...31).contains(day) else { return nil }
        let hasTime = group(4) != nil
        let hour = int(4) ?? 0, minute = int(5) ?? 0, second = int(6) ?? 0
        guard hour <= 24, minute <= 59, second <= 59, hour < 24 || (minute == 0 && second == 0) else { return nil }
        var ms = 0
        if let f = group(7) { ms = Int(String((f + "00").prefix(3))) ?? 0 }
        var zone = TimeZone(identifier: "UTC")!
        if let z = group(8) {
            if z != "Z" {
                let sign = z.hasPrefix("-") ? -1 : 1
                let parts = z.dropFirst().split(separator: ":").compactMap { Int($0) }
                guard parts.count == 2, parts[0] <= 23, parts[1] <= 59 else { return nil }
                zone = TimeZone(secondsFromGMT: sign * (parts[0] * 3600 + parts[1] * 60))!
            }
        } else if hasTime {
            zone = .current // JavaScript reads a date-time without zone as local time
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let comps = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
        // like JavaScript, a day the month does not have rolls over (30 February = 2 March)
        guard let date = cal.date(from: comps) else { return nil }
        return (date.timeIntervalSince1970 * 1000).rounded() + Double(ms)
    }

    /// Newest first; notifications without a valid time follow at the end, in the order given.
    public static func newestFirst(_ list: [HANotification]) -> [HANotification] {
        list.enumerated()
            .map { (i: $0.offset, n: $0.element, ms: createdMs($0.element.createdAt)) }
            .sorted { a, b in
                switch (a.ms, b.ms) {
                case (nil, nil): return a.i < b.i
                case (nil, _): return false
                case (_, nil): return true
                case let (x?, y?): return x != y ? x > y : a.i < b.i
                }
            }
            .map(\.n)
    }

    /// "gerade eben", "vor 3min", "vor 2h", "vor 4 Tagen": the key and count for `seconds` since the moment (negative =
    /// in the future, which counts as "just now" like in the web).
    public static func relative(seconds: Double) -> (key: String, count: Int?) {
        if seconds < 30 { return ("common.time.justNow", nil) }
        if seconds < 60 { return ("common.time.secondsAgo", Int((seconds + 0.5).rounded(.down))) } // Math.round
        if seconds < 3600 { return ("common.time.minutesAgo", Int((seconds / 60).rounded(.down))) }
        if seconds < 86400 { return ("common.time.hoursAgo", Int((seconds / 3600).rounded(.down))) }
        return ("common.time.daysAgo", Int((seconds / 86400).rounded(.down)))
    }

    /// The time of a notification in words, nil without a valid time.
    public static func relativeText(_ l: Localizer, createdAt: String?, now: Date) -> String? {
        createdMs(createdAt).map { relativeText(l, ms: $0, now: now) }
    }

    public static func relativeText(_ l: Localizer, ms: Double, now: Date) -> String {
        let r = relative(seconds: (now.timeIntervalSince1970 * 1000 - ms) / 1000)
        return l.t(r.key, r.count.map { ["count": .number(Double($0))] } ?? [:])
    }
}
