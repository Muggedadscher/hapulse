import AVFoundation
import WebRTC

/// WebRTC's sound output for an app that only listens. WebRTC's own device opens the microphone together with the
/// speaker (a permission question, and the user's music stops with every camera picture), so this one never records:
///
/// - sound off: the samples are fetched in step with the clock and thrown away (picture and sound stay in step, the
///   camera's sound is at the right place when it is switched on); the audio session of the app is not touched
/// - sound on: playback through an `AVAudioEngine`, other apps' music pauses like with any video
///
/// Everything mutable runs on `queue`; WebRTC's calls only hand over what it wants.
final class PlaybackDevice: NSObject, RTCAudioDevice, @unchecked Sendable {
    private static let rate: Double = 48_000
    private enum Way { case off, discard, speaker }

    private let queue = DispatchQueue(label: "hapulse.webrtc.sound", qos: .userInteractive)
    private let lock = NSLock()
    // under `lock`, for WebRTC's questions
    private var delegate: (any RTCAudioDeviceDelegate)?
    private var prepared = false
    private var playing = false
    // on `queue`
    private var wanting: Set<ObjectIdentifier> = []
    /// silent for a moment only: the user's music does not start in between
    private var keeping: Set<ObjectIdentifier> = []
    private var pages = 0
    private var way = Way.off
    private var timer: (any DispatchSourceTimer)?
    private var engine: AVAudioEngine?
    private var sessionActive = false
    /// the speaker is not available (call, error): discard until the next occasion
    private var blocked = false
    private var release: DispatchWorkItem?

