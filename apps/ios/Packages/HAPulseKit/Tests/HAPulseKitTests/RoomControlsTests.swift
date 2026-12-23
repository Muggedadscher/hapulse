import Foundation
import Testing
@testable import HAPulseKit

/// The heating plan in words, the kinds of sensors and lights, own names, and the demo home's answers to the detail's
/// controls.
@Suite struct RoomTextTests {
    private func plain(_ s: String) -> String { s.replacing("\u{202F}", with: " ").replacing("\u{00A0}", with: " ") }

    @Test func heatingInWords() {
        let de = HeatingText(Localizer(locale: .de)), en = HeatingText(Localizer(locale: .en))
        #expect(de.range(TimePeriod(from: "06:00", to: "08:30")) == "06:00–08:30")
        #expect(de.time("24:00") == "24:00")
        #expect(de.time("00:00") == "00:00")
        #expect(plain(en.time("24:00")) == "12:00 AM")
        #expect(plain(en.time("16:30")) == "4:30 PM")
        #expect(plain(de.duration(TimePeriod(from: "08:00", to: "22:30"))) == "14 Std. 30 Min.")
        #expect(plain(de.duration(TimePeriod(from: "08:00", to: "10:00"))) == "2 Std.")
        #expect(plain(de.duration(TimePeriod(from: "08:00", to: "08:05"))) == "5 Min.")
        #expect(HeatingWeekday.allCases.map(de.chip) == ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"])
        #expect(de.day(.wednesday, .long) == "Mittwoch")
        #expect(de.days([.saturday, .sunday]) == "Wochenende")
        #expect(de.days([.friday]) == "Freitag")
        #expect(de.span([.monday, .wednesday, .thursday, .friday]).filter { $0 != "." } == "Mo, Mi–Fr")
        #expect(de.temperature(20.5) == "20,5" && de.temperature(21) == "21" && de.temperature(nil) == "—")
    }

    @Test func statusLine() {
        let de = HeatingText(Localizer(locale: .de))
        func line(_ phase: HeatingPlans.Phase, _ until: HeatingPlans.Until? = nil, deviates: Bool = false) -> String {
            de.status(HeatingPlans.Status(phase: phase, until: until), deviates: deviates)
        }
        #expect(line(.comfort, .init(time: "20:00", dayOffset: 0, weekday: .monday)) == "Komfort bis 20:00")
        #expect(line(.eco, .init(time: "05:30", dayOffset: 1, weekday: .tuesday)) == "Eco bis morgen 05:30")
        #expect(line(.eco, .init(time: "05:30", dayOffset: 2, weekday: .wednesday)).hasPrefix("Eco bis Mi"))
        #expect(line(.window) == "Fenster offen · Heizung aus")
        #expect(line(.off) == "Aus · Thermostat von Hand")
        #expect(line(.comfort, .init(time: "20:00", dayOffset: 0, weekday: .monday), deviates: true) == "Komfort · Thermostat folgt dem Plan nicht")
        #expect(line(.unknown) == "Unbekannt")
    }

    private func entity(_ id: String, _ state: String, _ a: [String: JSONValue] = [:]) -> HAEntity {
        HAEntity(entityId: id, state: state, attributes: a, context: [:], lastChangedMs: 0, lastUpdatedMs: 0)
    }

    @Test func sensorColours() {
        #expect(SensorTone(entity("binary_sensor.a", "on", ["device_class": "smoke"])) == .danger)
        #expect(SensorTone(entity("binary_sensor.a", "off", ["device_class": "smoke"])) == nil)
        #expect(SensorTone(entity("binary_sensor.a", "on", ["device_class": "window"])) == .info)
        #expect(SensorTone(entity("binary_sensor.a", "on", ["device_class": "connectivity"])) == .positive)
        #expect(SensorTone(entity("binary_sensor.a", "on")) == .accent)
        #expect(SensorTone(entity("sensor.a", "on")) == nil)
    }

