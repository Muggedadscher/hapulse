import Foundation

/// Setting and steering the home battery from its window (port of the web's core `batteryDetails.ts` E5 part and
/// `batteryControl.ts` E5b, with the window's derivation of `EnergyBatteryWindow.tsx`).
///
/// HAPulse finds the battery's settings through the entity registry: the charge sensor's device and integration, and a
/// profile per integration that names the entities by the end of their `unique_id`. The window sets the charge limit,
/// the reserve and the mode; with the integration's signed power setpoint the manual mode is HAPulse's steering: a
/// permanent command or a daily plan that the scheduler component (`switch.schedule_*`, tag `hapulse-batterie`)
/// switches. `saveCalls` turns the window's draft into Home Assistant calls in a safe order; `recheck` sends what Home
/// Assistant does not show a moment after a save.
public enum BatteryControl {
    // MARK: profiles and entities

    struct Profile {
        let platform: String
        let chargeLimit: String?
        let reserve: String?
        let mode: String?
        let setpoint: String?
        let modes: [String: String]
    }

    /// One line per integration (`BATTERY_PROFILES`).
    static let profiles = [
        Profile(platform: "aecc_battery", chargeLimit: "_max_soc", reserve: "_min_soc", mode: "_work_mode",
                setpoint: "_signed_power_setpoint", modes: ["Self-Consumption (AI)": "auto", "Custom / Manual": "manual"]),
    ]

    /// The battery's settings in Home Assistant (`BatteryDetailIds`).
    public struct Ids: Equatable, Sendable {
        public var chargeLimit: String?
        public var reserve: String?
        public var mode: String?
        public var setpoint: String?
        /// the mode's options HAPulse names (`auto`, `manual`)
        public var modes: [String: String]

        /// Every entity the window reads.
        public var all: [String] { [chargeLimit, reserve, mode, setpoint].compactMap { $0 } }
    }

    /// `findBatteryDetails`: the entities of the one battery; nil with no or more than one battery, no device, no known
    /// integration, or none found.
    public static func ids(_ registries: Registries?, soc: [String], power: [String]) -> Ids? {
        guard let registries, soc.count == 1 else { return nil }
        func device(_ id: String) -> String? {
            registries.entities.first { $0.entityId == id }?.deviceId.flatMap { $0.isEmpty ? nil : $0 }
        }
        guard let dev = device(soc[0]) ?? (power.count == 1 ? device(power[0]) : nil) else { return nil }
        let on = registries.entities.filter { $0.deviceId == dev && ($0.disabledBy ?? "").isEmpty }
        guard let profile = profiles.first(where: { p in on.contains { $0.platform == p.platform } }) else { return nil }
        let mine = on.filter { $0.platform == profile.platform }
        func pick(_ end: String?, _ domain: String) -> String? {
            guard let end else { return nil }
            let hits = mine.filter { $0.entityId.hasPrefix(domain + ".") && ($0.uniqueId ?? "").hasSuffix(end) }
            return hits.count == 1 ? hits[0].entityId : nil
        }
        let ids = Ids(chargeLimit: pick(profile.chargeLimit, "number"), reserve: pick(profile.reserve, "number"),
                      mode: pick(profile.mode, "select"), setpoint: pick(profile.setpoint, "number"), modes: profile.modes)
        return ids.all.isEmpty ? nil : ids
    }

    static let noState: Set<String> = ["unavailable", "unknown", ""]

    /// A setting's values from `min` to `max` in steps of `step` counted from `min`.
    public struct Range: Equatable, Sendable {
        public var min: Double
        public var max: Double
        public var step: Double
    }

    public struct Limit: Equatable, Sendable {
        public var entityId: String
        public var value: Double
        /// nil when the entity names no usable range: then it is shown, not set
        public var range: Range?
    }

    public struct ModeOption: Equatable, Hashable, Sendable {
        /// the option as Home Assistant has it
        public var raw: String
        public var key: String?
    }

    public struct Mode: Equatable, Sendable {
        public var entityId: String
        public var raw: String
        public var key: String?
        /// the select's options in its order; empty when it names none (then the mode is shown, not set)
        public var options: [ModeOption]
    }

    public struct Controls: Equatable, Sendable {
        public var chargeLimit: Limit?
        public var reserve: Limit?
        public var mode: Mode?
    }

    /// The range of a number entity (`batteryRange`); nil when min or max is missing or they make no range.
    static func range(_ e: HAEntity?) -> Range? {
        guard let a = e?.attributes, let min = a["min"]?.number, let max = a["max"]?.number else { return nil }
        let rawStep = a["step"] ?? .null
        let step: Double
        if case .null = rawStep { step = 1 } else if let s = rawStep.number { step = s } else { return nil }
        guard min.isFinite, max.isFinite, step.isFinite, min < max, step > 0 else { return nil }
        return Range(min: min, max: max, step: step)
    }

