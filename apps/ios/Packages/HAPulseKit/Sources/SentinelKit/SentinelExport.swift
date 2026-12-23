import Foundation
import HAPulseKit

// Clip download (plugin with feature `export`): the requests of `client.ts` and the rules of the web's `clip-logic.ts`.
// The browser-only ways to save a file (`clipWays`) have no counterpart here.

/// `POST api/export`: the job, with the range as the server cut it.
public struct SentinelExportStart: Decodable, Equatable, Sendable, Identifiable {
    public var id: String
    public var from: Double
    public var to: Double
    /// the end was not recorded yet and has been lowered
    public var clipped: Bool?
    /// length without the gaps
    public var durationMs: Double?
    public var gaps: [SentinelRange]?
    public var estBytes: Double?
    public var filename: String
}

/// `GET api/export-status`.
public struct SentinelExportStatus: Decodable, Equatable, Sendable, Identifiable {
    public enum State: String, Decodable, Sendable { case running, done, failed, cancelled }
    public var id: String
    public var state: State
    /// 0 … 1
    public var progress: Double?
    public var bytes: Double?
    public var filename: String?
    public var error: String?
    /// done: the file is deleted after this (ms)
    public var expiresAt: Double?
}

extension SentinelClient {
    /// Starts an export of `range`. Throws `SentinelHTTPError`, see `SentinelClipRules.ErrorKind`.
    public func startExport(camera: String, range: SentinelRange, tz: String? = TimeZone.current.identifier) async throws -> SentinelExportStart {
        try await postJSON("api/export?camera=\(SentinelURL.encodeComponent(camera))&from=\(SentinelURL.jsRound(range.from))&to=\(SentinelURL.jsRound(range.to))"
            + (tz.map { "&tz=\(SentinelURL.encodeComponent($0))" } ?? ""))
    }

    public func exportStatus(_ id: String) async throws -> SentinelExportStatus {
        try await getJSON("api/export-status?id=\(SentinelURL.encodeComponent(id))")
    }

    /// The finished file (attachment, byte ranges).
    public func exportFileURL(_ id: String) -> String { url("api/export-file?id=\(SentinelURL.encodeComponent(id))") }

    /// Stops a job or drops its file; false on any failure.
    @discardableResult
    public func cancelExport(_ id: String) async -> Bool {
        await post("api/export-cancel?id=\(SentinelURL.encodeComponent(id))", timeout: 5)
    }
}

public enum SentinelClipRules {
    /// longest clip (the plugin answers 413 above it)
    public static let maxMs: Double = 30 * 60_000
    /// before and after an event
    public static let padMs: Double = 5_000
    /// an event's range starts at most this long before its trigger
    public static let leadMs: Double = 10_000
    /// the plugin cuts the end to "now − 10 s"
    public static let liveEdgeMs: Double = 10_000
    /// proposal around the playback position
    public static let aroundMs: Double = 30_000
    /// proposal while live
    public static let liveMs: Double = 60_000
    public static let gapMs: Double = 2_000
    /// status poll of a running export
    public static let pollMs: Double = 700
    /// a job whose status could not be read for this long is given up
    public static let pollGiveUpMs: Double = 60_000

    public enum Edge: String, Sendable { case from, to }

    public struct Proposal: Equatable, Sendable {
        public var range: SentinelRange
        /// taken from an event that is still running
        public var open: Bool
    }

    /// An event as a clip: start (at most 10 s before the trigger) to end, 5 s more on both sides (`clipRangeForEvent`).
    public static func range(for ev: SentinelEvent, now: Double) -> Proposal {
        let t = ev.timestamp
        let start = max(min(ev.startTs ?? t, t), t - leadMs)
        let open = ev.open == true
        let end = open ? max(now, ev.endTs ?? t) : max(ev.endTs ?? t, t)
        return Proposal(range: SentinelRange(from: start - padMs, to: end + padMs), open: open)
    }

    /// Keeps a proposal inside what can be exported (`clampClipRange`). A range set by hand is shown as it is, with `hints`.
    public static func clamp(_ r: SentinelRange, now: Double, oldest: Double? = nil, cap: Bool = true) -> SentinelRange {
        var from = r.from, to = r.to
        if let oldest, from < oldest { from = oldest }
        to = min(to, now - liveEdgeMs)
        if cap && to - from > maxMs { to = from + maxMs }
        if to < from { from = to }
        return SentinelRange(from: from, to: to)
    }

