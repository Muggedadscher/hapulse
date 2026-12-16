import Testing
@testable import HAPulseKit

/// The attribute list of the detail, rule by rule as in the web's `EntityDetailModal`.
@Suite struct EntityAttributesTests {
    private func entity(_ a: [String: JSONValue]) -> HAEntity {
        HAEntity(entityId: "light.x", state: "on", attributes: a, context: [:], lastChangedMs: 0, lastUpdatedMs: 0)
    }

    @Test func leavesOutWhatTheWebLeavesOut() {
        let e = entity(["friendly_name": "X", "icon": "mdi:x", "entity_picture": "/x", "supported_features": 4, "attribution": "x",
                        "hidden_by": .null, "assumed_state": true, "editable": true, "restored": true, "entity_id": ["light.a"],
                        "_private": 1, "brightness": 128])
        #expect(EntityAttributes.rows(e, Localizer(locale: .de)).map(\.key) == ["brightness"])
    }

    @Test func titlesAndValues() {
        let e = entity(["current_temperature": 21.456, "min_mireds": 153, "modes": ["auto", 1.5], "none": .null, "empty": [],
                        "nested": ["b": 1, "a": "/x"], "on": true, "big": 1_234_567])
        func value(_ locale: AppLocale, _ key: String) -> String? {
            EntityAttributes.rows(e, Localizer(locale: locale)).first { $0.key == key }?.value
        }
        #expect(EntityAttributes.rows(e, Localizer(locale: .de)).first { $0.key == "current_temperature" }?.title == "Current temperature")
        #expect(value(.de, "current_temperature") == "21,46" && value(.en, "current_temperature") == "21.46")
        #expect(value(.de, "min_mireds") == "153" && value(.de, "big") == "1234567")
        #expect(value(.de, "modes") == "auto, 1,5")
        #expect(value(.de, "none") == "—" && value(.de, "empty") == "—" && value(.de, "on") == "true")
        #expect(value(.de, "nested") == #"{"a":"/x","b":1}"#)
        #expect(EntityAttributes.rows(e, Localizer(locale: .de)).map(\.key) == e.attributes.keys.sorted())
    }

    @Test func membersOfAGroup() {
        #expect(EntityAttributes.members(entity(["entity_id": ["light.a", 3, "light.b"]])) == ["light.a", "light.b"])
        #expect(EntityAttributes.members(entity(["entity_id": "light.a"])).isEmpty && EntityAttributes.members(entity([:])).isEmpty)
    }
}
