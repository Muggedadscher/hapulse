import Foundation
import Observation

/// What is typed to connect Music Assistant directly (web `MAConnectPrompt`), with a test the web does not have. The
/// token is only ever sent to the address on screen.
@MainActor
@Observable
public final class MusicSetupForm {
    public enum Probe: Equatable, Sendable { case idle, busy, ok, failed(MusicServer.Failure) }

    public var address: String { didSet { if address != oldValue { touched() } } }
    public var token: String { didSet { if token != oldValue { touched() } } }
    public private(set) var probe: Probe = .idle
    public private(set) var saving = false

    /// Counts the changes of the fields: an answer to what is no longer on screen is dropped.
    @ObservationIgnored private var round = 0

    public init(address: String = "", token: String = "") {
        self.address = address
        self.token = token
    }

    /// Music Assistant mostly runs next to Home Assistant: its usual port at the same address, only at home.
    public static func suggestion(homeAssistant: URL?) -> String {
        guard let host = homeAssistant?.host()?.lowercased() else { return "" }
        let part = host.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) ?? -1 }
        let local = part.count == 4 && (part[0] == 10 || (part[0] == 192 && part[1] == 168) || (part[0] == 172 && (16...31).contains(part[1])))
        return local || host.hasSuffix(".local") ? "http://\(host):8095" : ""
    }

    private var typedToken: String { token.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Everything filled in: it can be tested and saved (without a test too, as in the web).
    public var complete: Bool { MusicServer.base(address) != nil && !typedToken.isEmpty }
    public var busy: Bool { probe == .busy || saving }

    private func touched() {
        round += 1
        probe = .idle
    }

    /// `server`: `HomeSession.musicServer`.
    public func test(_ server: (_ address: String, _ token: String) -> MusicServer?) async {
        guard complete, !busy, let line = server(address, typedToken) else { return }
        let mine = round
        probe = .busy
        let out: Probe
        do {
            try await line.check()
            out = .ok
        } catch {
            out = .failed(error as? MusicServer.Failure ?? .unreachable)
        }
        await line.close()
        if mine == round { probe = out }
    }

    /// `store`: `HomeSession.saveMusic`. false: not saved.
    public func save(_ store: (_ address: String, _ token: String) async -> Bool) async -> Bool {
        guard complete, !busy else { return false }
        saving = true
        defer { saving = false }
        return await store(address, typedToken)
    }
}
