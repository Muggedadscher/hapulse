import AVFAudio
import Foundation
import SentinelKit
import WebRTC

/// WebRTC behind `SentinelPeer`. Its calls can block for a moment, so they run on one queue of their own, in the order
/// they are made; every answer comes back on the main actor.
@MainActor final class WebRTCPeer: SentinelPeer {
    var onEvent: ((SentinelPeerEvent) -> Void)?
    private let core: PeerCore
    #if DEBUG
    /// instead of the real microphone (demo house, UI tests)
    var pretends: PretendMicrophone?
    #endif

    init(setup: SentinelPeerSetup, sink: FrameSink?) {
        core = PeerCore(sink: sink)
        core.event = { [weak self] e in self?.onEvent?(e) }
        core.run { $0.connect(setup) }
    }

    func createLocal(offer: Bool, _ done: @escaping @MainActor (SentinelDescription?) -> Void) {
        core.run { $0.createLocal(offer: offer, done) }
    }

    func setRemote(_ d: SentinelDescription, _ done: @escaping @MainActor (Bool) -> Void) { core.run { $0.setRemote(d, done) } }
    func add(_ c: SentinelCandidate) { core.run { $0.add(c) } }
    func stats(_ done: @escaping @MainActor (SentinelVideoStats) -> Void) { core.run { $0.stats(done) } }
    func setSound(_ on: Bool, kept: Bool) { core.run { $0.setSound(on, kept: kept) } }

    func setMicrophone(_ on: Bool, _ done: @escaping @MainActor (Bool) -> Void) {
        #if DEBUG
        if let pretends { return pretends.set(on, voice: { [weak self] in self?.onEvent?(.voice($0)) }, done) }
        #endif
        core.run { $0.setMicrophone(on, done) }
    }

    func close() {
        #if DEBUG
        pretends?.set(false, voice: { _ in }) { _ in }
        #endif
        core.run { $0.close() }
    }
}

