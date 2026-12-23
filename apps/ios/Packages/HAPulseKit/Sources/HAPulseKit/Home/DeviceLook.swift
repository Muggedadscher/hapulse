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
