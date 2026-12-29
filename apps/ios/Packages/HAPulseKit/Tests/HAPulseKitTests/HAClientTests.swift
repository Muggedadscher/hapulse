import Foundation
import Testing
@testable import HAPulseKit

/// Collects values from @Sendable callbacks.
final class Bag<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [T] = []
    func add(_ v: T) { lock.lock(); items.append(v); lock.unlock() }
    var all: [T] { lock.lock(); defer { lock.unlock() }; return items }
}

/// The wait ends as soon as `check` holds; the bound only matters on a loaded runner (CI runs every suite in parallel,
/// and loading the whole demo house took over 3 s there).
func eventually(_ what: String = "", timeout: Duration = .seconds(15), _ check: () async -> Bool) async throws {
    let clock = ContinuousClock()
    let end = clock.now.advanced(by: timeout)
    var looks = 0
    while clock.now < end || looks < patience {
        looks += 1
        if await check() { return }
        try await Task.sleep(for: .milliseconds(5))
    }
    Issue.record("timed out waiting: \(what)")
}

@Suite(.serialized)
struct HAClientTests {
    /// - Parameter limit: how long an answer may take; room for a busy runner, a test that waits for the limit sets its own
    func makeClient(_ ha: FakeHA, token: String = "good", limit: Duration = .seconds(10)) throws -> HAClient {
        var o = HAClient.Options()
        o.retryDelays = [.milliseconds(10), .milliseconds(20)]
        o.commandTimeout = limit
        o.pingInterval = .seconds(3600)
        return try HAClient(baseURL: URL(string: "https://ha.example:8123/")!, transport: ha, token: { token }, options: o)
    }

    func connected(_ c: HAClient) async -> Bool {
        if case .connected = await c.status { return true }
        return false
    }

    @Test func websocketURL() {
        #expect(HAURL.websocket(URL(string: "https://ha.example:8123/")!)?.absoluteString == "wss://ha.example:8123/api/websocket")
        #expect(HAURL.websocket(URL(string: "http://192.168.2.10:8123")!)?.absoluteString == "ws://192.168.2.10:8123/api/websocket")
        #expect(HAURL.websocket(URL(string: "https://x.de/ha/?a=1")!)?.absoluteString == "wss://x.de/ha/api/websocket")
        #expect(HAURL.websocket(URL(string: "ftp://x.de")!) == nil)
    }

