import Foundation
import HAPulseKit
import Observation

/// Plays a camera, live and recorded: port of the WebRTC parts of `PlayerController` (`@sentinel-nvr/web`
/// `src/player/controller.ts`). It decides, `SentinelPeer` decodes, `SentinelFrameGate` lets pictures through.
///
/// Different from the web: no still is painted over the video, the gate keeps the last picture in the view instead.
/// There is no fallback without WebRTC yet: `failed` is shown and live tries again by itself.
@MainActor @Observable public final class SentinelPlayer {
    public enum Label: String, Sendable { case none, loading, live, playing, paused, scrub, noRecording, failed }

    public private(set) var label = Label.none
    public private(set) var live = false
    public private(set) var paused = false
    public private(set) var rate: Double = 1
    public private(set) var sound = false
    /// size of the pictures of the running stream (0 = none yet)
    public private(set) var picture: (width: Int, height: Int) = (0, 0)

    /// counts the places asked for that have no recording (the page says so once)
    public private(set) var nothingThere = 0
    /// counts what the user chose (live, a place, pause, a gesture): something loaded for an earlier choice is then too late
    @ObservationIgnored public private(set) var choices = 0
    /// jumps within the running recording run fast to their target; false = cut, as for a far jump (only tests)
    @ObservationIgnored public var runsToTarget = true
    /// the event chosen last, until another place is asked for
    @ObservationIgnored private var chosen: SentinelEvent?
    static let runMaxMs: Double = 3_600_000
    public static let speeds: [Double] = [1, 2, 4, 8]
    /// a relay seek at most this often, a scrub target at most this often and at least this far from the last one
    static let seekFloorMs: Double = 150, targetFloorMs: Double = 120, targetStepMs: Double = 250
    /// the scrub profile ends this long after the gesture, later while the picture has not arrived (checked this often)
    static let scrubOffMs: Double = 1500, settleCheckMs: Double = 250
    static let pollMs: Double = 600
    static let liveStallMs: Double = 8000, retriesMs: [Double] = [5000, 15_000, 60_000]
    /// a recording is rebuilt at once when its session had lived this long, else this long after that one began (the
    /// network is not back yet when the phone is unlocked)
    static let rebuildGapsMs: [Double] = [1000, 4000]

    /// talking to the person at the door, only while live (`setTalk`)
    public let talk: SentinelTalk

    @ObservationIgnored public let gate: SentinelFrameGate
    @ObservationIgnored private let parts: SentinelPlayerParts
    @ObservationIgnored private let relayOnly: SentinelRelayOnly
    @ObservationIgnored private var signalingURL: ([(String, String)]) -> String? = { _ in nil }
    @ObservationIgnored private var clips: [SentinelClip] = []
    @ObservationIgnored private var range = SentinelRange(from: 0, to: .infinity)

    @ObservationIgnored private var session: SentinelSession?
    /// pictures of the running stream, shown or not
    @ObservationIgnored private(set) var frames = 0
    @ObservationIgnored private var lastFrameAt: Double = 0
    @ObservationIgnored private var epoch = 0
    @ObservationIgnored private var suspended = false
    @ObservationIgnored private var hasCamera = false
    /// where a recording goes on after the pause / after the app was in the background
    @ObservationIgnored private var pausedTs: Double?
    @ObservationIgnored private var hiddenTs: Double?
    /// where a recording that failed goes on with the next try
    @ObservationIgnored private var failedTs: Double?

    // live
    @ObservationIgnored private var liveTimer: SentinelTimer?
    @ObservationIgnored private var retryTimer: SentinelTimer?
    @ObservationIgnored private var liveWatch = (last: -1, at: 0.0, since: 0.0)
    @ObservationIgnored private var liveRestarts = 0
    @ObservationIgnored private var liveFailures = 0