    /// `batteryControls` with `batteryDetails`: the three with what the window needs to set them.
    public static func controls(_ ids: Ids?, _ entities: [String: HAEntity]) -> Controls {
        func num(_ id: String?) -> Double? {
            guard let id, let s = entities[id]?.state, !noState.contains(s) else { return nil }
            return JSNumber.parse(s).flatMap { $0.isFinite ? $0 : nil }
        }
        let limit = num(ids?.chargeLimit).flatMap { $0 > 0 && $0 <= 100 ? $0 : nil }
        let res = num(ids?.reserve).flatMap { $0 >= 0 && $0 < (limit ?? 100) ? $0 : nil }
        func control(_ id: String?, _ value: Double?) -> Limit? {
            guard let id, let value else { return nil }
            return Limit(entityId: id, value: value, range: range(entities[id]))
        }
        var mode: Mode?
        if let ids, let id = ids.mode, let raw = entities[id]?.state, !noState.contains(raw) {
            let options = (entities[id]?.attributes["options"]?.array ?? []).compactMap(\.string).filter { !$0.isEmpty }
                .map { ModeOption(raw: $0, key: ids.modes[$0]) }
            mode = Mode(entityId: id, raw: raw, key: ids.modes[raw], options: options)
        }
        return Controls(chargeLimit: control(ids?.chargeLimit, limit), reserve: control(ids?.reserve, res), mode: mode)
    }

    // MARK: the sliders of the range

    static let eps = 1e-6
    private static func tidy(_ v: Double) -> Double { jsRound(v * 1e6) / 1e6 }

    public enum Knob: String, Sendable { case chargeLimit, reserve }

    public struct Slider: Equatable, Sendable {
        /// the stops in order: the grid of the range and Home Assistant's value (which may lie off it)
        public var stops: [Double]
        /// the first and last stop the slider may take now (the reserve stays below the charge limit)
        public var first: Int
        public var last: Int
        public init(stops: [Double], first: Int, last: Int) {
            self.stops = stops
            self.first = first
            self.last = last
        }
    }

    /// `batterySlider`: the grid of the range plus `keep`; only stops below the charge limit (`other`, for the reserve)
    /// or above the reserve may be taken. nil when none is left.
    public static func slider(_ knob: Knob, _ range: Range, keep: Double?, other: Double?) -> Slider? {
        let n = Int(((range.max - range.min) / range.step + eps).rounded(.down))
        let grid = (0...max(0, n)).map { tidy(range.min + Double($0) * range.step) }
        let stops = keep.map { k in grid.contains { abs($0 - k) <= eps } ? grid : (grid + [k]).sorted() } ?? grid
        func ok(_ v: Double) -> Bool {
            guard let other else { return true }
            return knob == .reserve ? v < other - eps : v > other + eps
        }
        guard let first = stops.firstIndex(where: ok) else { return nil }
        var last = first
        while last + 1 < stops.count, ok(stops[last + 1]) { last += 1 }
        return Slider(stops: stops, first: first, last: last)
    }

    // MARK: the command

    public enum CommandKind: String, Sendable { case idle, charge, discharge }

    /// What the battery does now: `watts` is 0 for `idle`, else above 0.
    public struct Command: Equatable, Sendable {
        public var kind: CommandKind
        public var watts: Double
        public init(kind: CommandKind, watts: Double) {
            self.kind = kind
            self.watts = watts
        }
    }

    /// The command a setpoint means (plus charges, minus discharges; under half a watt rests).
    public static func command(of setpoint: Double) -> Command {
        guard setpoint.isFinite, abs(setpoint) >= 0.5 else { return Command(kind: .idle, watts: 0) }
        return Command(kind: setpoint > 0 ? .charge : .discharge, watts: jsRound(abs(setpoint)))
    }

    public static func setpoint(of c: Command) -> Double {
        if c.kind == .idle || c.watts <= 0 { return 0 }
        return c.kind == .charge ? c.watts : -c.watts
    }

    public static let powerStep = 50.0
    public static let powerStart = 200.0

    /// The setpoint entity: its value now and the most it takes each way.
    public struct Setpoint: Equatable, Sendable {
        public var entityId: String
        /// nil while Home Assistant has none (unavailable)
        public var value: Double?
        public var maxCharge: Double
        public var maxDischarge: Double
    }

