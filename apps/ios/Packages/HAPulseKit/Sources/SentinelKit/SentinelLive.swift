import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import HAPulseKit

// The real clock, socket and server for `SentinelPlayer` (the tests bring their own).

public final class SentinelSystemTime: SentinelTime {
    public init() {}
    public var now: Double { Date().timeIntervalSince1970 * 1000 }

    public func after(_ ms: Double, _ run: @escaping @MainActor () -> Void) -> SentinelTimer {
        let task = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(max(0, ms)))
            if !Task.isCancelled { run() }
        }
        return SentinelTimer { task.cancel() }
    }
}

/// The signaling WebSocket. After `close()` or the first failure nothing is reported any more.
public final class SentinelWebSocket: NSObject, SentinelSocket {
    public var onOpen: (() -> Void)?
    public var onText: ((String) -> Void)?
    public var onClose: (() -> Void)?

    private let url: URL
    private var session: URLSession?
    private var task: URLSessionWebSocketTask?
    private var reading: Task<Void, Never>?

    public init?(_ url: String) {
        guard let u = URL(string: url) else { return nil }
        self.url = u
        super.init()
    }

    public func open() {
        guard task == nil else { return }
        let opened = Opened()
        opened.onOpen = { [weak self] in self?.onOpen?() }
        // a session of its own: it holds its delegate until it is invalidated (`end`)
        let s = URLSession(configuration: .ephemeral, delegate: opened, delegateQueue: nil)
        let t = s.webSocketTask(with: url)
        session = s
        task = t
        reading = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let m = try? await t.receive() else { break }
                guard let self, !Task.isCancelled else { return }
                if case .string(let text) = m { onText?(text) }
            }
            guard let self, !Task.isCancelled, task === t else { return }
            end()
            onClose?()
        }
        t.resume()
    }

    public func send(_ text: String) {
        // a failed send ends the socket too, `receive` then reports it
        task?.send(.string(text)) { _ in }
    }

    public func close() { end() }

    private func end() {
        reading?.cancel()
        reading = nil
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        session?.invalidateAndCancel()
        session = nil
    }

    private final class Opened: NSObject, URLSessionWebSocketDelegate, @unchecked Sendable {
        /// set once before the session starts
        var onOpen: (@MainActor () -> Void)?
        func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {
            let run = onOpen
            Task { @MainActor in run?() }
        }
        /// `receive` reports the end; on Linux the method is required
        func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didCloseWith closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {}
    }
}

extension SentinelPlayerParts {
    /// The parts for a real Sentinel; the peer connection comes from the caller (WebRTC, not in this package).
    public static func live(client: SentinelClient, device: String, screen: (width: Double, height: Double, scale: Double),
                            peer: @escaping (SentinelPeerSetup, Int) -> any SentinelPeer) -> SentinelPlayerParts {
        let clock = SentinelSystemTime()
        var limit = SentinelLogLimit()
        return SentinelPlayerParts(
            peer: peer, socket: { SentinelWebSocket($0) },
            relay: { c, done in Task { @MainActor in done(await client.relay(c)) } },
            time: clock, userAgent: device, screen: screen,
            log: { tag, data in
                guard let d = limit.take(tag, data, now: clock.now) else { return }
                Task { await client.log(SentinelLogLine(tag: tag, data: d, device: device)) }
            })
    }
}
