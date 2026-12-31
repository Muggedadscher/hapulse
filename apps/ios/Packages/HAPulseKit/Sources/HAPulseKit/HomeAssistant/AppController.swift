import Foundation
import Observation

/// What the app shows: start, sign-in, or a connected (or demo) session. The SwiftUI layer only renders this and
/// opens the system sign-in window; every decision is here, so it is tested on Linux.
@MainActor
@Observable
public final class AppController {
    public enum Phase: Equatable, Sendable {
        /// reading the Keychain
        case starting
        case signedOut
        /// a session exists (`session`), connected or still connecting
        case signedIn
    }

    /// Why the sign-in page shows a message. The page turns it into text (`onboarding.*` keys of the web app).
    public enum Problem: Equatable, Sendable {
        case missingURL
        case missingToken
        /// the sign-in page or the code exchange failed
        case signInFailed
        /// Home Assistant refused the long-lived token
        case tokenRejected
        /// Home Assistant could not be reached (message for `onboarding.connectionError`)
        case connection(String)
        /// iOS keeps the app from the local network ("Local Network" is off for HAPulse)
        case localNetwork
        /// the stored sign-in cannot be read on this device (Keychain); Home Assistant was not asked at all
        case storedUnreadable
        /// something on this device failed (Keychain, demo data)
        case generic
        /// the same on the token way (the web's text names address and token)
        case tokenGeneric
    }

    /// The two ways to sign in: Home Assistant's own page, or a long-lived access token.
    public enum SignInWay: Equatable, Sendable { case page, token }

    /// How the open session is connected (the badge of the settings' connection card and the word on its button).
    public enum ConnectionKind: Equatable, Sendable { case demo, account, token }

    public private(set) var phase: Phase = .starting
    public private(set) var session: HomeSession?
    public private(set) var isDemo = false
    public private(set) var problem: Problem?
    /// the form the problem belongs to (the web shows it inside that form)
    public private(set) var problemWay: SignInWay = .page
    /// the sign-in that is running (its button shows the loading text)
    public private(set) var running: SignInWay?
    /// a sign-in step is running
    public var busy: Bool { running != nil }
    /// how the open session is connected; nil without a session
    public private(set) var connection: ConnectionKind?
    /// the Home Assistant address of the open session (nil in the demo)
    public private(set) var address: URL?
    /// the last four characters of the long-lived token in use (the settings show it masked, like the web)
    public private(set) var tokenTail: String?

    /// the homes to choose from on the sign-in page; nil while the HAPulse server is being asked, empty = type the address
    public private(set) var homes: [SignInHome]?

    private let auth: HAAuth
    /// this device's own tokens (Sentinel, Music Assistant)
    private let secrets: any DeviceSecretStore
    private let transport: any HATransport
    private let clientOptions: HAClient.Options
    private let makeDemo: @MainActor () throws -> HomeSession
    private let findHomes: @Sendable () async -> [SignInHome]
    /// Brings up iOS's question for the local network and waits for the answer (`LocalNetworkGate`).
    private let mayReach: @MainActor (URL) async -> Bool
    private var pendingURL: URL?
    private var watcher: Task<Void, Never>?
    private let log = Log("app")

    public init(auth: HAAuth, secrets: any DeviceSecretStore = MemorySecretStore(), transport: any HATransport, clientOptions: HAClient.Options = .init(),
                mayReach: @escaping @MainActor (URL) async -> Bool = { _ in true },
                findHomes: @escaping @Sendable () async -> [SignInHome] = { [] },
                makeDemo: @escaping @MainActor () throws -> HomeSession = { try HomeSession.demo(.en) }) {
        self.auth = auth
        self.secrets = secrets
        self.transport = transport
        self.clientOptions = clientOptions
        self.mayReach = mayReach
        self.makeDemo = makeDemo
        self.findHomes = findHomes
    }