    public static func setpointControl(_ id: String?, _ entities: [String: HAEntity]) -> Setpoint? {
        guard let id, let e = entities[id], let min = e.attributes["min"]?.number, let max = e.attributes["max"]?.number,
              min.isFinite, max.isFinite, min < max else { return nil }
        let maxCharge = Swift.max(0, max.rounded(.down)) + 0, maxDischarge = Swift.max(0, (-min).rounded(.down)) + 0
        guard maxCharge > 0 || maxDischarge > 0 else { return nil }
        let raw = noState.contains(e.state) ? nil : JSNumber.parse(e.state)
        return Setpoint(entityId: id, value: raw.flatMap { $0.isFinite ? $0 : nil }, maxCharge: maxCharge, maxDischarge: maxDischarge)
    }

    /// The power slider's stops for one way: every 50 W up to the most, that most itself, and `keep`.
    public static func powerStops(_ most: Double, keep: Double? = nil) -> [Double] {
        guard most > 0 else { return [] }
        var stops: [Double] = []
        var w = powerStep
        while w <= most { stops.append(w); w += powerStep }
        if stops.last != most { stops.append(most) }
        if let keep, keep > 0, keep <= most, !stops.contains(keep) { stops.append(keep) }
        return stops.sorted()
    }

    /// The power a new command starts with: 200 W, or the nearest stop.
    public static func startPower(_ most: Double) -> Double {
        let stops = powerStops(most)
        guard var best = stops.first else { return 0 }
        for s in stops where abs(s - powerStart) < abs(best - powerStart) { best = s }
        return best
    }

    // MARK: the plan

    public static let planTag = "hapulse-batterie"
    public static let planName = "Batterie"
    static let day = 24 * 60

    /// One period of the plan with its setpoint (never 0; the time outside rests).
    public struct PlanPeriod: Equatable, Hashable, Sendable {
        public var from: String
        public var to: String
        public var setpoint: Double
        public init(from: String, to: String, setpoint: Double) {
            self.from = from
            self.to = to
            self.setpoint = setpoint
        }
        var period: TimePeriod { TimePeriod(from: from, to: to) }
    }

    /// One scheduler timeslot as `scheduler.add` and `scheduler.edit` take it.
    public struct Timeslot: Equatable, Sendable {
        public var start: String
        public var stop: String
        public var value: Double
        public var setpointId: String

        var json: JSONValue {
            .object(["start": .string(start), "stop": .string(stop),
                     "actions": .array([.object(["service": "number.set_value", "entity_id": .string(setpointId),
                                                 "service_data": .object(["value": .number(value)])])])])
        }
    }

    private static func sortedPeriods(_ periods: [PlanPeriod]) -> [PlanPeriod] {
        periods.enumerated().sorted { a, b in
            let l = (TimePeriods.minutes(a.element.from), TimePeriods.minutes(a.element.to), a.offset)
            let r = (TimePeriods.minutes(b.element.from), TimePeriods.minutes(b.element.to), b.offset)
            return l < r
        }.map(\.element)
    }

    /// The day in parts without gaps: the periods with their setpoint (an earlier one wins), 0 between them.
    static func planParts(_ periods: [PlanPeriod]) -> [(start: Int, stop: Int, value: Double)] {
        var parts: [(start: Int, stop: Int, value: Double)] = []
        func push(_ start: Int, _ stop: Int, _ value: Double) {
            guard stop > start else { return }
            if let last = parts.last, last.value == value, last.stop == start { parts[parts.count - 1].stop = stop }
            else { parts.append((start, stop, value)) }
        }
        var at = 0
        for p in sortedPeriods(periods) {
            let from = max(at, TimePeriods.minutes(p.from)), to = min(day, TimePeriods.minutes(p.to))
            push(at, from, 0)
            push(from, to, jsRound(p.setpoint))
            at = max(at, to)
        }
        push(at, day, 0)
        return parts
    }

    /// `HH:MM` as the scheduler writes it: midnight at the end is `00:00`.
    static func hhmm(_ minutes: Int) -> String {
        let t = max(0, min(day, minutes)) % day
        return String(format: "%02d:%02d", t / 60, t % 60)
    }

    public static func timeslots(_ periods: [PlanPeriod], _ setpointId: String) -> [Timeslot] {
        planParts(periods).map { Timeslot(start: hhmm($0.start), stop: hhmm($0.stop), value: $0.value, setpointId: setpointId) }
    }

    /// What the plan does at `minutes` past midnight (`batteryPlanAt`): the setpoint until it changes, also over
    /// midnight into tomorrow's first; `24:00` when the whole day is the same.
    public static func planAt(_ periods: [PlanPeriod], _ minutes: Int) -> (setpoint: Double, until: String) {
        let parts = planParts(periods)
        let i = parts.firstIndex { $0.start <= minutes && minutes < $0.stop }
        let part = i.map { parts[$0] } ?? parts[parts.count - 1]
        let first = parts[0]
        let until = part.stop == day && (i ?? -1) > 0 && first.value == part.value ? first.stop : part.stop
        return (part.value, TimePeriods.time(until))
    }

