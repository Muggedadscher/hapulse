import Foundation
import Testing
@testable import HAPulseKit

/// The devices in the settings: what stands where, by which name, and what the search finds.
struct DeviceListTests {
    private func e(_ id: String, _ name: String? = nil) -> HAEntity {
        HAEntity(entityId: id, state: "on", attributes: name.map { ["friendly_name": .string($0)] } ?? [:], context: [:], lastChangedMs: 0, lastUpdatedMs: 0)
    }

    private func list() -> DeviceList {
        let entities = [e("light.b", "Übersee"), e("light.a", "Decke"), e("switch.p", "Shelly Plug S 3"), e("sensor.w"), e("scene.x", "Abend")]
        var settings = SettingsState()
        settings.applySnapshot(["customization": .object([
            "entityOverrides": .object(["switch.p": .object(["name": "Stehlampe"]), "light.a": .object(["name": "Decke"]), "light.b": .object(["icon": "x"])]),
            "hiddenEntities": ["light.b", "light.gone"], "favorites": ["switch.p", "light.gone"],
        ])])
        return DeviceList(rooms: [Room(id: "k", name: "Küche", entityIds: ["switch.p", "light.b", "light.a", "light.stateless"], domains: [:], domainOrder: [])],
                          entities: Dictionary(uniqueKeysWithValues: entities.map { ($0.entityId, $0) }), settings: settings, locale: Locale(identifier: "de"))
    }

    @Test func aRoomByNameWithoutWhatHasNoState() {
        let items = list().items(.room("k"))
        #expect(items.map(\.name) == ["Decke", "Stehlampe", "Übersee"])
        // the same name is no other one; an override without a name is none
        #expect(items.map(\.original) == [nil, "Shelly Plug S 3", nil])
        #expect(items.map(\.hidden) == [false, false, true] && items.map(\.favorite) == [false, true, false])
        #expect(list().items(.room("gone")).isEmpty)
    }

    @Test func theRestAndTheLists() {
        #expect(list().items(.noRoom).map(\.id) == ["scene.x", "sensor.w"])
        #expect(list().items(.hidden).map(\.id) == ["light.b"] && list().count(.hidden) == 1)
        #expect(list().items(.favorites).map(\.id) == ["switch.p"] && list().count(.noRoom) == 2)
    }

    @Test func searchReadsBothNamesAndTheId() {
        #expect(list().search("steh").map(\.id) == ["switch.p"])
        #expect(list().search("SHELLY").map(\.id) == ["switch.p"])
        #expect(list().search("ubersee").map(\.id) == ["light.b"])
        #expect(list().search("sensor.").map(\.id) == ["sensor.w"])
        #expect(list().search("  ").isEmpty && list().search("gibtsnicht").isEmpty)
        #expect(list().room(of: "light.a")?.id == "k" && list().room(of: "scene.x") == nil)
    }
}
