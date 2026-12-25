import Foundation

/// Decides when the views see what Home Assistant reported. Every report the views see lets SwiftUI work out the page
/// anew, and a real home reports all the time (1600 entities: some 45 changes within five seconds, 43 trackers in one
/// go), so shown one by one they cost the frames scrolling needs. `store` always holds the newest state; the views get
/// it at once when the last time is long enough ago, else together with what follows until then.
struct EntityFeed {
    /// Something switched, opened, rang or was set: at most this often, so an own tap is answered at once.
    static let prompt: Duration = .milliseconds(100)
    /// Readings that tick by themselves.
    static let calm: Duration = .milliseconds(500)
    static let calmDomains: Set<String> = ["sensor", "device_tracker", "weather", "sun", "update", "camera", "image"]

    /// Every single change counts: a ring, a contact, a lock that buzzes for a moment.
    static let singleDomains: Set<String> = ["event", "button", "input_button", "binary_sensor", "lock"]

    /// More of that kind: what the front-door controller says step by step while a finger is enrolled.
    var single: Set<String> = []
    private(set) var store = EntityStore()
    private var shownAt: ContinuousClock.Instant?

    /// Takes one event in; returns when the views should get `store` (`now` or earlier: at once), nil if nothing changed.
    mutating func take(_ event: JSONValue, now: ContinuousClock.Instant) -> ContinuousClock.Instant? {
        let touched = store.apply(event)
        // added or removed: the first list, a reconnect, a new device; nothing waits then
        if event["a"] != nil || event["r"] != nil { return now }
        guard !touched.isEmpty else { return nil }
        guard let shownAt, !touched.contains(where: { single.contains($0) || Self.singleDomains.contains(Rooms.domainOf($0)) }) else { return now }
        let calm = touched.allSatisfy { Self.calmDomains.contains(Rooms.domainOf($0)) }
        return max(now, shownAt.advanced(by: calm ? Self.calm : Self.prompt))
    }

    mutating func shown(at now: ContinuousClock.Instant) { shownAt = now }
}
