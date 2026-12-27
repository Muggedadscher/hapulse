import Foundation
import Testing
@testable import HAPulseKit
@testable import SentinelKit

/// The player against a pretend Sentinel: clock, socket, peer connection and relay answers are moved by hand.
@MainActor private final class Lab: SentinelTime {
    final class Peer: SentinelPeer {
        var onEvent: ((SentinelPeerEvent) -> Void)?
        let setup: SentinelPeerSetup, epoch: Int
        var calls: [String] = [], stats = SentinelVideoStats(), sound = false, kept = false, closed = false, accepts = true
        init(_ s: SentinelPeerSetup, _ e: Int) { setup = s; epoch = e }
        func createLocal(offer: Bool, _ done: @escaping @MainActor (SentinelDescription?) -> Void) {
            calls.append(offer ? "offer" : "answer")
            done(SentinelDescription(type: offer ? "offer" : "answer", sdp: "local"))
        }
        func setRemote(_ d: SentinelDescription, _ done: @escaping @MainActor (Bool) -> Void) { calls.append("remote \(d.type)"); done(accepts) }
        func add(_ c: SentinelCandidate) { calls.append("candidate \(c.candidate)") }
        func stats(_ done: @escaping @MainActor (SentinelVideoStats) -> Void) { done(stats) }
        func setSound(_ on: Bool, kept: Bool) { (sound, self.kept) = (on, kept) }
        /// the microphone's answer waits until `microphoneReady`
        var microphone = false, microphoneReady: (@MainActor (Bool) -> Void)?
        func setMicrophone(_ on: Bool, _ done: @escaping @MainActor (Bool) -> Void) {
            microphone = on
            if on { microphoneReady = done } else { done(true) }
        }
        func close() { closed = true }
    }

    final class Socket: SentinelSocket {
        var onOpen: (() -> Void)?, onText: ((String) -> Void)?, onClose: (() -> Void)?
        let url: String
        var sent: [JSONValue] = [], closed = false
        init(_ u: String) { url = u }
        func open() {}
        func send(_ t: String) { sent.append(try! JSONDecoder().decode(JSONValue.self, from: Data(t.utf8))) }
        func close() { closed = true }
        var types: [String] { sent.compactMap { $0["type"]?.string } }
    }

    var now: Double = 1_790_000_000_000
    private var timers: [(id: Int, at: Double, run: @MainActor () -> Void)] = []
    private var ids = 0
    var peers: [Peer] = [], sockets: [Socket] = [], logs: [String] = []
    var asked: [(command: SentinelRelayCommand, answer: @MainActor (SentinelRelayAnswer) -> Void)] = []
    /// what `relay-pos` answers by itself; nil = left open like the other commands
    var position: (() -> JSONValue)?
    var player: SentinelPlayer!

    /// tries to talk that came to nothing
    var talkFails = 0

    init(clips: Bool = true, runs: Bool = false) {
        let parts = SentinelPlayerParts(
            peer: { [unowned self] in let p = Peer($0, $1); peers.append(p); return p },
            socket: { [unowned self] in let s = Socket($0); sockets.append(s); return s },
            relay: { [unowned self] c, done in
                if case .position = c, let position { return done(SentinelRelayAnswer(ok: true, json: position())) }
                asked.append((c, done))
            },
            time: self, userAgent: "test", screen: (402, 874, 3), log: { [unowned self] t, _ in logs.append(t) })
        player = SentinelPlayer(parts: parts, relayOnly: SentinelRelayOnly())
        player.runsToTarget = runs
        player.talk.onFail = { [unowned self] in talkFails += 1 }
        let c = SentinelClient(origin: "https://192.0.2.7:10443", token: "t")
        player.setCamera { c.signalingURL(camera: "33", params: $0) }
        if clips {
            player.setClips([SentinelClip(id: "a", startTime: now - 3_600_000, duration: 3_600_000)], range: SentinelRange(from: now - 3_600_000, to: now + 60_000))
        }
    }

    func after(_ ms: Double, _ run: @escaping @MainActor () -> Void) -> SentinelTimer {
        ids += 1
        let id = ids
        timers.append((id, now + ms, run))
        return SentinelTimer { [weak self] in MainActor.assumeIsolated { self?.timers.removeAll { $0.id == id } } }
    }

    /// Moves the clock; `fps` = pictures arriving meanwhile.
    func run(_ ms: Double, fps: Double = 0, width: Int = 1280) {
        let end = now + ms
        var next = fps > 0 ? now + 1000 / fps : .infinity
        while true {
            let t = timers.min { ($0.at, $0.id) < ($1.at, $1.id) }
            let at = min(t?.at ?? .infinity, next)
            if at > end { break }
            now = max(now, at)
            if next <= at {
                frame(width)
                next += 1000 / fps
            } else if let t {
                timers.removeAll { $0.id == t.id }
                t.run()
            }
        }
        now = end
    }

    @discardableResult func frame(_ width: Int = 1280, epoch: Int? = nil) -> Bool {
        let e = epoch ?? peers.last!.epoch
        guard let shown = player.gate.admit(epoch: e, width: width) else { return false }
        player.frame(epoch: e, width: width, height: width * 3 / 4, shown: shown)
        return shown
    }

    func say(_ json: String) { sockets.last!.onText?(json) }