    /// On app start: a stored sign-in connects right away, otherwise the sign-in page.
    public func launch(retry: Duration = .seconds(1)) async {
        for attempt in 0..<5 {
            do {
                if let t = try await auth.storedTokens() {
                    await open(t.hassURL)
                } else {
                    phase = .signedOut
                }
                return
            } catch {
                // the Keychain can be unreadable for a moment (before the first unlock); that is not "signed out"
                log.error("reading the stored sign-in failed (\(attempt + 1)/5): \(error)")
                try? await Task.sleep(for: retry)
            }
        }
        phase = .signedOut
        problem = .storedUnreadable
        problemWay = .page
    }

    /// Starts the app once, however many windows ask (each iPad window shows the same session): a stored sign-in or
    /// the sign-in page, or with `demo` the demo home (screenshot scenes).
    public func launchIfNeeded(demo: Bool = false) async {
        guard !launched else { return }
        launched = true
        if demo {
            await startDemo()
            if session == nil { phase = .signedOut }
        } else {
            await launch()
        }
    }

    private var launched = false

    // MARK: sign-in

    /// Asks for the homes to choose from, on every visit of the sign-in page and when the app comes back to it without any
    /// (there was no network yet). Homes once found stay when the server does not answer later.
    public func loadHomes() async {
        guard homes?.isEmpty ?? true else { return }
        let found = await findHomes()
        if homes?.isEmpty ?? true { homes = found }
    }

    /// First step of the sign-in with Home Assistant's page: the address the app opens in the system sign-in window,
    /// or nil (with `problem` set) when the typed address is no address or iOS keeps the app from the local network.
    /// nil without a problem while a sign-in runs. iOS's question for the local network comes here, before the page.
    public func beginSignIn(address: String) async -> URL? {
        guard !busy else { return nil }
        problem = nil
        problemWay = .page
        guard let hass = HAURL.normalize(address) else {
            problem = .missingURL
            return nil
        }
        running = .page
        guard await mayReach(hass) else {
            running = nil
            problem = .localNetwork
            return nil
        }
        guard let page = await auth.authorizeURL(hassURL: hass) else {
            running = nil
            problem = .missingURL
            return nil
        }
        pendingURL = hass
        return page
    }

    /// Before the page that explains the sign-in: is what was typed an address at all?
    public func accepts(address: String) -> Bool {
        guard !busy else { return false }
        problemWay = .page
        problem = HAURL.normalize(address) == nil ? .missingURL : nil
        return problem == nil
    }

    /// The user corrects what they typed: what was wrong with it no longer stands beside it.
    public func clearProblem() {
        guard !busy else { return }
        problem = nil
    }

    /// The sign-in window was closed without a result.
    public func cancelSignIn() {
        pendingURL = nil
        running = nil
    }

    /// The sign-in window failed (no network, certificate, …).
    public func signInWindowFailed(_ message: String) {
        pendingURL = nil
        running = nil
        problem = .connection(message)
    }

    /// Second step: the callback `hapulse://auth-callback?code=…` from the sign-in window. Stays on the sign-in page
    /// until Home Assistant has accepted the connection (or says why not), like the web.
    public func finishSignIn(callback: URL) async {
        defer { running = nil }
        guard let hass = pendingURL else { return }
        pendingURL = nil
        do {
            _ = try await auth.finish(callback: callback, hassURL: hass)
            log.info("signed in with the Home Assistant page")
        } catch let e as HAError {
            log.error("sign-in failed: \(e.code)")
            problem = .signInFailed // refused code, wrong answer, callback of another sign-in
            return
        } catch {
            log.error("sign-in failed: \(error)")
            problem = .connection(error.localizedDescription)
            return
        }
        await open(hass, verify: true)
    }

