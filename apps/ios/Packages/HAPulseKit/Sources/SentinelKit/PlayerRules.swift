import Foundation

// Decisions of the web's PlayerController that need no player: `@sentinel-nvr/web` `src/player/{relaystate,settle,skip,
// stills}.ts`. All times in ms. `clips.ts` is in SentinelDays.swift.

/// Relay session: which `relay-pos` answers count, where the playhead is between them, when a failing relay is retried.
public enum SentinelRelay {
    /// an answer this soon after a seek …
    public static let preSwapMs: Double = 2500
    /// … and this far from its target still shows the old position
    public static let preSwapDistanceMs: Double = 5000

    public enum Verdict: String, Sendable {
        /// other session, or answered across a seek or rate change
        case stale
        /// the old position right after a seek
        case preSwap = "pre-swap"
        case position
        /// the server lost the session
        case dead
        case ignore
    }

    /// `t` = the answer's position (nil: none), `fresh` = same session and command generation as when it was asked.
    public static func verdict(_ t: Double?, fresh: Bool, now: Double, seekAt: Double, seekTarget: Double) -> Verdict {
        if !fresh { return .stale }
        guard let t, !t.isNaN else { return .ignore }
        if t <= 0 { return .dead }
        return now - seekAt < preSwapMs && abs(t - seekTarget) > preSwapDistanceMs ? .preSwap : .position
    }

    /// `v` of an answer is the picture's mean speed over this long.
    public static let visibleRateMs: Double = 600

    /// The playhead between two answers: moved on at the picture's own speed `v` (nil = older server: the feeder's
    /// rate). While the server steers onto `target`, never past it and never back behind the answer.
    public static func playhead(pos: Double, at: Double, now: Double, v: Double?, rate: Double, target: Double?) -> Double {
        let dt = now - at
        let r = rate == 0 ? 1 : rate
        let x = v.map { pos + min(dt, visibleRateMs) * $0 + max(0, dt - visibleRateMs) * r } ?? pos + dt * r
        guard let target else { return x }
        return min(max(pos, target), max(min(pos, target), x))
    }

    /// this many dead answers in a row = the session is gone
    public static let deadPolls = 3
    /// a failing relay is rebuilt this often, then the fallback plays; a presented frame resets the count
    public static let retries = 2

    /// After failure number `n` (from 1): retry the relay? (`relayFailure`)
    public static func retry(afterFailure n: Int) -> Bool { n <= retries }

    /// a first picture later than this after the start is worth the jump back
    public static let startLateMs: Double = 1000
    public static let startDriftWaitMs: Double = 1500

    public enum Start: String, Sendable { case wait, rewind, play }

    /// First presented frame of a new session: is the picture later than the start asked for? `drift` = last position
    /// minus the start (nil = no answer yet), `driftAge` = ms since that answer, `sinceFrame` = ms since the frame.
    public static func start(drift: Double?, driftAge: Double, sinceFrame: Double) -> (how: Start, drift: Double?) {
        guard let drift else { return (sinceFrame < startDriftWaitMs ? .wait : .play, nil) }
        let d = (drift + max(0, driftAge) + 0.5).rounded(.down)
        return (d > startLateMs ? .rewind : .play, d)
    }
}

/// When a scrub gesture may hand the timeline back to the playhead: only once the picture plays at normal speed at the
/// target, the picture trails the server's steering by more than a second.
public struct SentinelSettle: Equatable, Sendable {
    public static let nearMs: Double = 5000
    /// "normal speed" between the last two polls
    public static let speed: ClosedRange<Double> = 0.5...2
    /// give up when the distance has not shrunk by `progressMs` for this long …
    public static let stallMs: Double = 3000
    public static let progressMs: Double = 1000
    /// … and at the latest after this
    public static let capMs: Double = 30_000

    public enum State: String, Sendable { case arrived, wait, giveup }

    /// One poll: picture on screen, when it was received, the server's rate, the poll before it (same command generation).
    public struct Sample: Equatable, Sendable {
        public var pos: Double
        public var at: Double
        public var rate: Double?
        public var prev: Poll?

        public struct Poll: Equatable, Sendable {
            public var pos: Double
            public var at: Double
            public init(pos: Double, at: Double) { self.pos = pos; self.at = at }
        }

        public init(pos: Double, at: Double, rate: Double?, prev: Poll?) {
            self.pos = pos
            self.at = at
            self.rate = rate
            self.prev = prev
        }
    }

    let startedAt: Double
    private(set) var best: Double
    private(set) var bestAt: Double

    public init(pos: Double, target: Double, now: Double) {
        startedAt = now
        best = abs(pos - target)
        bestAt = now
    }

    /// One check against the gesture's final target.
    public mutating func step(_ x: Sample, target: Double, now: Double) -> State {
        let d = abs(x.pos - target)
        if d <= Self.nearMs, x.rate == nil || x.rate == 1, let p = x.prev, x.at > p.at,
           Self.speed.contains((x.pos - p.pos) / (x.at - p.at)) { return .arrived }
        if d <= best - Self.progressMs {
            best = d
            bestAt = now
        } else if d > best {
            best = d // moving away: the way back counts as progress from here
        }
        return now - startedAt >= Self.capMs || now - bestAt >= Self.stallMs ? .giveup : .wait
    }
}

/// ±N-second jumps (`skip.ts`).
public enum SentinelSkip: Equatable, Sendable {
    case to(Double)
    case live
    /// forward while live
    case none

    /// Recorded playback cannot go closer to "now" than this.
    public static let liveEdgeMs: Double = 20_000

    public static func target(live: Bool, current: Double?, by ms: Double, now: Double) -> SentinelSkip {
        if live { return ms > 0 ? .none : .to(now + ms) }
        let ts = (current ?? now) + ms
        return ms > 0 && ts > now - liveEdgeMs ? .live : .to(ts)
    }
}

/// How long a still picture covers a jump. The server names a marker width in its seek answer, and the first presented
/// frame of that width is the new position (`stills.ts`).
public enum SentinelStills {
    /// server without markers: lifted this long after the answer, plus one presented frame
    public static let swapMs: Double = 2600
    public static let markCapMs: Double = 12_000
    /// further presented frames before a still fades
    public static let liftFrames = 2
    public static let liftFadeMs: Double = 120
    /// safety net for the still of a new session
    public static let capMs: Double = 90_000

    /// Is a presented frame of width `w` the first one of the marked seek?
    public static func isMarker(pending: Bool, marker: Int, width w: Int) -> Bool { pending && marker != 0 && w == marker }

    /// `now` = the marker width is already on screen, `marker` = wait for its first frame, `timer` = no marker (0).
    public enum Lift: String, Sendable { case now, marker, timer }

    public static func lift(marker: Int, shown: Int) -> Lift { marker == 0 ? .timer : shown == marker ? .now : .marker }

    /// Width the server must avoid for a marked seek: the last presented frame's, else the player's.
    public static func avoid(shown: Int, video: Int) -> Int { shown != 0 ? shown : video }
}
