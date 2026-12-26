import Foundation
import Testing
@testable import HAPulseKit

/// Waiting for iOS's question about the local network. The question itself exists only on a real device.
@MainActor
struct LocalNetworkTests {
    let url = URL(string: "http://192.0.2.10:8123")!

    /// iOS: what an attempt gets, and whether its question stands on the screen.
    actor Phone {
        private(set) var attempts = 0
        private var answer: LocalNetworkAnswer
        init(_ answer: LocalNetworkAnswer) { self.answer = answer }
        func set(_ a: LocalNetworkAnswer) { answer = a }
        func attempt() -> LocalNetworkAnswer {
            attempts += 1
            return answer
        }
    }

    @MainActor final class Screen { var question = false }

    func gate(_ phone: Phone, _ screen: Screen) -> LocalNetworkGate {
        var g = LocalNetworkGate(attempt: { _ in await phone.attempt() }, active: { !screen.question })
        g.interval = .milliseconds(10)
        g.patience = .milliseconds(150)
        return g
    }

    @Test func reachedAtOnce() async {
        let phone = Phone(.reached)
        #expect(await gate(phone, Screen()).mayReach(url))
        #expect(await phone.attempts == 1)
    }

    /// The question stays open longer than the patience; "Allow" lets the sign-in go on.
    @Test(arguments: [LocalNetworkAnswer.blocked, .unclear])
    func waitsForTheAnswer(first: LocalNetworkAnswer) async throws {
        let phone = Phone(first), screen = Screen()
        screen.question = true
        var done: Bool?
        let run = Task { done = await gate(phone, screen).mayReach(url) }
        try await Task.sleep(for: .milliseconds(400))
        #expect(done == nil)
        await phone.set(.reached)
        screen.question = false
        await run.value
        #expect(done == true)
    }

    @Test func refused() async throws {
        let phone = Phone(.blocked), screen = Screen()
        screen.question = true
        var done: Bool?
        let run = Task { done = await gate(phone, screen).mayReach(url) }
        try await Task.sleep(for: .milliseconds(50))
        screen.question = false
        await run.value
        #expect(done == false)
        // the next try: no question any more, the answer stands
        #expect(await !gate(phone, screen).mayReach(url))
    }

    /// A wrong address is not a matter of the permission: the sign-in goes on and says so itself.
    @Test func wrongAddressPasses() async {
        let phone = Phone(.unclear)
        #expect(await gate(phone, Screen()).mayReach(url))
        #expect(await phone.attempts == 1)
    }
}