    // recorded: names as in the web (`rw…`)
    @ObservationIgnored private var pollTimer: SentinelTimer?
    @ObservationIgnored private var startMs: Double = 0
    @ObservationIgnored private var startedAt: Double = 0
    /// the first picture of a new session is not on screen yet; it can lie into the recording (`SentinelRelay.start`)
    @ObservationIgnored private var awaitStart = false
    @ObservationIgnored private var rewinding = false
    @ObservationIgnored private var rewindTs: Double?
    @ObservationIgnored private var rewindShownAt: Double?
    @ObservationIgnored private var firstFrameAt: Double?
    @ObservationIgnored private var drift: (ms: Double, at: Double)?
    @ObservationIgnored private var noRewindFor: Double?
    @ObservationIgnored private var pos: (ts: Double, at: Double, v: Double?)?
    @ObservationIgnored private var serverRate: Double = 1
    @ObservationIgnored private var srate: Double = 1
    @ObservationIgnored private var scrub = false
    @ObservationIgnored private var scrubMoves = 0
    @ObservationIgnored private var scrubOff: SentinelTimer?
    @ObservationIgnored private var seekBusy = false
    @ObservationIgnored private var pendingSeek: Seek?
    @ObservationIgnored private var lastSeek: (ts: Double, at: Double)?
    @ObservationIgnored private var seekAt: Double = 0
    @ObservationIgnored private var seekTarget: Double = 0
    @ObservationIgnored private var command = 0
    /// counts the jumps: a new speed meanwhile does not make a jump's answer old
    @ObservationIgnored private var seeks = 0
    @ObservationIgnored private var swap: (at: Double, width: Int)?
    @ObservationIgnored private var swapTimer: SentinelTimer?
    @ObservationIgnored private var capTimer: SentinelTimer?
    @ObservationIgnored private var targetBusy = false
    @ObservationIgnored private var pendingTarget: Double?
    @ObservationIgnored private var lastTarget: (ts: Double, at: Double)?
    /// where the video is running to (`run`), nil = not
    @ObservationIgnored private var runTarget: Double?
    @ObservationIgnored private var poll: (t: Double, at: Double, r: Double?, command: Int, prev: SentinelSettle.Sample.Poll?)?
    @ObservationIgnored private var pollBusy = false
    @ObservationIgnored private var watch = (last: -1, at: 0.0, grace: 0.0, dead: 0)
    @ObservationIgnored private var recoveries = 0

    private struct Seek {
        var ts: Double
        var srate: Double
        var mark: Bool
    }

    private var now: Double { parts.time.now }
    private var recorded: SentinelSession? { live ? nil : session }

    public init(parts: SentinelPlayerParts, gate: SentinelFrameGate = SentinelFrameGate(), relayOnly: SentinelRelayOnly = .shared) {
        self.parts = parts
        self.gate = gate
        self.relayOnly = relayOnly
        talk = SentinelTalk(time: parts.time, log: parts.log)
    }

    /// A forgotten `stop()` must not leave a stream running.
    isolated deinit { session?.stop() }

    /// Another camera: everything of the one before ends. `signaling` = its address with these parameters.
    public func setCamera(signaling: @escaping ([(String, String)]) -> String?) {
        stop()
        signalingURL = signaling
        hasCamera = true
        recoveries = 0
        liveFailures = 0
    }

    /// The loaded recordings and the time the timeline spans.
    public func setClips(_ clips: [SentinelClip], range: SentinelRange) {
        self.clips = clips
        self.range = range
    }

    /// Ends every stream (camera left).
    public func stop() {
        talk.stop()
        teardown()
        live = false
        paused = false
        pausedTs = nil
        hiddenTs = nil
        failedTs = nil
        hasCamera = false
        clips = []
        gate.hold()
        label = .none
    }

    // MARK: position

    /// Time of the picture on screen, nil while live.
    public var position: Double? { position(at: now) }

    private func position(at now: Double) -> Double? {
        if recorded != nil {
            if awaitStart || rewinding || rewindTs != nil { return startMs }
            guard let pos else { return startMs }
            return SentinelRelay.playhead(pos: pos.ts, at: pos.at, now: now, v: pos.v, rate: serverRate, target: scrub || scrubMoves > 0 ? lastTarget?.ts : nil)
        }
        if live { return nil }
        return pausedTs ?? hiddenTs ?? failedTs
    }

