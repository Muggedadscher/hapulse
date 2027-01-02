import Foundation
import Testing
@testable import HAPulseKit

@Suite struct BatteryTrendTests {
    private static let monday = ISO8601.parse("2026-06-15T00:00:00Z")!

    /// Weeks up to the one of `monday`, one after the other; nil = a week without a value.
    private static func weeks(_ means: [Double?], spread: Double = 2) -> [BatteryTrend.Week] {
        means.enumerated().compactMap { i, mean in
            let start = monday.addingTimeInterval(Double(i - means.count + 1) * 7 * 86400)
            return mean.map { .init(start: start, end: start.addingTimeInterval(7 * 86400), mean: $0, min: $0 - spread / 2, max: $0 + spread / 2) }
        }
    }

    @Test func onlyAnUnusualDropIsReported() {
        // the week means of three real sensors
        let fast: [Double?] = [86, 86, 82, 77, 77, 75, 74, 73.5, 64, 64, 61.5, 58.2, 55, 53.9, 50]
        #expect(BatteryTrend.fastDrop(Self.weeks(fast)) == .init(points: 24, weeks: 8))
        #expect(BatteryTrend.fastDrop(Self.weeks([50, 50, 50, 48, 45, 43, 43, 43, 43, 43])) == nil)
        #expect(BatteryTrend.fastDrop(Self.weeks([33, 33, 32, 31, 31, 30, 29, 28, 28])) == nil)
        // changed five weeks ago: only what came after counts
        #expect(BatteryTrend.fastDrop(Self.weeks([20, 15, 10, 5, 100, 95, 90, 84, 80])) == .init(points: 20, weeks: 4))
        #expect(BatteryTrend.fastDrop(Self.weeks([40, 30, 20, 10, 5, 100, 90, 80])) == nil)
        // a phone goes up and down within the week
        #expect(BatteryTrend.fastDrop(Self.weeks([80, 76, 72, 68, 64, 60, 56, 52, 48], spread: 70)) == nil)
        #expect(BatteryTrend.fastDrop([]) == nil)
        // silent for three weeks: how long the drop took is not known
        #expect(BatteryTrend.fastDrop(Self.weeks([90, 88, 86, nil, nil, nil, 60, 58, 56])) == nil)
    }

    @Test func words() {
        let drop = BatteryTrend.Drop(points: 24, weeks: 8)
        #expect(drop.text(Localizer(locale: .de)) == "−24\u{00A0}% in 8 Wochen")
        #expect(drop.text(Localizer(locale: .en)) == "−24% in 8 weeks")
        #expect(drop.longText(Localizer(locale: .de)) == "24 Prozentpunkte weniger als vor 8 Wochen")
    }

    /// The demo home: the sensors come with a week each, the hallway's empties fast; one without a value has no weeks.
    @MainActor
    @Test func readFromHomeAssistant() async throws {
        let session = try HomeSession.demo(.de, system: "on")
        await session.start()
        for _ in 0..<200 where !session.loaded { try await Task.sleep(for: .milliseconds(20)) }
        let store = BatteryTrendStore()
        #expect(await store.load(session, ids: ["sensor.hallway_motion_battery", "sensor.bedroom_sensor_battery", "sensor.demo_motion_battery"]))
        #expect(store.loaded)
        let weeks = try #require(store.weeks["sensor.hallway_motion_battery"])
        #expect((26...28).contains(weeks.count) && weeks.last?.mean == 24)
        #expect(store.drop("sensor.hallway_motion_battery") == .init(points: 24, weeks: 8))
        #expect(store.drop("sensor.bedroom_sensor_battery") == nil)
        #expect(store.weeks["sensor.demo_motion_battery"] == nil)
        await session.stop()
        #expect(await store.load(session, ids: ["sensor.bedroom_sensor_battery"]) == false)
        #expect(store.weeks.count == 2, "what was read stays")
    }

    @Test func aDemoHomeWithFewChanges() throws {
        for count in [0, 2] {
            let home = try DemoHome.load().localized(.de).withSystem().withChanges(count)
            let entities = home.entities.map { id, e in
                HAEntity(entityId: id, state: e["state"]?.string ?? "", attributes: e["attributes"]?.object ?? [:], context: [:], lastChangedMs: 0, lastUpdatedMs: 0)
            }
            #expect(RecentActivity.list(entities, Localizer(locale: .de), .init(), limit: 20).count == count)
        }
    }

    @Test func theDemoHomeOfTheSystemPage() throws {
        let home = try DemoHome.load().localized(.de).withSystem(busy: true)
        let r = Registries(areas: home.registries["areas"] ?? .null, devices: home.registries["devices"] ?? .null, entities: home.registries["entities"] ?? .null)
        let entities = Dictionary(uniqueKeysWithValues: home.entities.map { id, e in
            (id, HAEntity(entityId: id, state: e["state"]?.string ?? "", attributes: e["attributes"]?.object ?? [:], context: [:], lastChangedMs: 0, lastUpdatedMs: 0))
        })
        #expect(SystemPage.tafel(entities, r).level == .warning)
        let batteries = SystemPage.batteries(entities, r)
        #expect(batteries.filter(\.isLow).count == 2 && batteries.filter { $0.charge == nil }.count == 2)
        #expect(batteries.first?.name == "Klimasensor Bad")
        let out = SystemPage.unavailable(entities, r)
        #expect(out.rooms.map(\.name) == ["Büro"] && out.devicesOut == 1)
        #expect(out.partly.map { "\($0.device.name) \($0.down)/\($0.total)" } == ["Bewegungsmelder Küche 1/3"])
        #expect(out.elsewhere.map(\.platform) == ["demo_car"])
        // each kind of device has its symbol
        let devices = Dictionary(uniqueKeysWithValues: Devices.build(r, entity: { entities[$0] }).map { ($0.id, $0) })
        func symbol(_ id: String) -> String? { devices[id].map { DeviceLook.symbol($0) { entities[$0] } } }
        #expect(["dev_demo_window", "dev_demo_motion", "dev_demo_tablet", "dev_demo_climate", "dev_ha_lock", "dev_lr_tv", "dev_ha_door"].map(symbol)
            == ["grid-2x2", "person-standing", "tablet", "droplets", "lock", "tv", "door-closed"])
    }
}
