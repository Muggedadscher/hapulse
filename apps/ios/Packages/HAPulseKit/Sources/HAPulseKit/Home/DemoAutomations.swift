import Foundation

/// The demo home's automation runs of a day, as Home Assistant's logbook lists them: the last one at the automation's own
/// `last_triggered`, earlier ones at a fixed step before it. Same answer for the same clock.
enum DemoAutomations {
    private static let plan: [String: (minutes: Int, sources: [String])] = [
        "automation.advanced_heating_living_room": (95, ["state of climate.living_room", "schedule.heating_living_room via template"]),
        "automation.comfort_temperature": (70, ["state of sensor.living_room_temperature"]),
        "automation.security_motion": (23, ["state of binary_sensor.hallway_motion", "state of binary_sensor.hallway_motion", "state of binary_sensor.living_room_motion"]),
        "automation.security_front_door": (140, ["state of binary_sensor.front_door"]),
        "automation.arrival_home": (600, ["state of person.alice"]),
        "automation.morning_lights": (0, ["sun.sun via template"]),
    ]

    static func runs(_ id: String, last: Date?, start: Date, end: Date) -> [JSONValue] {
        guard let last else { return [] }
        let (minutes, sources) = plan[id] ?? (0, ["time"])
        var out: [JSONValue] = [], when = last, n = 0
        while when >= start {
            if when <= end {
                let source = sources[n % sources.count]
                out.append(.object(["entity_id": .string(id), "domain": "automation", "message": .string("triggered by \(source)"),
                                    "source": .string(source), "when": .number(when.timeIntervalSince1970)]))
            }
            guard minutes > 0 else { break }
            when -= Double(minutes * 60)
            n += 1
        }
        return out
    }
}
