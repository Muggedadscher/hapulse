import Foundation
import HAPulseKit

// WebSocket signaling of the plugin (its docs/API.md §6) and one WebRTC session over it: port of `WebRtcSession`
// (`@sentinel-nvr/web` `src/player/webrtc.ts`). WebRTC itself sits behind `SentinelPeer`, so everything here runs in
// the tests on Linux.

public struct SentinelICEServer: Equatable, Sendable {
    public var urls: [String]
    public var username: String?
    public var credential: String?

    public init(urls: [String], username: String? = nil, credential: String? = nil) {
        self.urls = urls
        self.username = username
        self.credential = credential
    }
}

/// What the server asks the peer connection to look like.
public struct SentinelPeerSetup: Equatable, Sendable {
    public enum Direction: String, Sendable { case recvonly, sendrecv, sendonly, inactive }

    /// what the web uses when the server names none
    public var iceServers = [SentinelICEServer(urls: ["stun:stun.l.google.com:19302"])]
    /// only through a TURN server
    public var relayOnly = false
    public var audio: Direction?
    public var video: Direction?
    public var dataChannel: String?

    var hasTurn: Bool { iceServers.contains { $0.urls.contains { $0.lowercased().hasPrefix("turn") } } }

    public init() {}

    public init(_ v: JSONValue?) {
        if let list = v?["configuration"]?["iceServers"]?.array {
            iceServers = list.compactMap { s in
                let urls = s["urls"]?.array?.compactMap(\.string) ?? (s["urls"]?.string ?? s["url"]?.string).map { [$0] } ?? []
                return urls.isEmpty ? nil : SentinelICEServer(urls: urls, username: s["username"]?.string, credential: s["credential"]?.string)
            }
        } else if v?["configuration"]?.object != nil {
            iceServers = []
        }
        relayOnly = v?["configuration"]?["iceTransportPolicy"]?.string == "relay"
        audio = Self.direction(v?["audio"])
        video = Self.direction(v?["video"])
        dataChannel = v?["datachannel"]?["label"]?.string
    }

    private static func direction(_ v: JSONValue?) -> Direction? {
        guard let v, v.object != nil else { return nil }
        return v["direction"]?.string.flatMap(Direction.init(rawValue:)) ?? .recvonly
    }
}

public struct SentinelDescription: Equatable, Sendable {
    public var type: String
    public var sdp: String
    public init(type: String, sdp: String) { self.type = type; self.sdp = sdp }
}

public struct SentinelCandidate: Equatable, Sendable {
    public var candidate: String
    public var sdpMid: String?
    public var sdpMLineIndex: Int

    public init(candidate: String, sdpMid: String?, sdpMLineIndex: Int) {
        self.candidate = candidate
        self.sdpMid = sdpMid
        self.sdpMLineIndex = sdpMLineIndex
    }

    init?(_ v: JSONValue?) {
        guard let c = v?["candidate"]?.string else { return nil }
        self.init(candidate: c, sdpMid: v?["sdpMid"]?.string, sdpMLineIndex: v?["sdpMLineIndex"]?.number.flatMap { Int(exactly: $0) } ?? 0)
    }

    var json: JSONValue {
        .object(["candidate": .string(candidate), "sdpMid": sdpMid.map(JSONValue.string) ?? .null, "sdpMLineIndex": .number(Double(sdpMLineIndex))])
    }
}

/// A message of the server; unknown types (`keepalive`) are nil.
enum SentinelSignal: Equatable {
    case createLocal(reqId: JSONValue, offer: Bool, setup: SentinelPeerSetup)
    case setRemote(reqId: JSONValue, SentinelDescription, setup: SentinelPeerSetup)
    case candidate(SentinelCandidate)
    case started(String)
    /// the answer to a wish to talk (docs/API.md §6)
    case talk(on: Bool, error: String?)
    case error(String)

    init?(_ text: String) {
        guard let m = try? JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)) else { return nil }
        let id = m["reqId"] ?? .null
        switch m["type"]?.string {
        case "createLocalDescription":
            self = .createLocal(reqId: id, offer: m["dtype"]?.string == "offer", setup: SentinelPeerSetup(m["setup"]))
        case "setRemoteDescription":
            guard let type = m["description"]?["type"]?.string, let sdp = m["description"]?["sdp"]?.string else { return nil }
            self = .setRemote(reqId: id, SentinelDescription(type: type, sdp: sdp), setup: SentinelPeerSetup(m["setup"]))
        case "addIceCandidate":
            guard let c = SentinelCandidate(m["candidate"]) else { return nil }
            self = .candidate(c)
        case "sessionStarted":
            guard let id = m["id"]?.string else { return nil }
            self = .started(id)
        case "talk":
            let ok = m["ok"] == .bool(true)
            self = .talk(on: m["on"] == .bool(true), error: ok ? nil : m["error"]?.string ?? "error")
        case "error": self = .error(m["reason"]?.string ?? "error")
        default: return nil
        }
    }
}

