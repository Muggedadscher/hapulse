import Foundation
import HAPulseKit

/// Event markers that would overlap on the vertical timeline become one marker with a count
/// (`@sentinel-nvr/web` `timeline-groups.ts`). `px` = points per ms.
public struct SentinelEventGroup: Equatable, Sendable {
    /// markers closer than this form a group; the group marker is as tall, so two groups never touch
    public static let gap: Double = 14
    /// a tap zooms so the group fills this share of the height …
    public static let fill = 0.5
    /// … by at least one step of the zoom buttons
    public static let minStep = 1.7

    /// newest first, never empty
    public var events: [SentinelEvent]
    public var newest: SentinelEvent { events[0] }
    public var oldest: SentinelEvent { events[events.count - 1] }
    /// most important class of all members
    public var mainClass: SentinelEventClass { events.map(\.mainClass).min { $0.rank < $1.rank } ?? .motion }

    /// From the first sighting of the oldest to the end of the last one to end; a short event is only a moment.
    public func span(now: Double) -> SentinelRange {
        var from = oldest.timestamp, to = newest.timestamp
        for e in events {
            if let s = e.span(now: now) { (from, to) = (min(from, s.start), max(to, s.end)) }
        }
        return SentinelRange(from: from, to: to)
    }

    /// Groups events sorted newest first. A group is anchored at its newest event; without a scale every event stands alone.
    public static func groups(_ newestFirst: [SentinelEvent], px: Double, gap: Double = gap) -> [SentinelEventGroup] {
        var out: [SentinelEventGroup] = []
        for e in newestFirst {
            if px > 0, let cur = out.last, (cur.newest.timestamp - e.timestamp) * px < gap {
                out[out.count - 1].events.append(e)
            } else {
                out.append(SentinelEventGroup(events: [e]))
            }
        }
        return out
    }

    /// Scale after a tap on the group, nil at the finest scale already (no zoom separates the events).
    public func zoom(px: Double, height: Double, maxPx: Double) -> Double? {
        guard px > 0, px < maxPx * 0.999 else { return nil }
        let span = newest.timestamp - oldest.timestamp
        let want = span > 0 ? height * Self.fill / span : maxPx
        return min(maxPx, max(want, px * Self.minStep))
    }

    /// markers that are drawn as `bars` form a group below this: a capsule is 16 high with a line around it, so two never touch
    public static let capsule: Double = 19

    /// Where each group's bar is drawn, in points below the place of `ref` (groups newest first, formed with `capsule`):
    /// as long as it lasted, at least a tap's worth, and never into its neighbour. Two bars meet where the newer one
    /// begins, at the latest halfway above the older group's newest event, so a capsule always has room.
    public static func bars(_ groups: [SentinelEventGroup], px: Double, now: Double, ref: Double) -> [SentinelEventBar] {
        let line = 1.5
        var end = -Double.infinity
        return groups.enumerated().map { i, g in
            let s = g.span(now: now), least: Double = g.events.count > 1 ? 16 : 8
            let middle = (ref - (s.from + s.to) / 2) * px, half = max(least, (s.to - s.from) * px) / 2
            let limit = i + 1 < groups.count && px > 0 ? (ref - groups[i + 1].newest.timestamp) * px - capsule / 2 - line : .infinity
            var bottom = min(middle + half, limit)
            let top = max(min(middle - half, bottom - least), px > 0 ? end + 2 * line : -.infinity)
            bottom = max(bottom, top + least)
            end = bottom
            return SentinelEventBar(group: g, top: top, bottom: bottom)
        }
    }

    /// Text on the marker, two digits at most.
    public var countLabel: String { events.count > 99 ? "99+" : "\(events.count)" }
}

/// The place of a group's bar, in points from top to bottom.
public struct SentinelEventBar: Equatable, Sendable {
    public var group: SentinelEventGroup
    public var top: Double
    public var bottom: Double
}

/// Rules of the camera page around the player (`camera-logic.ts`).
public enum SentinelCameraRules {
    /// The date chip's arrows: back down to the retention floor (nil = unknown, no limit), never past today.
    public static func dateNav(day: Double, oldest: Double?, today: Double, clock: SentinelClock) -> (prevDisabled: Bool, nextDisabled: Bool) {
        (oldest.map { clock.addDays(day, -1) < $0 } ?? false, day >= today)
    }

    /// A gesture that never reported its end stops blocking the refresh after this long.
    public static let gestureStaleMs: Double = 10_000

    /// May today's data be refreshed now: also during playback and pause, but not while a timeline gesture runs or
    /// settles, and not in the background. `gestureAt` = last activity of a running gesture.
    public static func refreshAllowed(hidden: Bool, gestureAt: Double?, settling: Bool, now: Double) -> Bool {
        if hidden || settling { return false }
        guard let gestureAt, gestureAt > 0 else { return true }
        return now - gestureAt >= gestureStaleMs
    }

    /// Number in the tab "Ereignisse (N)": only the day in the middle of the timeline (local midnight).
    public static func events(_ events: [SentinelEvent], on day: Double, clock: SentinelClock) -> Int {
        events.count { clock.day(of: $0.timestamp) == day }
    }
}