    public static let maxPeriods = 6
    public static let firstPeriod = TimePeriod(from: "18:00", to: "22:00")

    /// The periods with one more (`addBatteryPeriod`: the largest gap, the first in the evening), the new one with
    /// `setpoint`; nil when no more fit.
    public static func addPeriod(_ periods: [PlanPeriod], setpoint: Double) -> [PlanPeriod]? {
        guard let next = TimePeriods.add(periods.map { TimePeriod(from: $0.from, to: $0.to) }, max: maxPeriods, first: firstPeriod)
        else { return nil }
        var pool = periods
        return next.map { t in
            if let i = pool.firstIndex(where: { $0.from == t.from && $0.to == t.to }) { return pool.remove(at: i) }
            return PlanPeriod(from: t.from, to: t.to, setpoint: setpoint)
        }
    }

    /// The periods with one edge of one moved (`TimePeriods.move`), each keeping its setpoint.
    public static func movePeriod(_ periods: [PlanPeriod], _ index: Int, _ edge: TimePeriods.Edge, to minutes: Double) -> [PlanPeriod] {
        let moved = TimePeriods.move(periods.map { TimePeriod(from: $0.from, to: $0.to) }, index, edge, to: minutes)
        return zip(periods, moved).map { PlanPeriod(from: $1.from, to: $1.to, setpoint: $0.setpoint) }
    }

    /// HAPulse's battery plan in Home Assistant.
    public struct PlanState: Equatable, Sendable {
        public var entityId: String
        public var state: String
        /// the schedule runs (`on`, or `triggered` for the minute after a switch)
        public var on: Bool
        public var periods: [PlanPeriod]
        /// the schedule holds something HAPulse does not write: saving replaces it
        public var foreign: Bool
        /// the running period's setpoint and when it ends; nil when off
        public var now: Now?
        /// further schedules with the tag that run: HAPulse switches them off when it saves
        public var others: [String]

        public struct Now: Equatable, Sendable {
            public var setpoint: Double
            public var until: String
        }
    }