    /// What the button proposes: the event at the playback position (newest first), else ± 30 s, live (`playhead` nil)
    /// the last minute (`clipProposal`).
    public static func proposal(playhead: Double?, now: Double, events: [SentinelEvent], oldest: Double? = nil) -> Proposal {
        func cut(_ r: SentinelRange, open: Bool = false) -> Proposal { Proposal(range: clamp(r, now: now, oldest: oldest), open: open) }
        guard let p = playhead else { return cut(SentinelRange(from: now - liveEdgeMs - liveMs, to: now - liveEdgeMs)) }
        var hit: Proposal?
        var hitTs = -Double.infinity
        for e in events where e.timestamp > hitTs {
            let r = range(for: e, now: now)
            if p >= r.range.from && p <= r.range.to { (hit, hitTs) = (r, e.timestamp) }
        }
        if let hit { return cut(hit.range, open: hit.open) }
        return cut(SentinelRange(from: p - aroundMs, to: p + aroundMs))
    }

    /// Moves one edge. An edge that passes the other swaps roles, so the range never turns upside down (`clipSetEdge`).
    public static func move(_ edge: Edge, of r: SentinelRange, to ts: Double) -> (range: SentinelRange, edge: Edge) {
        switch edge {
        case .from: ts <= r.to ? (SentinelRange(from: ts, to: r.to), .from) : (SentinelRange(from: r.to, to: ts), .to)
        case .to: ts >= r.from ? (SentinelRange(from: r.from, to: ts), .to) : (SentinelRange(from: ts, to: r.from), .from)
        }
    }

    /// Recorded ms and recording gaps (≥ 2 s) inside a range, by the loaded clips (`clipCoverage`).
    public static func coverage(_ clips: [SentinelClip], _ r: SentinelRange) -> (covered: Double, gaps: [SentinelRange]) {
        let runs = SentinelClips.runs(clips, gapMs: gapMs).filter { $0.to > r.from && $0.from < r.to }
        var covered = 0.0, cur = r.from
        var gaps: [SentinelRange] = []
        for x in runs {
            let s = max(x.from, r.from), e = min(x.to, r.to)
            if s - cur >= gapMs { gaps.append(SentinelRange(from: cur, to: s)) }
            covered += max(0, e - s)
            cur = max(cur, e)
        }
        if !runs.isEmpty && r.to - cur >= gapMs { gaps.append(SentinelRange(from: cur, to: r.to)) }
        return (covered, gaps)
    }

    public struct Hints: Equatable, Sendable {
        public var tooLong: Bool
        public var noRecording: Bool
        public var gaps: Bool
        /// the end is not recorded yet: the clip ends here
        public var endsAt: Double?
        public var canCreate: Bool
    }

    /// Hints and the lock of "Clip erstellen"; the server checks again (`clipHints`).
    public static func hints(_ r: SentinelRange, clips: [SentinelClip], now: Double) -> Hints {
        let tooLong = r.to - r.from > maxMs
        let hi = now - liveEdgeMs
        let cov = coverage(clips, SentinelRange(from: r.from, to: min(r.to, hi)))
        let none = cov.covered <= 0
        return Hints(tooLong: tooLong, noRecording: none, gaps: !none && !cov.gaps.isEmpty,
                     endsAt: r.to > hi ? max(r.from, hi) : nil,
                     canCreate: !tooLong && !none && r.to - r.from >= 1000 && r.from < hi)
    }

    /// Which text an export error gets (`clipErrorKind`): status and `error` of the answer, or the `error` of a failed job.
    public enum ErrorKind: String, Sendable {
        case busy, noSpace, noRecording, tooLong, streamChange, oldServer, expired, failed

        public init(status: Int, code: String?) {
            switch (code, status) {
            case ("busy", _), (_, 429): self = .busy
            case ("no space", _), (_, 507): self = .noSpace
            case ("no recording", _): self = .noRecording
            case ("too long", _), (_, 413): self = .tooLong
            case ("stream change", _): self = .streamChange
            case ("unknown export", _): self = .expired
            // an older plugin does not know the route: 404 without a code
            case (nil, 404), ("", 404): self = .oldServer
            default: self = .failed
            }
        }
    }
}