    /// The advanced way: address plus a long-lived access token. Kept only when Home Assistant accepts it.
    public func signInWithToken(address: String, token: String) async {
        guard !busy else { return }
        problem = nil
        problemWay = .token
        guard let hass = HAURL.normalize(address) else {
            problem = .missingURL
            return
        }
        let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else {
            problem = .missingToken
            return
        }
        running = .token
        defer { running = nil }
        guard await mayReach(hass) else {
            problem = .localNetwork
            return
        }
        do {
            _ = try await auth.useLongLivedToken(t, hassURL: hass)
        } catch {
            log.error("storing the token failed: \(error)")
            problem = .tokenGeneric
            return
        }
        await open(hass, verify: true)
    }

    /// The demo home, without any Home Assistant.
    public func startDemo() async {
        guard !busy else { return }
        problem = nil
        problemWay = .page
        do {
            let s = try makeDemo()
            await closeSession()
            install(s, demo: true, kind: .demo, address: nil)
            await s.start()
        } catch {
            log.error("demo failed to load: \(error)")
            problem = .generic
        }
    }

    /// What has to be done while the sign-in is still valid (the notification service forgets this device). It has 3 s:
    /// a server that does not answer does not keep anybody signed in.
    @ObservationIgnored public var beforeSignOut: (@MainActor () async -> Void)?
    var beforeSignOutLimit: Duration = .seconds(3)

    /// The stored sign-in for a call without a session: a button of a notification, pressed while the app is closed.
    public func savedAccess() async throws -> (home: URL, token: String) {
        let token = try await auth.accessToken()
        guard let stored = try await auth.storedTokens() else { throw HAError("signed_out", "signed out") }
        return (stored.hassURL, token)
    }

