import Foundation
import Testing
@testable import HAPulseKit

/// The homes the sign-in page offers: the list against the web (`Fixtures/signinhomes.json`), and when it is asked for.
@MainActor
@Suite struct SignInHomesTests {
    @Test func readsTheListLikeTheWeb() throws {
        let cases = try #require(try Golden.load("signinhomes", as: JSONValue.self)["cases"]?.array)
        #expect(cases.count > 10)
        for c in cases {
            let want = (c["homes"]?.array ?? []).map { SignInHome(name: $0["name"]?.string ?? "?", url: $0["url"]?.string ?? "?") }
            #expect(SignInHomes.read(Data((c["text"]?.string ?? "").utf8)) == want, "\(c)")
        }
    }

    actor Server {
        var answers: [[SignInHome]]
        private(set) var asked = 0
        init(_ answers: [[SignInHome]]) { self.answers = answers }
        func next() -> [SignInHome] { asked += 1; return answers.isEmpty ? [] : answers.removeFirst() }
    }

    /// Without a network the page asks again when the app comes back; homes once found are not asked for twice.
    @Test func asksAgainUntilHomesAreThere() async {
        let home = SignInHome(name: "Zuhause", url: "https://ha.example.org")
        let server = Server([[], [home], []])
        let app = AppController(auth: HAAuth(http: FakeTokenServer(), store: MemoryTokenStore()), transport: FakeHA(),
                                findHomes: { await server.next() })
        #expect(app.homes == nil)
        await app.loadHomes()
        #expect(app.homes == [])
        await app.loadHomes()
        #expect(app.homes == [home])
        await app.loadHomes()
        #expect(app.homes == [home])
        #expect(await server.asked == 2)
    }
}