    /// Where the user wants to be: the place a jump, a run or the gesture is on its way to, else the picture's. Pause,
    /// background, another ±15 s and a rebuilt session go on from here, so nothing asked for gets lost on the way.
    private var aim: Double? { aim(at: now) }

    private func aim(at time: Double) -> Double? {
        guard recorded != nil else { return position }
        return pendingSeek?.ts ?? runTarget ?? (scrubMoves > 0 ? pendingTarget ?? lastTarget?.ts : nil) ?? position(at: time)
    }

    /// The same when the pictures have stopped: from the last one seen, not from where the clock has run to since.
    private var aimAtLastPicture: Double { aim(at: min(now, max(lastFrameAt, seekAt))) ?? startMs }

    private func setPosition(_ ts: Double, v: Double? = nil) { pos = (ts, now, v) }

    // MARK: pictures

    /// Every decoded picture, in order (`shown` = the gate let it through).
    public func frame(epoch: Int, width: Int, height: Int, shown: Bool) {
        guard epoch == self.epoch, session != nil else { return }
        frames += 1
        lastFrameAt = now
        if picture != (width, height) { picture = (width, height) }
        if live {
            if label == .loading { label = .live }
            talk.pictures()
            return
        }
        if shown, let s = swap, s.width != 0, width == s.width { swapVisible("marker") }
        if awaitStart { startAtFirstFrame() }
    }

    // MARK: live

    public func goLive() {
        choices += 1
        chosen = nil
        showLive()
    }

    private func showLive() {
        guard hasCamera else { return }
        teardown()
        paused = false
        pausedTs = nil
        hiddenTs = nil
        failedTs = nil
        live = true
        liveRestarts = 0
        label = .loading
        if !suspended { startLive() }
    }

    private func startLive() {
        endSession()
        let s = begin(.live, held: false)
        label = .loading
        s.onVideo = { [weak self, weak s] in
            guard let self, session === s else { return }
            liveWatch = (frames, now + Self.liveStallMs, now)
        }
        s.onFail = { [weak self, weak s] _ in
            guard let self, session === s else { return }
            liveFailed()
        }
        s.onEnd = { [weak self, weak s] in
            guard let self, session === s else { return }
            restartLive("live-ended")
        }
        // no track yet: the session's own connect timeout counts
        liveWatch = (-1, .infinity, now)
        s.start()
        if session === s { watchLive() }
    }

    /// Once a second: no picture for 8 s → a new session, after three in a row it has failed. Flowing pictures reset both.
    private func watchLive() {
        liveTimer?.cancel()
        liveTimer = parts.time.after(1000) { [weak self] in
            guard let self, live, session != nil else { return }
            if frames != liveWatch.last {
                liveWatch.last = frames
                if now > liveWatch.at { liveWatch.at = now }
                if now - liveWatch.since > 30_000 {
                    liveRestarts = 0
                    liveFailures = 0
                    liveWatch.since = now
                }
            } else if now - liveWatch.at > Self.liveStallMs {
                return restartLive("live-stall")
            }
            watchLive()
        }
    }

    private func restartLive(_ why: String) {
        liveRestarts += 1
        parts.log(why, ["n": .number(Double(liveRestarts)), "pf": .number(Double(frames))])
        if liveRestarts > 3 { liveFailed() } else { startLive() }
    }

    private func liveFailed() {
        endSession()
        guard live else { return }
        label = .failed
        talk.fail("live")
        let wait = Self.retriesMs[min(liveFailures, Self.retriesMs.count - 1)]
        liveFailures += 1
        parts.log("live-failed", ["n": .number(Double(liveFailures))])
        retryTimer = parts.time.after(wait) { [weak self] in
            guard let self, live, !suspended else { return }
            liveRestarts = 0
            startLive()
        }
    }

    /// The button on a failed picture.
    public func retry() {
        guard label == .failed else { return }
        if live { return goLive() }
        recoveries = 0
        if let t = failedTs {
            choices += 1
            play(at: t, jump: true)
        }
    }

    // MARK: sessions

