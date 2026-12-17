import Foundation

/// The colour of a binary sensor that reports something (web `SensorTile.binaryOnType`): danger red, good news green,
/// something to look at amber, without a known class blue. A colour only where it is on.
public enum SensorTone: String, Sendable {
    case danger, positive, info, accent

    public init?(_ e: HAEntity) {
        guard e.domain == "binary_sensor", e.state == "on" else { return nil }
        self = Self.of(deviceClass: e.attributes["device_class"]?.string)
    }

    /// The colour of "on" for a device class.
    public static func of(deviceClass: String?) -> SensorTone {
        switch deviceClass {
        case "moisture", "smoke", "gas", "carbon_monoxide", "problem": .danger
        case "presence", "occupancy", "connectivity", "plug": .positive
        case "door", "window", "motion", "vibration": .info
        default: .accent
        }
    }
}
