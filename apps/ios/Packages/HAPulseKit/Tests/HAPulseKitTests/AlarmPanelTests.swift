import Testing
@testable import HAPulseKit

/// The alarm card's rules, the cases of the web's `alarmLogic` and `AlarmPanelCard`.
struct AlarmPanelTests {
    static func panel(_ state: String, _ attributes: [String: JSONValue] = [:]) -> HAEntity {
        HAEntity(entityId: "alarm_control_panel.home", state: state, attributes: attributes, context: [:], lastChangedMs: 0, lastUpdatedMs: 0)
    }

    @Test func modesTheEntityOffers() {
        // without supported_features every mode, in the web's order
        #expect(Alarm.actions(Self.panel("disarmed")) == [.armHome, .armAway, .armNight, .armVacation, .disarm])
        // home + away (1 + 2): night and vacation fall away, disarming always stays
        #expect(Alarm.actions(Self.panel("disarmed", ["supported_features": .number(3)])) == [.armHome, .armAway, .disarm])
        #expect(Alarm.actions(Self.panel("disarmed", ["supported_features": .number(32)])) == [.armVacation, .disarm])
        #expect(Alarm.actions(Self.panel("disarmed", ["supported_features": .number(0)])) == [.disarm])
        // not a number (old integrations) → all
        #expect(Alarm.actions(Self.panel("disarmed", ["supported_features": .string("x")])).count == 5)
    }

    @Test func disabledButtons() {
        #expect(Alarm.isDisabled("disarmed", .disarm))
        #expect(!Alarm.isDisabled("disarmed", .armAway))
        #expect(Alarm.isDisabled("armed_away", .armAway))
        #expect(!Alarm.isDisabled("armed_away", .disarm))
        for state in ["unavailable", "unknown"] {
            #expect(Alarm.Action.allCases.allSatisfy { Alarm.isDisabled(state, $0) })
        }
        for state in ["arming", "pending"] {
            #expect(!Alarm.isDisabled(state, .disarm))
            #expect([Alarm.Action.armHome, .armAway, .armNight, .armVacation].allSatisfy { Alarm.isDisabled(state, $0) })
        }
        #expect(!Alarm.isDisabled("triggered", .disarm))
        #expect(!Alarm.isDisabled("triggered", .armHome))
    }

    /// The one row that stands out in the list, and that every symbol is there.
    @Test func theMarkedMode() {
        let all = Alarm.Action.allCases
        #expect(Alarm.marked("disarmed", all) == .disarm)
        #expect(Alarm.marked("armed_away", all) == .armAway)
        #expect(Alarm.marked("armed_vacation", all) == .armVacation)
        for state in ["arming", "pending", "triggered"] { #expect(Alarm.marked(state, all) == .disarm) }
        for state in ["unavailable", "unknown", "armed_custom_bypass", ""] { #expect(Alarm.marked(state, all) == nil) }
        // in a mode the panel does not offer
        #expect(Alarm.marked("armed_night", [.armAway, .disarm]) == nil)
        #expect(all.allSatisfy { IconLibrary.icon($0.icon) != nil })
    }

    @Test func theDemosAlarmStates() throws {
        let home = try DemoHome.load()
        #expect(home.withAlarm("arming").entities["alarm_control_panel.home"]?["state"]?.string == "arming")
        let two = home.withAlarm("two").entities
        #expect(two["alarm_control_panel.home"]?["state"]?.string == "triggered")
        #expect(two["alarm_control_panel.garage"]?["state"]?.string == "disarmed")
        #expect(two["alarm_control_panel.garage"]?["attributes"]?["friendly_name"]?.string == "Garage")
        #expect(home.entities["alarm_control_panel.garage"] == nil)
    }

    @Test func servicesCodeAndLook() {
        #expect(Alarm.Action.armNight.service == "alarm_arm_night")
        #expect(Alarm.Action.disarm.service == "alarm_disarm")
        #expect(Alarm.Action.armVacation.targetState == "armed_vacation")
        #expect(Alarm.needsCode(Self.panel("disarmed", ["code_format": .string("number")])))
        #expect(!Alarm.needsCode(Self.panel("disarmed", ["code_format": .string("")])))
        #expect(!Alarm.needsCode(Self.panel("disarmed", ["code_format": .null])))
        #expect(!Alarm.needsCode(Self.panel("disarmed")))
        #expect(Alarm.stateTone("armed_night") == .armed)
        #expect(Alarm.stateTone("pending") == .warning)
        #expect(Alarm.stateTone("triggered") == .triggered)
        #expect(Alarm.stateTone("disarmed") == .calm)
        #expect(Alarm.stateIcon("disarmed") == "lucide.shield-off")
        #expect(Alarm.stateIcon("armed_custom_bypass") == "lucide.shield-check")
        #expect(Alarm.stateIcon("arming") == "lucide.shield")
        #expect(Alarm.stateIcon("triggered") == "lucide.shield-alert")
    }
}
