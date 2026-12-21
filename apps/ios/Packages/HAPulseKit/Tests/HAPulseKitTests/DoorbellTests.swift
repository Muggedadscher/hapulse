import Foundation
import Testing
@testable import HAPulseKit

/// The doorbell rules against the web's core (`Fixtures/doorbell.json`).
@Suite struct DoorbellTests {
    let g: JSONValue

    init() throws { g = try Golden.load("doorbell", as: JSONValue.self) }

    private static func entity(_ v: JSONValue?) -> HAEntity? {
        guard let v, v != .null else { return nil }
        return SecurityTests.entity(v)
    }

    @Test func findsTheDoorbells() throws {
        let homes = try #require(g["homes"]?.array)
        #expect(homes.count == 120)
        for (i, h) in homes.enumerated() {
            let entities = (h["entities"]?.array ?? []).compactMap { Self.entity($0) }
            let r = h["registries"] ?? .null
            let registries = r == .null ? nil : Registries(areas: r["areas"] ?? .array([]), devices: r["devices"] ?? .array([]), entities: r["entities"] ?? .array([]))
            let cameras = (h["cameras"]?.array ?? []).map { (id: $0["id"]?.string ?? "", name: $0["name"]?.string ?? "") }
            let got = Doorbell.find(entities, registries, cameras: cameras, locale: Locale(identifier: "en-US"))
            let want = h["found"]?.array ?? []
            #expect(got.count == want.count, "home \(i)")
            for (a, b) in zip(got, want) {
                #expect(a.entityId == b["entityId"]?.string && a.name == b["name"]?.string, "home \(i): \(a)")
                #expect(a.area == b["area"]?.string && a.cameraId == b["cameraId"]?.string, "home \(i): \(a)")
                #expect(a.quickReplyEntity == b["quickReplyEntity"]?.string, "home \(i): \(a)")
            }
            for q in h["quick"]?.array ?? [] {
                let e = entities.first { $0.entityId == q["id"]?.string }
                #expect(Doorbell.quickReplyOptions(e) == (q["options"]?.array ?? []).compactMap(\.string), "home \(i)")
            }
        }
    }

    @Test func ringsLive() throws {
        let now = Doorbell.ms(ISO8601.parse("2026-06-15T09:41:00Z")!)
        for (i, c) in try #require(g["live"]?.array).enumerated() {
            let at = Doorbell.ringAt(previous: Self.entity(c["prev"]), next: Self.entity(c["next"]), now: now)
            #expect(at == c["at"]?.number.map { Int64($0) }, "case \(i): \(c["prev"]?["state"] ?? .null) → \(c["next"]?["state"] ?? .null)")
        }
    }

    @Test func ringsFromTheHistory() throws {
        for (i, c) in try #require(g["history"]?.array).enumerated() {
            let rings = Doorbell.rings(c["entityId"]?.string ?? "", history: c["rows"])
            #expect(rings == (c["rings"]?.array ?? []).compactMap { $0.number.map { Int64($0) } }, "case \(i)")
            let seen = Int64(c["seenAt"]?.number ?? -1)
            #expect(Doorbell.missed(rings, seenAt: seen) == (c["missed"]?.array ?? []).compactMap { $0.number.map { Int64($0) } }, "case \(i)")
        }
    }

    @Test func openOrUnlock() throws {
        for c in try #require(g["locks"]?.array) {
            let a = c["attributes"] ?? .null
            let lock = a == .null ? nil : HAEntity(entityId: "lock.door", state: "locked", attributes: a.object ?? [:], context: [:], lastChangedMs: 0, lastUpdatedMs: 0)
            #expect(Doorbell.openService(lock) == c["service"]?.string, "\(a)")
        }
    }
}
