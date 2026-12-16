import Foundation

/// The temperature unit Home Assistant is set to (`get_config`); nil while unknown, then never guessed.
public enum TemperatureUnit: String, Sendable { case celsius = "°C", fahrenheit = "°F" }

/// A thermostat's target with its grid (port of `climateLogic.ts`).
public struct ClimateSetpoint: Equatable, Sendable {
    /// The single target temperature; nil when the thermostat has none (range mode, off): nothing is sent then.
    public var value: Double?
    public var step: Double
    public var min: Double
    public var max: Double
    public var decimals: Int { step < 1 ? 1 : 0 }

    public init(_ attributes: [String: JSONValue], unit: TemperatureUnit?) {
        let f = unit == .fahrenheit
        value = attributes["temperature"]?.number
        step = attributes["target_temp_step"]?.number ?? (f ? 1 : 0.5)
        min = attributes["min_temp"]?.number ?? (f ? 45 : 7)
        max = attributes["max_temp"]?.number ?? (f ? 95 : 35)
    }

    /// Next setpoint one step up or down, on the step grid, within min/max.
    public func stepped(from: Double, up: Bool) -> Double { Setpoint.next(from, up: up, step: step, min: min, max: max) }
}

/// A humidifier's target (port of `humiditySetpoint`/`stepHumidity` in `humidifier.ts`).
public struct HumiditySetpoint: Equatable, Sendable {
    public var value: Double?
    public var step: Double
    public var min: Double
    public var max: Double

    public init(_ attributes: [String: JSONValue]) {
        let s = attributes["target_humidity_step"]?.number
        let lo = attributes["min_humidity"]?.number ?? 0
        let hi = attributes["max_humidity"]?.number ?? 100
        value = attributes["humidity"]?.number
        step = s.map { $0 > 0 ? $0 : 1 } ?? 1
        min = Swift.min(lo, hi)
        max = Swift.max(lo, hi)
    }

    public func stepped(from: Double, up: Bool) -> Double { Setpoint.next(from, up: up, step: step, min: min, max: max) }
}

enum Setpoint {
    /// `Math.round` (halves up) on the grid, clamped, two decimals.
    static func next(_ from: Double, up: Bool, step: Double, min: Double, max: Double) -> Double {
        guard step > 0 else { return from }
        func round(_ d: Double) -> Double { (d + 0.5).rounded(.down) }
        let next = round((from + (up ? step : -step)) / step) * step
        return round(Swift.min(max, Swift.max(min, next)) * 100) / 100
    }
}

/// The setpoint under the user's taps (port of `useClimateStepper`): until Home Assistant reports the new value, the
/// value just sent is shown and the next tap builds on it, so three quick taps send 6, 7, 8 and not 6 three times.
public struct PendingSetpoint: Equatable, Sendable {
    public static let hold: TimeInterval = 4
    private var value: Double?
    private var at = Date.distantPast
    public init() {}

    /// The value to show: the one just sent while it is fresh, otherwise Home Assistant's.
    public func shown(_ reported: Double?, now: Date = .now) -> Double? {
        value != nil && now.timeIntervalSince(at) < Self.hold ? value : reported
    }

    /// Remembers what was sent.
    public mutating func sent(_ v: Double, now: Date = .now) {
        value = v
        at = now
    }

    /// The call failed or Home Assistant has reported: its value counts again.
    public mutating func clear() { value = nil }
}

/// What a thermostat or humidifier does now, for its colour.
public enum ClimateTone: String, Sendable {
    case heat, cool, auto, idle

    /// `climateTone` of `roomGlance.ts`.
    public init(climate e: HAEntity) {
        switch e.attributes["hvac_action"]?.string {
        case "heating": self = .heat
        case "cooling": self = .cool
        default: self = e.state == "auto" || e.state == "heat_cool" ? .auto : .idle
        }
    }
}

public enum HumidifierTone: String, Sendable {
    case active, idle, off

    public init(_ e: HAEntity) {
        guard e.state == "on" else { self = .off; return }
        switch e.attributes["action"]?.string {
        case "drying", "humidifying": self = .active
        case "off": self = .off
        default: self = .idle
        }
    }
}
