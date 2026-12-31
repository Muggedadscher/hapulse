import Foundation
import Testing
@testable import HAPulseKit

@MainActor
@Suite(.serialized)
struct AppControllerTests {
    let hass = URL(string: "https://ha.example:8123")!

    func make(_ ha: FakeHA, store: MemoryTokenStore = MemoryTokenStore(), server: FakeTokenServer = FakeTokenServer(),
              mayReach: @escaping @MainActor (URL) async -> Bool = { _ in true }) -> AppController {
        var o = HAClient.Options()
        o.retryDelays = [.milliseconds(10)]
        o.pingInterval = .seconds(3600)
        return AppController(auth: HAAuth(http: server, store: store), transport: ha, clientOptions: o, mayReach: mayReach)
    }

    func connected(_ app: AppController) async -> Bool {
        guard let c = app.session?.client else { return false }
        if case .connected = await c.status { return true }
        return false
    }

    @Test func addressesLikeTheUserTypesThem() {
        #expect(HAURL.normalize("  https://ha.example:8123/  ")?.absoluteString == "https://ha.example:8123")
        #expect(HAURL.normalize("homeassistant.local:8123")?.absoluteString == "http://homeassistant.local:8123")
        #expect(HAURL.normalize("192.168.2.10:8123")?.absoluteString == "http://192.168.2.10:8123")
        #expect(HAURL.normalize("abc.ui.nabu.casa")?.absoluteString == "https://abc.ui.nabu.casa")
        #expect(HAURL.normalize("ha.example.de/ha")?.absoluteString == "https://ha.example.de/ha")
        #expect(HAURL.normalize("") == nil)
        #expect(HAURL.normalize("ftp://x.de") == nil)
        #expect(HAURL.normalize("https://") == nil)
    }

    /// To the background while a call still waits: the connection stays until the answer is there, then it closes.
    @Test func backgroundWaitsForRunningCalls() async throws {
        let ha = FakeHA()
        let app = make(ha)
        await app.launch()
        await app.signInWithToken(address: hass.absoluteString, token: "good")
        try await eventuallyMainAsync("connected") { await connected(app) }
        let s = try #require(app.session)
        await ha.setHold(true)
        let open = Task { try await s.call("cover", "open_cover") }
        try await eventuallyMain("sent") { s.running == 1 }
        let pause = Task { await app.pause() }
        try await Task.sleep(for: .milliseconds(250))
        #expect(await connected(app))
        await ha.answerHeld()
        _ = try await open.value
        await pause.value
        #expect(await !connected(app))
        // back before the end: the connection stays
        await app.resume()
        try await eventuallyMainAsync("connected again") { await connected(app) }
        await ha.setHold(true)
        let lock = Task { try await s.call("lock", "lock") }
        try await eventuallyMain("sent") { s.running == 1 }
        let second = Task { await app.pause() }
        try await Task.sleep(for: .milliseconds(150))
        await app.resume()
        await second.value
        #expect(await connected(app))
        await ha.answerHeld()
        _ = try await lock.value
        // nothing under way: at once; a call without an answer holds it only for the limit
        await ha.setHold(true)
        let lost = Task { try await s.call("lock", "lock") }
        try await eventuallyMain("sent") { s.running == 1 }
        await app.pause(limit: .milliseconds(200))
        #expect(await !connected(app))
        await #expect(throws: HAError.notConnected) { _ = try await lost.value }
        await app.signOut()
    }

