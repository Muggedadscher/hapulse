import Foundation
import HAPulseKit

/// From … to in ms. The server sends spans as `[from, to]`.
public struct SentinelRange: Codable, Equatable, Sendable {
    public var from: Double
    public var to: Double

    public init(from: Double, to: Double) {
        self.from = from
        self.to = to
    }

    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        from = try c.decode(Double.self)
        to = try c.decode(Double.self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(from)
        try c.encode(to)
    }
}

/// Recording segment (`api/clips` → `clips`).
public struct SentinelClip: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var videoId: String?
    public var thumbnailId: String?
    public var startTime: Double
    public var duration: Double?

    public init(id: String, videoId: String? = nil, thumbnailId: String? = nil, startTime: Double, duration: Double? = nil) {
        self.id = id
        self.videoId = videoId
        self.thumbnailId = thumbnailId
        self.startTime = startTime
        self.duration = duration
    }

    /// End for "does it cover this moment": a minute is assumed when the length is missing or 0.
    var coverEnd: Double {
        if let duration, duration != 0 { return startTime + duration }
        return startTime + 60_000
    }

    /// id for `api/segment`
    public var segmentId: String { videoId.flatMap { $0.isEmpty ? nil : $0 } ?? id }
}

/// `api/clips`: one camera's day. Missing lists count as empty.
public struct SentinelDay: Decodable, Equatable, Sendable {
    public var clips: [SentinelClip]
    public var events: [SentinelEvent]
    public var motion: [SentinelRange]
    public var codecs: String?
    public var features: [String]?

    public init(clips: [SentinelClip] = [], events: [SentinelEvent] = [], motion: [SentinelRange] = [], codecs: String? = nil, features: [String]? = nil) {
        self.clips = clips
        self.events = events
        self.motion = motion
        self.codecs = codecs
        self.features = features
    }

    enum CodingKeys: String, CodingKey { case clips, events, motion, codecs, features }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        clips = try c.decodeIfPresent([SentinelClip].self, forKey: .clips) ?? []
        events = try c.decodeIfPresent([SentinelEvent].self, forKey: .events) ?? []
        motion = try c.decodeIfPresent([SentinelRange].self, forKey: .motion) ?? []
        codecs = try c.decodeIfPresent(String.self, forKey: .codecs)
        features = try c.decodeIfPresent([String].self, forKey: .features)
    }

    public func has(_ feature: String) -> Bool { features?.contains(feature) ?? false }
}

/// Several loaded days as one continuous data set (`sentinelMergeDays`).
public struct SentinelMergedDays: Equatable, Sendable {
    public var clips: [SentinelClip] = []
    public var events: [SentinelEvent] = []
    public var motion: [SentinelRange] = []
    public var codecs: String?
    public var oldestDay: Double?

    /// `days` by local midnight. A clip, event or motion span that crosses midnight comes with both days and is kept once.
    public init(_ days: [Double: SentinelDay]) {
        let keys = days.keys.sorted()
        oldestDay = keys.first
        var clipById: [String: SentinelClip] = [:], eventById: [String: SentinelEvent] = [:]
        var raw: [SentinelRange] = []
        for k in keys {
            let d = days[k]!
            for c in d.clips { clipById[c.id] = c }
            for e in d.events { eventById[e.id] = e }
            raw += d.motion
            if let c = d.codecs, !c.isEmpty { codecs = c }
        }
        clips = clipById.values.sorted { ($0.startTime, $0.id) < ($1.startTime, $1.id) }
        events = eventById.values.sorted { ($0.timestamp, $0.id) < ($1.timestamp, $1.id) }
        for m in raw.sorted(by: { ($0.from, $0.to) < ($1.from, $1.to) }) {
            if let last = motion.last, m.from <= last.to { motion[motion.count - 1].to = max(last.to, m.to) } else { motion.append(m) }
        }
    }
}

public enum SentinelClips {
    /// Contiguous recording: segments at most `gapMs` apart are drawn as one band (`sentinelClipRuns`).
    public static func runs(_ clips: [SentinelClip], gapMs: Double = 2000) -> [SentinelRange] {
        var out: [SentinelRange] = []
        for c in clips {
            let end = c.startTime + (c.duration ?? 0)
            if let last = out.last, c.startTime - last.to <= gapMs { out[out.count - 1].to = max(last.to, end) } else {
                out.append(SentinelRange(from: c.startTime, to: end))
            }
        }
        return out
    }

    /// Gaps up to this long between two recordings count as no gap: a jump into one plays the next recording.
    public static let gapSnapMs: Double = 2000

    /// The clip a jump to `ts` plays: the one that covers it, else the next one starting at most `gapSnapMs` later; nil
    /// = nothing recorded there (player `clips.ts` `clipAt`).
    public static func index(at ts: Double, in clips: [SentinelClip]) -> Int? {
        var next: Int?
        for (i, c) in clips.enumerated() {
            if ts >= c.startTime && ts < c.coverEnd { return i }
            if c.startTime > ts, c.startTime - ts <= gapSnapMs, next.map({ c.startTime < clips[$0].startTime }) ?? true { next = i }
        }
        return next
    }

