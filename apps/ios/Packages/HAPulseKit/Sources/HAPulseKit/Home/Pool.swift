import Foundation

/// The pool pump: the rules behind its page and window (port of core `pool.ts`, and of the dashboard's `poolConfig.ts`,
/// `poolPlan.ts`, `usePoolTimer.ts`). Home Assistant decides when the pump runs; the app shows that and sets the helpers
/// behind it. The schedule is in `PoolSchedule.swift`, the page's state in `PoolState.swift`, the words in `PoolText.swift`.
public enum Pool {
    /// The entities (`POOL_ENTITIES`).
    public enum ID {
        public static let mode = "input_select.modus_poolpumpe"
        public static let pump = SummaryChips.poolPump
        /// The controller's own override of the pump's switch.
        public static let bypass = "switch.esppoolpumpe_schalter_uberbrucken"
        public static let restartButton = "button.poolpumpe_esppoolpumpe_geraeteneustart"
        public static let manualTimer = "timer.poolpumpe_manuell"
        /// Minutes of a manual run; Home Assistant reads it when the mode turns to manual.
        public static let manualDuration = "input_number.poolpumpe_manuell_dauer"
        /// Starts the manual timer anew with the set duration (the mode already is manual).
        public static let manualRestart = "script.pool_manuell_timer_starten"
        public static let siriDuration = "input_number.poolpumpe_siri_dauer"
        public static let runtimeToday = "sensor.laufzeit_poolpumpe_heute"
        public static let consumptionToday = "sensor.geschatzter_verbrauch_poolpumpe_energy_daily"
        public static let consumptionWeek = "sensor.geschatzter_verbrauch_poolpumpe_energy_weekly"
        public static let consumptionMonth = "sensor.geschatzter_verbrauch_poolpumpe_energy_monthly"
        /// Hours a day, and the time of day they are done by.
        public static let dailyTarget = "input_number.poolpumpe_tagesziel"
        public static let finishBy = "input_datetime.poolpumpe_tagesziel_fertig_bis"
        /// The latest start that still reaches the target; `unknown` once Home Assistant gave up for the day.
        public static let mustRunFrom = "sensor.poolpumpe_pflichtlauf_ab"
        /// Why the pump runs in automatic mode.
        public static let reason = "input_select.poolpumpe_grund"
        public static let batterySoc = "sensor.batteriespeicher_battery_soc"
        public static let batteryChargeLimit = "number.batteriespeicher_charge_limit"
        public static let surplusOn = "input_number.poolpumpe_akku_uberschuss_ab"
        public static let surplusOff = "input_number.poolpumpe_akku_uberschuss_aus_unter"
        public static let surplusActive = "input_boolean.poolpumpe_akku_uberschuss_aktiv"
        /// Off until a meter lets the battery feed the house; without it the pump would run from the grid.
        public static let zeroFeedIn = "input_boolean.poolpumpe_nulleinspeisung_aktiv"
        public static let solarPower = "sensor.batteriespeicher_pv_power"
        public static let solarThreshold = "input_number.schwellwert_poolpumpe_solarleistung"
        public static let schedule = "switch.schedule_zeitplan_poolpumpe"
        /// What the schedule switches.
        public static let scheduleBoolean = "input_boolean.poolpumpe_zeitplan"
    }

    static let day = 24 * 60

    /// `Math.round`: halves up.
    static func round(_ v: Double) -> Double { (v + 0.5).rounded(.down) }

    // MARK: pump and mode

    /// A switch as Home Assistant knows it. `unreachable`: it exists, but says neither on nor off (the controller is
    /// away); the web shows that as "off".
    public enum Power: String, Sendable {
        case on, off, unreachable

        public init(_ state: String) {
            // the scheduler's switch is `triggered` for the minute after each of its switchings (`BatteryControl.runs`)
            self = state == "triggered" ? .on : Power(rawValue: state) ?? .unreachable
        }
    }

    /// What a mode is, whatever Home Assistant calls it (`poolModeTone`).
    public enum ModeTone: String, Sendable {
        case off, auto, manual, neutral

        public init(_ option: String) {
            let o = option.lowercased()
            func has(_ parts: String...) -> Bool { parts.contains { o.contains($0) } }
            if has("auto") { self = .auto } else if has("manu", "hand") { self = .manual }
            // the short words only as whole ones ("Pause" is not "aus")
            else if Self.words(o).contains(where: { ["aus", "off", "av"].contains($0) })
                || has("ausgeschal", "apagad", "arret", "arrêt", "spent", "deslig") { self = .off } else { self = .neutral }
        }

