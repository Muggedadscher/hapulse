import Foundation
import Testing
@testable import HAPulseKit

/// Two-factor sign-in: the rules against the web (`Fixtures/twofactor.json`), and setting it up on a Home Assistant that
/// answers like the real one (`DemoHA`).
@Suite struct TwoFactorTests {
    static let utc = TimeZone(identifier: "UTC")!

    @Test func rulesLikeTheWeb() throws {
        let g = try Golden.load("twofactor", as: JSONValue.self)
        for c in try #require(g["users"]?.array) {
            #expect(TwoFactor.state(c["user"] ?? .null).rawValue == c["state"]?.string, "\(c)")
        }
        for c in try #require(g["answers"]?.array) {
            let want = c["answer"]
            switch TwoFactor.answer(c["raw"] ?? .null) {
            case .form(let setup, let wrong):
                #expect(want?["kind"]?.string == "form")
                #expect(setup.flowId == want?["setup"]?["flowId"]?.string && setup.secret == want?["setup"]?["secret"]?.string)
                #expect(wrong == want?["wrongCode"]?.bool)
            case .done: #expect(want?["kind"]?.string == "done")
            case .failed: #expect(want?["kind"]?.string == "failed", "\(c)")
            }
        }
        for c in try #require(g["codes"]?.array) { #expect(TwoFactor.code(c["text"]?.string ?? "?") == c["code"]?.string) }
        for c in try #require(g["links"]?.array) {
            #expect(TwoFactor.link(secret: c["secret"]?.string ?? "", account: c["account"]?.string ?? "", host: c["host"]?.string ?? "") == c["link"]?.string)
        }
        for c in try #require(g["hosts"]?.array) { #expect(TwoFactor.host(URL(string: c["url"]?.string ?? "")) == c["host"]?.string) }
        #expect(TwoFactor.host(nil) == "")
        for c in try #require(g["days"]?.array) {
            let at = try #require(ISO8601.parse(c["at"]?.string ?? ""))
            #expect(TwoFactor.localDay(at, Self.utc) == c["day"]?.string)
            for (state, row) in zip([TwoFactor.State.on, .off, .unavailable, nil], try #require(c["due"]?.array)) {
                for (asked, due) in zip([nil, "2026-12-26", "2026-12-27"], row.array ?? []) {
                    #expect(TwoFactor.askDue(state, askedOn: asked, now: at, zone: Self.utc) == due.bool)
                }
            }
        }
    }

    @Test func knowsTheCodesOfASecret() throws {
        let g = try Golden.load("twofactor", as: JSONValue.self)
        #expect(TwoFactor.totp("GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ", step: 1) == "287082") // RFC 6238, appendix B
        for c in try #require(g["totp"]?.array) {
            #expect(TwoFactor.totp(c["secret"]?.string ?? "?", step: Int(c["step"]?.number ?? -1)) == c["code"]?.string, "\(c)")
        }
        for c in try #require(g["late"]?.array) {
            let now = Date(timeIntervalSince1970: (c["now"]?.number ?? 0) / 1000)
            #expect(TwoFactor.lateCodes(c["typed"]?.string ?? "?", secret: c["secret"]?.string ?? "", now: now) == c["tries"]?.array?.compactMap(\.string), "\(c)")
        }
    }

    @Test func remindsOncePerDayAndUser() throws {
        let name = "twofactor.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let r = TwoFactorReminder(defaults: defaults), now = Date()
        let papa = HAUser(id: "a", name: "A", isAdmin: false, isOwner: false, twoFactor: .off)
        #expect(r.due(papa, now: now) && !r.due(nil, now: now))
        r.asked(papa, now: now)
        #expect(!r.due(papa, now: now) && r.due(papa, now: now.addingTimeInterval(36 * 3600)))
        r.askAgain(papa)
        #expect(r.due(papa, now: now))
        #expect(r.due(HAUser(id: "b", name: "B", isAdmin: false, isOwner: false, twoFactor: .off), now: now))
    }

    @MainActor private func session(_ on: Bool?) async throws -> (HomeSession, DemoHA) {
        let ha = DemoHA(home: try DemoHome.load(), twoFactor: on)
        let s = HomeSession(client: try HAClient(baseURL: URL(string: "https://demo.invalid")!, transport: ha, token: { DemoHA.token }))
        await s.start()
        try await eventuallyMain("user") { s.user != nil }
        s.twoFactor.limit = .milliseconds(400)
        return (s, ha)
    }

    @Test @MainActor func setsItUpAndSwitchesItOff() async throws {
        let (s, _) = try await session(false)
        #expect(s.user?.twoFactor == .off)
        let f = s.twoFactor
        await f.begin()
        let first = try #require(f.setup)
        // the window closed and opened again: the code saved in "Passwords" stays the right one
        await f.begin()
        #expect(f.setup == first)
        #expect(await f.confirm(DemoHA.wrongCode) == false)
        #expect(f.problem == .wrong && f.setup == first && !f.busy)
        #expect(await f.confirm("482913"))
        #expect(f.problem == nil && f.setup == nil && s.user?.twoFactor == .on)
        try await f.turnOff()
        #expect(s.user?.twoFactor == .off)
        await s.stop()
    }

    /// Home Assistant's setup takes only the code of this moment; the one copied half a minute ago is as good.
    @Test @MainActor func aCodeThatJustRanOutCounts() async throws {
        let (s, ha) = try await session(false)
        let f = s.twoFactor, now = Date(timeIntervalSince1970: 1_798_000_000), step = 1_798_000_000 / 30
        f.now = { now }
        await f.begin()
        let secret = try #require(f.setup?.secret)
        await ha.acceptOnly(TwoFactor.totp(secret, step: step))
        #expect(await f.confirm(TwoFactor.totp(secret, step: step - 9)) == false)
        #expect(f.problem == .wrong && f.setup?.secret == secret)
        #expect(await f.confirm(TwoFactor.totp(secret, step: step - 2)))
        #expect(s.user?.twoFactor == .on)
        await s.stop()
    }

    @Test @MainActor func aForgottenSetupStartsAnew() async throws {
        let (s, ha) = try await session(false)
        let f = s.twoFactor
        await f.begin()
        let first = try #require(f.setup)
        await ha.forgetTwoFactorSetup()
        #expect(await f.confirm("482913") == false)
        #expect(f.problem == .expired && f.setup != nil && f.setup != first)
        #expect(await f.confirm("482913"))
        await s.stop()
    }

    @Test @MainActor func aLostStartSaysSo() async throws {
        let (s, ha) = try await session(false)
        await ha.loseAnswers("auth/setup_mfa")
        await s.twoFactor.begin()
        #expect(s.twoFactor.setup == nil && s.twoFactor.problem == .unreachable && !s.twoFactor.busy)
        await s.twoFactor.begin()
        #expect(s.twoFactor.setup != nil && s.twoFactor.problem == nil)
        await s.stop()
    }

    /// Coming back from "Passwords" the app connects again; the code typed meanwhile waits for that.
    @Test @MainActor func waitsForTheConnection() async throws {
        let (s, _) = try await session(false)
        s.twoFactor.limit = .seconds(5)
        await s.twoFactor.begin()
        await s.stop()
        async let on = s.twoFactor.confirm("482913")
        try await Task.sleep(for: .milliseconds(150))
        await s.start()
        #expect(await on)
        await s.stop()
    }

    @Test @MainActor func aHomeWithoutItOffersNothing() async throws {
        let (s, _) = try await session(nil)
        #expect(s.user?.twoFactor == .unavailable)
        await s.stop()
    }
}
