import Foundation
import Observation

/// What the timeline steers and follows.
@MainActor public protocol SentinelTimelinePlayer: AnyObject {
    var live: Bool { get }
    var position: Double? { get }
    var settling: Bool { get }
    func play(at ts: Double)
    func goLive()
    func scrubBegin()
    func scrubMove(to ts: Double)
    func scrubEnd(at ts: Double)
}

extension SentinelPlayer: SentinelTimelinePlayer {}

/// Where a time stands on the screen: `center` on the line, `px` points per ms, the newer the higher.
public struct SentinelTimelineScale: Sendable {
    public let line: Double
    public let center: Double
    public let px: Double

    public func y(_ ts: Double) -> Double { line + (center - ts) * px }
}

/// The camera page's timeline without its drawing (web `VerticalTimeline`): the newest at the top, a fixed line at 35 %
/// of the height, and the time under it. It follows the picture; while a finger moves it, the picture follows the line.
/// All times in ms, all lengths in points.
@MainActor @Observable public final class SentinelTimelineModel {
    /// The line's place: more of the past below it, a little future above (web `HEAD`).
    public static let line = 0.35
    /// A thumbnail's height with the space below it.
    public static let thumbStep = 82.0
    /// The time on the line.
    public private(set) var center: Double { didSet { place() } }
    /// The day on the line, and the days on screen from the first to the last midnight (to load). Change with the day
    /// only, so what shows them is not drawn again for every step.
    public private(set) var day: Double
    public private(set) var days: SentinelRange
    public let clock: SentinelClock
    /// Points per ms.
    public private(set) var px: Double = 0
    public private(set) var height: Double = 0
    /// A finger moves the timeline, or it still runs on from it.
    public private(set) var moving = false
    /// Counts the events that passed the line under the finger, and the arrivals at the live end (haptics).
    public private(set) var passed = 0
    public private(set) var arrived = 0
    /// One event, or several too close together to draw apart; newest first.
    public private(set) var groups: [SentinelEventGroup] = []
    /// The groups with a picture, by their newest event.
    public private(set) var pictured: Set<String> = []

    public private(set) var events: [SentinelEvent] = []
    public private(set) var range: SentinelRange
    @ObservationIgnored public var reduceMotion = false
    /// A clip's edge that belongs on the line: while there is one, the timeline rests there instead of following the
    /// picture. `onMoved` hears where the finger takes it.
    @ObservationIgnored public var hold: (@MainActor () -> Double?)?
    @ObservationIgnored public var onMoved: (@MainActor (Double) -> Void)?
    @ObservationIgnored private weak var player: (any SentinelTimelinePlayer)?
    @ObservationIgnored private let now: @MainActor () -> Double
    /// the scale on its way (a tap on a group)
    @ObservationIgnored private var pxGoal: Double?
    /// the scale before a clip was opened
    @ObservationIgnored private var pxBefore: Double?
    @ObservationIgnored private var lastTick: Double?
    @ObservationIgnored private var lastPass = 0.0
    @ObservationIgnored private var moved = false

    /// `at`: where the page opens when the player does not play there yet.
    public init(player: any SentinelTimelinePlayer, at: Double? = nil, clock: SentinelClock = SentinelClock(),
                now: @escaping @MainActor () -> Double = { Date().timeIntervalSince1970 * 1000 }) {
        self.player = player
        self.clock = clock
        self.now = now
        let start = at ?? player.position ?? now()
        center = start
        let today = clock.day(of: start)
        day = today
        days = SentinelRange(from: today, to: today)
        range = SentinelRange(from: start, to: start)
    }

    // MARK: what it shows

    public var minPx: Double { height / (3 * SentinelClock.dayMs) }
    public var maxPx: Double { height / 120_000 }

    /// The first size opens two hours; later the part of time on screen stays.
    public func setHeight(_ h: Double) {
        guard h > 0, h != height else { return }
        // also on the way to another scale: the clip's bar takes some of the height just then
        if px > 0 { (pxGoal, pxBefore) = (pxGoal.map { $0 * h / height }, pxBefore.map { $0 * h / height }) }
        px = px > 0 ? px * h / height : h / 7_200_000
        height = h
        regroup()
    }