public struct SentinelVideoStats: Equatable, Sendable {
    public var received = -1
    public var decoded = -1
    public var dropped = -1
    public var videoBytes = -1
    public var audioBytes = -1
    public var lost = -1
    public var width = 0
    public init() {}

    var json: [String: JSONValue] {
        ["recv": .number(Double(received)), "dec": .number(Double(decoded)), "drop": .number(Double(dropped)),
         "vBytes": .number(Double(videoBytes)), "aBytes": .number(Double(audioBytes)), "lost": .number(Double(lost)), "w": .number(Double(width))]
    }
}

public enum SentinelPeerEvent: Equatable, Sendable {
    public enum Ice: String, Sendable { case connected, failed, other }
    case candidate(SentinelCandidate)
    case ice(Ice)
    /// the video track is there (again)
    case video
    /// how loud the own voice is, 0…1, some times a second while the microphone is on
    case voice(Double)
    /// iOS has taken the microphone away (a phone call)
    case microphoneLost
}

/// One WebRTC peer connection. Calls take effect in the order they are made; every answer comes on the main actor.
@MainActor public protocol SentinelPeer: AnyObject {
    var onEvent: ((SentinelPeerEvent) -> Void)? { get set }
    /// creates an offer or answer and sets it as the local description
    func createLocal(offer: Bool, _ done: @escaping @MainActor (SentinelDescription?) -> Void)
    func setRemote(_ d: SentinelDescription, _ done: @escaping @MainActor (Bool) -> Void)
    func add(_ c: SentinelCandidate)
    func stats(_ done: @escaping @MainActor (SentinelVideoStats) -> Void)
    /// `kept` = wanted, though silent for the moment (a recording on its way to a place)
    func setSound(_ on: Bool, kept: Bool)
    /// The microphone into the stream; the answer comes when it really records (false: not possible here).
    func setMicrophone(_ on: Bool, _ done: @escaping @MainActor (Bool) -> Void)
    func close()
}

@MainActor public protocol SentinelSocket: AnyObject {
    var onOpen: (() -> Void)? { get set }
    var onText: ((String) -> Void)? { get set }
    var onClose: (() -> Void)? { get set }
    func open()
    func send(_ text: String)
    func close()
}

/// Clock and timers, so the tests move time by hand. Milliseconds.
@MainActor public protocol SentinelTime: AnyObject {
    var now: Double { get }
    func after(_ ms: Double, _ run: @escaping @MainActor () -> Void) -> SentinelTimer
}

@MainActor public final class SentinelTimer {
    private var stop: (() -> Void)?
    public init(_ stop: @escaping () -> Void) { self.stop = stop }
    public func cancel() { stop?(); stop = nil }
}

/// What the player needs from outside.
@MainActor public struct SentinelPlayerParts {
    /// `epoch` = the stream the peer's pictures belong to (`SentinelFrameGate`)
    public var peer: (SentinelPeerSetup, _ epoch: Int) -> any SentinelPeer
    public var socket: (_ url: String) -> (any SentinelSocket)?
    public var relay: (SentinelRelayCommand, @escaping @MainActor (SentinelRelayAnswer) -> Void) -> Void
    public var time: any SentinelTime
    /// what the client tells the server about itself (`options`)
    public var userAgent: String
    public var screen: (width: Double, height: Double, scale: Double)
    public var log: (String, [String: JSONValue]) -> Void

    public init(peer: @escaping (SentinelPeerSetup, Int) -> any SentinelPeer, socket: @escaping (String) -> (any SentinelSocket)?,
                relay: @escaping (SentinelRelayCommand, @escaping @MainActor (SentinelRelayAnswer) -> Void) -> Void, time: any SentinelTime,
                userAgent: String, screen: (width: Double, height: Double, scale: Double), log: @escaping (String, [String: JSONValue]) -> Void = { _, _ in }) {
        self.peer = peer
        self.socket = socket
        self.relay = relay
        self.time = time
        self.userAgent = userAgent
        self.screen = screen
        self.log = log
    }
}