    /// Carries a position in the clip list across a refresh: the same clip keeps its place, else it follows its
    /// predecessor, else the index stays. `idx` may be `prev.count` (player `clips.ts` `carryClipIndex`).
    public static func carry(_ idx: Int, from prev: [SentinelClip], to next: [SentinelClip]) -> Int {
        if idx < 0 { return idx }
        func place(_ i: Int) -> Int? { prev.indices.contains(i) ? next.firstIndex { $0.id == prev[i].id } : nil }
        if let own = place(idx) { return own }
        if let before = place(idx - 1) { return before + 1 }
        return idx
    }
}

/// Calendar days and wall-clock times of the viewer, in ms. A day is 23 or 25 hours long when the clocks change, so days
/// are always stepped by the calendar. Same results as the JavaScript `Date` arithmetic in `model.ts`: a wall time that
/// does not exist moves on by the gap, a repeated one means its first occurrence.
public struct SentinelClock: Sendable {
    public static let dayMs: Double = 86_400_000
    public var timeZone: TimeZone

    public init(_ timeZone: TimeZone = .current) { self.timeZone = timeZone }

    private func offset(_ utc: Double) -> Double {
        Double(timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: (utc / 1000).rounded(.down)))) * 1000
    }

    /// wall clock written as if it were UTC
    private func local(_ ts: Double) -> Double { let t = ts.rounded(.towardZero); return t + offset(t) }

    private func utc(_ local: Double) -> Double {
        let before = offset(local - Self.dayMs), after = offset(local + Self.dayMs)
        let hits = [before, after].map { local - $0 }.filter { self.local($0) == local }
        return hits.min() ?? local - before
    }

    private static func midnight(_ local: Double) -> Double { (local / dayMs).rounded(.down) * dayMs }

    /// Local midnight of the day containing `ts` (`sentinelDayOf`).
    public func day(of ts: Double) -> Double { utc(Self.midnight(local(ts))) }

    /// Local midnight `n` calendar days from the day of `ts` (`sentinelAddDays`).
    public func addDays(_ ts: Double, _ n: Int) -> Double { utc(local(day(of: ts)) + Double(n) * Self.dayMs) }

    /// Next local midnight (`sentinelDayEnd`).
    public func dayEnd(_ ts: Double) -> Double { addDays(ts, 1) }

    /// Wall-clock time on the local day of `ts` (`sentinelAtTime`).
    public func at(_ ts: Double, hour: Int, minute: Int, second: Int = 0) -> Double {
        utc(Self.midnight(local(ts)) + Double(hour * 3600 + minute * 60 + second) * 1000)
    }

    /// Wall-clock seconds since midnight (`sentinelWallSeconds`).
    public func wallSeconds(_ ts: Double) -> Int {
        let l = local(ts)
        return Int(((l - Self.midnight(l)) / 1000).rounded(.down))
    }

    /// Times of the wall-clock marks every `step` ms within `from … to`, ascending: a 3-h step marks 00:00/03:00/… local
    /// time in every zone. A mark that does not exist is skipped, a repeated hour marked once (`sentinelWallMarks`).
    public func wallMarks(from: Double, to: Double, step: Double, max limit: Int = 8000) -> [Double] {
        let stepSec = max(1, (step / 1000 + 0.5).rounded(.down))
        var out: [Double] = []
        var day = day(of: from)
        while day <= to && out.count < limit {
            let end = dayEnd(day)
            let regular = end - day == Self.dayMs
            // only the marks near the window (+1 h slack on days with a clock change)
            let k0 = max(0, ((from - day - 3_600_000) / (stepSec * 1000)).rounded(.down))
            let k1 = min((86_400 / stepSec).rounded(.down), ((to - day + 3_600_000) / (stepSec * 1000)).rounded(.up))
            var k = k0
            while k <= k1 && out.count < limit {
                let sec = k * stepSec
                k += 1
                if sec >= 86_400 { break }
                var t = day + sec * 1000
                if !regular {
                    t = at(day, hour: 0, minute: 0, second: Int(sec))
                    if wallSeconds(t) != Int(sec) { continue }
                }
                if t >= from && t <= to && out.last.map({ t > $0 }) ?? true { out.append(t) }
            }
            day = end
        }
        return out
    }

    /// The same hh:mm:ss lies one hour earlier or later as well (clocks go back): the time then needs its UTC offset
    /// (`clip-logic.ts` `clipTimeAmbiguous`).
    public func ambiguous(_ ts: Double) -> Bool {
        let w = wallSeconds(ts)
        return wallSeconds(ts - 3_600_000) == w || wallSeconds(ts + 3_600_000) == w
    }
}