    private func begin(_ mode: SentinelSession.Mode, held: Bool) -> SentinelSession {
        epoch = gate.begin(held: held)
        frames = 0
        let s = SentinelSession(parts: parts, relayOnly: relayOnly, mode: mode, epoch: epoch, url: signalingURL)
        session = s
        talk.stream(mode == .live ? s : nil)
        applySound()
        return s
    }

    /// Ends the stream and all timers; the view keeps its last picture.
    private func endSession() {
        for t in [liveTimer, retryTimer, pollTimer, scrubOff, swapTimer, capTimer] { t?.cancel() }
        liveTimer = nil
        retryTimer = nil
        pollTimer = nil
        scrubOff = nil
        swapTimer = nil
        capTimer = nil
        let s = session
        session = nil
        talk.stream(nil)
        s?.stop()
        awaitStart = false
        rewinding = false
        rewindTs = nil
        rewindShownAt = nil
        firstFrameAt = nil
        drift = nil
        pos = nil
        serverRate = 1
        srate = 1
        scrub = false
        scrubMoves = 0
        seekBusy = false
        pendingSeek = nil
        lastSeek = nil
        swap = nil
        targetBusy = false
        pendingTarget = nil
        lastTarget = nil
        runTarget = nil
        poll = nil
        pollBusy = false
    }

    private func teardown() {
        endSession()
        noRewindFor = nil
    }

    // MARK: recorded

    /// Plays the recording from `ts` (event, date, ±15 s): in the running session as a jump, else in a new one.
    public func play(at ts: Double) {
        choices += 1
        chosen = nil
        play(at: ts, jump: true)
    }

    /// Plays an event from shortly before it.
    public func play(_ event: SentinelEvent) {
        play(at: event.playTs)
        chosen = event
    }

    /// Where the next and the previous event count from (keys n and p): the place on screen or on the way there. An
    /// event chosen starts a little before it happens; until then it counts as reached, else the next one would be the same.
    public var eventPlace: Double {
        let at = aim ?? now
        return chosen.map { max(at, $0.timestamp) } ?? at
    }

    private func play(at ts: Double, jump: Bool) {
        guard hasCamera else { return }
        guard let i = SentinelClips.index(at: ts, in: clips) else {
            nothingThere += 1
            if session == nil { label = .noRecording } // a running picture goes on
            return
        }
        talk.stop()
        paused = false
        pausedTs = nil
        failedTs = nil
        let t = max(ts, clips[i].startTime)
        if suspended {
            endSession()
            live = false
            hiddenTs = t
            label = .loading
            return
        }
        hiddenTs = nil
        if let s = recorded, s.active {
            if jump, runs(to: t) { return run(to: t) }
            let seek = Seek(ts: t, srate: 1, mark: jump)
            if s.id == nil { pendingSeek = seek } else { relaySeek(seek) }
            return
        }
        recoveries = 0
        startRecorded(t)
    }

    private func startRecorded(_ ts: Double) {
        endSession()
        live = false
        startMs = ts
        startedAt = now
        lastFrameAt = now
        // not for a session rebuilt because that very jump back failed
        awaitStart = noRewindFor.map { abs($0 - ts) >= 1000 } ?? true
        noRewindFor = nil
        seekTarget = ts
        seekAt = 0
        command += 1
        failedTs = nil
        label = .loading
        let s = begin(.recorded(ts), held: awaitStart)
        s.onFail = { [weak self, weak s] _ in
            guard let self, session === s else { return }
            relayFailed(at: aim ?? ts)
        }
        s.onEnd = { [weak self, weak s] in
            guard let self, session === s else { return }
            relayFailed(at: aimAtLastPicture)
        }
        s.onId = { [weak self, weak s] in
            guard let self, session === s else { return }
            let p = pendingSeek
            pendingSeek = nil
            if let p, abs(p.ts - startMs) > 1500 { relaySeek(p) } else if rate != 1 { relaySpeed() }
            startAtFirstFrame()
        }
        watch = (-1, now, now + 8000, 0)
        s.start()
        if session === s { schedulePoll() }
    }

