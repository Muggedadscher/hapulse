import Foundation
import Observation

/// Two-factor sign-in of Home Assistant, its module `totp` (port of core `twoFactor.ts`, which says what Home Assistant
/// does): whether the user has it, the answers of its setup, the link that saves the code in "Passwords", and when to
/// remind.
public enum TwoFactor {
    /// The module HAPulse sets up; `notify` (codes by message) stays a matter of Home Assistant's own page.
    public static let module = "totp"
    public static let digits = 6

    /// `unavailable`: nothing to set up here (no password sign-in, or the module is switched off in Home Assistant).
    public enum State: String, Sendable { case on, off, unavailable }

    /// Reads `auth/current_user`; older versions may leave the parts out.
    public static func state(_ user: JSONValue) -> State {
        let modules = user["mfa_modules"]?.array ?? []
        if modules.contains(where: { $0["enabled"]?.bool == true }) { return .on }
        let password = (user["credentials"]?.array ?? []).contains { $0["auth_provider_type"]?.string == "homeassistant" }
        return password && modules.contains { $0["id"]?.string == module } ? .off : .unavailable
    }

    /// A setup under way. The picture of the code is drawn here (`link` with the other scheme), Home Assistant's is an SVG.
    public struct Setup: Equatable, Sendable {
        public var flowId: String
        public var secret: String
    }

    public enum Answer: Equatable, Sendable {
        case form(Setup, wrongCode: Bool)
        case done
        case failed
    }

    /// Reads an answer of `auth/setup_mfa`.
    public static func answer(_ raw: JSONValue) -> Answer {
        if raw["type"]?.string == "create_entry" { return .done }
        guard raw["type"]?.string == "form", let flow = raw["flow_id"]?.string,
              let secret = raw["description_placeholders"]?["code"]?.string, !secret.isEmpty else { return .failed }
        return .form(Setup(flowId: flow, secret: secret), wrongCode: raw["errors"]?["base"]?.string == "invalid_code")
    }

    /// The digits of what was typed or pasted ("482 913"), at most six.
    public static func code(_ text: String) -> String { String(text.filter { $0.isASCII && $0.isNumber }.prefix(digits)) }

    /// The host a password app keeps the sign-in under ("ha.example.org").
    public static func host(_ address: URL?) -> String { address?.host(percentEncoded: false)?.lowercased() ?? "" }

    /// The link that hands the secret over: `apple-otpauth` to Apple's "Passwords", `otpauth` in a QR code to any app. Its
    /// issuer is the host, because Passwords looks for the saved sign-in by it; Home Assistant's own link says
    /// "Home Assistant", which matches none.
    public static func link(secret: String, account: String, host: String, scheme: String = "apple-otpauth") -> String {
        let label = encoded(host.isEmpty ? account : "\(host):\(account)")
        let issuer = host.isEmpty ? "" : "&issuer=\(encoded(host))"
        return "\(scheme)://totp/\(label)?secret=\(secret)\(issuer)&digits=\(digits)&period=30"
    }

    /// JavaScript's `encodeURIComponent`.
    private static func encoded(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn:
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()")) ?? text
    }

    /// The calendar day of the user, "2026-12-27".
    public static func localDay(_ now: Date, _ zone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let d = calendar.dateComponents([.year, .month, .day], from: now)
        func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
        return "\(d.year ?? 0)-\(two(d.month ?? 0))-\(two(d.day ?? 0))"
    }

    /// Whether to ask now: at most once a day per device and user (Jannick, 2026-12-27).
    public static func askDue(_ state: State?, askedOn: String?, now: Date, zone: TimeZone = .current) -> Bool {
        state == .off && askedOn != localDay(now, zone)
    }
}

/// The day this device last reminded each user (web `askedOn`), never synced: every device asks on its own.
public struct TwoFactorReminder {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private func key(_ user: HAUser) -> String { "hp.twofactor.asked.\(user.id)" }