        /// The parts between JavaScript's `\b`: ASCII letters, digits and `_`.
        private static func words(_ s: String) -> [String] {
            s.unicodeScalars.split { !($0.isASCII && ($0.properties.isAlphabetic || $0.properties.numericType != nil || $0 == "_")) }.map { String($0) }
        }
    }

    /// Why the pump runs in automatic mode (`poolReason`).
    public enum Reason: Equatable, Sendable {
        case battery, sun, target, schedule, minRun
        /// An option the app does not know, as Home Assistant words it.
        case other(String)

        /// nil when there is none.
        public init?(_ option: String?) {
            switch option {
            case nil, "", "Keiner", "unknown", "unavailable": return nil
            case "Akku voll": self = .battery
            case "Sonne": self = .sun
            case "Tagesziel": self = .target
            case "Zeitplan": self = .schedule
            case "Mindestlaufzeit": self = .minRun
            case let raw?: self = .other(raw)
            }
        }
    }

    // MARK: filter time

    /// Today's filter time against its target, in hours (`poolTargetStatus`).
    public enum TargetStatus: Equatable, Sendable {
        /// No target (0 h) or no usable figures.
        case none
        case reached
        /// Not reached; the run starts at `at` at the latest.
        case startsBy(rest: Double, at: Date)
        /// Not reached and the latest start has passed: the pump runs until it is.
        case runningNow(rest: Double)
        /// Not reached, and Home Assistant gave up for today.
        case missed(rest: Double)
        /// Not reached, the latest start is not known.
        case rest(Double)

        /// The hours still missing.
        public var rest: Double? {
            switch self {
            case .none, .reached: nil
            case .startsBy(let r, _), .runningNow(let r), .missed(let r), .rest(let r): r
            }
        }
    }

    public static func targetStatus(runtime: Double?, target: Double?, mustRunFrom: String?, now: Date) -> TargetStatus {
        guard let target, target.isFinite, target > 0, let runtime, runtime.isFinite else { return .none }
        let rest = target - runtime
        if rest <= 0 { return .reached }
        if mustRunFrom == "unknown" { return .missed(rest: rest) }
        guard let at = mustRunFrom.flatMap(JSDate.parse) else { return .rest(rest) }
        return at > now ? .startsBy(rest: rest, at: at) : .runningNow(rest: rest)
    }

    /// The missing hours as whole five minutes, at least five.
    public static func restMinutes(_ hours: Double) -> Int { max(5, Int(round(hours * 60 / 5)) * 5) }

    // MARK: "finished by"

    /// The window the time may be set in, as Home Assistant's own (10:00 to 23:00), and the step.
    public static let finishRange = 10 * 60 ... 23 * 60
    public static let finishStep = 30

    /// Minutes past midnight of a time state ("20:00:00"); nil when it is none.
    public static func clockMinutes(_ state: String?) -> Int? {
        guard let m = state?.prefixMatch(of: /([0-9]{1,2}):([0-9]{2})/), let h = Int(m.1), let min = Int(m.2), h < 24, min < 60 else { return nil }
        return h * 60 + min
    }

    /// "20:30:00" for `input_datetime.set_datetime`.
    public static func clockState(_ minutes: Int) -> String { String(format: "%02d:%02d:00", minutes / 60, minutes % 60) }

    /// The next time one step later or earlier, on the grid of the step and within the window; nil at its edge. Never
    /// moves the other way (09:00 and a step earlier).
    public static func shiftFinishBy(_ minutes: Int?, later: Bool) -> Int? {
        guard let minutes else { return nil }
        let down = minutes / finishStep * finishStep
        let snapped = later ? down + finishStep : (down == minutes ? minutes : down + finishStep) - finishStep
        let next = min(finishRange.upperBound, max(finishRange.lowerBound, snapped))
        return (later ? next > minutes : next < minutes) ? next : nil
    }

    // MARK: battery surplus

    /// "Off below" stays at least this far under "on from", as Home Assistant's automation keeps it.
    public static let surplusGap = 5.0

    public enum SurplusEdge: Sendable { case on, off }

    /// The two charges (%) between which the battery's surplus lets the pump run, with their ranges (`surplusSteps`).
    public struct Surplus: Equatable, Sendable {
        public var on: Double?
        public var off: Double?
        public var onRange: Range
        public var offRange: Range

        public init(on: Double?, off: Double?, onRange: Range, offRange: Range) {
            self.on = on
            self.off = off
            self.onRange = onRange
            self.offRange = offRange
        }

