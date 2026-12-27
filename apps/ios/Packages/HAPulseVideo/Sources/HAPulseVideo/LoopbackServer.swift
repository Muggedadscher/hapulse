#if DEBUG
import CoreVideo
import Foundation
import HAPulseKit
import SentinelKit
import WebRTC

extension CameraPlayer {
    /// A player on a pretend Sentinel inside the app: a real WebRTC stream with a drawn picture, for the simulator and
    /// the UI tests. It proves signaling, decoder, screen and the marked jump, not the network or the real plugin.
    /// `microphone`: whether the pretend user allows it; the camera's speaker answers after `speaker`, `opens` = false: with a no.
    public static func loopback(microphone: Bool = true, speaker: Duration = .milliseconds(600), opens: Bool = true) -> CameraPlayer {
        let server = LoopbackServer()
        (server.speaker, server.opens) = (speaker, opens)
        _ = LoopbackLog.shared
        let p = CameraPlayer(pretendsAllowed: microphone) { peer in
            SentinelPlayerParts(peer: peer, socket: { LoopbackSocket(server, url: $0) }, relay: { server.command($0, $1) },
                                time: SentinelSystemTime(), userAgent: device, screen: size, log: { LoopbackLog.shared.add($0, $1) })
        }
        p.player.setCamera { ps in "loop://?" + ps.map { "\($0.0)=\($0.1)" }.joined(separator: "&") }
        return p
    }
}

/// What player, sender and WebRTC say about the pretend stream, for the probe and its UI test: the simulator's own log is
/// gone after a run.
@MainActor public final class LoopbackLog {
    static let shared = LoopbackLog()
    public static var text: String { (shared.lines + [shared.sending]).joined(separator: "\n") }
    private var lines: [String] = []
    /// the sender's latest numbers
    fileprivate var sending = "sender: nothing yet"
    private let webrtc = RTCCallbackLogger()

    private init() {
        webrtc.severity = .warning
        // called on WebRTC's threads
        webrtc.start { @Sendable message in
            guard message.localizedCaseInsensitiveContains("video") || message.contains("264") else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { LoopbackLog.shared.add(message.trimmingCharacters(in: .whitespacesAndNewlines)) } }
        }
    }

    fileprivate func add(_ tag: String, _ fields: [String: JSONValue]) {
        let json = (try? JSONEncoder().encode(JSONValue.object(fields))).map { String(decoding: $0, as: UTF8.self) }
        add(tag + " " + (json ?? ""))
    }

    /// Each line once: a failing encoder repeats itself with every picture.
    private func add(_ line: String) {
        guard lines.count < 40, !lines.contains(line) else { return }
        lines.append(line)
    }
}

/// The plugin's side of a session, reduced to what the player uses (docs/API.md §6 of the plugin).
@MainActor private final class LoopbackServer {
    fileprivate var sender: LoopbackSender?
    fileprivate var speaker = Duration.milliseconds(600), opens = true
    private var start = 0.0, since = Date(), rate = 1.0

    private var position: Double { start + Date().timeIntervalSince(since) * 1000 * rate }

    func open(recordedAt ts: Double?) {
        rate = 1
        start = ts ?? Date().timeIntervalSince1970 * 1000
        since = Date()
    }

    func command(_ c: SentinelRelayCommand, _ done: @escaping @MainActor (SentinelRelayAnswer) -> Void) {
        guard let sender else { return done(SentinelRelayAnswer(ok: false)) }
        var json: JSONValue?
        switch c {
        case .seek(_, let ts, _, _, let avoid):
            start = ts
            since = Date()
            if let avoid { json = .object(["w": .number(Double(sender.jump(avoiding: avoid, shade: Int(ts / 1000) % 200)))]) }
        case .speed(_, let r):
            start = position
            since = Date()
            rate = r
        case .target(_, let ts):
            start = ts
            since = Date()
        case .scrub: break
        case .position: json = .object(["t": .number(position), "r": .number(rate), "v": .number(rate)])
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            done(SentinelRelayAnswer(ok: true, json: json))
        }
    }
}

/// One session: asks the client for an offer, answers it, exchanges the candidates.
@MainActor private final class LoopbackSocket: SentinelSocket {
    var onOpen: (() -> Void)?
    var onText: ((String) -> Void)?
    var onClose: (() -> Void)?
    private let server: LoopbackServer
    private let sender = LoopbackSender()
    private let recordedAt: Double?
    private var asked = false