    @Test func signsInAndCallsServices() async throws {
        let ha = FakeHA()
        let c = try makeClient(ha)
        await c.start()
        try await eventually("connected") { await connected(c) }
        #expect(await c.haVersion == "2026.11.2")
        let r = try await c.callService("light", "turn_on", data: ["brightness": 128], target: ["entity_id": "light.kitchen"])
        #expect(r["context"]?["id"] == "c1")
        let sent = await ha.received.last
        #expect(sent?["service_data"]?["brightness"] == 128)
        #expect(sent?["target"]?["entity_id"] == "light.kitchen")
        await #expect(throws: HAError("service_not_found", "Service nope.x not found.")) {
            try await c.callService("nope", "x")
        }
        await #expect(throws: HAError.timeout) { try await c.command(["type": "slow"], timeout: .milliseconds(300)) }
        await c.stop()
    }

    @Test func wrongTokenStopsRetrying() async throws {
        let ha = FakeHA()
        let c = try makeClient(ha, token: "bad")
        await c.start()
        try await eventually("authFailed") {
            if case .authFailed = await c.status { return true }
            return false
        }
        try await Task.sleep(for: .milliseconds(80))
        #expect(await ha.connections == 1)
        await #expect(throws: HAError.notConnected) { try await c.command(["type": "ping"]) }
    }

    @Test func subscriptionsSurviveAReconnect() async throws {
        let ha = FakeHA()
        let c = try makeClient(ha)
        let events = Bag<JSONValue>()
        _ = try await c.subscribe(["type": "subscribe_entities"]) { events.add($0) }
        await c.start()
        try await eventually("subscribed") { await ha.subscriptions["subscribe_entities"] != nil }
        await ha.push("subscribe_entities", .object(["a": .object([:])]))
        try await eventually("first event") { events.all.count == 1 }

        await ha.dropCurrent()
        try await eventually("reconnected") { await ha.connections == 2 }
        try await eventually("subscribed again") { await ha.subscriptions["subscribe_entities"] != nil }
        try await eventually("connected") { await connected(c) }
        await ha.push("subscribe_entities", .object(["r": .array(["x.y"])]))
        try await eventually("second event") { events.all.count == 2 }
        #expect(events.all.last?["r"] == .array(["x.y"]))
        await c.stop()
    }

    @Test func aConnectAsksInOrderAndWithoutWaiting() async throws {
        let ha = FakeHA()
        let c = try makeClient(ha, limit: .seconds(1))
        // the first is never answered: the others must not wait for it
        for type in ["slow", "subscribe_entities", "subscribe_events", "persistent_notification/subscribe"] {
            try await c.subscribe(["type": .string(type)]) { _ in }
        }
        await c.start()
        try await eventually("all asked") { await ha.received.count == 5 }
        #expect(await ha.received.compactMap { $0["type"]?.string }
            == ["auth", "slow", "subscribe_entities", "subscribe_events", "persistent_notification/subscribe"])
        #expect(await ha.connections == 1)
        // one that stays without an answer starts the connection over
        try await eventually("anew") { await ha.connections == 2 }
        await c.stop()
    }

    @Test func idsNeverOvertakeEachOther() async throws {
        let ha = FakeHA()
        let c = try makeClient(ha)
        await c.start()
        try await eventually("connected") { await connected(c) }
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<200 { group.addTask { _ = try? await c.command(["type": "ping"]) } }
        }
        #expect(await ha.received.count == 201)
        #expect(await ha.reusedIds == 0)
        await c.stop()
    }

    /// Opens at once while the token is on its way; after a long wait the socket is a fresh one.
    @Test(arguments: [(limit: 5000, sockets: 1), (limit: 10, sockets: 2)])
    func opensWhileTheTokenIsRefreshed(limit: Int, sockets: Int) async throws {
        let ha = FakeHA()
        var o = HAClient.Options()
        o.unauthenticatedLimit = .milliseconds(limit)
        let gate = Mailbox()
        let c = try HAClient(baseURL: URL(string: "https://ha.example:8123/")!, transport: ha, token: { await gate.take() ?? "" }, options: o)
        await c.start()
        try await eventually("open") { await ha.connections == 1 }
        #expect(await ha.received.isEmpty)
        try await Task.sleep(for: .milliseconds(30))
        await gate.put("good")
        try await eventually("connected") { await connected(c) }
        #expect(await ha.connections == sockets)
        if sockets == 2 { #expect(await !ha.isOpen(1)) }
        await c.stop()
    }

    @Test func aFailedTokenLeavesNothingOpen() async throws {
        let ha = FakeHA()
        let c = try HAClient(baseURL: URL(string: "https://ha.example:8123/")!, transport: ha, token: { throw HAError.authInvalid })
        await c.start()
        try await eventually("refused") { if case .authFailed = await c.status { true } else { false } }
        #expect(await ha.connections == 1)
        #expect(await !ha.isOpen(1))
        await c.stop()
    }

    @Test func unsubscribeStopsEvents() async throws {
        let ha = FakeHA()
        let c = try makeClient(ha)
        await c.start()
        try await eventually("connected") { await connected(c) }
        let events = Bag<JSONValue>()
        let sub = try await c.subscribe(["type": "subscribe_events", "event_type": "state_changed"]) { events.add($0) }
        await ha.push("subscribe_events", .object(["n": 1]))
        try await eventually("event") { events.all.count == 1 }
        await c.unsubscribe(sub)
        #expect(await ha.subscriptions["subscribe_events"] == nil)
        #expect(await ha.received.last?["type"] == "unsubscribe_events")
        await c.stop()
    }

    @Test func missingPongReconnects() async throws {
        let ha = FakeHA()
        await ha.setAnswerPings(false)
        var o = HAClient.Options()
        o.retryDelays = [.milliseconds(10)]
        o.commandTimeout = .milliseconds(50)
        o.pingInterval = .milliseconds(30)
        let c = try HAClient(baseURL: URL(string: "http://ha.local:8123")!, transport: ha, token: { "good" }, options: o)
        let statuses = Bag<HAConnectionStatus>()
        let watch = Task { for await s in await c.statusUpdates() { statuses.add(s) } }
        await c.start()
        try await eventually("reconnect after missing pong") { await ha.connections >= 2 }
        #expect(statuses.all.contains { if case .disconnected = $0 { return true }; return false })
        await c.stop()
        watch.cancel()
    }

    @Test func stopDuringHandshakeLeavesNothingOpen() async throws {
        let ha = FakeHA()
        await ha.setSilent(true)
        let c = try makeClient(ha)
        await c.start()
        try await eventually("socket opened") { await ha.connections == 1 }
        await c.stop()
        #expect(await c.status == .idle)
        try await eventually("socket closed") { await !ha.isOpen(1) }
        try await Task.sleep(for: .milliseconds(60))
        #expect(await ha.connections == 1) // no retry after stop
        // a quick stop/start pair runs ONE loop
        await ha.setSilent(false)
        await c.start()
        await c.stop()
        await c.start()
        try await eventually("connected") { await connected(c) }
        try await Task.sleep(for: .milliseconds(60))
        let n = await ha.connections
        #expect(n <= 3)
        for k in 1..<n { #expect(await !ha.isOpen(k)) }
        await c.stop()
    }

    @Test func silentServerTimesOut() async throws {
        let ha = FakeHA()
        await ha.setSilent(true)
        var o = HAClient.Options()
        o.retryDelays = [.milliseconds(10)]
        o.handshakeTimeout = .milliseconds(50)
        let c = try HAClient(baseURL: URL(string: "https://ha.example:8123/")!, transport: ha, token: { "good" }, options: o)
        await c.start()
        try await eventually("retried") { await ha.connections >= 3 }
        await ha.setSilent(false)
        try await eventually("connected") { await connected(c) }
        await c.stop()
    }

    @Test func refusedSubscriptionAndBrokenFrameKeepTheConnection() async throws {
        let ha = FakeHA()
        let c = try makeClient(ha)
        let got = Bag<JSONValue>()
        try await c.subscribe(["type": "subscribe_nope"]) { _ in }
        try await c.subscribe(["type": "subscribe_entities"]) { got.add($0) }
        await c.start()
        try await eventually("subscribed") { await ha.subscriptions["subscribe_entities"] != nil }
        await ha.pushRaw("{not json")
        await ha.push("subscribe_entities", ["a": .object([:])])
        try await eventually("event after broken frame") { got.all.count == 1 }
        try await Task.sleep(for: .milliseconds(60))
        #expect(await ha.connections == 1)
        await c.stop()
    }
}

/// How often a wait looks at least, whatever the clock says: on a slow runner the whole suite shares the main actor, and
/// 15 s can pass before the code waited for had its turns. With an idle main actor these are over long before the time is.
let patience = 400

@MainActor
func eventuallyMain(_ what: String = "", timeout: Duration = .seconds(15), _ check: @MainActor () -> Bool) async throws {
    let clock = ContinuousClock()
    let end = clock.now.advanced(by: timeout)
    var looks = 0
    while clock.now < end || looks < patience {
        looks += 1
        if check() { return }
        try await Task.sleep(for: .milliseconds(5))
    }
    Issue.record("timed out waiting: \(what)")
}

@MainActor
func eventuallyMainAsync(_ what: String = "", timeout: Duration = .seconds(15), _ check: @MainActor () async -> Bool) async throws {
    let clock = ContinuousClock()
    let end = clock.now.advanced(by: timeout)
    var looks = 0
    while clock.now < end || looks < patience {
        looks += 1
        if await check() { return }
        try await Task.sleep(for: .milliseconds(5))
    }
    Issue.record("timed out waiting: \(what)")
}