    /// `events` in any order, without those filtered away.
    public func set(events: [SentinelEvent], range: SentinelRange) {
        self.range = range
        let sorted = events.sorted { ($0.timestamp, $0.id) > ($1.timestamp, $1.id) }
        guard sorted != self.events else { return }
        self.events = sorted
        regroup()
    }

    private func place() {
        let d = clock.day(of: center)
        if d != day { day = d }
        guard px > 0 else { return }
        let v = visible, shown = SentinelRange(from: clock.day(of: v.from), to: clock.day(of: v.to))
        if shown != days { days = shown }
    }

    private func regroup() {
        guard px > 0 else { return }
        place()
        groups = SentinelEventGroup.groups(events, px: px, gap: SentinelEventGroup.capsule)
        // which ones get a picture depends on the scale only: none comes or goes while the timeline moves
        var out = Set<String>(), last: Double?
        if px > height / (8 * 3_600_000) {
            for g in groups {
                let ts = g.newest.timestamp
                if let last, (last - ts) * px < Self.thumbStep { continue }
                last = ts
                out.insert(g.newest.id)
            }
        }
        pictured = out
    }

    public func y(_ ts: Double) -> Double { scale.y(ts) }
    /// Time to place as a value, for drawing code that is not on the main actor.
    public var scale: SentinelTimelineScale { SentinelTimelineScale(line: height * Self.line, center: center, px: px) }
    public func time(y: Double) -> Double { px > 0 ? center - (y - height * Self.line) / px : center }

    /// The times on screen, oldest first.
    public var visible: SentinelRange { SentinelRange(from: time(y: height), to: time(y: 0)) }

    /// Labels of the axis with their step, and the ruler's ticks: 2 long, at a label, 1 at the half, 0 at the quarters.
    public func marks(_ clock: SentinelClock) -> (step: Double, labels: [Double], ticks: [(ts: Double, size: Int)]) {
        guard px > 0 else { return (3_600_000, [], []) }
        let steps: [Double] = [1, 5, 10, 15, 30, 60, 120, 180, 360].map { $0 * 60_000 }
        let step = steps.first { $0 >= 70 / px } ?? steps[steps.count - 1]
        let from = visible.from - step, to = visible.to + step
        let sec = Int(step / 1000), quarter = step / 4
        let ticks: [(ts: Double, size: Int)] = quarter * px < 3 ? [] : clock.wallMarks(from: from, to: to, step: quarter).map { ts in
            let w = clock.wallSeconds(ts)
            return (ts, w % sec == 0 ? 2 : w % (sec / 2) == 0 ? 1 : 0)
        }
        return (step, clock.wallMarks(from: from, to: to, step: step), ticks)
    }

    /// Midnights on screen.
    public func midnights(_ clock: SentinelClock) -> [Double] {
        var out: [Double] = [], t = clock.dayEnd(visible.from)
        while t <= visible.to, out.count < 40 {
            out.append(t)
            t = clock.dayEnd(t)
        }
        return out
    }

    public func onScreen(_ from: Double, _ to: Double) -> Bool { to >= visible.from && from <= visible.to }

    /// Groups on screen, with room for their pictures.
    public var shown: [SentinelEventGroup] {
        guard px > 0 else { return [] }
        let v = visible, room = 60 / px
        let now = now()
        return groups.filter {
            let s = $0.span(now: now)
            return s.to >= v.from - room && s.from <= v.to + room
        }
    }

    /// The bars of the groups on screen, by their place there.
    public var bars: [SentinelEventBar] {
        let line = height * Self.line
        return SentinelEventGroup.bars(shown, px: px, now: now(), ref: center).map {
            SentinelEventBar(group: $0.group, top: line + $0.top, bottom: line + $0.bottom)
        }
    }

    /// The group a tap at `y` means: the nearest bar within a finger's width, on the pictures the one under the finger.
    public func group(at y: Double, onPicture: Bool) -> SentinelEventGroup? {
        let near = onPicture
            ? shown.filter { pictured.contains($0.newest.id) }.map { ($0, abs(self.y($0.newest.timestamp) - y)) }
            : bars.map { ($0.group, max(0, $0.top - y, y - $0.bottom)) }
        return near.filter { $0.1 <= (onPicture ? (Self.thumbStep - 6) / 2 : 22) }
            .min { $0.1 < $1.1 }?.0
    }

    // MARK: following