    /// Two more tries, then it has failed and tries again by itself now and then, like live; pictures that flow reset
    /// the count.
    private func relayFailed(at ts: Double) {
        recoveries += 1
        parts.log("relay-recover", ["n": .number(Double(recoveries))])
        let more = SentinelRelay.retry(afterFailure: recoveries)
        let wait = more ? Self.rebuildGapsMs[recoveries - 1] - (now - startedAt)
            : Self.retriesMs[min(recoveries - SentinelRelay.retries, Self.retriesMs.count) - 1]
        if wait <= 0 { return startRecorded(ts) }
        endSession()
        failedTs = ts
        label = more ? .loading : .failed
        retryTimer = parts.time.after(wait) { [weak self] in
            guard let self, !live, !suspended, let t = failedTs else { return }
            startRecorded(t)
        }
    }

    /// The server plays from the start while the connection is still being set up. Is the first picture later than the
    /// start asked for, jump back to it; the view keeps the old picture until then.
    private func startAtFirstFrame() {
        guard awaitStart, let s = recorded, s.active, s.id != nil, frames > 0 else { return }
        let first = firstFrameAt ?? now
        firstFrameAt = first
        let d = SentinelRelay.start(drift: drift?.ms, driftAge: drift.map { now - $0.at } ?? 0, sinceFrame: now - first)
        if d.how == .wait { return }
        awaitStart = false
        parts.log("start-rewind", ["ms": .number(now - startedAt), "drift": d.drift.map(JSONValue.number) ?? .null, "how": .string(d.how.rawValue)])
        if d.how == .play {
            setPosition(startMs + (d.drift ?? 0))
            if swap == nil {
                gate.open()
                if label == .loading { label = .playing }
            }
            return
        }
        rewindTs = startMs
        relaySeek(Seek(ts: startMs, srate: 1, mark: true))
    }

    // MARK: jumps

    /// One seek at a time, the latest wins.
    private func relaySeek(_ k: Seek) {
        guard let s = recorded, let id = s.id else { return }
        if k.mark {
            // the old position must not play on while the new one is on its way
            gate.hold()
            capTimer?.cancel()
            capTimer = parts.time.after(SentinelStills.markCapMs) { [weak self] in self?.swapVisible("cap") }
        }
        func wait() {
            var k = k
            k.mark = k.mark || pendingSeek?.mark == true
            pendingSeek = k
        }
        if seekBusy { return wait() }
        if !k.mark, let l = lastSeek, l.ts == k.ts, serverRate == rate, srate == k.srate, now - l.at < 1000 { return }
        if let l = lastSeek, now - l.at < Self.seekFloorMs {
            seekBusy = true
            wait()
            _ = parts.time.after(Self.seekFloorMs - (now - l.at)) { [weak self] in
                guard let self, session === s else { return }
                seekBusy = false
                sendPendingSeek()
            }
            return
        }
        if k.mark {
            // the server leaves the scrub profile for such a jump
            scrub = false
            steer()
            pendingTarget = nil
            lastTarget = nil
        } else {
            capTimer?.cancel()
            capTimer = nil
            gate.open()
        }
        awaitStart = false
        rewinding = k.mark && rewindTs == k.ts
        rewindTs = nil
        rewindShownAt = nil
        startMs = k.ts
        srate = k.srate
        serverRate = scrub ? k.srate : rate
        lastSeek = (k.ts, now)
        watch = (-1, now, now + 5000, watch.dead)
        setPosition(k.ts)
        label = scrub ? .scrub : .loading
        seekBusy = true
        seekTarget = k.ts
        seekAt = now
        command += 1
        seeks += 1
        swap = (now, 0)
        swapTimer?.cancel()
        swapTimer = nil
        let n = seeks
        parts.relay(.seek(session: id, ts: k.ts, rate: rate, srate: k.srate, avoid: k.mark ? gate.lastWidth : nil)) { [weak self] a in
            guard let self, session === s else { return }
            seekBusy = false
            guard a.ok else {
                if rewinding, n == seeks { noRewindFor = k.ts }
                // from the place itself, the clock has run on since
                return relayFailed(at: n == seeks && scrubMoves == 0 ? pendingSeek?.ts ?? k.ts : aim ?? k.ts)
            }
            if swap != nil, n == seeks {
                let width = a.json?["w"]?.number.flatMap { Int(exactly: $0) } ?? 0
                if width == 0 {
                    swapByTimer() // no marker: an older server, or no jump by the user
                } else {
                    swap?.width = width
                    if gate.open(atWidth: width) { swapVisible("marker") }
                }
            }
            sendPendingSeek()
        }
    }