    init(_ server: LoopbackServer, url: String) {
        self.server = server
        let items = URLComponents(string: url)?.queryItems ?? []
        recordedAt = items.first { $0.name == "start" }?.value.flatMap(Double.init)
    }

    func open() {
        server.sender = sender
        server.open(recordedAt: recordedAt)
        sender.onCandidate = { [weak self] c in
            self?.say(["type": .string("addIceCandidate"), "candidate": .object([
                "candidate": .string(c.sdp), "sdpMid": .string(c.mid), "sdpMLineIndex": .number(Double(c.line))])])
        }
        Task { @MainActor [weak self] in self?.onOpen?() }
    }

    func send(_ text: String) {
        guard let m = try? JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)) else { return }
        switch m["type"]?.string {
        case "options" where !asked:
            asked = true
            say(["type": .string("createLocalDescription"), "reqId": .number(1), "dtype": .string("offer"), "setup": .object([
                "configuration": .object(["iceServers": .array([])]),
                "audio": .object(["direction": .string("sendrecv")]), "video": .object(["direction": .string("recvonly")])])])
        case "response" where m["reqId"]?.number == 1:
            guard let sdp = m["description"]?["sdp"]?.string else { return }
            sender.answer(sdp) { [weak self] answer in
                self?.say(["type": .string("setRemoteDescription"), "reqId": .number(2),
                           "description": .object(["type": .string("answer"), "sdp": .string(answer)])])
                self?.say(["type": .string("sessionStarted"), "id": .string("loopback")])
            }
        case "talk":
            let on = m["on"] == .bool(true), ok = !on || server.opens, wait = server.speaker
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: wait)
                self?.say(["type": .string("talk"), "on": .bool(on && ok)].merging(ok ? ["ok": .bool(true)] : ["error": .string("failed")]) { a, _ in a })
            }
        case "iceCandidate":
            guard let c = m["candidate"]?["candidate"]?.string else { return }
            sender.add(c, mid: m["candidate"]?["sdpMid"]?.string, line: Int32(m["candidate"]?["sdpMLineIndex"]?.number ?? 0))
        default: break
        }
    }

    func close() {
        sender.close()
        if server.sender === sender { server.sender = nil }
    }

    private func say(_ m: [String: JSONValue]) {
        guard let d = try? JSONEncoder().encode(JSONValue.object(m)) else { return }
        onText?(String(decoding: d, as: UTF8.self))
    }
}

/// A microphone that hears a pretend voice.
@MainActor final class PretendMicrophone {
    private var speaking: Task<Void, Never>?

    func set(_ on: Bool, voice: @escaping @MainActor (Double) -> Void, _ done: @escaping @MainActor (Bool) -> Void) {
        speaking?.cancel()
        speaking = nil
        if on {
            speaking = Task { @MainActor in
                var n = 0.0
                while !Task.isCancelled {
                    voice(max(0, 0.45 + 0.35 * sin(n / 3) + 0.2 * sin(n / 1.3)))
                    n += 1
                    try? await Task.sleep(for: .milliseconds(80))
                }
            }
        }
        done(true)
    }
}

/// The sending peer connection with a drawn picture: a grey that changes with every jump and a bar that wanders. Small
/// enough for H.264 level 3.1 (3600 macroblocks): WebRTC offers no more on a device it does not know, like the simulator.
private final class LoopbackSender: NSObject, RTCPeerConnectionDelegate, @unchecked Sendable {
    struct Candidate: Sendable { let sdp: String, mid: String, line: Int32 }
    /// set before the first call
    var onCandidate: (@MainActor (Candidate) -> Void)?

    private let queue = DispatchQueue(label: "hapulse.loopback")
    // everything below on `queue`
    private var pc: RTCPeerConnection?
    private var source: RTCVideoSource?
    private var capturer: RTCVideoCapturer?
    private var timer: (any DispatchSourceTimer)?
    private var waiting: [RTCIceCandidate] = []
    private var width = 960, shade = 90, count = 0