    public func due(_ user: HAUser?, now: Date = Date()) -> Bool {
        guard let user else { return false }
        return TwoFactor.askDue(user.twoFactor, askedOn: defaults.string(forKey: key(user)), now: now)
    }

    public func asked(_ user: HAUser, now: Date = Date()) { defaults.set(TwoFactor.localDay(now), forKey: key(user)) }
}

/// Setting it up and switching it off (web `twoFactorStore.ts` and `twoFactorApi.ts`). It belongs to the session and stays
/// while the app is open, also when its window is closed: whoever has saved the code in "Passwords" and comes back later
/// must find the same one, a new setup would make the saved code worthless. The secret is only kept in memory.
@MainActor
@Observable
public final class TwoFactorFlow {
    /// `wrong`: not the current code; `expired`: Home Assistant forgot the setup, there is a new code to save.
    public enum Problem: Equatable, Sendable { case wrong, expired, unreachable }

    public private(set) var setup: TwoFactor.Setup?
    public private(set) var busy = false
    public private(set) var problem: Problem?
    @ObservationIgnored private weak var session: HomeSession?
    /// Home Assistant does not answer at all for a setup it no longer knows (it was restarted). As long is waited for the
    /// connection: iOS cut it while the user was in "Passwords".
    @ObservationIgnored var limit: Duration = .seconds(10)

    init(session: HomeSession) { self.session = session }

    /// The window opens anew: what went wrong before is no longer said.
    public func forgetProblem() { problem = nil }

    /// Starts a setup unless one is under way.
    public func begin() async {
        guard !busy, setup == nil else { return }
        busy = true
        defer { busy = false }
        problem = nil
        await fresh(nil)
    }

    /// Answers the setup with a code. true = it is on.
    public func confirm(_ code: String) async -> Bool {
        guard let setup, !busy else { return false }
        busy = true
        defer { busy = false }
        problem = nil
        do {
            switch TwoFactor.answer(try await ask(["type": "auth/setup_mfa", "flow_id": .string(setup.flowId), "user_input": .object(["code": .string(code)])])) {
            case .done: return isOn()
            case .form(_, wrongCode: true): problem = .wrong
            case .form, .failed: await fresh(.expired)
            }
        } catch {
            // no answer: the connection was gone, the answer got lost, or the setup is unknown after a restart
            do {
                if try await refresh() == .on { return isOn() }
                await fresh(.expired)
            } catch {
                problem = .unreachable
            }
        }
        return false
    }

    /// Switches off every module that is on (a code by message, too: "off" must mean the password alone is enough).
    public func turnOff() async throws {
        let user = try await ask(["type": "auth/current_user"])
        for m in user["mfa_modules"]?.array ?? [] where m["enabled"]?.bool == true {
            _ = try await ask(["type": "auth/depose_mfa", "mfa_module_id": m["id"] ?? .null])
        }
        try await refresh()
    }

    /// Asks Home Assistant whether it is on (set up on another device meanwhile?). Throws when it does not answer.
    @discardableResult
    public func refresh() async throws -> TwoFactor.State {
        let state = TwoFactor.state(try await ask(["type": "auth/current_user"]))
        session?.setTwoFactor(state)
        return state
    }

    private func isOn() -> Bool {
        session?.setTwoFactor(.on)
        setup = nil
        return true
    }

    private func fresh(_ problem: Problem?) async {
        if let raw = try? await ask(["type": "auth/setup_mfa", "mfa_module_id": .string(TwoFactor.module)]), case .form(let new, _) = TwoFactor.answer(raw) {
            setup = new
            self.problem = problem
        } else {
            setup = nil
            self.problem = .unreachable
        }
    }

    private func ask(_ message: [String: JSONValue]) async throws -> JSONValue {
        guard let session else { throw HAError.notConnected }
        let end = ContinuousClock.now + limit
        while ContinuousClock.now < end {
            if case .connected = session.status { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        return try await session.client.command(message, timeout: limit)
    }
}
