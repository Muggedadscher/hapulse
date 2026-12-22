import Foundation

/// The symbol of a device and the colour of what it does now. The web takes the most common kind of its entities and
/// colours every active device yellow; here the main part decides (a thermostat with three number fields is a
/// thermometer) and the colour says the state, as everywhere in the app: light yellow, heating orange, humidifier blue.
public struct DeviceLook: Equatable, Sendable {
    public enum Tone: Sendable { case light, heat, cool, media, fan, power, open }

    /// The Lucide name of the symbol.
    public var icon: String
    /// nil: off, nothing to say, or not reachable
    public var tone: Tone?

    /// What a device is, the most telling part first. A switch, a number or a button says little about the device and is
    /// left to the web's rule.
    static let parts = [
        "alarm_control_panel", "lock", "climate", "humidifier", "vacuum", "cover", "media_player", "fan", "light", "camera",
        "weather", "person",
    ]

    public init(_ device: DeviceModel, entity: (String) -> HAEntity?) {
        // its settings and diagnoses do not make a device (the status light of a loudspeaker)
        let own = device.entities.filter { $0.category == .controls || $0.category == .sensors }
        let part = Self.parts.first { p in own.contains { $0.domain == p } }
        let main = part ?? device.primaryDomain ?? ""
        let live = own.filter { $0.domain == main }.compactMap { entity($0.entityId) }
        let garage = main == "cover" ? live.first(where: Garage.isGarageDoor) : nil
        icon = garage != nil ? "warehouse" : part == nil && device.integrations.contains("mobile_app") ? "smartphone" : Self.icon(main)
        tone = live.lazy.compactMap(Self.tone).first
    }

    /// `DOMAIN_ICON` of the web's `deviceMeta.tsx`, with the kinds it draws as a chip but the app has a symbol for.
    static func icon(_ domain: String) -> String {
        switch domain {
        case "light": "lightbulb"
        case "switch": "plug"
        case "fan": "fan"
        case "climate": "thermometer"
        case "humidifier": "droplets"
        case "cover": "blinds"
        case "lock": "lock"
        case "media_player": "speaker"
        case "camera": "video"
        case "sensor", "binary_sensor": "gauge"
        case "alarm_control_panel": "shield-check"
        case "scene": "sparkles"
        case "person": "user"
        case "weather": "cloud-sun"
        case "sun": "sun"
        case "button": "circle-dot"
        default: "cpu"
        }
    }

    /// The symbol where many small sensors stand under each other (batteries, what does not answer): these say what
    /// they watch instead of all being a gauge. `entity`: as it is now.
    public static func symbol(_ d: DeviceModel, entity: (String) -> HAEntity?) -> String {
        let icon = DeviceLook(d, entity: entity).icon
        let kinds = d.entities.compactMap { r in entity(r.entityId).map { (r.domain, $0.attributes["device_class"]?.string) } }
        switch icon {
        case "smartphone":
            let words = "\(d.model ?? "") \(d.name)".lowercased()
            return words.contains("ipad") || words.contains("tablet") ? "tablet" : icon
        case "speaker":
            return kinds.contains { $0 == ("media_player", "tv") } ? "tv" : icon
        case "gauge", "cpu", "plug":
            // the sensors of one device from the most telling to the least
            for kind in ["motion", "occupancy", "garage_door", "door", "window", "opening", "moisture"]
                where kinds.contains(where: { $0 == ("binary_sensor", kind) }) {
                return symbol(sensorClass: kind) ?? icon
            }
            let measured = Set(kinds.filter { $0.0 == "sensor" }.compactMap(\.1))
            if icon == "plug" { return icon }
            if measured.contains("battery"), measured.contains("power") { return "battery-charging" }
            return measured.contains("humidity") ? "droplets" : measured.contains("temperature") ? "thermometer" : icon
        default:
            return icon
        }
    }

    /// nil: nothing of its own
    static func symbol(sensorClass: String?) -> String? {
        switch sensorClass {
        case "motion", "occupancy", "presence": "person-standing"
        case "garage_door": "warehouse"
        case "door": "door-closed"
        // the security page's symbol for windows
        case "window", "opening": "grid-2x2"
        case "moisture": "droplets"
        default: nil
        }
    }

    static func tone(_ e: HAEntity) -> Tone? {
        switch e.domain {
        case "light": return e.state == "on" ? .light : nil
        case "switch": return e.state == "on" ? .power : nil
        case "fan": return e.state == "on" ? .fan : nil
        case "media_player": return e.state == "playing" ? .media : nil
        case "vacuum": return e.state == "cleaning" ? .power : nil
        case "lock": return e.state == "unlocked" || e.state == "open" ? .open : nil
        case "cover": return Garage.isGarageDoor(e) && [.open, .moving].contains(Garage.status(e.state)) ? .open : nil
        case "humidifier": return HumidifierTone(e) == .active ? .cool : nil
        case "climate":
            switch ClimateTone(climate: e) {
            case .heat: return .heat
            case .cool: return .cool
            default: return nil
            }
        default: return nil
        }
    }
}
