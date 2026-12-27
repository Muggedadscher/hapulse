import AVFoundation
import Synchronization
import WebRTC

/// WebRTC's sound for an app that mostly listens. WebRTC's own device opens the microphone together with the speaker (a
/// permission question, and the user's music stops with every camera picture), so this one records only while the user
/// talks to someone at a door:
///
/// - sound off: the samples are fetched in step with the clock and thrown away (picture and sound stay in step, the
///   camera's sound is at the right place when it is switched on); the audio session of the app is not touched
/// - sound on: playback through an `AVAudioEngine`, other apps' music pauses like with any video
/// - talking: the same with the microphone, both through iOS's voice processing, which takes the camera's sound out of
///   what the microphone hears (no echo at the door)
///
/// Everything mutable runs on `queue`; WebRTC's calls only hand over what it wants.
final class PlaybackDevice: NSObject, RTCAudioDevice, @unchecked Sendable {
    private static let rate: Double = 48_000
    private enum Way: Equatable {
        case off, discard, speaker
        /// `plays`: there is sound of the camera too
        case talk(plays: Bool)
        /// uses the audio session
        var sounds: Bool { self != .off && self != .discard }
    }

    /// A peer connection whose user talks. The calls come on `queue`.
    struct Talker {
        /// once: the microphone runs, or cannot
        var ready: (@Sendable (Bool) -> Void)?
        /// how loud the voice is, 0…1
        let voice: @Sendable (Double) -> Void
        /// iOS took the microphone away
        let lost: @Sendable () -> Void

        init(ready: @escaping @Sendable (Bool) -> Void, voice: @escaping @Sendable (Double) -> Void, lost: @escaping @Sendable () -> Void) {
            (self.ready, self.voice, self.lost) = (ready, voice, lost)
        }
    }

    private let queue = DispatchQueue(label: "hapulse.webrtc.sound", qos: .userInteractive)
    private let lock = NSLock()
    // under `lock`, for WebRTC's questions
    private var delegate: (any RTCAudioDeviceDelegate)?
    private var prepared = false
    private var playing = false
    private var recordingPrepared = false
    private var recording = false
    private var inputRate = PlaybackDevice.rate
    // on `queue`
    private var talkers: [ObjectIdentifier: Talker] = [:]
    private var microphone: Microphone?
    private var voice: (any DispatchSourceTimer)?
    /// when the engine was built anew because iOS changed the way of the sound
    private var restarts: [DispatchTime] = []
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

    /// The user of `who` talks; WebRTC starts recording by itself with the track.
    func talk(_ who: ObjectIdentifier, _ talker: Talker) {
        queue.async { [self] in
            talkers[who] = talker
            blocked = false
            update()
        }
    }

    func endTalk(_ who: ObjectIdentifier) {
        queue.async { [self] in
            guard talkers.removeValue(forKey: who) != nil else { return }
            update()
        }
    }

    // MARK: the way the samples go