    @Test func signInWithTheHomeAssistantPage() async throws {
        let ha = FakeHA()
        await ha.setToken("A1")
        let store = MemoryTokenStore()
        let app = make(ha, store: store)
        await app.launch()
        #expect(app.phase == .signedOut)
        #expect(await app.beginSignIn(address: " ") == nil)
        #expect(app.problem == .missingURL)
        app.clearProblem() // the user types on
        #expect(app.problem == nil)
        // the page before asks the same, without beginning anything
        #expect(!app.accepts(address: " "))
        #expect(app.problem == .missingURL)
        #expect(app.accepts(address: "ha.example:8123"))
        #expect(app.problem == nil && !app.busy)
        let page = try #require(await app.beginSignIn(address: "https://ha.example:8123/"))
        #expect(app.busy)
        let state = try #require(URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "state" }?.value)
        // a callback of another sign-in is refused
        await app.finishSignIn(callback: URL(string: "hapulse://auth-callback?code=abc&state=nope")!)
        #expect(app.problem == .signInFailed)
        #expect(app.phase == .signedOut)
        _ = try #require(await app.beginSignIn(address: "https://ha.example:8123/"))
        let state2 = try #require(await app.pendingStateForTests())
        #expect(state2 != state)
        await app.finishSignIn(callback: URL(string: "hapulse://auth-callback?code=abc&state=\(state2)")!)
        #expect(app.phase == .signedIn)
        #expect(!app.busy)
        #expect(app.problem == nil)
        #expect(app.connection == .account && app.address == hass)
        try await eventuallyMainAsync("connected") { await connected(app) }
        #expect(try await store.load()?.hassURL == hass)

        // the next app start connects without a sign-in
        let again = make(ha, store: store)
        await again.launch()
        #expect(again.phase == .signedIn)
        #expect(again.connection == .account)
        try await eventuallyMainAsync("connected again") { await connected(again) }

        await app.signOut()
        #expect(app.phase == .signedOut)
        #expect(app.connection == nil && app.address == nil)
        #expect(try await store.load() == nil)
        await again.signOut()
    }

    /// A Keychain that cannot be read is this device's problem: the page does not blame Home Assistant, which was never asked.
    @Test func unreadableSignInDoesNotBlameHomeAssistant() async throws {
        struct Locked: HATokenStore {
            struct Failure: Error {}
            func load() async throws -> HATokens? { throw Failure() }
            func save(_ tokens: HATokens?) async throws {}
        }
        let app = AppController(auth: HAAuth(http: FakeTokenServer(), store: Locked()), transport: FakeHA())
        await app.launch(retry: .milliseconds(1))
        #expect(app.phase == .signedOut)
        #expect(app.problem == .storedUnreadable && app.problemWay == .page)
    }

    /// iOS's question for the local network stands before the sign-in page, not after the whole sign-in.
    @Test func localNetworkIsAskedBeforeTheSignInPage() async throws {
        let ha = FakeHA()
        let server = FakeTokenServer()
        @MainActor final class Phone { var allowed = false; var asked: [URL] = [] }
        let phone = Phone()
        let app = make(ha, server: server) { url in
            phone.asked.append(url)
            return phone.allowed
        }
        await app.launch()
        #expect(phone.asked.isEmpty)
        #expect(await app.beginSignIn(address: "https://ha.example:8123/") == nil)
        #expect(phone.asked == [hass])
        #expect(app.problem == .localNetwork && app.problemWay == .page)
        #expect(!app.busy)
        await app.signInWithToken(address: "https://ha.example:8123/", token: "good")
        #expect(app.problem == .localNetwork && app.problemWay == .token)
        #expect(!app.busy && app.phase == .signedOut)
        #expect(await server.calls.isEmpty)
        phone.allowed = true // switched on in the iOS settings
        #expect(await app.beginSignIn(address: "https://ha.example:8123/") != nil)
        #expect(app.problem == nil && app.busy)
        app.cancelSignIn()
        await app.signInWithToken(address: "https://ha.example:8123/", token: "good")
        #expect(app.phase == .signedIn)
        await app.signOut()
    }

    @Test func refusedTokenStaysOnSignIn() async throws {
        let ha = FakeHA()
        let store = MemoryTokenStore()
        let app = make(ha, store: store)
        await app.launch()
        await app.signInWithToken(address: "ha.example:8123", token: "  ")
        #expect(app.problem == .missingToken)
        #expect(app.problemWay == .token)
        await app.signInWithToken(address: "ha.example:8123", token: "wrong")
        #expect(app.phase == .signedOut)
        #expect(app.problem == .tokenRejected)
        #expect(app.problemWay == .token)
        #expect(app.session == nil)
        #expect(!app.busy)
        #expect(try await store.load() == nil)
        await app.signInWithToken(address: "ha.example:8123", token: "good")
        #expect(app.phase == .signedIn)
        #expect(app.problem == nil)
        #expect(app.connection == .token && app.tokenTail == "good")
        #expect(await connected(app))
        #expect(try await store.load()?.hassURL.absoluteString == "http://ha.example:8123")
        await app.signOut()
    }