    private func sendPendingSeek() {
        guard let p = pendingSeek else { return }
        pendingSeek = nil
        relaySeek(p)
    }

    /// Without a marker the new position is on screen this long after the answer, plus one picture.
    private func swapByTimer() {
        let n = frames
        func check(after ms: Double) {
            swapTimer = parts.time.after(ms) { [weak self] in
                guard let self, swap != nil else { return }
                if frames > n { swapVisible("timer") } else { check(after: 100) }
            }
        }
        check(after: SentinelStills.swapMs)
    }

    /// The new position is on screen.
    private func swapVisible(_ how: String) {
        swapTimer?.cancel()
        swapTimer = nil
        capTimer?.cancel()
        capTimer = nil
        if let s = swap { parts.log("swap", ["how": .string(how), "ms": .number(now - s.at), "w": .number(Double(gate.lastWidth))]) }
        swap = nil
        gate.open()
        if rewinding { rewindShownAt = now } // the clock runs from the next answer
        if label == .loading, recorded?.active == true { label = .playing }
    }

    // The video runs fast to the place instead of cutting to it (Jannick, 22.12.2026), with the same steering as the
    // timeline gesture. The server covers the way in about 0.4 s × ln(way / 1.5 s), at most 50 minutes a second.

    /// Only a longer way, or a stream that is not playing yet, is cut.
    private func runs(to t: Double) -> Bool {
        guard runsToTarget, recorded?.id != nil, !awaitStart, !rewinding, swap == nil, !seekBusy, frames > 0, let at = aim else { return false }
        return abs(t - at) <= Self.runMaxMs
    }

    private func run(to t: Double) {
        let at = position ?? t
        steer()
        scrubMoves = 1
        if abs(t - at) > 60_000 { setScrub(true) }
        relayTarget(t)
        runTarget = t
        applySound()
        label = .scrub
        scrubIdle()
    }

    /// ±N seconds; while the video still runs to a place, from there.
    public func skip(_ ms: Double) {
        switch SentinelSkip.target(live: live, current: aim, by: ms, now: now) {
        case .live: goLive()
        case .to(let t): play(at: t)
        case .none: break
        }
    }

    // MARK: pause, speed, sound

    public func togglePause() {
        if live { return }
        choices += 1
        if paused {
            let t = pausedTs ?? now - 1000
            paused = false
            play(at: t, jump: true)
            return
        }
        guard recorded?.active == true || hiddenTs != nil || failedTs != nil else { return }
        pausedTs = aim
        hiddenTs = nil
        failedTs = nil
        gate.hold()
        teardown()
        paused = true
        label = .paused
    }

    /// In place: no jump, nothing loads.
    public func setRate(_ r: Double) {
        guard !live, Self.speeds.contains(r) else { return }
        rate = r
        applySound()
        relaySpeed()
    }

    private func relaySpeed() {
        guard let s = recorded, let id = s.id else { return }
        let at = position
        // the clock of a start that is still waited for stays where it is
        if let at, !awaitStart, !rewinding { setPosition(at) }
        if !scrub { serverRate = rate }
        command += 1
        watch.grace = now + 5000
        let r = rate
        parts.relay(.speed(session: id, rate: r)) { [weak self] a in
            guard let self, session === s, !a.ok else { return }
            relaySeek(Seek(ts: at ?? startMs, srate: 1, mark: false))
        }
    }

    /// Talking to the person at the door, both hear each other: the sound comes on with it.
    public func setTalk(_ on: Bool) {
        guard on else { return talk.stop() }
        guard hasCamera, live, !suspended else { return }
        setSound(true)
        talk.start()
    }

