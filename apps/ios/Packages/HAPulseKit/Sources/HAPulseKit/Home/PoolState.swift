import Foundation

/// The pool as its page and window show it, read from the entities (the parts the web's cards compute for themselves).
/// Parts whose entities do not exist are nil.
public struct PoolState: Equatable, Sendable {
    public struct Mode: Equatable, Sendable {
        /// The mode, in Home Assistant's words; nil when it is not known.
        public var current: String?
        public var options: [String]
        public var tone: Pool.ModeTone { current.map(Pool.ModeTone.init) ?? .neutral }
        /// The option that stands for a tone (the first one).
        public func option(_ tone: Pool.ModeTone) -> String? { options.first { Pool.ModeTone($0) == tone } }
    }

    /// The daily filter time, in hours.
    public struct Target: Equatable, Sendable {
        public var hours: Double?
        public var range: Pool.Range
        public var runtime: Double?
        var mustRunFrom: String?
        /// "Finished by" in minutes past midnight.
        public var finishBy: Int?

        public func status(_ now: Date) -> Pool.TargetStatus {
            Pool.targetStatus(runtime: runtime, target: hours, mustRunFrom: mustRunFrom, now: now)
        }

        /// How much of the target is done; more than 1 when the pump ran longer.
        public var fraction: Double {
            guard let hours, hours > 0, let runtime else { return 0 }
            return runtime / hours
        }

        /// The target one step on; nil when it does not move.
        public func next(up: Bool) -> Double? { range.next(hours, up: up, grid: true) }
    }

    /// The home battery, as far as it lets the pump run.
    public struct Battery: Equatable, Sendable {
        public enum Status: Sendable {
            /// The pump may run from the battery.
            case surplus
            /// Full enough, but without the meter the power would come from the grid.
            case full
            case none
        }
        /// Charge in percent.
        public var soc: Double?
        public var chargeLimit: Double?
        public var limits: Pool.Surplus
        public var status: Status
        /// The meter is there (or the home does not ask for one).
        public var meter: Bool
        /// The battery never charges up to "on from".
        public var overLimit: Bool {
            guard let chargeLimit, let on = limits.on else { return false }
            return on > chargeLimit
        }
    }

    /// The solar power from which the pump may run.
    public struct Sun: Equatable, Sendable {
        /// The power now.
        public var power: Double?
        public var threshold: Double?
        public var range: Pool.Range
        public var unit: String
        public func next(up: Bool) -> Double? { range.next(threshold, up: up) }
    }

    public struct Schedule: Equatable, Sendable {
        public var power: Pool.Power
        public var plan: Pool.Schedule
        /// The scheduler told all of its slots and days. What is missing in the plan would be lost when it is saved.
        public var readable: Bool
        /// The next switching, while the schedule is on and holds times; `on` nil when it is not known which way.
        public var next: Next?
        public struct Next: Equatable, Sendable {
            public var at: Date
            public var on: Bool?
        }
    }

    /// One of the page's measured values.
    public struct Figure: Equatable, Sendable, Identifiable {
        /// The key of its name.
        public var key: String
        public var entity: HAEntity
        /// Opens its history.
        public var numeric: Bool
        public var id: String { entity.entityId }
    }

    public var pump: Pool.Power
    public var mode: Mode
    /// Why the pump runs; only while it runs in automatic mode.
    public var reason: Pool.Reason?
    public var target: Target?
    public var battery: Battery?
    public var sun: Sun?
    public var timer: Pool.Countdown
    /// Minutes of the last manual run, the first choice for the next one.
    public var manualMinutes: Int
    /// Minutes of a run started by Siri or the button.
    public var siriMinutes: Int?
    public var schedule: Schedule?
    /// Runtime and consumption, as far as they exist.
    public var figures: [Figure]
    /// Hours the pump ran today.
    public var runtimeToday: Double?
    public var bypass: Pool.Power?
    /// The controller's restart button: nil when there is none, false while the controller is away.
    public var canRestart: Bool?