    override init() {
        super.init()
        let c = NotificationCenter.default
        c.addObserver(self, selector: #selector(interrupted), name: AVAudioSession.interruptionNotification, object: nil)
        c.addObserver(self, selector: #selector(changed), name: .AVAudioEngineConfigurationChange, object: nil)
        c.addObserver(self, selector: #selector(reset), name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
    }

    /// `who` = a peer connection that wants to be heard; the speaker is on as long as there is one.
    func want(_ who: ObjectIdentifier, _ on: Bool, kept: Bool) {
        queue.async { [self] in
            if on { wanting.insert(who) } else { wanting.remove(who) }
            if kept { keeping.insert(who) } else { keeping.remove(who) }
            blocked = false
            update()
            releaseSession()
        }
    }

    /// A camera's player came or went. After the last one the app's own sounds follow the silent switch again.
    func page(_ open: Bool) {
        queue.async { [self] in pages += open ? 1 : -1 }
        guard !open else { return }
        queue.asyncAfter(deadline: .now() + 3) { [self] in
            guard pages == 0, !sessionActive else { return }
            try? AVAudioSession.sharedInstance().setCategory(.ambient)
        }
    }

    // MARK: the way the samples go

    private func update() {
        let playing = lock.withLock { self.playing && self.delegate != nil }
        let next: Way = !playing ? .off : wanting.isEmpty || blocked ? .discard : .speaker
        guard next != way else { return }
        // WebRTC expects the samples to be fetched by one thread until it hears of an interruption
        stopWay()
        if let native = lock.withLock({ self.delegate }) {
            nonisolated(unsafe) let n = native // WebRTC runs the block on its own thread
            native.dispatchAsync { n.notifyAudioOutputInterrupted() }
        }
        way = next
        switch next {
        case .off: break
        case .discard: startDiscarding()
        case .speaker:
            if !startSpeaker() {
                blocked = true
                stopWay()
                way = .discard
                startDiscarding()
            }
        }
        releaseSession()
    }

    private func stopWay() {
        timer?.cancel()
        timer = nil
        if let engine {
            engine.stop()
            self.engine = nil
        }
    }

    private func startDiscarding() {
        let frames = Int(Self.rate / 100), bytes = frames * MemoryLayout<Int16>.size
        let samples = UnsafeMutableRawPointer.allocate(byteCount: bytes, alignment: 16)
        let start = DispatchTime.now().uptimeNanoseconds
        var done = 0
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        t.schedule(deadline: .now(), repeating: .milliseconds(10), leeway: .milliseconds(1))
        t.setEventHandler { [weak self] in
            guard let self, let fetch = lock.withLock({ self.delegate })?.getPlayoutData else { return }
            let due = Int(Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9 * Self.rate) / frames
            // after a standstill (app in the background) go on from now instead of fetching all of it at once
            if due - done > 20 { done = due - 1 }
            while done < due {
                var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(bytes), mData: samples))
                var flags = AudioUnitRenderActionFlags()
                var time = AudioTimeStamp()
                time.mSampleTime = Double(done * frames)
                time.mHostTime = mach_absolute_time()
                time.mFlags = [.sampleTimeValid, .hostTimeValid]
                _ = fetch(&flags, &time, 0, UInt32(frames), &list)
                done += 1
            }
        }
        t.setCancelHandler { samples.deallocate() }
        timer = t
        t.resume()
    }

    private func startSpeaker() -> Bool {
        guard let fetch = lock.withLock({ self.delegate })?.getPlayoutData,
              let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Self.rate, channels: 1, interleaved: true),
              let mix = AVAudioFormat(standardFormatWithSampleRate: Self.rate, channels: 1) else { return false }
        release?.cancel()
        release = nil
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .moviePlayback)
            try session.setActive(true)
            sessionActive = true
            let e = AVAudioEngine()
            let source = AVAudioSourceNode(format: format) { silence, time, frames, output in
                var flags = AudioUnitRenderActionFlags()
                let status = fetch(&flags, time, 0, frames, output)
                if status != noErr {
                    for b in UnsafeMutableAudioBufferListPointer(output) { if let p = b.mData { memset(p, 0, Int(b.mDataByteSize)) } }
                    silence.pointee = true
                }
                return noErr
            }
            e.attach(source)
            e.connect(source, to: e.mainMixerNode, format: mix)
            engine = e
            try e.start()
            return true
        } catch {
            return false
        }
    }

    /// The user's music goes on, but not between two streams of the same page (jump, other camera).
    private func releaseSession() {
        guard sessionActive, release == nil, way != .speaker, keeping.isEmpty else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            release = nil
            guard way != .speaker, keeping.isEmpty, sessionActive else { return }
            sessionActive = false
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        release = work
        queue.asyncAfter(deadline: .now() + 2, execute: work)
    }

    // MARK: what iOS reports

    @objc private func interrupted(_ n: Notification) {
        guard let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt else { return }
        let began = raw == AVAudioSession.InterruptionType.began.rawValue
        queue.async { [self] in
            blocked = began
            update()
        }
    }

    /// Headphones in or out, another output: the engine has stopped, a new one takes the new output.
    @objc private func changed(_ n: Notification) {
        let from = (n.object as? AVAudioEngine).map(ObjectIdentifier.init)
        queue.async { [self] in
            guard way == .speaker, let engine, from == ObjectIdentifier(engine) else { return }
            restartSpeaker()
        }
    }

    @objc private func reset(_ n: Notification) {
        queue.async { [self] in
            guard way == .speaker else { return }
            restartSpeaker()
        }
    }

    private func restartSpeaker() {
        stopWay()
        way = .off
        update()
    }

    // MARK: RTCAudioDevice

    var deviceInputSampleRate: Double { Self.rate }
    var inputIOBufferDuration: TimeInterval { 0.01 }
    var inputNumberOfChannels: Int { 1 }
    var inputLatency: TimeInterval { 0 }
    var deviceOutputSampleRate: Double { Self.rate }
    var outputIOBufferDuration: TimeInterval { 0.01 }
    var outputNumberOfChannels: Int { 1 }
    var outputLatency: TimeInterval { 0 }

    var isInitialized: Bool { lock.withLock { delegate != nil } }

    func initialize(with delegate: any RTCAudioDeviceDelegate) -> Bool {
        lock.withLock { self.delegate = delegate }
        return true
    }

    func terminateDevice() -> Bool {
        lock.withLock {
            delegate = nil
            playing = false
            prepared = false
        }
        queue.sync { update() }
        return true
    }

    var isPlayoutInitialized: Bool { lock.withLock { prepared } }

    func initializePlayout() -> Bool {
        lock.withLock { prepared = true }
        return true
    }

    var isPlaying: Bool { lock.withLock { playing } }

    func startPlayout() -> Bool {
        lock.withLock { playing = true }
        queue.async { [self] in update() }
        return true
    }

    func stopPlayout() -> Bool {
        lock.withLock {
            playing = false
            prepared = false
        }
        // when this returns nothing may be fetched any more
        queue.sync { update() }
        return true
    }

    // never records
    var isRecordingInitialized: Bool { false }
    func initializeRecording() -> Bool { false }
    var isRecording: Bool { false }
    func startRecording() -> Bool { false }
    func stopRecording() -> Bool { true }
}