    public func setSound(_ on: Bool) {
        sound = on
        applySound()
    }

    /// Recordings are silent at any other speed (the sound would be chopped), and for the moment on the way to a place.
    private func applySound() {
        let kept = sound && (live || rate == 1)
        session?.setSound(kept && (live || (!scrub && runTarget == nil)), kept: kept)
    }

    // MARK: scrubbing (timeline gesture)

    public func scrubBegin() {
        choices += 1
        chosen = nil
        steer()
    }

    private func steer() {
        scrubOff?.cancel()
        scrubOff = nil
        scrubMoves = 0
        runTarget = nil
        applySound()
    }

    /// True until the picture has arrived after a gesture: so long the timeline stays where the finger left it.
    public var settling: Bool { scrubOff != nil }

    /// The middle of the timeline while it moves: the server steers the picture there.
    public func scrubMove(to ts: Double) {
        guard let s = recorded, s.active, s.id != nil else { return }
        scrubMoves += 1
        // the profile for scrubbing (two restarts of the encoder) only from the second movement on or for a long way
        if scrubMoves >= 2 || position.map({ abs(ts - $0) > 60_000 }) == true { setScrub(true) }
        relayTarget(clamp(ts))
    }

    /// The finger is gone.
    public func scrubEnd(at ts: Double) {
        if now - ts < 8000 { return goLive() }
        if let s = recorded, s.active, s.id != nil, scrubMoves > 0 {
            relayTarget(clamp(ts))
            scrubIdle()
        } else {
            play(at: clamp(ts), jump: recorded?.active == true)
        }
    }

    private func clamp(_ ts: Double) -> Double { min(max(ts, range.from), min(range.to - 1, now)) }

    private func setScrub(_ on: Bool, force: Bool = false) {
        guard let s = recorded, s.active, let id = s.id, scrub != on || (force && !on) else { return }
        if on { pendingSeek = nil } // the finger wins
        let at = position // read before `scrub` drops: it is still held at the target
        if on {
            awaitStart = false
            rewinding = false
            rewindTs = nil
            // the width a jump waits for never comes in this profile
            endSwap()
            label = .scrub
        }
        scrub = on
        applySound()
        command += 1
        if !on {
            srate = 1
            serverRate = rate
            if let at { setPosition(at) }
            if label == .scrub { label = .playing }
        }
        watch = (-1, now, now + 5000, watch.dead)
        parts.relay(.scrub(session: id, on: on)) { [weak self] a in
            guard let self, session === s, !a.ok else { return }
            relayFailed(at: aim ?? startMs)
        }
    }

    private func endSwap() {
        swapTimer?.cancel()
        swapTimer = nil
        capTimer?.cancel()
        capTimer = nil
        swap = nil
        gate.open()
    }

    private func relayTarget(_ ts: Double) {
        guard let s = recorded, s.active, let id = s.id else { return }
        if targetBusy {
            pendingTarget = ts
            return
        }
        if let l = lastTarget {
            if abs(ts - l.ts) < Self.targetStepMs { return }
            if now - l.at < Self.targetFloorMs {
                targetBusy = true
                pendingTarget = ts
                _ = parts.time.after(Self.targetFloorMs - (now - l.at)) { [weak self] in
                    guard let self, session === s else { return }
                    targetBusy = false
                    sendPendingTarget()
                }
                return
            }
        }
        if awaitStart || rewinding || pendingSeek != nil { // the user steers, the start or a waiting jump no longer counts
            pendingSeek = nil
            awaitStart = false
            rewinding = false
            endSwap()
        }
        lastTarget = (ts, now)
        watch.grace = now + 8000
        targetBusy = true
        parts.relay(.target(session: id, ts: ts)) { [weak self] a in
            guard let self, session === s else { return }
            targetBusy = false
            guard a.ok else { return relayFailed(at: ts) }
            sendPendingTarget()
        }
    }

    private func sendPendingTarget() {
        guard let p = pendingTarget else { return }
        pendingTarget = nil
        relayTarget(p)
    }