    /// `HH:MM` or `HH:MM:SS` in minutes (`hhmmToMinutes`); nil beyond 23:59.
    static func clock(_ s: String) -> Int? {
        let t = JSString.trim(s)
        let p = t.split(separator: ":", omittingEmptySubsequences: false)
        guard p.count == 2 || p.count == 3, (1...2).contains(p[0].count), p[1].count == 2, p.count == 2 || p[2].count == 2,
              p.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } }), let h = Int(p[0]), let m = Int(p[1]),
              h <= 23, m <= 59 else { return nil }
        return h * 60 + m
    }

    static func slot(_ v: JSONValue?) -> (start: Int, stop: Int)? {
        guard let s = v?.string else { return nil }
        let parts = s.components(separatedBy: " - ")
        guard parts.count == 2, let start = clock(parts[0]), let stop = clock(parts[1]) else { return nil }
        return (start, stop == 0 ? day : stop)
    }

    /// The value a slot's action sets, when it is `number.set_value` with a number.
    static func slotValue(_ action: JSONValue?) -> Double? {
        guard let a = action?.object, a["service"]?.string == "number.set_value" else { return nil }
        var data = a["data"]
        if data == nil || data == .null { data = a["service_data"] }
        guard let v = data?.object?["value"] else { return nil }
        let n: Double? = switch v {
        case .number(let d): d
        case .string(let s) where !JSString.trim(s).isEmpty: JSNumber.parse(s)
        default: nil
        }
        return n.flatMap { $0.isFinite ? $0 : nil }
    }

    static func isDaily(_ v: JSONValue?) -> Bool {
        guard let a = v?.array else { return false }
        if a.count == 1, a[0].string == "daily" { return true }
        let all = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
        return a.count == 7 && all.allSatisfy { d in a.contains { $0.string == d } }
    }

    /// The plan read from one schedule's attributes, and whether it is the way HAPulse writes it.
    static func parsePlan(_ e: HAEntity, _ setpointId: String) -> (periods: [PlanPeriod], foreign: Bool) {
        let a = e.attributes
        let slots = a["timeslots"]?.array ?? [], actions = a["actions"]?.array ?? [], targets = a["entities"]?.array ?? []
        var foreign = !isDaily(a["weekdays"]) || slots.isEmpty || slots.count != actions.count
        if !(targets.count == 1 && targets[0].string == setpointId) { foreign = true }
        var raw: [(start: Int, stop: Int, value: Double?)] = []
        for (i, s) in slots.enumerated() {
            guard let range = slot(s) else { foreign = true; continue }
            let value = slotValue(i < actions.count ? actions[i] : nil)
            if value == nil { foreign = true }
            raw.append((range.start, range.stop, value))
        }
        for (i, s) in raw.enumerated() where s.start != (i == 0 ? 0 : raw[i - 1].stop) || s.stop <= s.start { foreign = true }
        if let last = raw.last, last.stop != day { foreign = true }
        let periods = raw.compactMap { s -> PlanPeriod? in
            guard let v = s.value, v != 0, s.stop > s.start else { return nil }
            return PlanPeriod(from: TimePeriods.time(s.start), to: TimePeriods.time(s.stop), setpoint: jsRound(v))
        }
        return (sortedPeriods(periods), foreign)
    }

    static func runs(_ e: HAEntity?) -> Bool { e?.state == "on" || e?.state == "triggered" }

    public static func isPlanEntity(_ id: String, _ e: HAEntity?) -> Bool {
        guard let e, id.hasPrefix("switch.schedule_") else { return false }
        return e.attributes["tags"]?.array?.contains { $0.string == planTag } ?? false
    }

    private static func jsSorted(_ ids: [String]) -> [String] { ids.sorted { $0.utf16.lexicographicallyPrecedes($1.utf16) } }

    /// HAPulse's battery plan as Home Assistant has it; nil while there is none.
    public static func planState(_ entities: [String: HAEntity], _ setpointId: String?) -> PlanState? {
        guard let setpointId else { return nil }
        let ids = jsSorted(entities.keys.filter { isPlanEntity($0, entities[$0]) })
        guard let id = ids.first(where: { runs(entities[$0]) }) ?? ids.first, let e = entities[id] else { return nil }
        let (periods, foreign) = parsePlan(e, setpointId)
        let on = runs(e)
        var now: PlanState.Now?
        let slots = e.attributes["timeslots"]?.array ?? [], actions = e.attributes["actions"]?.array ?? []
        if on, let cur = e.attributes["current_slot"]?.number, cur.rounded() == cur, cur >= 0, cur < Double(slots.count) {
            let i = Int(cur)
            if let range = slot(slots[i]), let value = slotValue(i < actions.count ? actions[i] : nil) {
                now = PlanState.Now(setpoint: jsRound(value), until: TimePeriods.time(range.stop))
            }
        }
        let others = ids.filter { $0 != id && runs(entities[$0]) }
        return PlanState(entityId: id, state: e.state, on: on, periods: periods, foreign: foreign, now: now, others: others)
    }

    /// Schedules without HAPulse's tag that set the same setpoint and run.
    public static func rivals(_ entities: [String: HAEntity], _ setpointId: String) -> [String] {
        jsSorted(entities.keys.filter { id in
            guard let e = entities[id], id.hasPrefix("switch.schedule_"), !isPlanEntity(id, e), runs(e) else { return false }
            return e.attributes["entities"]?.array?.contains { $0.string == setpointId } ?? false
        })
    }

    // MARK: the steering as Home Assistant has it

    public struct Steer: Equatable, Sendable {
        public var setpoint: Setpoint
        public var plan: PlanState?
        public var rivals: [String]
    }

    public static func steer(_ setpointId: String?, _ entities: [String: HAEntity]) -> Steer? {
        guard let sp = setpointControl(setpointId, entities) else { return nil }
        return Steer(setpoint: sp, plan: planState(entities, sp.entityId), rivals: rivals(entities, sp.entityId))
    }

    /// How the window steers: a permanent command or the plan.
    public enum Steering: Equatable, Sendable {
        case command(Command)
        case plan([PlanPeriod])

        public var periods: [PlanPeriod]? { if case .plan(let p) = self { p } else { nil } }
    }

    /// What the window shows first: the plan while it runs; in another mode the plan when one is stored; else the
    /// command of the setpoint.
    public static func controlNow(_ steer: Steer, modeKey: String?) -> Steering {
        if let plan = steer.plan, plan.on || (modeKey != "manual" && !plan.periods.isEmpty) { return .plan(plan.periods) }
        return .command(command(of: steer.setpoint.value ?? 0))
    }

    public static func same(_ a: Steering, _ b: Steering) -> Bool {
        switch (a, b) {
        case (.command(let x), .command(let y)): setpoint(of: x) == setpoint(of: y)
        case (.plan(let x), .plan(let y)): timeslots(x, "x") == timeslots(y, "x")
        default: false
        }
    }

    public enum PlanProblem: String, Sendable { case empty, allDay }

    public static func planProblem(_ periods: [PlanPeriod]) -> PlanProblem? {
        if periods.isEmpty { return .empty }
        return timeslots(periods, "x").count == 1 ? .allDay : nil
    }

    public static func clamp(_ value: Double, _ sp: Setpoint) -> Double {
        jsRound(max(-sp.maxDischarge, min(sp.maxCharge, value)))
    }

    public static func outOfRange(_ periods: [PlanPeriod], _ sp: Setpoint) -> Bool {
        periods.contains { clamp($0.setpoint, sp) != jsRound($0.setpoint) }
    }

    /// The plan runs in the manual mode, but the setpoint is not the running period's.
    public static func mismatch(_ steer: Steer?, modeKey: String?) -> Bool {
        guard modeKey == "manual", let plan = steer?.plan, plan.on, let now = plan.now, let v = steer?.setpoint.value else { return false }
        return abs(now.setpoint - v) >= 0.5
    }

    // MARK: saving

    public enum Part: String, Sendable { case mode, chargeLimit, reserve, command, planOff, planOn, planAdd, planEdit, planRun }

    /// One Home Assistant call of a save.
    public struct Call: Equatable, Sendable {
        public var part: Part
        public var domain: String
        public var service: String
        public var data: JSONObject
        /// the call's target entity; the scheduler's own services name their schedule in `data`
        public var target: String?
        private var undoBox: [Call]
        /// what puts this call back when a later one fails
        public var undo: Call? { undoBox.first }

        init(_ part: Part, _ domain: String, _ service: String, _ data: JSONObject = [:], target: String? = nil, undo: Call? = nil) {
            self.part = part
            self.domain = domain
            self.service = service
            self.data = data
            self.target = target
            undoBox = undo.map { [$0] } ?? []
        }

        /// As the web's `BatteryCall` serializes.
        public var json: JSONValue {
            var o: JSONObject = ["part": .string(part.rawValue), "domain": .string(domain), "service": .string(service), "data": .object(data)]
            if let target { o["target"] = .string(target) }
            if let undo { o["undo"] = undo.json }
            return .object(o)
        }
    }

    /// The window's draft (nil = untouched).
    public struct Draft: Equatable, Sendable {
        public var mode: String?
        public var chargeLimit: Double?
        public var reserve: Double?
        public var control: Steering?
        public init(mode: String? = nil, chargeLimit: Double? = nil, reserve: Double? = nil, control: Steering? = nil) {
            self.mode = mode
            self.chargeLimit = chargeLimit
            self.reserve = reserve
            self.control = control
        }
    }

    /// `batteryWrites`: only what differs, the limits in the order that keeps the reserve below the charge limit, the
    /// mode last.
    public static func writes(_ controls: Controls, _ draft: Draft) -> [Call] {
        func write(_ part: Part, _ c: Limit?, _ v: Double?) -> Call? {
            guard let c, let v, abs(v - c.value) > eps else { return nil }
            return Call(part, "number", "set_value", ["value": .number(v)], target: c.entityId)
        }
        let lim = write(.chargeLimit, controls.chargeLimit, draft.chargeLimit)
        let res = write(.reserve, controls.reserve, draft.reserve)
        let reserveFirst = res != nil && draft.reserve != nil && (controls.chargeLimit == nil || draft.reserve! < controls.chargeLimit!.value)
        var out = (reserveFirst ? [res, lim] : [lim, res]).compactMap { $0 }
        if let mode = controls.mode, let m = draft.mode, m != mode.raw {
            out.append(Call(.mode, "select", "select_option", ["option": .string(m)], target: mode.entityId))
        }
        return out
    }

    static func planSwitch(_ part: Part, _ id: String, undo: Bool = false) -> Call {
        Call(part, "switch", part == .planOff ? "turn_off" : "turn_on", target: id, undo: undo ? planSwitch(.planOn, id) : nil)
    }

    /// The mode's key now; without a mode entity a setpoint means the manual mode.
    public static func modeKey(_ controls: Controls) -> String? { modeKey(controls, raw: nil) }

    static func modeKey(_ controls: Controls, raw: String?) -> String? {
        guard let mode = controls.mode else { return "manual" }
        guard let raw, raw != mode.raw else { return mode.key }
        return mode.options.first { $0.raw == raw }?.key
    }

    /// Both limits, also unchanged: a command carries the limits the integration remembers.
    static func limitCalls(_ controls: Controls, _ draft: Draft) -> [Call] {
        let limit = controls.chargeLimit?.range != nil ? draft.chargeLimit ?? controls.chargeLimit?.value : nil
        let res = controls.reserve?.range != nil ? draft.reserve ?? controls.reserve?.value : nil
        let lim = controls.chargeLimit.flatMap { c in limit.map { Call(.chargeLimit, "number", "set_value", ["value": .number($0)], target: c.entityId) } }
        let rsv = controls.reserve.flatMap { c in res.map { Call(.reserve, "number", "set_value", ["value": .number($0)], target: c.entityId) } }
        let reserveFirst = rsv != nil && res != nil && (controls.chargeLimit == nil || res! < controls.chargeLimit!.value)
        return (reserveFirst ? [rsv, lim] : [lim, rsv]).compactMap { $0 }
    }

    /// The steering the window shows and saves: the draft's, else what Home Assistant does now.
    public static func controlShown(_ controls: Controls, _ steer: Steer, _ draft: Draft) -> Steering {
        draft.control ?? controlNow(steer, modeKey: modeKey(controls))
    }

    /// `batterySaveCalls`: the calls of a save, in order.
    public static func saveCalls(_ controls: Controls, _ steer: Steer?, _ draft: Draft) -> [Call] {
        let e5 = writes(controls, draft)
        guard let steer else { return e5 }
        let mode = controls.mode
        let targetKey = modeKey(controls, raw: draft.mode ?? mode?.raw)
        let modeChanges = mode != nil && draft.mode != nil && draft.mode != mode?.raw
        let plan = steer.plan
        let othersOff = (plan?.others ?? []).map { planSwitch(.planOff, $0, undo: true) }
        let planOff = plan.map { $0.on ? [planSwitch(.planOff, $0.entityId, undo: true)] : [] } ?? []

        if targetKey != "manual" { return e5.isEmpty ? [] : planOff + othersOff + e5 }
        if draft.control == nil, !modeChanges { return e5 }

        let control = controlShown(controls, steer, draft)
        let manualRaw = mode.flatMap { m in m.options.first { $0.key == "manual" }?.raw ?? (m.key == "manual" ? m.raw : nil) }
        let modeCall = mode.flatMap { m in manualRaw.map { [Call(.mode, "select", "select_option", ["option": .string($0)], target: m.entityId)] } } ?? []
        let limits = limitCalls(controls, draft)
        let setpointId = steer.setpoint.entityId

        switch control {
        case .command(let c):
            let value = clamp(setpoint(of: c), steer.setpoint)
            return planOff + othersOff + limits + modeCall + [Call(.command, "number", "set_value", ["value": .number(value)], target: setpointId)]
        case .plan(let periods):
            if planProblem(periods) != nil { return [] }
            let clamped = periods.map { PlanPeriod(from: $0.from, to: $0.to, setpoint: clamp($0.setpoint, steer.setpoint)) }
            let slots = timeslots(clamped, setpointId)
            var out = othersOff + limits + modeCall
            let slotsJSON = JSONValue.array(slots.map(\.json))
            guard let plan else {
                out.append(Call(.planAdd, "scheduler", "add", ["name": .string(planName), "tags": .array([.string(planTag)]),
                                                                  "weekdays": .array(["daily"]), "repeat_type": "repeat",
                                                                  "timeslots": slotsJSON]))
                return out
            }
            let same = !plan.foreign && timeslots(plan.periods, setpointId) == slots
            if !same {
                out.append(Call(.planEdit, "scheduler", "edit", ["entity_id": .string(plan.entityId), "weekdays": .array(["daily"]),
                                                                   "repeat_type": "repeat", "timeslots": slotsJSON]))
            }
            if !plan.on { out.append(planSwitch(.planOn, plan.entityId)) }
            else if same { out.append(planRunCall(plan.entityId)) }
            return out
        }
    }

    /// What a save set, to check it a moment later.
    public struct Saved: Equatable, Sendable {
        public var modeKey: String?
        public var control: Steering?
    }

    public static func saved(_ controls: Controls, _ steer: Steer?, _ draft: Draft) -> Saved {
        let key = modeKey(controls, raw: draft.mode ?? controls.mode?.raw)
        let modeChanges = controls.mode != nil && draft.mode != nil && draft.mode != controls.mode?.raw
        let control = steer.flatMap { s in key == "manual" && (draft.control != nil || modeChanges) ? controlShown(controls, s, draft) : nil }
        return Saved(modeKey: key, control: control)
    }

    /// `batteryRecheck`: the calls to send once more a moment after a save, when Home Assistant shows something else.
    public static func recheck(_ controls: Controls, _ steer: Steer?, _ saved: Saved) -> [Call] {
        var out: [Call] = []
        if let mode = controls.mode, let key = saved.modeKey, !key.isEmpty, mode.key != key,
           let raw = mode.options.first(where: { $0.key == key })?.raw {
            out.append(Call(.mode, "select", "select_option", ["option": .string(raw)], target: mode.entityId))
        }
        guard let steer else { return out }
        if saved.modeKey != "manual" {
            if let plan = steer.plan, plan.on { out.insert(planSwitch(.planOff, plan.entityId), at: 0) }
            return out
        }
        switch saved.control {
        case nil: break
        case .command(let c)?:
            let want = clamp(setpoint(of: c), steer.setpoint)
            if let v = steer.setpoint.value, abs(v - want) >= 0.5 {
                out.append(Call(.command, "number", "set_value", ["value": .number(want)], target: steer.setpoint.entityId))
            }
        case .plan?:
            if let plan = steer.plan {
                if !plan.on { out.append(planSwitch(.planOn, plan.entityId)) }
                else if mismatch(steer, modeKey: "manual") { out.append(planRunCall(plan.entityId)) }
            }
        }
        return out
    }

    /// "Send again": the plan runs its current slot once more.
    public static func planRunCall(_ id: String) -> Call { Call(.planRun, "scheduler", "run_action", ["entity_id": .string(id)]) }

    /// "Switch the plan off" while the battery cannot be reached.
    public static func planOffCall(_ id: String) -> Call { planSwitch(.planOff, id) }

    // MARK: the window (`EnergyBatteryWindow.tsx`)

    /// What the window shows and what ✓ does, from Home Assistant's state and the draft.
    public struct Window: Equatable, Sendable {
        public var modeSettable: Bool
        /// the mode's rows: the select's options, and the mode now when they do not name it
        public var modeRows: [ModeOption]
        public var shownMode: String
        /// the mode chosen here, when it differs from Home Assistant's
        public var newMode: ModeOption?
        public var shownKey: String?
        /// the steering is shown (the manual mode, or no mode entity)
        public var steering: Bool
        /// the setpoint can be reached (else the steering is shown, not changed)
        public var reachable: Bool
        public var controlNow: Steering?
        public var shownControl: Steering?
        public var controlChanged: Bool
        public var planCut: Bool
        public var saveDraft: Draft
        /// something was changed here (swiping the window away would lose it)
        public var changed: Bool
        public var calls: [Call]
        public var planProblem: PlanProblem?
        public var steerWaits: Bool
        /// ✓ waits
        public var blocked: Bool
        /// ✓ is offered at all
        public var canSet: Bool
        /// the automatic mode while HAPulse's plan still runs
        public var planStillOn: Bool
        /// other schedules on the setpoint run outside the manual mode
        public var rivalsAuto: Bool
    }

    public static func window(_ controls: Controls, _ steer: Steer?, _ draft: Draft, quickBusy: Bool = false) -> Window {
        let mode = controls.mode
        let modeSettable = !(mode?.options.isEmpty ?? true)
        var rows: [ModeOption] = []
        if let mode {
            rows = mode.options
            if !rows.contains(where: { $0.raw == mode.raw }) { rows.append(ModeOption(raw: mode.raw, key: mode.key)) }
        }
        let shownMode = draft.mode ?? mode?.raw ?? ""
        let newMode = mode.flatMap { m in draft.mode.flatMap { d in d != m.raw ? rows.first { $0.raw == d } : nil } }
        let shownKey = mode.map { m in newMode.map(\.key) ?? m.key } ?? nil
        let steering = steer != nil && (shownKey == "manual" || mode == nil)
        let reachable = steer?.setpoint.value != nil
        let now = steer.map { controlNow($0, modeKey: modeKey(controls)) }
        let shown = steer.map { controlShown(controls, $0, draft) }
        let controlChanged = draft.control != nil && now != nil && !same(draft.control!, now!)
        var planCut = false
        if steering, reachable, !controlChanged, let periods = shown?.periods, let steer, steer.plan != nil {
            planCut = outOfRange(periods, steer.setpoint)
        }
        let saveControl: Steering? = !reachable ? nil : controlChanged ? draft.control : planCut ? shown : nil
        var saveDraft = draft
        saveDraft.control = saveControl
        let changed = !writes(controls, draft).isEmpty || controlChanged
        let calls = changed || saveControl != nil ? saveCalls(controls, steer, saveDraft) : []
        let toManual = newMode?.key == "manual"
        let savesSteering = steering && (saveControl != nil || toManual)
        let problem = savesSteering ? shown?.periods.flatMap(planProblem) : nil
        let steerWaits = steer != nil && !reachable && (controlChanged || toManual)
        let canSet = modeSettable || controls.chargeLimit?.range != nil || controls.reserve?.range != nil || reachable
        let planStillOn = (steer?.plan?.on ?? false) && mode != nil && mode?.key != "manual" && newMode == nil
        let rivalsAuto = !(steer?.rivals.isEmpty ?? true) && mode != nil && shownKey != "manual"
        return Window(modeSettable: modeSettable, modeRows: rows, shownMode: shownMode, newMode: newMode, shownKey: shownKey,
                      steering: steering, reachable: reachable, controlNow: now, shownControl: shown, controlChanged: controlChanged,
                      planCut: planCut, saveDraft: saveDraft, changed: changed, calls: calls, planProblem: problem,
                      steerWaits: steerWaits, blocked: problem != nil || steerWaits || quickBusy, canSet: canSet,
                      planStillOn: planStillOn, rivalsAuto: rivalsAuto)
    }

    // MARK: JS numbers

    /// `Math.round`: halves up (−2.5 → −2), never −0.
    static func jsRound(_ v: Double) -> Double { (v + 0.5).rounded(.down) + 0 }
}
