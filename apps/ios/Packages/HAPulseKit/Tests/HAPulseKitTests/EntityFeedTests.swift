import Foundation
import Testing
@testable import HAPulseKit

/// What Home Assistant reports reaches the views in bundles: at once after a pause, else with what follows.
struct EntityFeedTests {
    static func change(_ id: String, _ state: String) -> JSONValue {
        .object(["c": .object([id: .object(["+": .object(["s": .string(state), "lc": .number(1_798_190_000)])])])])
    }

    static let home: JSONValue = .object(["a": .object([
        "light.a": .object(["s": "off", "a": .object([:]), "c": "1", "lc": .number(1_798_100_000)]),
        "lock.a": .object(["s": "unlocked", "a": .object([:]), "c": "1", "lc": .number(1_798_100_000)]),
        "sensor.a": .object(["s": "1", "a": .object([:]), "c": "1", "lc": .number(1_798_100_000)]),
    ])])

    @Test func bundlesWhatComesInQuickSuccession() {
        var feed = EntityFeed()
        let start = ContinuousClock.now
        #expect(feed.take(Self.home, now: start) == start)
        feed.shown(at: start)
        // a reading waits longer than a switch; both hold the newest state at once
        let soon = start.advanced(by: .milliseconds(10))
        #expect(feed.take(Self.change("sensor.a", "2"), now: soon) == start.advanced(by: EntityFeed.calm))
        #expect(feed.take(Self.change("light.a", "on"), now: soon) == start.advanced(by: EntityFeed.prompt))
        #expect(feed.store["sensor.a"]?.state == "2")
        #expect(feed.store["light.a"]?.state == "on")
        // where every step counts nothing is left out
        feed.single = ["sensor.a"]
        #expect(feed.take(Self.change("sensor.a", "2.5"), now: soon) == soon)
        feed.single = []
        #expect(feed.take(Self.change("lock.a", "locked"), now: soon) == soon)
        // after a pause nothing waits
        let later = start.advanced(by: .seconds(2))
        #expect(feed.take(Self.change("light.a", "off"), now: later) == later)
        #expect(feed.take(Self.change("sensor.a", "3"), now: later) == later)
        // a new or a gone entity never waits
        #expect(feed.take(.object(["r": .array(["sensor.a"])]), now: soon) == soon)
        // nothing changed: nobody has to look
        #expect(feed.take(Self.change("light.unknown", "on"), now: later) == nil)
    }
}