    func answer(_ offer: String, _ done: @escaping @MainActor (String) -> Void) {
        queue.async { [self] in
            let c = RTCConfiguration()
            c.sdpSemantics = .unifiedPlan
            let none = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
            guard pc == nil, let pc = PeerCore.factory.peerConnection(with: c, constraints: none, delegate: self) else { return }
            self.pc = pc
            let source = PeerCore.factory.videoSource()
            self.source = source
            capturer = RTCVideoCapturer(delegate: source)
            let sender = pc.add(PeerCore.factory.videoTrack(with: source, trackId: "loop"), streamIds: ["loop"])
            // the width is the marker of a jump: never scaled down
            if let sender {
                let p = sender.parameters
                p.degradationPreference = NSNumber(value: RTCDegradationPreference.maintainResolution.rawValue)
                sender.parameters = p
            }
            // each answer goes back to the queue, the connection itself stays there
            pc.setRemoteDescription(RTCSessionDescription(type: .offer, sdp: offer)) { [self] _ in queue.async { [self] in makeAnswer(done) } }
        }
    }

    private func makeAnswer(_ done: @escaping @MainActor (String) -> Void) {
        pc?.answer(for: RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)) { [self] d, _ in
            guard let sdp = d?.sdp else { return }
            queue.async { [self] in
                pc?.setLocalDescription(RTCSessionDescription(type: .answer, sdp: sdp)) { [self] _ in
                    queue.async { [self] in begin() }
                    DispatchQueue.main.async { MainActor.assumeIsolated { done(sdp) } }
                }
            }
        }
    }

    private func begin() {
        guard let pc, timer == nil else { return }
        _ = pc.setBweMinBitrateBps(1_000_000, currentBitrateBps: 3_000_000, maxBitrateBps: 6_000_000)
        for c in waiting { pc.add(c) { _ in } }
        waiting = []
        draw()
    }

    func add(_ sdp: String, mid: String?, line: Int32) {
        queue.async { [self] in
            let c = RTCIceCandidate(sdp: sdp, sdpMLineIndex: line, sdpMid: mid)
            if let pc, timer != nil { pc.add(c) { _ in } } else { waiting.append(c) }
        }
    }

    @MainActor func jump(avoiding w: Int, shade: Int) -> Int {
        queue.sync {
            width = [944, 928, 960].first { $0 != w && $0 != width } ?? 960
            self.shade = 30 + shade
            return width
        }
    }

    func close() {
        queue.async { [self] in
            timer?.cancel()
            timer = nil
            pc?.delegate = nil
            pc?.close()
            pc = nil
            source = nil
            capturer = nil
        }
    }

    private func draw() {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: .milliseconds(50))
        t.setEventHandler { [weak self] in self?.frame() }
        timer = t
        t.resume()
    }

    /// What the encoder makes of the pictures, for `LoopbackLog`.
    private func report() {
        pc?.statistics { report in
            var out = "sender:"
            for r in report.statistics.values where ["media-source", "outbound-rtp"].contains(r.type) {
                for k in ["frames", "framesEncoded", "framesSent", "bytesSent", "encoderImplementation", "qualityLimitationReason"] {
                    if let v = r.values[k] { out += " \(k)=\(v)" }
                }
                if let id = r.values["codecId"] as? String, let c = report.statistics[id] {
                    for k in ["mimeType", "sdpFmtpLine"] { if let v = c.values[k] { out += " \(v)" } }
                }
            }
            let line = out
            DispatchQueue.main.async { MainActor.assumeIsolated { LoopbackLog.shared.sending = line } }
        }
    }

    private func frame() {
        guard let source, let capturer else { return }
        if count % 20 == 19 { report() }
        let w = width, h = w * 3 / 4
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &made)
        guard let b = made else { return }
        CVPixelBufferLockBaseAddress(b, [])
        let bar = count * 8 % h
        count += 1
        if let y = CVPixelBufferGetBaseAddressOfPlane(b, 0), let uv = CVPixelBufferGetBaseAddressOfPlane(b, 1) {
            let row = CVPixelBufferGetBytesPerRowOfPlane(b, 0)
            for i in 0..<h { memset(y + i * row, i >= bar && i < bar + 40 ? 235 : Int32(shade), w) }
            memset(uv, 128, CVPixelBufferGetBytesPerRowOfPlane(b, 1) * CVPixelBufferGetHeightOfPlane(b, 1))
        }
        CVPixelBufferUnlockBaseAddress(b, [])
        source.capturer(capturer, didCapture: RTCVideoFrame(buffer: RTCCVPixelBuffer(pixelBuffer: b), rotation: ._0,
                                                            timeStampNs: Int64(DispatchTime.now().uptimeNanoseconds)))
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
        let c = Candidate(sdp: candidate.sdp, mid: candidate.sdpMid ?? "0", line: candidate.sdpMLineIndex)
        let tell = onCandidate
        DispatchQueue.main.async { MainActor.assumeIsolated { tell?(c) } }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}
}
#endif
