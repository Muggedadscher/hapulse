import Foundation
import HAPulseKit
import Observation

/// The window "NVR-Verbindung" (web `NvrSetup.tsx` `useSetupForm`): an address and either the access token or a Scrypted
/// account, a test, saving. The password is only ever sent to the address on screen and kept nowhere.
@MainActor
@Observable
public final class SentinelSetupForm {
    public enum Mode: String, CaseIterable, Sendable { case token, login }
    public enum Step: Sendable { case login, probe }
    public enum Probe: Equatable, Sendable {
        case idle, busy, ok(cameras: Int), failed(status: Int, step: Step)
    }

    /// A pasted address that carries a token replaces the token field: a new one in a fresh address wins over the
    /// stored one the field started with.
    public var address: String {
        didSet {
            guard address != oldValue else { return }
            if let t = SentinelSetup.parse(address)?.token { token = t }
            touched()
        }
    }
    public var mode: Mode = .token { didSet { if mode != oldValue { touched() } } }
    public var token: String { didSet { if token != oldValue { touched() } } }
    public var user = "" { didSet { if user != oldValue { touched() } } }
    public var password = "" { didSet { if password != oldValue { touched() } } }
    public private(set) var probe: Probe = .idle
    public private(set) var saving = false

    /// Counts the changes of the fields: an answer to what is no longer on screen is dropped.
    @ObservationIgnored private var round = 0
    /// The token an account brought, for the fields as they are (saving after a test does not sign in again).
    @ObservationIgnored private var fetched: String?
    @ObservationIgnored private let http: any SentinelHTTP

    public init(address: String = "", token: String = "", http: any SentinelHTTP = URLSessionSentinelHTTP()) {
        self.address = address
        self.token = token
        self.http = http
    }

    private var parsed: SentinelSetup? { SentinelSetup.parse(address) }
    private var typedToken: String {
        let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? parsed?.token ?? "" : t
    }
    private var account: String { user.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Everything filled in: it can be tested and saved (without a test too, as in the web).
    public var complete: Bool {
        parsed != nil && (mode == .token ? !typedToken.isEmpty : !account.isEmpty && !password.isEmpty)
    }
    public var busy: Bool { probe == .busy || saving }

    private func touched() {
        round += 1
        fetched = nil
        probe = .idle
    }

    private func status(_ error: any Error) -> Int { (error as? SentinelHTTPError)?.status ?? 0 }

    /// The token for the fields as they are: the typed one, or the one the account brings.
    private func resolve(_ s: SentinelSetup) async throws -> String {
        if mode == .token { return typedToken }
        if let fetched { return fetched }
        return try await SentinelClient.exchangeToken(origin: s.origin, username: account, password: password, prefix: s.prefix, http: http)
    }

    public func test() async {
        guard complete, !busy, let s = parsed else { return }
        let mine = round
        probe = .busy
        var step = Step.login
        let out: Probe
        do {
            let t = try await resolve(s)
            guard mine == round else { return }
            if mode == .login { fetched = t }
            step = .probe
            let stats = try await SentinelClient(origin: s.origin, token: t, prefix: s.prefix, http: http).stats()
            out = .ok(cameras: stats.cameras)
        } catch {
            out = .failed(status: status(error), step: step)
        }
        if mine == round { probe = out }
    }

    /// `refused` = the account brought no token (`probe` says why); `dropped` = the fields changed meanwhile, or
    /// something is under way.
    public enum Saved: Sendable { case saved, notSaved, refused, dropped }

    /// `store` gets the address without a token and the token.
    public func save(_ store: @MainActor (_ address: String, _ token: String) async -> Bool) async -> Saved {
        guard complete, !busy, let s = parsed else { return .dropped }
        let mine = round
        saving = true
        defer { saving = false }
        let t: String
        do { t = try await resolve(s) } catch {
            guard mine == round else { return .dropped }
            probe = .failed(status: status(error), step: .login)
            return .refused
        }
        guard mine == round else { return .dropped }
        if mode == .login { fetched = t }
        guard await store(s.prefix.isEmpty ? s.origin : SentinelURL.publicBase(origin: s.origin, prefix: s.prefix), t) else { return .notSaved }
        password = ""
        return .saved
    }

    /// What went wrong in the test, in words under the row; nil = nothing did.
    public func problem(_ l: Localizer) -> String? {
        guard case .failed(let status, let step) = probe else { return nil }
        if step == .login {
            switch status {
            case 401: return l.t("glas.nvr.setup.loginFailed")
            case 403: return l.t("nvr.setup.loginDisabled")
            case 404: return l.t("nvr.setup.loginOld")
            case 429: return l.t("nvr.setup.loginBusy")
            default: break
            }
        }
        if status == 0 { return l.t("glas.nvr.unreachableApp") }
        if status == 401 || status == 403 { return l.t("nvr.error.unauthorized") }
        return l.t("nvr.setup.testHttp", ["status": .text(String(status))])
    }

    /// The test's result in one or two words, in the row itself.
    public func verdict(_ l: Localizer) -> String? {
        switch probe {
        case .idle, .busy: nil
        case .ok(let n): l.t("glas.nvr.setup.cameras", ["count": .number(Double(n))])
        case .failed(0, _): l.t("glas.nvr.setup.noAnswer")
        case .failed(401, _), .failed(403, _): l.t("glas.nvr.setup.refused")
        case .failed: l.t("glas.nvr.setup.failed")
        }
    }
}

/// The window "Kameras den Räumen zuordnen" (web `NvrCameraRoomsModal`): what is chosen until it is saved.
public struct SentinelRoomDraft: Equatable, Sendable {
    /// as stored when the window opened
    private let stored: [String: String?]
    private let areas: [(id: String, name: String)]
    /// only what this window changed
    public private(set) var changes: [String: String?] = [:]

    public static func == (a: Self, b: Self) -> Bool { a.stored == b.stored && a.changes == b.changes }

    public init(stored: [String: String?], areas: [(id: String, name: String)]) {
        self.stored = stored
        self.areas = areas
    }

    /// The camera's room; nil = none. One that no longer exists counts as none and stays stored until somebody chooses.
    public func room(_ camera: String) -> String? {
        guard let r = changes[camera] ?? stored[camera] ?? nil else { return nil }
        return areas.contains { $0.id == r } ? r : nil
    }

    public mutating func choose(_ room: String?, for camera: String) {
        // only a real change is one: back to what is stored takes it out again
        if room == (stored[camera] ?? nil) { changes[camera] = nil } else { changes[camera] = .some(room) }
    }

    /// Rooms by name for the cameras without one; true = found something.
    @discardableResult
    public mutating func suggest(_ cameras: [SentinelCamera]) -> Bool {
        var found = false
        for c in cameras where room(c.id) == nil {
            guard let r = SentinelRooms.suggestArea(for: c.name, areas: areas) else { continue }
            choose(r, for: c.id)
            found = true
        }
        return found
    }
}

extension SentinelRooms {
    /// `customization.nvrCameraRooms`: camera → area; nil = expressly none.
    public static func assigned(_ customization: JSONObject) -> [String: String?] {
        (customization["nvrCameraRooms"]?.object ?? [:]).mapValues { v in v.string.flatMap { $0.isEmpty ? nil : $0 } }
    }

    /// Cameras that should record and do not: offline or the recording hangs (the hint "Kamera nimmt nicht auf").
    public static func notRecording(_ cameras: [SentinelCamera]) -> [SentinelCamera] {
        cameras.filter { $0.recordingState == .offline || $0.recordingState == .stalled }
    }
}