/// Everything here but `run` and the delegate calls runs on `queue`.
final class PeerCore: NSObject, @unchecked Sendable {
    static let queue = DispatchQueue(label: "hapulse.webrtc", qos: .userInitiated)
    static let audio = PlaybackDevice()
    /// used on `queue` (the loopback server's queue too; the factory itself takes calls from any thread)
    nonisolated(unsafe) static let factory = RTCPeerConnectionFactory(encoderFactory: RTCDefaultVideoEncoderFactory(), decoderFactory: RTCDefaultVideoDecoderFactory(),
                                                  audioDevice: audio)
    nonisolated(unsafe) private static let none = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)

    /// set once before the first call
    var event: (@MainActor (SentinelPeerEvent) -> Void)?
    private let sink: FrameSink?
    private var pc: RTCPeerConnection?
    private var channel: RTCDataChannel?
    private var video: RTCVideoTrack?
    private var sound = (on: false, kept: false)
    private var talks = false
    private var closed = false

    init(sink: FrameSink?) { self.sink = sink }

    func run(_ work: @escaping @Sendable (PeerCore) -> Void) { Self.queue.async { work(self) } }

    private func tell(_ e: SentinelPeerEvent) {
        let event = event
        DispatchQueue.main.async { MainActor.assumeIsolated { event?(e) } }
    }

    private func answer<T: Sendable>(_ done: @escaping @MainActor (T) -> Void, _ value: T) {
        DispatchQueue.main.async { MainActor.assumeIsolated { done(value) } }
    }

    func connect(_ setup: SentinelPeerSetup) {
        guard !closed else { return }
        let c = RTCConfiguration()
        c.iceServers = setup.iceServers.map { RTCIceServer(urlStrings: $0.urls, username: $0.username, credential: $0.credential) }
        c.iceTransportPolicy = setup.relayOnly ? .relay : .all
        c.sdpSemantics = .unifiedPlan
        guard let pc = Self.factory.peerConnection(with: c, constraints: Self.none, delegate: self) else { return }
        self.pc = pc
        if let label = setup.dataChannel { channel = pc.dataChannel(forLabel: label, configuration: RTCDataChannelConfiguration()) }
        let receive = RTCRtpTransceiverInit()
        receive.direction = .recvOnly
        // a camera with a speaker: the way back is agreed on from the start but carries nothing, and no microphone is
        // touched, until there is a track (`setMicrophone`)
        let both = RTCRtpTransceiverInit()
        both.direction = .sendRecv
        talks = setup.audio == .sendrecv
        if setup.audio != nil { pc.addTransceiver(of: .audio, init: talks ? both : receive) }
        if setup.video != nil { pc.addTransceiver(of: .video, init: receive) }
    }

    func createLocal(offer: Bool, _ done: @escaping @MainActor (SentinelDescription?) -> Void) {
        guard let pc, !closed else { return answer(done, nil) }
        let made: @Sendable (RTCSessionDescription?, (any Error)?) -> Void = { [weak self] d, _ in
            guard let self, let d else { return DispatchQueue.main.async { MainActor.assumeIsolated { done(nil) } } }
            let (sdp, type) = (d.sdp, RTCSessionDescription.string(for: d.type))
            run { core in
                guard let pc = core.pc, !core.closed else { return core.answer(done, nil) }
                pc.setLocalDescription(RTCSessionDescription(type: RTCSessionDescription.type(for: type), sdp: sdp)) { error in
                    core.answer(done, error == nil ? SentinelDescription(type: type, sdp: sdp) : nil)
                }
            }
        }
        if offer { pc.offer(for: Self.none, completionHandler: made) } else { pc.answer(for: Self.none, completionHandler: made) }
    }

    func setRemote(_ d: SentinelDescription, _ done: @escaping @MainActor (Bool) -> Void) {
        guard let pc, !closed, ["offer", "answer", "pranswer"].contains(d.type) else { return answer(done, false) }
        pc.setRemoteDescription(RTCSessionDescription(type: RTCSessionDescription.type(for: d.type), sdp: d.sdp)) { [self] error in answer(done, error == nil) }
    }

    func add(_ c: SentinelCandidate) {
        guard let pc, !closed, let line = Int32(exactly: c.sdpMLineIndex) else { return }
        pc.add(RTCIceCandidate(sdp: c.candidate, sdpMLineIndex: line, sdpMid: c.sdpMid)) { _ in }
    }

    func stats(_ done: @escaping @MainActor (SentinelVideoStats) -> Void) {
        guard let pc, !closed else { return answer(done, SentinelVideoStats()) }
        pc.statistics { [self] report in
            var s = SentinelVideoStats()
            for r in report.statistics.values where r.type == "inbound-rtp" {
                func n(_ k: String) -> Int? { (r.values[k] as? NSNumber)?.intValue }
                if r.values["kind"] as? String == "audio" {
                    s.audioBytes = n("bytesReceived") ?? 0
                } else {
                    s.received = n("framesReceived") ?? -1
                    s.decoded = n("framesDecoded") ?? 0
                    s.dropped = n("framesDropped") ?? -1
                    s.videoBytes = n("bytesReceived") ?? 0
                    s.lost = n("packetsLost") ?? -1
                    s.width = n("frameWidth") ?? 0
                }
            }
            answer(done, s)
        }
    }

    func setSound(_ on: Bool, kept: Bool) {
        sound = (on, kept)
        applySound()
    }

    private func applySound() {
        guard let pc, !closed else { return }
        for t in pc.transceivers where t.mediaType == .audio { t.receiver.track?.isEnabled = sound.on }
        Self.audio.want(ObjectIdentifier(self), sound.on, kept: sound.kept)
    }

    /// WebRTC starts and stops recording with the track; the device says when the microphone really runs.
    func setMicrophone(_ on: Bool, _ done: @escaping @MainActor (Bool) -> Void) {
        let me = ObjectIdentifier(self)
        let sender = closed ? nil : pc?.transceivers.first { $0.mediaType == .audio }?.sender
        guard on else {
            sender?.track = nil
            Self.audio.endTalk(me)
            return answer(done, true)
        }
        guard talks, let sender, AVAudioApplication.shared.recordPermission == .granted else { return answer(done, false) }
        Self.audio.talk(me, .init(ready: { [weak self] ok in self?.answer(done, ok) }, voice: { [weak self] in self?.tell(.voice($0)) },
                                  lost: { [weak self] in self?.tell(.microphoneLost) }))
        sender.track = Self.factory.audioTrack(with: Self.factory.audioSource(with: nil), trackId: "microphone")
    }

    /// The tracks may have changed (first ones, renegotiation).
    private func tracks() {
        guard let pc, !closed else { return }
        applySound()
        guard let track = pc.transceivers.lazy.compactMap({ $0.receiver.track as? RTCVideoTrack }).first, track.trackId != video?.trackId else { return }
        if let sink {
            video?.remove(sink)
            track.add(sink)
        }
        video = track
        tell(.video)
    }

    func close() {
        guard !closed else { return }
        closed = true
        if let sink { video?.remove(sink) }
        video = nil
        Self.audio.want(ObjectIdentifier(self), false, kept: false)
        Self.audio.endTalk(ObjectIdentifier(self))
        channel?.close()
        channel = nil
        pc?.delegate = nil
        pc?.close()
        pc = nil
    }
}

/// Called on WebRTC's signaling thread.
extension PeerCore: RTCPeerConnectionDelegate {
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {
        switch newState {
        case .connected, .completed: tell(.ice(.connected))
        case .failed: tell(.ice(.failed))
        default: tell(.ice(.other))
        }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
        tell(.candidate(SentinelCandidate(candidate: candidate.sdp, sdpMid: candidate.sdpMid, sdpMLineIndex: Int(candidate.sdpMLineIndex))))
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd rtpReceiver: RTCRtpReceiver, streams mediaStreams: [RTCMediaStream]) {
        run { $0.tracks() }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}
}