    /// Socket open, descriptions exchanged, connected, video there.
    func connect(id: String? = "s1") {
        let n = sockets.last!
        n.onOpen?()
        say(#"{"type":"createLocalDescription","reqId":1,"dtype":"offer","setup":{"configuration":{"iceServers":[{"urls":"turn:192.0.2.7","username":"u","credential":"c"}]},"audio":{"direction":"recvonly"},"video":{"direction":"recvonly"}},"trickle":true}"#)
        say(#"{"type":"setRemoteDescription","reqId":2,"description":{"type":"answer","sdp":"remote"}}"#)
        if let id { say(#"{"type":"sessionStarted","id":"\#(id)"}"#) }
        peers.last!.stats.decoded = 5
        peers.last!.onEvent?(.video)
        peers.last!.onEvent?(.ice(.connected))
    }

    func answer(ok: Bool = true, _ json: JSONValue? = nil) { asked.removeFirst().answer(SentinelRelayAnswer(ok: ok, json: json)) }
    var commands: [String] { asked.map(\.command.path) }

    /// A recording that plays from `ts`, the first picture at the start.
    func playing(_ ts: Double) {
        player.play(at: ts)
        connect()
        let t0 = now
        position = { [unowned self] in .object(["t": .number(ts + now - t0), "r": .number(1), "v": .number(1)]) }
        run(700, fps: 20)
    }
}

@MainActor struct SentinelPlayerTests {
    @Test func liveConnectsAndShowsThePicture() {
        let l = Lab(), p = l.player!
        p.setSound(true)
        p.goLive()
        #expect(p.label == .loading && p.position == nil)
        #expect(l.sockets[0].url.hasPrefix("wss://192.0.2.7:10443/") && l.sockets[0].url.contains("camera=33") && l.sockets[0].url.contains("compat=1"))
        #expect(!l.sockets[0].url.contains("mode=recorded"))
        l.connect()
        #expect(l.sockets[0].types == ["options", "response", "response"])
        #expect(l.sockets[0].sent[1] == .object(["type": .string("response"), "reqId": .number(1), "ok": .bool(true),
                                                  "description": .object(["type": .string("offer"), "sdp": .string("local")])]))
        #expect(l.peers[0].calls == ["offer", "remote answer"] && l.peers[0].sound)
        #expect(l.peers[0].setup.iceServers == [SentinelICEServer(urls: ["turn:192.0.2.7"], username: "u", credential: "c")])
        #expect(l.peers[0].setup.video == .recvonly && l.peers[0].setup.dataChannel == nil)
        l.peers[0].onEvent?(.candidate(SentinelCandidate(candidate: "x", sdpMid: "0", sdpMLineIndex: 0)))
        #expect(l.sockets[0].sent.last?["candidate"]?["sdpMid"]?.string == "0")
        l.say(#"{"type":"addIceCandidate","candidate":{"candidate":"y","sdpMid":"1","sdpMLineIndex":1}}"#)
        l.say(#"{"type":"keepalive"}"#)
        #expect(l.peers[0].calls.last == "candidate y")
        #expect(l.frame() && p.label == .live && p.picture == (1280, 960))
        l.run(60_000, fps: 15)
        #expect(p.label == .live && l.sockets.count == 1)
        p.stop()
        #expect(l.peers[0].closed && l.sockets[0].closed && p.label == .none)
        #expect(!l.frame()) // a late picture
        #expect(p.label == .none)
    }

    @Test func optionsAreSentAgainUntilTheServerAnswers() {
        let l = Lab()
        l.player.goLive()
        l.sockets[0].onOpen?()
        l.run(4500)
        #expect(l.sockets[0].types == ["options", "options", "options"])
        l.say(#"{"type":"sessionStarted","id":"x"}"#)
        l.run(4000)
        #expect(l.sockets[0].types.count == 3)
    }

    @Test func connectTimeoutTriesTurnOnlyThenFailsAndComesBack() {
        let l = Lab(), p = l.player!
        p.goLive()
        let ask = #"{"type":"createLocalDescription","reqId":1,"dtype":"offer","setup":{"configuration":{"iceServers":[{"urls":["turns:192.0.2.7"]}]}}}"#
        l.sockets[0].onOpen?()
        l.say(ask)
        #expect(!l.peers[0].setup.relayOnly)
        l.run(12_000)
        #expect(l.sockets.count == 2 && l.sockets[0].closed && p.label == .loading)
        l.sockets[1].onOpen?()
        l.say(ask)
        #expect(l.peers[1].setup.relayOnly)
        l.run(12_000)
        #expect(p.label == .failed && l.peers[1].closed)
        l.run(5000)
        #expect(p.label == .loading && l.sockets.count == 3)
        l.sockets[2].onClose?()
        #expect(p.label == .failed)
        l.run(5000)
        #expect(l.sockets.count == 3) // longer the second time
        p.retry()
        #expect(l.sockets.count == 4 && p.label == .loading)
        l.connect()
        l.frame()
        #expect(p.label == .live)
        l.run(20_000, fps: 10)
        #expect(l.sockets.count == 4) // the old retry timer is gone
    }

    @Test func withoutATurnServerEveryWayStaysOpen() {
        let l = Lab(), p = l.player!
        p.goLive()
        l.sockets[0].onOpen?()
        l.run(12_000) // the server is silent (restarting)
        #expect(p.label == .failed && l.sockets.count == 1)
        l.run(5000)
        l.sockets[1].onOpen?()
        l.say(#"{"type":"createLocalDescription","reqId":1,"dtype":"offer","setup":{}}"#)
        l.run(12_000)
        l.run(15_000)
        l.sockets[2].onOpen?()
        l.say(#"{"type":"createLocalDescription","reqId":1,"dtype":"offer","setup":{}}"#)
        #expect(l.peers.count == 2 && l.peers.allSatisfy { !$0.setup.relayOnly })
    }

    @Test func connectedWithoutPicturesFails() {
        let l = Lab()
        l.player.goLive()
        l.connect()
        l.peers[0].stats.decoded = 0
        l.peers[0].stats.videoBytes = 9000
        l.run(5000)
        #expect(l.player.label == .failed && l.logs.contains("dec-check-fail"))
    }

    @Test func liveStallRestartsThreeTimes() {
        let l = Lab(), p = l.player!
        p.goLive()
        for n in 1...4 {
            l.connect()
            l.run(3000, fps: 10)
            #expect(p.label == .live && l.sockets.count == n)
            l.run(18_000)
        }
        #expect(p.label == .failed || l.sockets.count == 5)
        #expect(l.logs.filter { $0 == "live-stall" }.count == 4 && l.logs.contains("live-failed"))
    }

    @Test func aFailureInARunningSessionKeepsIt() {
        let l = Lab()
        l.player.goLive()
        l.connect()
        l.frame()
        l.peers[0].accepts = false
        l.say(#"{"type":"setRemoteDescription","reqId":3,"description":{"type":"offer","sdp":"again"}}"#)
        #expect(l.sockets[0].sent.last?["ok"]?.bool == false)
        #expect(l.player.label == .live && l.sockets.count == 1)
    }

    /// The server ends its session with the socket: no frozen picture under "live" until the watchdog notices.
    @Test func aSessionTheServerEndsIsRebuiltAtOnce() {
        let l = Lab(), p = l.player!, ts = l.now - 600_000
        p.goLive()
        l.connect()
        l.run(3000, fps: 10)
        l.sockets[0].onClose?()
        #expect(p.label == .loading && l.sockets.count == 2 && l.peers[0].closed)
        // again and again without pictures in between: like any other failure
        for _ in 0..<3 { l.connect(); l.sockets.last!.onClose?() }
        #expect(p.label == .failed && l.sockets.count == 4)
        l.playing(ts)
        l.run(5000, fps: 20)
        let n = l.sockets.count, at = p.position!
        l.sockets.last!.onClose?()
        #expect(l.sockets.count == n + 1 && abs(p.position! - at) < 700)
    }

    @Test func aRecordingStartsAtTheTimeAskedFor() {
        let l = Lab(), p = l.player!, ts = l.now - 600_000
        p.play(at: ts)
        #expect(l.sockets[0].url.contains("mode=recorded") && l.sockets[0].url.contains("start=\(Int(ts))") && p.label == .loading)
        l.connect()
        #expect(!l.frame() && p.position == ts) // held until the server says where it is
        l.position = { .object(["t": .number(ts + 300), "v": .number(1)]) }
        l.run(600)
        #expect(p.label == .playing && l.asked.isEmpty && l.frame())
        #expect(abs(p.position! - ts - 300) < 50)
        l.position = nil
        l.run(1000, fps: 20)
        #expect(abs(p.position! - ts - 1300) < 100)
    }

    @Test func aLateFirstPictureJumpsBackToTheStart() {
        let l = Lab(), p = l.player!, ts = l.now - 600_000
        p.play(at: ts)
        l.connect()
        l.frame()
        l.position = { .object(["t": .number(ts + 4000), "v": .number(1)]) }
        l.run(600)
        #expect(l.commands == ["api/relay-seek?session=s1&start=\(Int(ts))&rate=1&srate=1&mark=1&avoid=1280"])
        #expect(!l.frame() && p.position == ts)
        l.answer(.object(["w": .number(1264)]))
        #expect(!l.frame() && p.label == .loading)
        #expect(l.frame(1264) && p.label == .playing && p.position == ts)
        l.position = { .object(["t": .number(ts - 800), "v": .number(1)]) }
        l.run(600, fps: 20, width: 1264)
        #expect(p.position! < ts + 100) // the keyframe before the start
        #expect(l.logs.contains("swap"))
    }

    @Test func aJumpKeepsThePictureUntilTheNewOne() {
        let l = Lab(), p = l.player!, ts = l.now - 600_000
        l.playing(ts)
        #expect(p.label == .playing)
        p.skip(-15_000)
        #expect(l.asked.count == 1 && p.label == .loading && !l.frame())
        #expect(abs(p.position! - (ts + 700 - 15_000)) < 300)
        // the marked picture can be faster than the answer
        #expect(!l.frame(1248))
        l.answer(.object(["w": .number(1248)]))
        #expect(p.label == .playing && l.frame(1248))
    }

    @Test func jumpsAreCoalescedTheLastWins() {
        let l = Lab(), p = l.player!, ts = l.now - 600_000
        l.playing(ts)
        for k in 1...5 { p.play(at: ts + Double(k) * 10_000) }
        #expect(l.asked.count == 1)
        l.answer(.object(["w": .number(1264)]))
        #expect(l.asked.isEmpty)
        l.run(200, fps: 20)
        #expect(l.commands.count == 1 && l.commands[0].contains("start=\(Int(ts + 50_000))") && l.commands[0].contains("mark=1"))
        #expect(!l.frame(1264)) // still the picture of the first jump
    }

    @Test func aServerWithoutMarkersOpensByTime() {
        let l = Lab(), p = l.player!
        l.playing(l.now - 600_000)
        p.skip(-15_000)
        l.answer()
        l.run(2500, fps: 20)
        #expect(p.label == .loading && !l.frame())
        l.run(300, fps: 20)
        #expect(p.label == .playing && l.frame())
    }

    @Test func aJumpWithoutItsPictureOpensAfterTwelveSeconds() {
        let l = Lab(), p = l.player!
        l.playing(l.now - 600_000)
        p.skip(-15_000)
        l.answer(.object(["w": .number(1264)]))
        l.run(11_500, fps: 20)
        #expect(!l.frame())
        l.run(1000, fps: 20)
        #expect(l.frame() && p.label == .playing)
    }

    @Test func aFailedJumpBuildsANewSessionThere() {
        let l = Lab(), p = l.player!, ts = l.now - 600_000
        l.playing(ts)
        p.play(at: ts - 60_000)
        l.run(1000, fps: 20)
        l.answer(ok: false)
        #expect(l.sockets.count == 2 && l.sockets[1].url.contains("start=\(Int(ts - 60_000))") && l.peers[0].closed)
        // twice more, then it has failed: the button, or by itself after a while
        l.sockets[1].onClose?()
        #expect(l.sockets.count == 2 && p.label == .loading && p.position == ts - 60_000)
        l.run(4100)
        #expect(l.sockets.count == 3)
        l.sockets[2].onClose?()
        #expect(l.sockets.count == 3 && p.label == .failed && p.position == ts - 60_000)
        p.retry()
        #expect(l.sockets.count == 4 && p.label == .loading)
    }

    /// The network is back a few seconds after the phone was unlocked: every socket fails at once until then.
    @Test func aRecordingComesBackWithTheNetwork() {
        for how in ["wait", "background", "pause", "live"] {
            let l = Lab(), p = l.player!, ts = l.now - 600_000
            p.play(at: ts)
            var tried = 0
            func offline(_ ms: Double) {
                let end = l.now + ms
                while l.now < end {
                    if l.sockets.count > tried { tried = l.sockets.count; l.sockets.last!.onClose?() }
                    l.run(100)
                }
            }
            offline(8000)
            #expect(tried == 3 && p.label == .failed && p.position == ts, "\(how): \(tried)")
            switch how {
            case "background":
                p.suspend()
                l.run(100_000)
                #expect(l.sockets.count == 3)
                p.resume()
            case "pause":
                p.togglePause()
                l.run(100_000)
                #expect(l.sockets.count == 3 && p.label == .paused && p.position == ts)
                p.togglePause()
            case "live":
                p.goLive()
                l.connect()
                l.run(100_000, fps: 5)
                #expect(l.sockets.count == 4 && p.label == .live)
                continue
            default: l.run(3000)
            }
            #expect(l.sockets.count == 4 && l.sockets[3].url.contains("start=\(Int(ts))") && p.label == .loading, "\(how)")
            l.connect()
            l.run(3000, fps: 20)
            #expect(p.label == .playing, "\(how)")
        }
    }

    /// The clock runs on while nothing arrives; the new session starts where the picture stood.
    @Test func aStallSkipsNothing() {
        for speed in [1.0, 8] {
            let l = Lab(), p = l.player!, ts = l.now - 3_000_000
            l.playing(ts)
            p.setRate(speed)
            l.answer()
            let t0 = l.now, at = p.position!
            l.position = { .object(["t": .number(at + (l.now - t0) * speed), "r": .number(speed), "v": .number(speed)]) }
            l.run(12_000, fps: 20)
            let seen = p.position!
            l.position = nil
            l.run(6000)
            #expect(l.sockets.count == 2)
            let start = Double(l.sockets[1].url.split(separator: "start=")[1].prefix { $0.isNumber })!
            #expect(start <= seen && start > seen - 100 * speed, "\(speed): \(start - seen)")
        }
    }

    /// What the page loads for an earlier choice must not override a later one.
    @Test func choicesAreCounted() {
        let l = Lab(), p = l.player!, ts = l.now - 600_000
        #expect(p.choices == 0)
        l.playing(ts)
        #expect(p.choices == 1)
        p.suspend()
        p.resume()
        #expect(p.choices == 1)
        var n = 1
        for act in [{ p.scrubBegin() }, { p.togglePause() }, { p.goLive() }, { p.play(at: ts) }] {
            act()
            #expect(p.choices > n)
            n = p.choices
        }
    }

    @Test func frozenPicturesAndALostSessionAreRebuiltWhereTheyWere() {
        let l = Lab(), p = l.player!, ts = l.now - 600_000
        l.playing(ts)
        l.run(10_000, fps: 20)
        l.run(5000)
        #expect(l.sockets.count == 2 && l.logs.contains("stall-snap"))
        #expect(p.position! > ts + 9000)
        l.connect(id: "s2")
        l.position = { .object(["t": .number(-1)]) }
        l.run(1900, fps: 20)
        #expect(l.sockets.count == 3)
    }

    @Test func pauseEndsTheStreamAndGoesOnThere() {
        let l = Lab(), p = l.player!, ts = l.now - 600_000
        l.playing(ts)
        let at = p.position!
        p.togglePause()
        #expect(p.paused && p.label == .paused && l.peers[0].closed && p.position == at)
        l.run(60_000)
        #expect(p.position == at && l.sockets.count == 1)
        p.togglePause()
        #expect(!p.paused && l.sockets.count == 2 && l.sockets[1].url.contains("start=\(Int(at.rounded()))"))
    }

    @Test func speedChangesInPlaceAndIsSilent() {
        let l = Lab(), p = l.player!, ts = l.now - 600_000
        l.playing(ts)
        p.setSound(true)
        #expect(l.peers[0].sound)
        p.setRate(4)
        #expect(l.commands == ["api/relay-speed?session=s1&rate=4"] && !l.peers[0].sound && p.label == .playing && l.frame())
        l.position = nil
        let at = p.position!
        l.answer()
        l.run(1000, fps: 20)
        #expect(abs(p.position! - at - 4000) < 10)
        // a new session starts at 1×: the speed is sent again
        l.asked = []
        p.togglePause()
        p.togglePause()
        l.connect(id: "s2")
        #expect(l.commands == ["api/relay-speed?session=s2&rate=4"])
        p.setRate(3)
        #expect(p.rate == 4)
    }

    @Test func scrubbingSteersTheServerAndEndsAtTheTarget() {
        let l = Lab(), p = l.player!, ts = l.now - 1_800_000
        l.playing(ts)
        p.scrubBegin()
        p.scrubMove(to: ts + 5000)
        #expect(l.commands == ["api/relay-target?session=s1&ts=\(Int(ts + 5000))"] && p.label == .playing)
        p.scrubMove(to: ts + 20_000)
        p.scrubMove(to: ts + 30_000)
        #expect(p.label == .scrub && l.commands.last == "api/relay-scrub?session=s1&on=1")
        l.answer()
        l.answer()
        l.run(150, fps: 20)
        #expect(l.commands == ["api/relay-target?session=s1&ts=\(Int(ts + 30_000))"]) // the one in between is left out
        l.answer()
        #expect(p.position! <= ts + 30_000)
        p.scrubEnd(at: ts + 30_100)
        #expect(p.settling)
        // the picture arrives and plays on: back to the normal profile
        let t0 = l.now
        l.position = { .object(["t": .number(ts + 30_000 + l.now - t0), "r": .number(1), "v": .number(1)]) }
        l.run(1400, fps: 20)
        #expect(p.settling && l.asked.isEmpty)
        l.run(1500, fps: 20)
        #expect(!p.settling && l.commands == ["api/relay-scrub?session=s1&on=0"] && p.label == .playing)
    }

    @Test func scrubbingEndsAPendingJump() {
        let l = Lab(), p = l.player!, ts = l.now - 1_800_000
        l.playing(ts)
        p.play(at: ts + 300_000)
        l.answer(.object(["w": .number(1264)]))
        #expect(!l.frame())
        p.scrubBegin()
        p.scrubMove(to: ts + 301_000)
        p.scrubMove(to: ts + 303_000)
        #expect(l.frame(640) && p.label == .scrub)
    }

    @Test func aJumpRunsFastToItsTarget() {
        let l = Lab(runs: true), p = l.player!, ts = l.now - 1_800_000
        l.playing(ts)
        let at = p.position!
        p.skip(15_000)
        #expect(l.commands == ["api/relay-target?session=s1&ts=\(Int((at + 15_000).rounded()))"] && p.label == .scrub && l.frame())
        l.answer()
        p.skip(15_000) // from the target, not from the picture on its way
        l.run(200, fps: 20)
        #expect(l.commands == ["api/relay-target?session=s1&ts=\(Int((at + 30_000).rounded()))"])
        l.answer()
        let t0 = l.now
        l.position = { .object(["t": .number(at + 30_000 + l.now - t0), "r": .number(1), "v": .number(1)]) }
        l.run(3000, fps: 20)
        #expect(l.commands == ["api/relay-scrub?session=s1&on=0"] && p.label == .playing && !p.settling)
        l.answer()
        // the same place again later
        l.run(5000, fps: 20)
        p.play(at: at + 30_000)
        #expect(l.commands == ["api/relay-target?session=s1&ts=\(Int((at + 30_000).rounded()))"])
        l.answer()
        // more than a minute: the profile for scrubbing
        p.play(at: at + 300_000)
        l.run(200, fps: 20)
        #expect(l.commands.contains("api/relay-scrub?session=s1&on=1"))
    }

    /// "Next" twice in a row means two events, on the way there as well as before the event has happened in the picture.
    @Test func nextCountsFromTheEventChosen() {
        let l = Lab(runs: true), p = l.player!, ts = l.now - 1_800_000
        func event(_ at: Double) -> SentinelEvent { SentinelEvent(id: "\(at)", timestamp: at, classes: ["car"]) }
        #expect(p.eventPlace == l.now)
        l.playing(ts)
        #expect(p.eventPlace == p.position)
        let first = event(ts + 60_000)
        #expect(first.playTs < first.timestamp - 500)
        p.play(first)
        #expect(p.eventPlace == first.timestamp)
        l.answer()
        // there, but still before the event itself
        let t0 = l.now
        l.position = { .object(["t": .number(first.playTs + l.now - t0), "r": .number(1), "v": .number(1)]) }
        l.run(1500, fps: 20)
        #expect(p.position! < first.timestamp && p.eventPlace == first.timestamp)
        // it has happened: the picture counts again
        l.run(20_000, fps: 20)
        #expect(p.position! > first.timestamp && p.eventPlace == p.position)
        // any other place asked for ends it
        p.play(first)
        p.play(at: ts)
        #expect(p.eventPlace < first.playTs)
        let later = event(ts + 600_000)
        p.play(later)
        #expect(p.eventPlace == later.timestamp)
        p.scrubBegin()
        #expect(p.eventPlace < later.playTs)
        p.play(first)
        p.goLive()
        #expect(p.eventPlace == l.now)
    }

    @Test func aFarJumpIsStillCut() {
        let l = Lab(runs: true), p = l.player!
        p.setClips([SentinelClip(id: "a", startTime: l.now - 36_000_000, duration: 36_000_000)], range: SentinelRange(from: l.now - 36_000_000, to: l.now + 60_000))
        l.playing(l.now - 600_000)
        p.play(at: l.now - 20_000_000)
        #expect(l.commands.count == 1 && l.commands[0].contains("relay-seek") && !l.frame())
        // while that one is on its way the next one is cut too
        p.skip(15_000)
        #expect(!l.commands.contains { $0.contains("relay-target") })
    }

    @Test func aGestureEndsTheRun() {
        let l = Lab(runs: true), p = l.player!, ts = l.now - 1_800_000
        l.playing(ts)
        p.play(at: ts + 600_000)
        p.scrubBegin()
        #expect(!p.settling)
        p.scrubMove(to: ts + 100_000)
        p.scrubEnd(at: ts + 100_000)
        l.answer()
        l.answer()
        l.run(200, fps: 20)
        #expect(l.commands.last == "api/relay-target?session=s1&ts=\(Int(ts + 100_000))")
    }

    @Test func lettingGoAtTheEndGoesLive() {
        let l = Lab(), p = l.player!
        l.playing(l.now - 600_000)
        p.scrubBegin()
        p.scrubMove(to: l.now - 3000)
        p.scrubEnd(at: l.now - 3000)
        #expect(p.live && l.sockets.count == 2 && l.peers[0].closed)
        p.skip(15_000)
        #expect(p.live && l.sockets.count == 2)
        p.skip(-60_000)
        #expect(!p.live && l.sockets.count == 3)
    }

    @Test func nothingRecordedThere() {
        let l = Lab(clips: false)
        l.player.play(at: l.now - 1000)
        #expect(l.player.label == .noRecording && l.sockets.isEmpty)
    }

    @Test func theBackgroundEndsEveryStream() {
        let l = Lab(), p = l.player!, ts = l.now - 600_000
        l.playing(ts)
        let at = p.position!
        p.suspend()
        #expect(l.peers[0].closed && p.position == at)
        l.run(30_000)
        #expect(l.sockets.count == 1)
        p.resume()
        #expect(l.sockets.count == 2 && l.sockets[1].url.contains("start=\(Int(at.rounded()))"))
        p.goLive()
        p.suspend()
        #expect(p.live)
        l.run(120_000)
        #expect(l.sockets.count == 3)
        p.resume()
        #expect(l.sockets.count == 4 && p.live)
        // paused stays paused
        p.play(at: ts)
        p.togglePause()
        let n = l.sockets.count
        p.suspend()
        p.resume()
        #expect(p.paused && l.sockets.count == n)
    }

    @Test func picturesOfAnOldStreamNeverCount() {
        let l = Lab(), p = l.player!
        l.playing(l.now - 600_000)
        let old = l.peers[0].epoch
        p.goLive()
        #expect(!l.frame(1280, epoch: old) && p.label == .loading)
    }

    @Test func logLimit() {
        var x = SentinelLogLimit()
        #expect(x.take("a", [:], now: 0) == [:])
        #expect(x.take("a", [:], now: 1000) == nil)
        #expect(x.take("b", ["k": .bool(true)], now: 1000) == ["k": .bool(true), "dropped": .number(1)])
        for i in 0..<18 { #expect(x.take("t\(i)", [:], now: 2000) != nil) }
        #expect(x.take("z", [:], now: 2000) == nil)
        #expect(x.take("z", [:], now: 61_500) == ["dropped": .number(1)])
    }

    // MARK: found by the independent review (22.12.2026)

    @Test func aFailureOnTheWayKeepsTheTarget() {
        for how in ["gone", "ice", "background", "pause", "polls"] {
            let l = Lab(runs: true), p = l.player!, ts = l.now - 1_800_000, to = ts + 600_000
            l.playing(ts)
            p.play(at: to)
            if how == "gone" {
                l.run(500, fps: 20)
                l.answer(ok: false)
            } else {
                l.answer()
                l.answer()
                l.run(300, fps: 20)
            }
            switch how {
            case "ice": l.peers[0].onEvent?(.ice(.failed))
            case "background": p.suspend(); p.resume()
            case "pause": p.togglePause(); p.togglePause()
            case "polls": l.position = { .object(["t": .number(-1)]) }; l.run(1900, fps: 20)
            default: break
            }
            #expect(l.sockets.count == 2 && l.sockets[1].url.contains("start=\(Int(to))"), "\(how): \(l.sockets.last!.url)")
        }
    }

    @Test func aNewSpeedDuringAJumpNeitherFreezesNorGetsLost() {
        let l = Lab(), p = l.player!, ts = l.now - 600_000
        l.playing(ts)
        p.skip(-15_000)
        p.setRate(2)
        l.answer(.object(["w": .number(1264)]))
        l.answer()
        #expect(l.frame(1264) && p.label == .playing)
        p.play(at: ts + 10_000)
        l.run(200, fps: 20, width: 1264)
        p.play(at: ts + 60_000)
        p.setRate(4)
        while !l.asked.isEmpty { l.answer(.object(["w": .number(1248)])) }
        l.run(300, fps: 20)
        #expect(l.commands.last?.contains("start=\(Int(ts + 60_000))&rate=4") == true)
        let m = Lab()
        m.player.play(at: ts)
        m.player.play(at: ts + 60_000)
        m.player.setRate(4)
        m.connect()
        #expect(m.commands.first?.contains("rate=4") == true)
    }

    @Test func theLastWishWins() {
        // a waiting target must not steer away from a later far jump
        let l = Lab(runs: true), p = l.player!, from = l.now - 36_000_000, far = l.now - 20_000_000
        p.setClips([SentinelClip(id: "a", startTime: from, duration: 36_000_000)], range: SentinelRange(from: from, to: l.now + 60_000))
        l.playing(l.now - 600_000)
        p.skip(-15_000)
        p.skip(-15_000)
        p.play(at: far)
        l.answer()
        l.run(200, fps: 20)
        #expect(l.commands.last?.contains("relay-seek") == true && l.commands.last?.contains("start=\(Int(far))") == true)
        // nor a waiting jump pull the picture away from the finger
        let m = Lab(), ts = m.now - 1_800_000
        m.playing(ts)
        m.player.play(at: ts + 100_000)
        m.player.play(at: ts + 200_000)
        m.player.scrubBegin()
        m.player.scrubMove(to: ts + 500_000)
        m.player.scrubMove(to: ts + 505_000)
        for _ in 0..<4 where !m.asked.isEmpty {
            m.answer(.object(["w": .number(1264)]))
            m.run(200, fps: 20)
            #expect(!m.commands.contains { $0.contains("start=\(Int(ts + 200_000))") })
        }
    }

    @Test func everyTapCounts() {
        let l = Lab(), p = l.player!, ts = l.now - 600_000
        l.playing(ts)
        let at = p.position!
        for _ in 0..<3 { p.skip(15_000) }
        l.answer(.object(["w": .number(1264)]))
        l.run(200, fps: 20)
        #expect(l.commands.last?.contains("start=\(Int((at + 45_000).rounded()))") == true)
        let m = Lab(runs: true)
        m.player.play(at: ts)
        m.player.skip(15_000)
        m.player.skip(15_000)
        m.player.suspend()
        m.player.resume()
        #expect(m.sockets.last!.url.contains("start=\(Int(ts + 30_000))"))
        m.player.skip(15_000)
        m.connect()
        #expect(m.commands.last?.contains("start=\(Int(ts + 45_000))") == true)
    }

    @Test func silentOnTheWay() {
        let l = Lab(runs: true), p = l.player!, ts = l.now - 1_800_000
        p.setSound(true)
        l.playing(ts)
        #expect(l.peers[0].sound)
        p.play(at: ts + 30_000)
        #expect(!l.peers[0].sound && l.peers[0].kept) // the user's music does not start for that moment
        l.answer()
        let t0 = l.now
        l.position = { .object(["t": .number(ts + 30_000 + l.now - t0), "r": .number(1), "v": .number(1)]) }
        l.run(3000, fps: 20)
        #expect(l.peers[0].sound && p.sound)
        p.setRate(2)
        #expect(!l.peers[0].sound && !l.peers[0].kept)
    }

    @Test func aPlaceWithoutRecordingLeavesTheRunningPicture() {
        let l = Lab(clips: false), p = l.player!
        p.goLive()
        l.connect()
        l.frame()
        p.skip(-15_000)
        #expect(p.label == .live && p.live && p.nothingThere == 1)
    }

    @Test func aForgottenPlayerEndsItsStream() {
        let l = Lab()
        l.player.goLive()
        l.connect()
        l.player = nil
        #expect(l.peers[0].closed && l.sockets[0].closed)
    }
}

/// Talking at the door: what goes to the server and when, and everything that ends it.
@MainActor struct SentinelTalkTests {
    /// Live with a picture and the microphone recording; the server has not answered yet.
    private func asking(_ l: Lab) {
        l.player.goLive()
        l.player.setTalk(true)
        l.connect()
        l.frame()
        l.peers.last!.microphoneReady?(true)
    }

    private func talking(_ l: Lab) {
        asking(l)
        l.say(#"{"type":"talk","on":true,"ok":true}"#)
    }

    private func wishes(_ s: Lab.Socket) -> [Bool] { s.sent.filter { $0["type"]?.string == "talk" }.map { $0["on"] == .bool(true) } }

    @Test func oneTapStartsPictureSoundAndMicrophoneInThisOrder() {
        let l = Lab(), p = l.player!
        p.goLive()
        p.setTalk(true)
        #expect(p.talk.state == .connecting && p.sound)
        l.connect()
        #expect(!l.peers[0].microphone) // connected is not enough: what is said now would be lost
        l.frame()
        #expect(l.peers[0].microphone && wishes(l.sockets[0]).isEmpty)
        l.peers[0].microphoneReady?(true)
        #expect(wishes(l.sockets[0]) == [true] && p.talk.state == .connecting)
        l.say(#"{"type":"talk","on":true,"ok":true}"#)
        #expect(p.talk.state == .on && l.peers[0].sound)
        l.peers[0].onEvent?(.voice(0.4))
        #expect(p.talk.voice == 0.4)
        l.run(60_000, fps: 10)
        #expect(p.talk.state == .on && l.talkFails == 0)

        p.setTalk(false)
        #expect(p.talk.state == .off && !l.peers[0].microphone && wishes(l.sockets[0]) == [true, false] && p.talk.voice == 0)
        l.peers[0].onEvent?(.voice(0.4))
        l.say(#"{"type":"talk","on":false,"ok":true}"#)
        #expect(p.talk.state == .off && p.talk.voice == 0 && p.live && p.label == .live && l.talkFails == 0)
    }

    @Test func aRefusalEndsTheTalkButNotThePicture() {
        let l = Lab(), p = l.player!
        asking(l)
        l.say(#"{"type":"talk","on":false,"error":"no-intercom"}"#)
        #expect(p.talk.state == .off && l.talkFails == 1 && !l.peers[0].microphone && p.label == .live)
        #expect(wishes(l.sockets[0]) == [true, false]) // closed for sure, a start that failed may still open it
        l.say(#"{"type":"talk","on":false,"ok":true}"#)
        #expect(l.talkFails == 1)
    }

    @Test func aMicrophoneThatDoesNotStartNeverOpensTheSpeaker() {
        let l = Lab(), p = l.player!
        p.goLive()
        l.connect()
        l.frame()
        p.setTalk(true)
        l.peers[0].microphoneReady?(false)
        #expect(p.talk.state == .off && l.talkFails == 1 && wishes(l.sockets[0]).isEmpty && !l.peers[0].microphone)
    }

    @Test func withoutAnAnswerItGivesUp() {
        let l = Lab(), p = l.player!
        asking(l)
        l.run(14_000, fps: 10)
        #expect(p.talk.state == .connecting)
        l.run(1500, fps: 10)
        #expect(p.talk.state == .off && l.talkFails == 1 && wishes(l.sockets[0]) == [true, false])
        // an answer that comes too late opens nothing any more
        l.say(#"{"type":"talk","on":true,"ok":true}"#)
        #expect(p.talk.state == .off)
    }

    @Test func itFailsTogetherWithLive() {
        let l = Lab(), p = l.player!
        p.goLive()
        p.setTalk(true)
        l.sockets[0].onOpen?()
        l.run(12_000) // the server is silent
        #expect(p.label == .failed && p.talk.state == .off && l.talkFails == 1)
        l.run(5000)
        #expect(p.label == .loading && p.talk.state == .off) // live tries again, nobody talks by itself
    }

    @Test func quickTapsCountInOrder() {
        let l = Lab(), p = l.player!
        asking(l)
        p.setTalk(false)
        p.setTalk(true)
        l.peers[0].microphoneReady?(true)
        #expect(wishes(l.sockets[0]) == [true, false, true])
        l.say(#"{"type":"talk","on":true,"ok":true}"#)
        l.say(#"{"type":"talk","on":false,"ok":true}"#)
        #expect(p.talk.state == .connecting)
        l.say(#"{"type":"talk","on":true,"ok":true}"#)
        #expect(p.talk.state == .on)
    }

    @Test func theMicrophoneReadyAfterTheTapToStopStaysOff() {
        let l = Lab(), p = l.player!
        p.goLive()
        l.connect()
        l.frame()
        p.setTalk(true)
        let late = l.peers[0].microphoneReady
        p.setTalk(false)
        late?(true)
        #expect(p.talk.state == .off && wishes(l.sockets[0]).isEmpty && !l.peers[0].microphone)
    }

    @Test func aBrokenStreamTakesTheTalkAlongIntoTheNextOne() {
        let l = Lab(), p = l.player!
        talking(l)
        l.run(6000, fps: 10)
        l.sockets[0].onClose?()
        #expect(p.talk.state == .connecting && l.sockets.count == 2)
        l.connect(id: "s2")
        l.frame()
        l.peers[1].microphoneReady?(true)
        l.say(#"{"type":"talk","on":true,"ok":true}"#)
        #expect(p.talk.state == .on && wishes(l.sockets[1]) == [true])
    }

    @Test func itEndsWithLive() {
        for end in [{ $0.play(at: 1_790_000_000_000 - 600_000) }, { $0.suspend() }, { $0.stop() }] as [@MainActor (SentinelPlayer) -> Void] {
            let l = Lab(), p = l.player!
            talking(l)
            end(p)
            #expect(p.talk.state == .off && !l.peers[0].microphone && wishes(l.sockets[0]) == [true, false] && l.talkFails == 0)
        }
        let l = Lab()
        talking(l)
        l.player.suspend()
        l.player.resume()
        l.connect(id: "s2")
        l.frame()
        #expect(l.player.talk.state == .off && !l.peers[1].microphone) // never on again by itself
    }

    @Test func onlyWhileLiveAndNotAfterAPhoneCall() {
        let l = Lab(), p = l.player!
        l.playing(l.now - 600_000)
        p.setTalk(true)
        #expect(p.talk.state == .off && !p.sound)

        let m = Lab()
        talking(m)
        m.peers[0].onEvent?(.microphoneLost)
        #expect(m.player.talk.state == .off && m.talkFails == 0 && wishes(m.sockets[0]) == [true, false])
    }

    @Test func theCameraSaysWhetherItCanSpeak() throws {
        func cam(_ more: String) throws -> SentinelCamera {
            try JSONDecoder().decode(SentinelCamera.self, from: Data(#"{"id":"40","name":"Klingel","recording":true,"online":true,"eventsToday":0\#(more)}"#.utf8))
        }
        #expect(try cam(#","intercom":true"#).intercom == true && cam("").intercom == nil)
    }
}