    public func signOut() async {
        if !isDemo, let work = beforeSignOut {
            var done = false
            let task = Task {
                await work()
                done = true
            }
            let end = ContinuousClock.now + beforeSignOutLimit
            while !done, ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(30)) }
            task.cancel()
        }
        await closeSession()
        problemWay = .page
        if !isDemo {
            if await !forgetSecrets() { problem = .generic }
            if await !auth.signOut() { problem = .generic }
        }
        isDemo = false
        phase = .signedOut
        log.info("signed out")
    }

    /// The next user or home on this device does not inherit the cameras.
    @discardableResult
    private func forgetSecrets() async -> Bool {
        for attempt in 1...3 {
            do { try await secrets.save(nil); return true } catch {
                log.error("removing the device's tokens failed (\(attempt)/3): \(error)")
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        return false
    }

    // MARK: foreground / background

    /// App in the background: close the connection (iOS would cut it anyway); subscriptions stay registered.
    /// Work still under way (`HomeSession.running`) may end first, at most `limit`; back in the foreground before
    /// that, the connection simply stays.
    /// A save of the battery's window or the setup of a heating plan gets up to `batteryLimit` (iOS gives an app about 30 s in the background).
    public func pause(limit: Duration = .seconds(10), batteryLimit: Duration = .seconds(25)) async {
        guard let session else { return }
        pauses += 1
        let mine = pauses
        let end = ContinuousClock.now + (session.batterySaving > 0 || session.settingUpHeating ? batteryLimit : limit)
        while session.running > 0, ContinuousClock.now < end, mine == pauses { try? await Task.sleep(for: .milliseconds(100)) }
        guard mine == pauses else { return }
        await session.stop()
    }

    private var pauses = 0

    /// Back in the foreground: reconnect.
    public func resume() async {
        pauses += 1
        await session?.start()
    }

    // MARK: internals

    /// The `state` of the sign-in page that is open (tests only).
    func pendingStateForTests() async -> String? { await auth.pendingState() }

    /// `verify`: a fresh sign-in. The sign-in page stays until the first answer of Home Assistant; a refusal or no
    /// connection forgets the new tokens and says why. Without it (app start with a stored sign-in) the session shows
    /// at once and connects in the background.
    private func open(_ hass: URL, verify: Bool = false) async {
        let client: HAClient
        do {
            let auth = self.auth
            client = try HAClient(baseURL: hass, transport: transport, token: { try await auth.accessToken() }, options: clientOptions)
        } catch {
            log.error("bad Home Assistant address")
            phase = .signedOut
            problem = .missingURL
            return
        }
        let s = HomeSession(client: client)
        s.secretStore = secrets
        await closeSession()
        if verify {
            await forgetSecrets() // a fresh sign-in, maybe somebody else's
        } else {
            // unreadable for a moment: the session works without them, a save reads them again
            do { s.deviceSecrets = try await secrets.load() ?? .init() } catch { log.error("reading the device's tokens failed: \(error)") }
        }
        // a long-lived token has no refresh token
        let stored = (try? await auth.storedTokens()) ?? nil
        let longLivedNow = stored.map { $0.refreshToken == nil } ?? false
        let kind: ConnectionKind = longLivedNow ? .token : .account
        let tail = longLivedNow ? stored.map { String($0.accessToken.suffix(4)) } : nil
        guard verify else {
            install(s, demo: false, kind: kind, address: hass, tokenTail: tail)
            await s.start()
            return
        }
        await s.start()
        let first = await Self.firstAnswer(client, timeout: verifyTimeout)
        switch first {
        case .connected:
            install(s, demo: false, kind: kind, address: hass, tokenTail: tail)
        case .authFailed:
            let longLived = ((try? await auth.storedTokens()) ?? nil).map { $0.refreshToken == nil } ?? false
            await s.close()
            await auth.signOut()
            phase = .signedOut
            problem = longLived ? .tokenRejected : .signInFailed
        case .disconnected(let reason):
            await s.close()
            await auth.signOut()
            phase = .signedOut
            problem = .connection(reason)
        case .idle, .connecting:
            await s.close()
            await auth.signOut()
            phase = .signedOut
            problem = .connection("timeout")
        }
    }

    /// How long a fresh sign-in waits for Home Assistant.
    var verifyTimeout: Duration = .seconds(20)

    /// The first status that answers the question "does this work": connected, refused or failed (or the last one
    /// seen when time runs out).
    private static func firstAnswer(_ client: HAClient, timeout: Duration) async -> HAConnectionStatus {
        await withTaskGroup(of: HAConnectionStatus?.self) { group in
            group.addTask {
                for await status in await client.statusUpdates() {
                    switch status {
                    case .connected, .authFailed, .disconnected: return status
                    case .idle, .connecting: continue
                    }
                }
                return nil
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first ?? .connecting
        }
    }

    private func install(_ s: HomeSession, demo: Bool, kind: ConnectionKind, address: URL?, tokenTail: String? = nil) {
        session = s
        isDemo = demo
        connection = kind
        self.address = address
        self.tokenTail = tokenTail
        phase = .signedIn
        let client = s.client
        let auth = self.auth
        watcher = Task { [weak self] in
            var retried = false
            for await status in await client.statusUpdates() {
                switch status {
                case .connected:
                    retried = false
                case .authFailed:
                    // one refused access token is not the end: refresh it once and connect again
                    if !retried, await auth.expireAccessToken() {
                        retried = true
                        self?.log.error("access token refused, refreshing once")
                        await client.start()
                        continue
                    }
                    await self?.refused()
                    return
                default:
                    break
                }
            }
        }
    }

    /// Home Assistant refused the sign-in for good: back to the sign-in page with a message.
    private func refused() async {
        let longLived = ((try? await auth.storedTokens()) ?? nil).map { $0.refreshToken == nil } ?? false
        await closeSession()
        await forgetSecrets()
        await auth.signOut() // a refused token is useless; a revoked refresh token is already gone
        isDemo = false
        phase = .signedOut
        problem = longLived ? .tokenRejected : .signInFailed
        problemWay = longLived ? .token : .page
        log.error("Home Assistant refused the sign-in")
    }

    private func closeSession() async {
        watcher?.cancel()
        watcher = nil
        connection = nil
        address = nil
        tokenTail = nil
        if let s = session {
            session = nil
            await s.close()
        }
    }
}
