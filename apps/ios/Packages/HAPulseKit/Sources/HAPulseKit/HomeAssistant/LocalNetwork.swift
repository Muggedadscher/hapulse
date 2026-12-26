import Foundation
#if canImport(Network)
import Network
#endif

/// What one attempt to reach an address of this home says about iOS's "Local Network" permission.
public enum LocalNetworkAnswer: Sendable {
    case reached
    /// iOS holds the app back: the question is still open, or was answered with no
    case blocked
    /// not reached for another reason (wrong address, nothing there, too slow)
    case unclear
}

/// Asks iOS for the local network before the sign-in needs it, and waits for the answer.
///
/// iOS puts the question at the app's first access and may let that access fail before it is answered (Apple TN3179).
/// Home Assistant's sign-in page runs in Safari, which needs no permission: without this the first access is the code
/// exchange after the whole sign-in, and that sign-in is lost.
@MainActor
public struct LocalNetworkGate {
    /// one attempt; the first one brings up iOS's question
    let attempt: @Sendable (URL) async -> LocalNetworkAnswer
    /// false while iOS's question is on the screen
    let active: @MainActor () -> Bool
    var interval: Duration = .milliseconds(500)
    /// blocked this long with no question on the screen: the answer was no
    var patience: Duration = .seconds(3)

    public init(attempt: @escaping @Sendable (URL) async -> LocalNetworkAnswer, active: @escaping @MainActor () -> Bool) {
        self.attempt = attempt
        self.active = active
    }

    /// false only when iOS keeps the app from the local network. An address that does not answer passes: the sign-in
    /// itself then says what is wrong with it.
    public func mayReach(_ url: URL) async -> Bool {
        var blockedSince: ContinuousClock.Instant?
        while true {
            let answer = await attempt(url)
            if answer == .reached { return true }
            // the question may come up a moment after the attempt
            try? await Task.sleep(for: interval)
            if Task.isCancelled { return true }
            guard active() else {
                blockedSince = nil
                continue
            }
            if answer == .unclear { return true }
            let since = blockedSince ?? .now
            if .now - since >= patience { return false }
            blockedSince = since
        }
    }
}

#if canImport(Network)
extension LocalNetworkGate {
    /// Opens a TCP connection to the address and closes it again; nothing is sent.
    public nonisolated static func connect(_ url: URL) async -> LocalNetworkAnswer {
        let standard: UInt16 = url.scheme?.lowercased() == "https" ? 443 : 80
        guard let host = url.host(), let number = UInt16(exactly: url.port ?? Int(standard)),
              let port = NWEndpoint.Port(rawValue: number) else { return .unclear }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: .tcp)
        let (answers, out) = AsyncStream.makeStream(of: LocalNetworkAnswer.self)
        connection.stateUpdateHandler = { [weak connection] state in
            switch state {
            case .ready: out.yield(.reached)
            case .waiting(let error):
                out.yield(connection?.currentPath?.unsatisfiedReason == .localNetworkDenied || refused(error) ? .blocked : .unclear)
            case .failed: out.yield(.unclear)
            default: break
            }
        }
        connection.start(queue: .global(qos: .userInitiated))
        let limit = Task {
            try? await Task.sleep(for: .seconds(5))
            out.yield(.unclear)
        }
        defer {
            limit.cancel()
            connection.stateUpdateHandler = nil
            connection.cancel()
        }
        for await answer in answers { return answer }
        return .unclear
    }

    /// A `.local` name is refused while it is looked up (`kDNSServiceErr_PolicyDenied`).
    private nonisolated static func refused(_ error: NWError) -> Bool {
        if case .dns(-65570) = error { return true }
        return false
    }
}
#endif