    /// Every frame or tenth of a second: onto the picture's time, a far one in a short glide. True = more frames are
    /// wanted at once.
    @discardableResult
    public func tick() -> Bool {
        let t = now(), dt = min(100, max(0, t - (lastTick ?? t)))
        lastTick = t
        let part = reduceMotion ? 1 : 1 - exp(-dt / 70)
        var busy = false
        if let goal = pxGoal {
            let next = px * pow(goal / px, part)
            if abs(log(goal / next)) < 0.01 { px = goal; pxGoal = nil } else { px = next; busy = true }
            regroup()
        }
        guard !moving, let player, let target = hold?() ?? (player.live ? t : player.settling ? nil : player.position) else { return busy }
        let d = target - center
        if abs(d) * px > 3, !reduceMotion {
            center += d * part
            return true
        }
        if abs(d) * px >= 0.1 || abs(d) >= 500 { center = target }
        return busy
    }

    // MARK: the finger

    public func begin() {
        guard !moving else { return }
        moving = true
        moved = false
        pxGoal = nil
    }

    /// The timeline was moved: the picture follows the line.
    public func move(to wanted: Double) {
        guard moving else { return }
        // a touch alone stops nothing
        if !moved { player?.scrubBegin() }
        moved = true
        let ts = clamp(wanted), before = center, t = now()
        center = ts
        onMoved?(ts)
        let low = min(before, ts), high = max(before, ts)
        // at most every 50 ms, so a fast sweep over many events purrs instead of hammering
        if t - lastPass >= 50, events.contains(where: { $0.timestamp > low && $0.timestamp <= high }) {
            lastPass = t
            passed += 1
        }
        if before < t - 1000, ts >= t - 1000 { arrived += 1 }
        guard let player else { return }
        if player.live {
            // away from now: the recording starts while the finger still moves
            if t - ts > 8000 {
                player.play(at: ts)
                player.scrubBegin()
            }
        } else {
            player.scrubMove(to: ts)
        }
    }

    public func end() {
        guard moving else { return }
        moving = false
        // touched, or not moved away from live
        if let player, moved, !(player.live && now() - center < 8000) { player.scrubEnd(at: center) }
    }

    /// Nothing outside of the loaded days, nothing in the future.
    private func clamp(_ ts: Double) -> Double { min(max(ts, range.from), max(range.from, min(range.to, now()))) }

    // MARK: zoom

    /// The line keeps its time, so zooming never moves the picture.
    public func zoom(to wanted: Double) {
        let p = min(maxPx, max(minPx, wanted))
        guard height > 0, p != px else { return }
        (pxGoal, pxBefore) = (nil, nil)
        px = p
        regroup()
    }

    /// One step in or out (VoiceOver, keyboard).
    public func zoomStep(_ closer: Bool) {
        let p = min(maxPx, max(minPx, (pxGoal ?? px) * (closer ? 1.7 : 1 / 1.7)))
        if p != px { (pxGoal, pxBefore) = (p, nil) }
    }

    /// A clip was opened: closer until it takes a quarter of the height, so its edges can be set; never further away.
    public func closer(to r: SentinelRange) {
        guard px > 0, r.to > r.from else { return }
        let goal = min(maxPx, height / 4 / (r.to - r.from)), from = pxGoal ?? px
        guard goal > from else { return }
        pxBefore = pxBefore ?? from
        pxGoal = goal
    }

    /// The clip is closed: as far away as before, unless the scale was changed meanwhile.
    public func back() {
        guard let p = pxBefore else { return }
        (pxGoal, pxBefore) = (p, nil)
    }

    /// Several events under one marker: closer until they fill half of the height, and the picture there. The event to
    /// open instead when it cannot come any closer.
    public func open(_ g: SentinelEventGroup, clips: [SentinelClip]) -> SentinelEvent? {
        guard g.events.count > 1, let p = g.zoom(px: px, height: height, maxPx: maxPx) else { return g.newest }
        let middle = (g.newest.timestamp + g.oldest.timestamp) / 2
        // the middle may lie between two recordings; the event itself is always recorded
        let ts = SentinelClips.index(at: middle, in: clips) != nil ? middle : g.newest.timestamp
        (pxGoal, pxBefore) = (p, nil)
        if now() - ts < 8000 { goLive() } else { player?.play(at: ts) }
        return nil
    }

    public func goLive() {
        if player?.live == false { arrived += 1 }
        player?.goLive()
    }
}
