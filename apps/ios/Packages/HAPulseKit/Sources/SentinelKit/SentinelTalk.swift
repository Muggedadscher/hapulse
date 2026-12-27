import Foundation
import HAPulseKit
import Observation

/// Talking to the person at a camera's door (two-way audio, server feature `talk`, docs/API.md §6 of the plugin): the
/// microphone goes into the running live stream, the server opens the camera's speaker. `SentinelPlayer` tells it about
/// the stream; it ends with everything that ends live (a recording, the camera left, the app in the background).
///
/// The order matters: first the picture runs (what is said earlier would be lost), then the microphone is on, then the
/// server opens the speaker; `on` only when the server says so.
@MainActor @Observable public final class SentinelTalk {
    public enum State: Sendable { case off, connecting, on }

    public private(set) var state = State.off
    /// how loud the own voice is, 0…1
    public private(set) var voice: Double = 0
    /// it could not begin, or broke off for good (the page says so)
    @ObservationIgnored public var onFail: (() -> Void)?

    /// from the tap, or from a stream that broke off, until the server has to have opened the speaker
    static let connectMs: Double = 15_000

    @ObservationIgnored private let time: any SentinelTime
    @ObservationIgnored private let log: (String, [String: JSONValue]) -> Void
    @ObservationIgnored private weak var session: SentinelSession?
    /// the running stream shows pictures
    @ObservationIgnored private var ready = false
    /// this stream's microphone was switched on
    @ObservationIgnored private var microphone = false
    /// the server was asked to open the speaker of this stream, and how many of its answers are still to come
    @ObservationIgnored private var asked = false
    @ObservationIgnored private var open = 0
    @ObservationIgnored private var timer: SentinelTimer?

    init(time: any SentinelTime, log: @escaping (String, [String: JSONValue]) -> Void) {
        self.time = time
        self.log = log
    }

    // MARK: the user

    func start() {
        guard state == .off else { return }
        connect()
        tryNow()
    }

    public func stop() {
        guard state != .off else { return }
        state = .off
        quiet()
    }

    // MARK: the stream

    /// Another live stream begins, or none (nil): the talk goes on in the next one.
    func stream(_ s: SentinelSession?) {
        session = s
        ready = false
        microphone = false
        asked = false
        open = 0
        voice = 0
        if state == .on { connect() }
        s?.onTalk = { [weak self, weak s] on, error in
            guard let self, let s, session === s else { return }
            answer(on, error)
        }
        s?.onVoice = { [weak self, weak s] v in
            guard let self, let s, session === s, state != .off else { return }
            voice = v
        }
        // a phone call has taken the microphone: like in any call it stays off until the user talks again
        s?.onMicrophoneLost = { [weak self, weak s] in
            guard let self, let s, session === s else { return }
            stop()
        }
    }

    /// Its first picture is there.
    func pictures() {
        guard !ready else { return }
        ready = true
        tryNow()
    }

    // MARK: steps

    private func connect() {
        state = .connecting
        timer?.cancel()
        timer = time.after(Self.connectMs) { [weak self] in self?.fail("timeout") }
    }

    private func tryNow() {
        guard state == .connecting, ready, !microphone, let s = session else { return }
        microphone = true
        s.setMicrophone(true) { [weak self, weak s] ok in
            guard let self, let s, session === s, state == .connecting, microphone, !asked else { return }
            guard ok else { return fail("microphone") }
            asked = true
            open += 1
            s.sendTalk(true)
        }
    }

    /// Every request gets one answer, in the order they were made; only the last one still counts.
    private func answer(_ on: Bool, _ error: String?) {
        open = max(0, open - 1)
        guard open == 0, state == .connecting, asked else { return }
        guard on, error == nil else { return fail(error ?? "refused") }
        timer?.cancel()
        timer = nil
        state = .on
        log("talk", ["on": .bool(true)])
    }

    /// Also when live itself has failed.
    func fail(_ why: String) {
        guard state != .off else { return }
        log("talk-fail", ["why": .string(why)])
        state = .off
        quiet()
        onFail?()
    }

    /// Microphone off and speaker closed.
    private func quiet() {
        timer?.cancel()
        timer = nil
        voice = 0
        if microphone { session?.setMicrophone(false) { _ in } }
        microphone = false
        if asked {
            open += 1
            session?.sendTalk(false)
        }
        asked = false
    }
}