    /// Back to the normal profile once the picture plays at the target (`SentinelSettle`).
    private func scrubIdle() {
        scrubOff?.cancel()
        let idleAt = now
        var track: SentinelSettle?
        func check(after ms: Double) {
            scrubOff = parts.time.after(ms) { [weak self] in
                guard let self else { return }
                let steered = scrubMoves > 0
                if steered, now - idleAt < Self.scrubOffMs + SentinelSettle.capMs {
                    // no answer yet where the picture is: not arrived either
                    if targetBusy || pendingTarget != nil || poll == nil { return check(after: Self.settleCheckMs) }
                    if let p = poll, let target = lastTarget?.ts {
                        var t = track ?? SentinelSettle(pos: p.t, target: target, now: now)
                        let st = t.step(.init(pos: p.t, at: p.at, rate: p.r, prev: p.prev), target: target, now: now)
                        track = t
                        if st == .wait { return check(after: Self.settleCheckMs) }
                        if st == .giveup { parts.log("settle", ["ms": .number(now - idleAt), "d": .number(p.t - target)]) }
                    }
                }
                scrubOff = nil
                setScrub(false, force: steered)
                scrubMoves = 0
                lastTarget = nil
                runTarget = nil
                applySound()
            }
        }
        check(after: Self.scrubOffMs)
    }

    // MARK: watching a recording

    private func schedulePoll() {
        pollTimer = parts.time.after(Self.pollMs) { [weak self] in
            guard let self, let s = recorded, s.active else { return }
            schedulePoll()
            if let id = s.id { pollOnce(s, id) }
        }
    }

    private func pollOnce(_ s: SentinelSession, _ id: String) {
        if awaitStart {
            startAtFirstFrame() // a picture that waited in vain for an answer
        } else if rewinding, let at = rewindShownAt, now - at > 1500 {
            rewinding = false
            setPosition(startMs)
        }
        if frames > 0 {
            if frames != watch.last {
                watch.last = frames
                watch.at = now
                recoveries = 0
                if label == .loading, swap == nil, !awaitStart { label = .playing }
            } else if scrub {
                watch.at = now
            } else if now - watch.at > 4000, now > watch.grace {
                s.peer?.stats { [parts] in parts.log("stall-snap", $0.json) }
                return relayFailed(at: aimAtLastPicture)
            }
        }
        guard session === s, !pollBusy else { return }
        pollBusy = true
        let c = command
        parts.relay(.position(session: id)) { [weak self] a in
            guard let self, session === s else { return }
            pollBusy = false
            answer(a, asked: c)
        }
    }

    private func answer(_ a: SentinelRelayAnswer, asked c: Int) {
        let t = a.json?["t"]?.number
        switch SentinelRelay.verdict(t, fresh: c == command, now: now, seekAt: seekAt, seekTarget: seekTarget) {
        case .stale, .preSwap, .ignore: break
        case .dead:
            watch.dead += 1
            if watch.dead >= SentinelRelay.deadPolls { relayFailed(at: aimAtLastPicture) }
        case .position:
            guard let t else { return }
            watch.dead = 0
            if awaitStart {
                drift = (t - startMs, now)
                return startAtFirstFrame()
            }
            if rewinding, rewindShownAt == nil { return }
            rewinding = false
            setPosition(t, v: a.json?["v"]?.number)
            let r = a.json?["r"]?.number
            poll = (t, now, r, c, poll.flatMap { $0.command == c ? .init(pos: $0.t, at: $0.at) : nil })
            if scrub || scrubMoves > 0, let r, r != 0 { serverRate = r }
        }
    }

    // MARK: background

    /// The app leaves the foreground: no camera stream runs on unseen.
    public func suspend() {
        guard !suspended else { return }
        suspended = true
        talk.stop()
        if !live, recorded != nil || failedTs != nil { hiddenTs = aim }
        gate.hold()
        teardown()
    }

    public func resume() {
        guard suspended else { return }
        suspended = false
        if live { showLive() } else if let t = hiddenTs, !paused { play(at: t, jump: true) }
    }
}