    @Test func unreachableAddressStaysOnSignIn() async throws {
        let ha = FakeHA()
        await ha.setUnreachable(true)
        let store = MemoryTokenStore()
        let app = make(ha, store: store)
        await app.launch()
        await app.signInWithToken(address: "ha.typo.example", token: "good")
        #expect(app.phase == .signedOut)
        guard case .connection(let message)? = app.problem else {
            Issue.record("expected a connection problem, got \(String(describing: app.problem))")
            return
        }
        #expect(message.contains("Could not connect"))
        #expect(try await store.load() == nil)
    }

    @Test func secondSignInWhileOneRunsIsIgnored() async throws {
        let app = make(FakeHA())
        await app.launch()
        let first = await app.beginSignIn(address: "ha.example:8123")
        #expect(first != nil && app.busy && app.running == .page)
        #expect(await app.beginSignIn(address: "other.example") == nil)
        #expect(app.problem == nil)
        await app.startDemo()
        #expect(app.phase == .signedOut) // the demo waits too
        app.cancelSignIn()
        #expect(!app.busy)
        await app.finishSignIn(callback: URL(string: "hapulse://auth-callback?code=abc&state=x")!)
        #expect(!app.busy)
    }

    @Test func oneRefusedAccessTokenIsRefreshedOnce() async throws {
        let ha = FakeHA()
        await ha.setToken("A1") // the server only takes the refreshed token
        let store = MemoryTokenStore(HATokens(hassURL: hass, clientID: HAAuth.defaultClientID, accessToken: "old",
                                              refreshToken: "R", expires: Date().addingTimeInterval(1800)))
        let app = make(ha, store: store)
        await app.launch()
        try await eventuallyMainAsync("connected after refresh") { await connected(app) }
        #expect(app.phase == .signedIn)
        #expect(try await store.load()?.accessToken == "A1")
        await app.signOut()
    }

    @Test func demoNeedsNoSignIn() async throws {
        let store = MemoryTokenStore()
        let app = make(FakeHA(), store: store)
        await app.launch()
        await app.startDemo()
        #expect(app.isDemo)
        #expect(app.phase == .signedIn)
        #expect(app.connection == .demo && app.address == nil)
        try await eventuallyMain("demo loaded") { app.session?.loaded == true }
        await app.signOut()
        #expect(app.phase == .signedOut)
        #expect(!app.isDemo)
        #expect(app.session == nil)
    }

    @Test func launchOnceForAllWindows() async throws {
        let app = make(FakeHA())
        await app.launchIfNeeded(demo: true)
        let first = try #require(app.session)
        #expect(app.isDemo)
        // a second window asks again: same session, no second connection
        await app.launchIfNeeded(demo: true)
        await app.launchIfNeeded()
        #expect(app.session === first)
        #expect(app.phase == .signedIn)
        await app.signOut()
    }

    @Test func brokenDemoShowsTheSignInPage() async {
        struct Broken: Error {}
        var o = HAClient.Options()
        o.pingInterval = .seconds(3600)
        let app = AppController(auth: HAAuth(http: FakeTokenServer(), store: MemoryTokenStore()), transport: FakeHA(), clientOptions: o,
                                makeDemo: { throw Broken() })
        await app.launchIfNeeded(demo: true)
        #expect(app.phase == .signedOut)
        #expect(app.problem == .generic)
    }

    @Test func aLastCallBeforeSigningOut() async throws {
        let ha = FakeHA()
        let store = MemoryTokenStore(HATokens(hassURL: URL(string: "http://ha.test:8123")!, clientID: "", accessToken: "LLAT-1234", refreshToken: nil, expires: .distantFuture))
        await ha.setToken("LLAT-1234")
        let app = make(ha, store: store)
        await app.launch()
        let access = try await app.savedAccess()
        #expect(access.home.absoluteString == "http://ha.test:8123" && access.token == "LLAT-1234")
        var asked: String?
        app.beforeSignOut = { asked = try? await app.savedAccess().token }
        await app.signOut()
        #expect(asked == "LLAT-1234" && app.phase == .signedOut)
        await #expect(throws: (any Error).self) { try await app.savedAccess() }

        // a server that never answers holds nobody
        try await store.save(HATokens(hassURL: URL(string: "http://ha.test:8123")!, clientID: "", accessToken: "LLAT-1234", refreshToken: nil, expires: .distantFuture))
        await app.launch()
        app.beforeSignOutLimit = .milliseconds(100)
        app.beforeSignOut = { try? await Task.sleep(for: .seconds(60)) }
        let began = ContinuousClock.now
        await app.signOut()
        #expect(app.phase == .signedOut && ContinuousClock.now - began < .seconds(20))
    }
}