    /// nil when this home has no pool (`POOL_REQUIRED_ENTITIES`).
    public init?(_ e: [String: HAEntity]) {
        guard SummaryChips.poolRequired.allSatisfy({ e[$0] != nil }), let mode = e[Pool.ID.mode], let pump = e[Pool.ID.pump] else { return nil }
        func number(_ id: String) -> Double? { e[id].flatMap { JSCompare.parseFloat($0.state) } }
        func known(_ s: String) -> Bool { s != "unavailable" && s != "unknown" && !s.isEmpty }

        self.pump = Pool.Power(pump.state)
        self.mode = Mode(current: known(mode.state) ? mode.state : nil, options: (mode.attributes["options"]?.array ?? []).compactMap(\.string))
        reason = self.pump == .on && self.mode.tone == .auto ? Pool.Reason(e[Pool.ID.reason]?.state) : nil

        target = e[Pool.ID.dailyTarget].map { t in
            Target(hours: number(Pool.ID.dailyTarget), range: Pool.Range(t, .init(min: 0, max: 12, step: 0.5)), runtime: number(Pool.ID.runtimeToday),
                   mustRunFrom: e[Pool.ID.mustRunFrom]?.state, finishBy: Pool.clockMinutes(e[Pool.ID.finishBy]?.state))
        }

        let percent = Pool.Range(min: 0, max: 100, step: 5)
        if [Pool.ID.batterySoc, Pool.ID.surplusOn, Pool.ID.surplusOff].allSatisfy({ e[$0] != nil }) {
            let meter = e[Pool.ID.zeroFeedIn].map { $0.state == "on" } ?? true
            battery = Battery(
                soc: number(Pool.ID.batterySoc), chargeLimit: number(Pool.ID.batteryChargeLimit),
                limits: Pool.Surplus(on: number(Pool.ID.surplusOn), off: number(Pool.ID.surplusOff),
                                     onRange: Pool.Range(e[Pool.ID.surplusOn], percent), offRange: Pool.Range(e[Pool.ID.surplusOff], percent)),
                status: e[Pool.ID.surplusActive]?.state == "on" ? (meter ? .surplus : .full) : .none, meter: meter)
        }

        sun = e[Pool.ID.solarThreshold].map { t in
            Sun(power: number(Pool.ID.solarPower), threshold: number(Pool.ID.solarThreshold), range: Pool.Range(t, .init(min: 0, max: 1000, step: 50)),
                unit: t.attributes["unit_of_measurement"]?.string ?? "W")
        }

        timer = Pool.Countdown(e[Pool.ID.manualTimer])
        manualMinutes = e[Pool.ID.manualDuration] == nil ? Pool.manualDefault : Pool.clampManual(number(Pool.ID.manualDuration))
        siriMinutes = e[Pool.ID.siriDuration] == nil ? nil : Pool.clampManual(number(Pool.ID.siriDuration))

        schedule = e[Pool.ID.schedule].map { s in
            let a = s.attributes
            let power = Pool.Power(s.state)
            let plan = Pool.Schedule(attributes: a)
            var next: Schedule.Next?
            // without times the scheduler still "switches off" at midnight: nothing to announce
            if power == .on, !plan.periods.isEmpty, let at = a["next_trigger"]?.string.flatMap(JSDate.parse) {
                let actions = a["actions"]?.array ?? []
                let slot = a["next_slot"]?.number.flatMap { Int(exactly: $0) }.flatMap { actions.indices.contains($0) ? actions[$0] : nil }
                next = Schedule.Next(at: at, on: Pool.turnsOn(slot))
            }
            return Schedule(power: power, plan: plan, readable: Pool.Schedule.readable(a), next: next)
        }

        figures = [("pool.data.runtimeToday", Pool.ID.runtimeToday), ("pool.data.consumptionToday", Pool.ID.consumptionToday),
                   ("pool.data.consumptionWeek", Pool.ID.consumptionWeek), ("pool.data.consumptionMonth", Pool.ID.consumptionMonth)].compactMap { key, id in
            e[id].map { Figure(key: key, entity: $0, numeric: JSCompare.parseFloat($0.state) != nil) }
        }
        runtimeToday = number(Pool.ID.runtimeToday)
        bypass = e[Pool.ID.bypass].map { Pool.Power($0.state) }
        // a button nobody has pressed yet is `unknown`
        canRestart = e[Pool.ID.restartButton].map { $0.state != "unavailable" }
    }

    public var reachable: Bool { pump != .unreachable }

    /// A manual run can start: there is a manual mode, and the pump can be reached. Home Assistant would start the timer
    /// all the same, with a pump that does not run.
    public var canStartManual: Bool { mode.option(.manual) != nil && reachable }

    /// What the filter time says below its figures.
    public enum TargetLine: Equatable, Sendable { case startsBy(Date), runningNow, missed }

    /// Only the automatic mode acts on the target, and only a pump that can be reached starts.
    public func targetLine(_ now: Date) -> TargetLine? {
        guard let target, targetApplies else { return nil }
        switch target.status(now) {
        case .startsBy(_, let at): return reachable ? .startsBy(at) : nil
        case .runningNow: return pump == .on ? .runningNow : nil
        case .missed: return .missed
        case .none, .reached, .rest: return nil
        }
    }

    /// Else the page says that the filter time counts in automatic mode only.
    public var targetApplies: Bool { mode.tone == .auto }
}
