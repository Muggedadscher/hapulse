import Foundation
import Synchronization

/// Decides per decoded picture whether it is shown. The web covers a jump with a still copied from the video; here the
/// view simply keeps its last picture while the gate is closed, and opens with exactly the first picture of the new
/// position. Called from WebRTC's threads.
public final class SentinelFrameGate: Sendable {
    private struct State {
        var epoch = 0
        /// nil = open; 0 = closed; else opens with a picture of this width
        var waits: Int?
        var last = 0
    }

    private let state = Mutex(State())
    public init() {}

    /// A new stream: pictures of the one before no longer count.
    public func begin(held: Bool) -> Int {
        state.withLock {
            $0.epoch += 1
            $0.waits = held ? 0 : nil
            $0.last = 0
            return $0.epoch
        }
    }

    public func hold() { state.withLock { $0.waits = 0 } }
    public func open() { state.withLock { $0.waits = nil } }

    /// Opens with the first picture of `width`; true = that one was the last to arrive, so it is open now.
    public func open(atWidth width: Int) -> Bool {
        state.withLock {
            let now = $0.last == width
            $0.waits = now ? nil : width
            return now
        }
    }

    /// Width of the last picture of this stream, shown or not (0 = none yet).
    public var lastWidth: Int { state.withLock { $0.last } }
    public var held: Bool { state.withLock { $0.waits != nil } }

    /// nil = a picture of an old stream; else whether to show it.
    public func admit(epoch: Int, width: Int) -> Bool? {
        state.withLock {
            guard epoch == $0.epoch else { return nil }
            $0.last = width
            if let w = $0.waits, w != 0, w == width { $0.waits = nil }
            return $0.waits == nil
        }
    }
}