    private func update() {
        let (playing, recording) = lock.withLock { (self.playing && self.delegate != nil, self.recording && self.delegate != nil) }
        // muted while talking: the sound still runs, without being heard
        if case .talk = way { engine?.mainMixerNode.outputVolume = wanting.isEmpty ? 0 : 1 }
        let next: Way = recording && !talkers.isEmpty && !blocked ? .talk(plays: playing)
            : !playing ? .off : wanting.isEmpty || blocked ? .discard : .speaker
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
        case .talk(let plays):
            let ok = startTalk(plays: plays)
            for who in talkers.keys {
                talkers[who]?.ready?(ok)
                talkers[who]?.ready = nil
            }
            guard !ok else { break }
            // without the microphone go on as before
            loseTalkers()
            stopWay()
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            way = .off
            update()
        }
        releaseSession()
    }

    private func loseTalkers() {
        let all = talkers.values
        talkers = [:]
        for t in all {
            t.ready?(false)
            t.lost()
        }
    }

    private func stopWay() {
        timer?.cancel()
        timer = nil
        voice?.cancel()
        voice = nil
        microphone?.close()
        if let engine {
            engine.stop()
            self.engine = nil
        }
        microphone = nil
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
        keepSession()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .moviePlayback)
            try session.setActive(true)
            sessionActive = true
            let e = AVAudioEngine()
            guard play(into: e) else { return false }
            engine = e
            try e.start()
            return true
        } catch {
            return false
        }
    }

    /// The camera's sound as a source of the engine.
    private func play(into e: AVAudioEngine) -> Bool {
        guard let fetch = lock.withLock({ self.delegate })?.getPlayoutData,
              let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Self.rate, channels: 1, interleaved: true),
              let mix = AVAudioFormat(standardFormatWithSampleRate: Self.rate, channels: 1) else { return false }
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
        return true
    }

    /// Speaker and microphone like in a video call: the loudspeaker unless headphones are connected.
    private func startTalk(plays: Bool) -> Bool {
        guard let native = lock.withLock({ self.delegate }) else { return false }
        keepSession()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .videoChat, options: [.allowBluetoothHFP, .defaultToSpeaker])
            try session.setPreferredIOBufferDuration(0.01)
            // the button's tap in the hand comes while the microphone already runs
            try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
            try session.setActive(true)
            sessionActive = true
            let e = AVAudioEngine()
            try e.inputNode.setVoiceProcessingEnabled(true)
            guard !plays || play(into: e) else { return false }
            e.mainMixerNode.outputVolume = wanting.isEmpty ? 0 : 1
            // the format the microphone has here; WebRTC is told its rate and converts by itself
            let format = e.inputNode.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0, format.commonFormat == .pcmFormatFloat32 else { return false }
            let m = Microphone(native.deliverRecordedData)
            let sink = AVAudioSinkNode { time, frames, input in m.take(time, frames, input) }
            e.attach(sink)
            e.connect(e.inputNode, to: sink, format: format)
            engine = e
            microphone = m
            lock.withLock { inputRate = format.sampleRate }
            nonisolated(unsafe) let n = native
            native.dispatchAsync {
                n.notifyAudioInputInterrupted()
                n.notifyAudioInputParametersChange()
                m.open()
            }
            try e.start()
            listen(m)
            return true
        } catch {
            return false
        }
    }

    /// Tells the talkers how loud they are.
    private func listen(_ m: Microphone) {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: .milliseconds(80), leeway: .milliseconds(10))
        var shown = 0.0
        t.setEventHandler { [weak self] in
            // up at once, down slowly: calm between two words
            shown = max(m.loudness(), shown * 0.8)
            guard let self else { return }
            for x in talkers.values { x.voice(shown) }
        }
        voice = t
        t.resume()
    }

    private func keepSession() {
        release?.cancel()
        release = nil
    }

    /// The user's music goes on, but not between two streams of the same page (jump, other camera).
    private func releaseSession() {
        guard sessionActive, release == nil, !way.sounds, keeping.isEmpty else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            release = nil
            guard !way.sounds, keeping.isEmpty, sessionActive else { return }
            sessionActive = false
            let session = AVAudioSession.sharedInstance()
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            // the gong keeps quiet as long as someone talks (`DoorbellChime`) and goes by the category
            if session.category == .playAndRecord { try? session.setCategory(.playback) }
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
            if began { loseTalkers() }
            update()
        }
    }

    /// Headphones in or out, another output: the engine has stopped, a new one takes the new output.
    @objc private func changed(_ n: Notification) {
        let from = (n.object as? AVAudioEngine).map(ObjectIdentifier.init)
        queue.async { [self] in
            guard way.sounds, let engine, from == ObjectIdentifier(engine) else { return }
            if case .talk = way {
                // voice processing changes the sound's way itself when it starts: an engine that runs is fine
                if engine.isRunning { return }
                let now = DispatchTime.now()
                restarts = restarts.filter { $0 + .seconds(5) > now } + [now]
                if restarts.count > 3 { loseTalkers() }
            }
            restart()
        }
    }

    @objc private func reset(_ n: Notification) {
        queue.async { [self] in
            guard way.sounds else { return }
            restart()
        }
    }

    private func restart() {
        stopWay()
        way = .off
        update()
    }

    // MARK: RTCAudioDevice

    var deviceInputSampleRate: Double { lock.withLock { inputRate } }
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
            recording = false
            recordingPrepared = false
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

    // only with a track of the microphone (`PeerCore.setMicrophone`), which needs the permission
    var isRecordingInitialized: Bool { lock.withLock { recordingPrepared } }

    func initializeRecording() -> Bool {
        lock.withLock { recordingPrepared = true }
        return true
    }

    var isRecording: Bool { lock.withLock { recording } }

    func startRecording() -> Bool {
        lock.withLock { recording = true }
        queue.async { [self] in update() }
        return true
    }

    func stopRecording() -> Bool {
        lock.withLock {
            recording = false
            recordingPrepared = false
        }
        // when this returns nothing may be delivered any more
        queue.sync { update() }
        return true
    }
}

/// What the microphone hears on its way to WebRTC, on the audio thread: 16 bit, one channel, and how loud it is.
private final class Microphone: @unchecked Sendable {
    private static let most = 8192
    private let deliver: RTCAudioDeviceDeliverRecordedDataBlock
    private let samples = UnsafeMutablePointer<Int16>.allocate(capacity: Microphone.most)
    private let running = Atomic<Bool>(false)
    /// the loudest block since it was last asked, as bits of a Float
    private let peak = Atomic<UInt32>(0)

    init(_ deliver: @escaping RTCAudioDeviceDeliverRecordedDataBlock) { self.deliver = deliver }
    deinit { samples.deallocate() }

    func open() { running.store(true, ordering: .releasing) }
    func close() { running.store(false, ordering: .releasing) }

    func take(_ time: UnsafePointer<AudioTimeStamp>, _ frames: AVAudioFrameCount, _ input: UnsafePointer<AudioBufferList>) -> OSStatus {
        let n = Int(frames), first = input.pointee.mBuffers
        guard running.load(ordering: .acquiring), n > 0, n <= Self.most, let data = first.mData else { return noErr }
        // the first channel; more than one lie in buffers of their own, or side by side in this one
        let from = data.assumingMemoryBound(to: Float.self), step = max(1, Int(first.mNumberChannels))
        guard Int(first.mDataByteSize) >= n * step * MemoryLayout<Float>.size else { return noErr }
        var sum: Float = 0
        for i in 0..<n {
            let v = max(-1, min(1, from[i * step]))
            sum += v * v
            samples[i] = Int16(v * 32767)
        }
        let loud = (sum / Float(n)).squareRoot()
        if loud > Float(bitPattern: peak.load(ordering: .relaxed)) { peak.store(loud.bitPattern, ordering: .relaxed) }
        var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 1, mDataByteSize: UInt32(n * 2), mData: samples))
        var flags = AudioUnitRenderActionFlags()
        return deliver(&flags, time, 1, frames, &list, nil, nil)
    }

    /// 0 = quiet (−50 dB and below), 1 = loud (−12 dB).
    func loudness() -> Double {
        let v = Float(bitPattern: peak.exchange(0, ordering: .relaxed))
        guard v > 0 else { return 0 }
        return min(1, max(0, (20 * log10(Double(v)) + 50) / 38))
    }
}