        /// One step of an edge; nil when it may not go there.
        public func next(_ edge: SurplusEdge, up: Bool) -> Double? {
            guard let on, let off, on.isFinite, off.isFinite else { return nil }
            switch edge {
            case .on:
                let v = on + (up ? onRange.step : -onRange.step)
                return (up ? v <= onRange.max : v >= Swift.max(onRange.min, off + Pool.surplusGap)) ? v : nil
            case .off:
                let v = off + (up ? offRange.step : -offRange.step)
                return (up ? v <= Swift.min(offRange.max, on - Pool.surplusGap) : v >= offRange.min) ? v : nil
            }
        }
    }

    /// What a number helper allows.
    public struct Range: Equatable, Sendable {
        public var min: Double
        public var max: Double
        public var step: Double

        public init(min: Double, max: Double, step: Double) {
            self.min = min
            self.max = max
            self.step = step
        }

        /// From the helper's attributes, `fallback` for each that is missing.
        init(_ e: HAEntity?, _ fallback: Range) {
            func n(_ key: String) -> Double? { e?.attributes[key]?.number.flatMap { $0.isFinite ? $0 : nil } }
            min = n("min") ?? fallback.min
            max = n("max") ?? fallback.max
            // a step of 0 would divide by it
            step = n("step").flatMap { $0 > 0 ? $0 : nil } ?? fallback.step
        }

        public func clamp(_ value: Double) -> Double { Swift.min(max, Swift.max(min, value)) }

        /// One step on, kept in the range; nil when nothing changes. `grid`: onto the multiples of the step (the target).
        public func next(_ value: Double?, up: Bool, grid: Bool = false) -> Double? {
            guard let value, value.isFinite else { return nil }
            var v = value + (up ? step : -step)
            if grid { v = Pool.round(v / step) * step }
            v = clamp(v)
            return v == value ? nil : v
        }
    }

    // MARK: manual run

    /// Minutes a manual run may last, the step, and the lengths offered at once.
    public static let manualRange = 5 ... day
    public static let manualStep = 5
    public static let manualPresets = [30, 60, 120, 360, 1440]
    /// The length offered while Home Assistant has none.
    public static let manualDefault = 30

    /// `clampManualMinutes`; something that is no number gives the shortest.
    public static func clampManual(_ minutes: Double?) -> Int {
        guard let minutes, minutes.isFinite else { return manualRange.lowerBound }
        return Int(min(Double(manualRange.upperBound), max(Double(manualRange.lowerBound), round(minutes))))
    }

    /// The length one step longer or shorter; nil at the end of the range.
    public static func nextManual(_ minutes: Int, up: Bool) -> Int? {
        let next = clampManual(Double(minutes + (up ? manualStep : -manualStep)))
        return next == minutes ? nil : next
    }

    /// The manual run's timer (`usePoolTimer`). Home Assistant tells its end while it runs and what is left while it is
    /// paused; the seconds in between are the app's clock.
    public struct Countdown: Equatable, Sendable {
        public enum State: String, Sendable { case idle, active, paused }
        public var state: State
        /// Seconds of the whole run; 0 when not known.
        public var duration: Int
        /// While it runs.
        public var finishesAt: Date?
        /// Seconds left while it is paused.
        var pausedAt: Int

        public init(_ e: HAEntity?) {
            state = e.flatMap { State(rawValue: $0.state) } ?? .idle
            duration = Self.seconds(e?.attributes["duration"])
            finishesAt = state == .active ? e?.attributes["finishes_at"]?.string.flatMap(JSDate.parse) : nil
            pausedAt = state == .paused ? Self.seconds(e?.attributes["remaining"]) : 0
        }

        /// Seconds left.
        public func remaining(_ now: Date) -> Int {
            guard state == .active else { return pausedAt }
            guard let finishesAt else { return 0 }
            return max(0, Int(Pool.round(finishesAt.timeIntervalSince(now))))
        }

        /// What is left of the whole, 0 to 1.
        public func fraction(_ now: Date) -> Double {
            duration > 0 ? min(1, max(0, Double(remaining(now)) / Double(duration))) : 0
        }

        /// "2:00:00" in seconds, 0 when it is none.
        static func seconds(_ v: JSONValue?) -> Int {
            guard let s = v?.string, let m = JSString.trim(s).wholeMatch(of: /([0-9]+):([0-9]{2}):([0-9]{2})/),
                  let h = Int(m.1), let min = Int(m.2), let sec = Int(m.3), h < 1_000_000 else { return 0 }
            return h * 3600 + min * 60 + sec
        }
    }
}