/// After a connect timeout or a connection without any media the next sessions use TURN only, for ten minutes, or until
/// that fails too. Only where the server names a TURN server: without one nothing could ever connect (the web then falls
/// back to other ways, the app has none).
@MainActor public final class SentinelRelayOnly {
    public static let shared = SentinelRelayOnly()
    static let ms: Double = 600_000
    private var until: Double = 0
    public init() {}
    func forced(_ now: Double) -> Bool { now < until }
    func force(_ now: Double) { until = now + Self.ms }
    func lift() { until = 0 }
}

/// One live or recorded stream: signaling, peer connection, connect timeout, check that pictures are decoded.
@MainActor final class SentinelSession {
    static let connectMs: Double = 12_000
    /// the first message can get lost on the way into an older plugin: sent again until the server answers
    static let resendMs: Double = 2000
    static let resends = 4

    enum Mode: Equatable {
        case live
        case recorded(Double)
        var name: String { self == .live ? "live" : "recorded" }
    }

    private let parts: SentinelPlayerParts
    private let relayOnly: SentinelRelayOnly
    private let url: ([(String, String)]) -> String?
    private let mode: Mode
    private let epoch: Int
    private var socket: (any SentinelSocket)?
    private(set) var peer: (any SentinelPeer)?
    /// the server's id: from here on the relay commands reach this stream
    private(set) var id: String?
    private(set) var active = false
    private(set) var connected = false
    private var sound = (on: false, kept: false)
    private var connectTimer: SentinelTimer?
    private var optionsTimer: SentinelTimer?
    private var checkTimer: SentinelTimer?
    private var answered = false
    /// the server named a TURN server
    private var turn = false
    private var resent = 0

    var onVideo: (() -> Void)?
    var onId: (() -> Void)?
    var onFail: ((String) -> Void)?
    /// it had been connected and the server ended it
    var onEnd: (() -> Void)?
    var onTalk: ((_ on: Bool, _ error: String?) -> Void)?
    var onVoice: ((Double) -> Void)?
    var onMicrophoneLost: (() -> Void)?

    /// `url` = the signaling address with these parameters
    init(parts: SentinelPlayerParts, relayOnly: SentinelRelayOnly, mode: Mode, epoch: Int, url: @escaping ([(String, String)]) -> String?) {
        self.parts = parts
        self.relayOnly = relayOnly
        self.mode = mode
        self.epoch = epoch
        self.url = url
    }

    func start() {
        // compat = the server re-encodes live as Baseline at 1280 px, like for every phone and tablet on the web
        var p: [(String, String)] = []
        if case .recorded(let ts) = mode { p += [("mode", "recorded"), ("start", SentinelURL.jsRound(ts))] }
        p.append(("compat", "1"))
        guard let u = url(p), let s = parts.socket(u) else {
            active = true
            fail("ws")
            return
        }
        socket = s
        active = true
        answered = false
        resent = 0
        connectTimer = parts.time.after(Self.connectMs) { [weak self] in self?.connectTimeout() }
        s.onOpen = { [weak self] in self?.sendOptions() }
        s.onText = { [weak self] in self?.receive($0) }
        s.onClose = { [weak self] in
            guard let self, active else { return }
            // the server's session ends with its socket (its time limit, a restart): the picture will not come back
            if checkTimer != nil, let onEnd {
                stop()
                parts.log("session-end", ["kind": .string(mode.name)])
                onEnd()
            } else {
                fail("ws-closed")
            }
        }
        s.open()
    }

    func stop() {
        active = false
        connected = false
        for t in [connectTimer, optionsTimer, checkTimer] { t?.cancel() }
        connectTimer = nil
        optionsTimer = nil
        checkTimer = nil
        if let s = socket {
            s.onOpen = nil
            s.onText = nil
            s.onClose = nil
            s.close()
        }
        peer?.onEvent = nil
        peer?.close()
        socket = nil
        peer = nil
        id = nil
    }

    func setSound(_ on: Bool, kept: Bool) {
        sound = (on, kept)
        peer?.setSound(on, kept: kept)
    }

    func setMicrophone(_ on: Bool, _ done: @escaping @MainActor (Bool) -> Void) {
        guard let peer else { return done(false) }
        peer.setMicrophone(on, done)
    }

    /// The camera's speaker; the answer comes with `onTalk`.
    func sendTalk(_ on: Bool) { send(["type": .string("talk"), "on": .bool(on)]) }

    private func fail(_ reason: String) {
        guard active else { return }
        stop()
        parts.log("session-fail", ["kind": .string(mode.name), "why": .string(reason)])
        onFail?(reason)
    }