    @Test func lightColours() {
        let c = LightColors(entity("light.a", "on", ["supported_color_modes": ["color_temp", "xy"], "hs_color": [30, 60]]))
        #expect(c.kelvin == 2200...6500 && c.color && c.hue == 30 && c.saturation == 60)
        let plain = LightColors(entity("light.a", "on", ["supported_color_modes": ["brightness"]]))
        #expect(plain.kelvin == nil && !plain.color)
        // a range that makes no sense offers none (a slider needs one)
        #expect(LightColors(entity("light.a", "on", ["supported_color_modes": ["color_temp"], "min_color_temp_kelvin": 4000, "max_color_temp_kelvin": 4000])).kelvin == nil)
    }

    @Test func ownNames() {
        let s = SettingsState(raw: ["customization": ["entityOverrides": ["light.a": ["name": "Lampe"], "light.b": ["name": ""]]]])
        #expect(s.ownName("light.a") == "Lampe" && s.ownName("light.b") == nil && s.ownName("light.c") == nil)
    }

    /// "Klima": the heating plan stands between the thermostats and the humidifiers (web `Room.tsx`).
    @Test func climateOrder() {
        let ids = ["humidifier.bath", "climate.bath", "climate.towel"]
        let plan = RoomSections.climateOrder(ids, hasPlan: true)
        #expect(plan.before == ["climate.bath", "climate.towel"] && plan.after == ["humidifier.bath"])
        let none = RoomSections.climateOrder(ids, hasPlan: false)
        #expect(none.before == ids && none.after.isEmpty)
    }
}

/// The demo home answers the detail's controls as Home Assistant would.
@MainActor
@Suite(.serialized)
struct DemoControlsTests {
    @Test func demoDevicesFollow() async throws {
        var o = HAClient.Options()
        o.pingInterval = .seconds(3600)
        let s = HomeSession(client: try HAClient(baseURL: URL(string: "https://demo.invalid")!, transport: DemoHA(home: try DemoHome.load()),
                                                 token: { DemoHA.token }, options: o))
        await s.start()
        try await eventuallyMain("loaded") { s.loaded }
        func run(_ id: String, _ service: String, _ data: [String: JSONValue]? = nil) {
            s.send(Rooms.domainOf(id), service, data: data, target: ["entity_id": .string(id)])
        }
        func e(_ id: String) -> HAEntity? { s.entities[id] }
        run("media_player.living_room_tv", "media_play_pause")
        try await eventuallyMain("paused") { e("media_player.living_room_tv")?.state == "paused" }
        run("media_player.living_room_tv", "volume_set", ["volume_level": 0.2])
        try await eventuallyMain("volume") { e("media_player.living_room_tv")?.attributes["volume_level"]?.number == 0.2 }
        run("cover.bedroom_blinds", "open_cover")
        try await eventuallyMain("open") { e("cover.bedroom_blinds")?.state == "open" }
        run("climate.living_room", "set_temperature", ["temperature": 18])
        try await eventuallyMain("idle") { e("climate.living_room")?.attributes["hvac_action"]?.string == "idle" }
        run("humidifier.bathroom_dehumidifier", "set_humidity", ["humidity": 75])
        try await eventuallyMain("dry enough") { e("humidifier.bathroom_dehumidifier")?.attributes["action"]?.string == "idle" }
        run("light.living_room_ceiling", "turn_on", ["hs_color": [200, 80]])
        try await eventuallyMain("hue") { e("light.living_room_ceiling").map { LightColors($0).hue } == 200 }
        // out of range: refused, as Home Assistant does
        run("input_number.heating_plan_living_room_eco", "set_value", ["value": 99])
        run("input_number.heating_plan_living_room_comfort", "set_value", ["value": 22.5])
        try await eventuallyMain("comfort") { e("input_number.heating_plan_living_room_comfort")?.state == "22.5" }
        #expect(e("input_number.heating_plan_living_room_eco")?.state == "18.0")
        await s.stop()
    }
}