    private func send(_ m: [String: JSONValue]) {
        guard let d = try? JSONEncoder().encode(JSONValue.object(m)) else { return }
        socket?.send(String(decoding: d, as: UTF8.self))
    }

    private func sendOptions() {
        guard active, !answered else { return }
        let s = parts.screen
        send(["type": .string("options"), "options": .object([
            "userAgent": .string(parts.userAgent),
            "screen": .object(["devicePixelRatio": .number(s.scale), "width": .number(s.width), "height": .number(s.height)]),
        ])])
        guard resent < Self.resends else { return }
        optionsTimer = parts.time.after(Self.resendMs) { [weak self] in
            self?.resent += 1
            self?.sendOptions()
        }
    }

    private func retryRelayOnly() -> Bool {
        let now = parts.time.now
        guard turn, !relayOnly.forced(now) else {
            relayOnly.lift()
            return false
        }
        relayOnly.force(now)
        parts.log("retry-relay-only", ["kind": .string(mode.name)])
        stop()
        start()
        return true
    }

    private func connectTimeout() {
        guard active, !connected else { return }
        parts.log("connect-timeout", ["kind": .string(mode.name), "answered": .bool(answered), "resends": .number(Double(resent))])
        if !retryRelayOnly() { fail("timeout") }
    }

    private func receive(_ text: String) {
        guard active, let m = SentinelSignal(text) else { return }
        switch m {
        case .candidate, .talk: break
        default:
            answered = true
            optionsTimer?.cancel()
            optionsTimer = nil
        }
        switch m {
        case .createLocal(let req, let offer, let setup): createLocal(req, offer: offer, setup)
        case .setRemote(let req, let d, let setup): setRemote(req, d, setup)
        case .candidate(let c): peer?.add(c)
        case .started(let id):
            self.id = id
            onId?()
        case .talk(let on, let error): onTalk?(on, error)
        case .error(let reason): fail(reason)
        }
    }

    private func ensurePeer(_ setup: SentinelPeerSetup) -> any SentinelPeer {
        if let peer { return peer }
        var setup = setup
        turn = setup.hasTurn
        if turn, relayOnly.forced(parts.time.now) { setup.relayOnly = true }
        let p = parts.peer(setup, epoch)
        peer = p
        p.setSound(sound.on, kept: sound.kept)
        p.onEvent = { [weak self] e in
            guard let self, active else { return }
            switch e {
            case .candidate(let c): send(["type": .string("iceCandidate"), "candidate": c.json])
            case .video: onVideo?()
            case .voice(let v): onVoice?(v)
            case .microphoneLost: onMicrophoneLost?()
            case .ice(.connected): connectedNow()
            case .ice(.failed): fail("ice-failed")
            case .ice(.other): connected = false
            }
        }
        return p
    }

    private func connectedNow() {
        connected = true
        connectTimer?.cancel()
        connectTimer = nil
        guard checkTimer == nil else { return }
        checkTimer = parts.time.after(mode == .live ? 5000 : 9000) { [weak self] in self?.checkDecoding() }
    }

    /// Connected but no picture decoded: without a single byte the way is blocked (TURN then), else the video itself fails.
    private func checkDecoding() {
        guard let p = peer else { return }
        p.stats { [weak self] s in
            guard let self, active, peer === p else { return }
            parts.log(s.decoded > 0 ? "dec-ok" : "dec-check-fail", s.json.merging(["kind": .string(mode.name)]) { a, _ in a })
            guard s.decoded <= 0 else { return }
            if s.videoBytes <= 0, s.audioBytes <= 0, retryRelayOnly() { return }
            fail("no-decode")
        }
    }

    // A failure in the middle of a running session (renegotiation) never ends it.

    private func createLocal(_ req: JSONValue, offer: Bool, _ setup: SentinelPeerSetup) {
        let p = ensurePeer(setup), mid = connected
        p.createLocal(offer: offer) { [weak self] d in
            guard let self, active, peer === p else { return }
            guard let d else {
                if !mid { fail("createLocal") }
                return
            }
            send(["type": .string("response"), "reqId": req, "ok": .bool(true),
                  "description": .object(["type": .string(d.type), "sdp": .string(d.sdp)])])
        }
    }

    private func setRemote(_ req: JSONValue, _ d: SentinelDescription, _ setup: SentinelPeerSetup) {
        let p = ensurePeer(setup), mid = connected
        p.setRemote(d) { [weak self] ok in
            guard let self, active, peer === p else { return }
            send(["type": .string("response"), "reqId": req, "ok": .bool(ok)])
            if !ok, !mid { fail("sRD") }
        }
    }
}
