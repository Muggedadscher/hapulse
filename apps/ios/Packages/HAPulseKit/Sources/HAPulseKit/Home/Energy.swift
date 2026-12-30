import Foundation

/// What the overview's energy card needs of Home Assistant's energy settings (`energy/get_prefs`, web `EnergyPreferences`):
/// the statistics of grid, solar and battery. Both grid formats are read: the lists `flow_from`/`flow_to` and the flat
/// one, where each connection names its import and export itself. Gas, water, devices and prices come with the energy page.
public struct EnergyPrefs: Equatable, Sendable {
    public struct Battery: Equatable, Sendable {
        /// Its charge (%), its power (W, positive = discharging) and its usable capacity (kWh).
        public var soc: String?
        public var power: String?
        public var capacity: Double?
        /// Its energy counters: into it and out of it.
        public var charged: String?
        public var discharged: String?
    }

    public var gridFrom: [String] = [], gridTo: [String] = [], solar: [String] = []
    public var batteryOut: [String] = [], batteryIn: [String] = []
    public var batteries: [Battery] = []
    public var hasGrid = false, hasSolar = false, hasBattery = false

    public init(_ json: JSONValue) {
        func id(_ v: JSONValue?, _ key: String) -> String? { v?[key]?.string.flatMap { $0.isEmpty ? nil : $0 } }
        func legs(_ s: JSONValue, _ list: String, _ key: String) -> [String] {
            if let flows = s[list]?.array, !flows.isEmpty { return flows.compactMap { id($0, key) } }
            return id(s, key).map { [$0] } ?? []
        }
        for s in json["energy_sources"]?.array ?? [] {
            switch s["type"]?.string {
            case "grid":
                hasGrid = true
                gridFrom += legs(s, "flow_from", "stat_energy_from")
                gridTo += legs(s, "flow_to", "stat_energy_to")
            case "solar":
                hasSolar = true
                if let from = id(s, "stat_energy_from") { solar.append(from) }
            case "battery":
                hasBattery = true
                if let out = id(s, "stat_energy_from") { batteryOut.append(out) }
                if let into = id(s, "stat_energy_to") { batteryIn.append(into) }
                batteries.append(Battery(soc: id(s, "stat_soc"), power: id(s, "stat_rate"), capacity: s["capacity"]?.number,
                                         charged: id(s, "stat_energy_to"), discharged: id(s, "stat_energy_from")))
            default: break
            }
        }
    }

    /// Something the card can show: without grid, solar and battery there is no home consumption.
    public var isConfigured: Bool { !statisticIds.isEmpty }

    /// The statistics to ask for, each once.
    public var statisticIds: [String] {
        var seen: Set<String> = []
        return (gridFrom + gridTo + solar + batteryOut + batteryIn).filter { seen.insert($0).inserted }
    }
}

/// Long-term statistics by id (`recorder/statistics_during_period`): per bucket its start and how much was added (kWh).
public struct EnergyStatistics: Equatable, Sendable {
    public struct Row: Equatable, Sendable {
        public var start: Date
        public var change: Double
    }

    public var rows: [String: [Row]]

    public init(rows: [String: [Row]] = [:]) { self.rows = rows }

    public init(_ json: JSONValue) {
        rows = (json.object ?? [:]).mapValues { list in
            (list.array ?? []).compactMap { r in
                r["start"]?.number.map { Row(start: Date(timeIntervalSince1970: $0 / 1000), change: r["change"]?.number ?? 0) }
            }
        }
    }

    /// Only the rows that start before `end` (the comparison stops at the last full hour).
    public func before(_ end: Date) -> EnergyStatistics {
        EnergyStatistics(rows: rows.mapValues { $0.filter { $0.start < end } })
    }

    func sum(_ ids: [String]) -> Double {
        ids.reduce(0) { total, id in total + (rows[id] ?? []).reduce(0) { $0 + $1.change } }
    }
}

public enum EnergyPeriod: String, CaseIterable, Sendable { case day, week, month }

/// The overview's energy card (port of core `glasEnergy.ts` and of what it uses of `energy.ts` and `energyFlow.ts`): the
/// hours of today or the last 7 or 30 days up to today, one bar per hour or day of what the home used, split by where it
/// came from. Local calendar, so a day of the clock change has 23 or 25 hours.
public enum Energy {
    public struct Window: Equatable, Sendable {
        public var period: EnergyPeriod
        /// The buckets' limits, one more than buckets.
        public var bounds: [Date]
        /// Home Assistant's bucket (`hour` or `day`).
        public var bucket: String { period == .day ? "hour" : "day" }
    }

    public struct Bar: Equatable, Sendable {
        public var start: Date
        public var end: Date
        /// What the home used (kWh), by origin.
        public var grid = 0.0, battery = 0.0, solar = 0.0, total = 0.0
        /// A statistics row fell into this bucket.
        public var hasData = false
        /// Starts after now.
        public var future: Bool
        /// Contains now: still running.
        public var current: Bool

        /// Still to come, or running without a row yet: no value to show.
        public var isStub: Bool { future || (current && !hasData) }
    }

    /// What the home used, by origin (the part of `Allocation` the card shows).
    struct HomeUse: Equatable { var solar, battery, grid: Double }

    /// The flows of one bucket (web `EnergyAllocation`): where solar, battery and grid went; `home` is what the home used.
    public struct Allocation: Equatable, Sendable {
        public var solarHome = 0.0, solarBattery = 0.0, solarGrid = 0.0, batteryHome = 0.0, batteryGrid = 0.0
        public var gridHome = 0.0, gridBattery = 0.0, home = 0.0
    }

    static func positive(_ v: Double) -> Double { v.isFinite && v > 0 ? v : 0 }

    static func allocate(solar: Double, batteryOut: Double, gridIn: Double, batteryIn: Double, gridOut: Double) -> HomeUse {
        let a = allocation(solar: solar, batteryOut: batteryOut, gridIn: gridIn, batteryIn: batteryIn, gridOut: gridOut)
        return HomeUse(solar: a.solarHome, battery: a.batteryHome, grid: a.gridHome)
    }

    /// Home Assistant's order (web `allocateEnergy`): grid import beyond what the home used went into the battery; the
    /// battery charges from solar, the solar left over is exported, an export beyond it came from the battery, a charge
    /// beyond the solar came from the grid; what the home used comes from solar, then the battery, then the grid.
    public static func allocation(solar: Double, batteryOut: Double, gridIn: Double, batteryIn: Double, gridOut: Double) -> Allocation {
        var s = positive(solar), bo = positive(batteryOut), gi = positive(gridIn), bi = positive(batteryIn), go = positive(gridOut)
        var need = max(0, gi + s + bo - go - bi)
        var gridBattery = max(0, min(bi, gi - need))
        bi -= gridBattery
        gi -= gridBattery
        let solarBattery = min(s, bi)
        bi -= solarBattery
        s -= solarBattery
        let solarGrid = min(s, go)
        go -= solarGrid
        s -= solarGrid
        let batteryGrid = min(bo, go)
        bo -= batteryGrid
        let moreFromGrid = min(gi, bi)
        gridBattery += moreFromGrid
        gi -= moreFromGrid
        let solarHome = min(need, s)
        need -= solarHome
        let batteryHome = min(bo, need)
        need -= batteryHome
        let gridHome = min(need, gi)
        return Allocation(solarHome: solarHome, solarBattery: solarBattery, solarGrid: solarGrid, batteryHome: batteryHome,
                          batteryGrid: batteryGrid, gridHome: gridHome, gridBattery: gridBattery, home: solarHome + batteryHome + gridHome)
    }

    private static func days(_ t: Date, _ n: Int, _ calendar: Calendar) -> Date { calendar.date(byAdding: .day, value: n, to: t) ?? t }

    public static func window(_ period: EnergyPeriod, now: Date, calendar: Calendar = .current) -> Window {
        let today = calendar.startOfDay(for: now)
        func midnight(_ n: Int) -> Date { calendar.startOfDay(for: days(today, n, calendar)) }
        switch period {
        case .day:
            let next = midnight(1)
            return Window(period: period, bounds: Array(stride(from: today, to: next, by: 3600)) + [next])
        case .week: return Window(period: period, bounds: (-6...1).map(midnight))
        case .month: return Window(period: period, bounds: (-29...1).map(midnight))
        }
    }

    /// One bar per bucket; a statistics row counts for the bucket that contains its start.
    public static func bars(_ window: Window, _ prefs: EnergyPrefs, _ stats: EnergyStatistics, now: Date) -> [Bar] {
        let b = window.bounds
        var bars = zip(b, b.dropFirst()).map { Bar(start: $0, end: $1, future: $0 > now, current: $0 <= now && now < $1) }
        // the rows with the same start are one value first, so a negative correction takes off what the others added
        func series(_ ids: [String]) -> [Date: Double] {
            ids.reduce(into: [:]) { out, id in for r in stats.rows[id] ?? [] { out[r.start, default: 0] += r.change } }
        }
        let all = [prefs.solar, prefs.batteryOut, prefs.gridFrom, prefs.batteryIn, prefs.gridTo].map(series)
        var raw = Array(repeating: [0.0, 0, 0, 0, 0], count: bars.count)
        for start in Set(all.flatMap(\.keys)).sorted() {
            guard let i = bars.lastIndex(where: { $0.start <= start }), start < bars[i].end else { continue }
            bars[i].hasData = true
            for k in all.indices { raw[i][k] += positive(all[k][start] ?? 0) }
        }
        for i in bars.indices {
            let r = raw[i], use = allocate(solar: r[0], batteryOut: r[1], gridIn: r[2], batteryIn: r[3], gridOut: r[4])
            bars[i].solar = use.solar
            bars[i].battery = use.battery
            bars[i].grid = use.grid
            bars[i].total = use.solar + use.battery + use.grid
        }
        return bars
    }

    /// What the home used altogether (kWh).
    public static func home(_ prefs: EnergyPrefs, _ stats: EnergyStatistics) -> Double {
        stats.sum(prefs.gridFrom) + stats.sum(prefs.solar) + stats.sum(prefs.batteryOut) - stats.sum(prefs.gridTo) - stats.sum(prefs.batteryIn)
    }

    /// The spans the comparison compares: from the window's start to the last full hour (where Home Assistant's hourly
    /// statistics end), and the same one 1, 7 or 30 days earlier at the same local times.
    public static func compare(_ window: Window, now: Date, calendar: Calendar = .current) -> (current: Range<Date>, previous: Range<Date>) {
        let start = window.bounds[0]
        let end = max(start, Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 3600).rounded(.down) * 3600))
        let shift = switch window.period { case .day: -1; case .week: -7; case .month: -30 }
        let from = days(start, shift, calendar)
        return (start..<end, from..<max(from, days(end, shift, calendar)))
    }

    /// The change in whole percent; nil with nothing to compare with.
    public static func change(_ current: Double, _ previous: Double) -> Int? {
        guard current.isFinite, previous.isFinite, previous > 0 else { return nil }
        // JavaScript rounds halves up
        return Int(((current - previous) / previous * 100 + 0.5).rounded(.down))
    }

    /// The axis: three lines 0, step, 2·step with the smallest "nice" step whose top covers `highest`.
    public static func axisStep(_ highest: Double) -> Double {
        let need = max(highest, 0.5) / 2
        let magnitude = pow(10, log10(need).rounded(.down))
        let nice = [1, 2, 2.5, 5, 10].first { $0 * magnitude >= need - 1e-9 } ?? 10
        return (nice * magnitude * 1e6).rounded() / 1e6
    }

    /// The average of the completed buckets with data, nil without one.
    public static func average(_ bars: [Bar]) -> Double? {
        let done = bars.filter { !$0.future && !$0.current && $0.hasData }
        return done.isEmpty ? nil : done.reduce(0) { $0 + $1.total } / Double(done.count)
    }
}

/// The home battery right now (port of `energyBatteryIds`, `findBatteryDetails`, `combinedSoc`, the state of `batteryStatus`
/// and of their use in `useBatteryNow`).
public enum EnergyBattery {
    public enum State: String, Sendable { case charging, discharging, full, reserve, idle }

    public struct Now: Equatable, Sendable {
        /// The charge of all batteries together (%); nil while one does not report it.
        public var soc: Double?
        /// nil when it is not certain: without a power sensor only "full" and "reserve reached" are.
        public var state: State?
    }

    /// Power below this is no flow (W, core `POWER_FLOW_MIN`).
    static let flowMin = 50.0
    /// The charge limit and the reserve per integration, by the end of the settings' `unique_id` (`BATTERY_PROFILES`).
    static let profiles = [(platform: "aecc_battery", full: "_max_soc", reserve: "_min_soc")]
    private static let factors: [String: Double] = ["W": 1, "kW": 1000, "MW": 1_000_000, "GW": 1_000_000_000, "mW": 0.001]

    /// What the battery's window shows (web `useBatteryNow` with `batteryStatus`): the line's charge and state, and the
    /// power, the capacity, the times, the limits and the mode.
    public struct Detail: Equatable, Sendable {
        public var now: Now
        /// W, plus = discharging; nil without a reading of every battery
        public var power: Double?
        /// kWh, nil unless every battery names one
        public var capacity: Double?
        /// "full at about" (charging) and "lasts until about" (discharging, with a reserve), ms on the quarter hour
        public var fullAt: Int64?
        public var until: Int64?
        public var chargeLimit: Double?
        public var reserve: Double?
        /// the mode: HAPulse's name for it (`auto`, `manual`) or nil, and Home Assistant's option as it is
        public var modeKey: String?
        public var modeRaw: String?
        /// The charge sensors and their capacities (when every one has one), for the history.
        public var socIds: [String]
        public var capacities: [Double]?
        /// Their energy counters, one per battery; empty when one battery has none.
        public var chargedIds: [String]
        public var dischargedIds: [String]
    }

    /// The modes HAPulse names, per integration (`BATTERY_PROFILES.modes`), and the mode's `unique_id` ending.
    static let modes: [String: (end: String, names: [String: String])] = [
        "aecc_battery": ("_work_mode", ["Self-Consumption (AI)": "auto", "Custom / Manual": "manual"]),
    ]

    /// nil without a battery whose charge is an entity.
    public static func detail(_ prefs: EnergyPrefs, _ entities: [String: HAEntity], _ registries: Registries?,
                              now date: Date = .now) -> Detail? {
        let list = prefs.batteries.filter { $0.soc != nil }
        let socs = list.compactMap { entities[$0.soc ?? ""] }
        guard !list.isEmpty, socs.count == list.count else { return nil }
        let powerIds = list.compactMap(\.power), everyPower = powerIds.count == list.count ? powerIds : []
        let caps = list.map { $0.capacity ?? 0 }
        let capacities = caps.allSatisfy { $0 > 0 } ? caps : nil
        let soc = combined(socs.map { finite($0.state) }, capacities)
        let powers = everyPower.map { watts(entities[$0]) }
        let power: Double? = powers.isEmpty || powers.contains(nil) ? nil : powers.reduce(0) { $0 + ($1 ?? 0) }
        let capacity = capacities.map { $0.reduce(0, +) }
        let socIds = list.compactMap(\.soc)
        let charged = list.compactMap(\.charged), discharged = list.compactMap(\.discharged)
        let limits = limits(registries, soc: socIds, power: everyPower, entity: { entities[$0] })
        let mode = mode(registries, soc: socIds, power: everyPower, entities)
        var d = Detail(now: Now(soc: soc, state: nil), power: power, capacity: capacity, chargeLimit: limits.full,
                       reserve: limits.reserve, modeKey: mode?.key, modeRaw: mode?.raw, socIds: socIds, capacities: capacities,
                       chargedIds: charged.count == list.count ? charged : [], dischargedIds: discharged.count == list.count ? discharged : [])
        guard let soc else { return d }
        let st = status(soc, power, capacity: capacity, now: date, full: limits.full, reserve: limits.reserve)
        d.now.state = power != nil || st.state == .full || st.state == .reserve ? st.state : nil
        d.fullAt = st.at
        d.until = st.until
        return d
    }

    /// `batteryStatus` with its times: charging to the charge limit, discharging to the reserve, rounded to the quarter
    /// hour on the epoch and never one that has passed; nil beyond 24 h, without capacity or below 50 W.
    static func status(_ soc: Double, _ power: Double?, capacity: Double?, now: Date, full limit: Double?,
                       reserve: Double?) -> (state: State, at: Int64?, until: Int64?) {
        let state = state(soc, power, full: limit, reserve: reserve)
        let p = power ?? 0
        let nowMs = (now.timeIntervalSince1970 * 1000).rounded(.down)
        func time(_ points: Double) -> Int64? {
            guard let capacity, capacity > 0, points > 0 else { return nil }
            let hours = points / 100 * capacity / (abs(p) / 1000)
            guard hours <= 24 else { return nil }
            let q = ((nowMs + hours * 3_600_000) / 900_000 + 0.5).rounded(.down) * 900_000 // JS Math.round
            return Int64(max(q, (nowMs / 900_000).rounded(.up) * 900_000))
        }
        switch state {
        case .charging: return (state, time((limit ?? 100) - soc), nil)
        case .discharging: return (state, nil, reserve.flatMap { time(soc - $0) })
        default: return (state, nil, nil)
        }
    }

    /// The one battery's mode (`findBatteryDetails` with `batteryDetails`): nil without the entity or a state.
    static func mode(_ registries: Registries?, soc: [String], power: [String],
                     _ entities: [String: HAEntity]) -> (key: String?, raw: String)? {
        guard let registries, soc.count == 1 else { return nil }
        func device(_ id: String) -> String? {
            registries.entities.first { $0.entityId == id }?.deviceId.flatMap { $0.isEmpty ? nil : $0 }
        }
        guard let device = device(soc[0]) ?? (power.count == 1 ? device(power[0]) : nil) else { return nil }
        let on = registries.entities.filter { $0.deviceId == device && ($0.disabledBy ?? "").isEmpty }
        guard let platform = profiles.first(where: { p in on.contains { $0.platform == p.platform } })?.platform,
              let profile = modes[platform] else { return nil }
        let hits = on.filter { $0.platform == platform && $0.entityId.hasPrefix("select.") && ($0.uniqueId ?? "").hasSuffix(profile.end) }
        guard hits.count == 1, let raw = entities[hits[0].entityId]?.state, !["unavailable", "unknown", ""].contains(raw) else { return nil }
        return (profile.names[raw], raw)
    }

    /// nil without a battery whose charge is an entity.
    public static func now(_ prefs: EnergyPrefs, _ entities: [String: HAEntity], _ registries: Registries?) -> Now? {
        now(prefs, registries) { entities[$0] }
    }

    /// Asks for the battery's own entities only.
    public static func now(_ prefs: EnergyPrefs, _ registries: Registries?, entity: (String) -> HAEntity?) -> Now? {
        let list = prefs.batteries.filter { $0.soc != nil }
        let socs = list.compactMap { entity($0.soc ?? "") }
        guard !list.isEmpty, socs.count == list.count else { return nil }
        let powerIds = list.compactMap(\.power), everyPower = powerIds.count == list.count ? powerIds : []
        let capacities = list.map { $0.capacity ?? 0 }
        let soc = combined(socs.map { finite($0.state) }, capacities.allSatisfy { $0 > 0 } ? capacities : nil)
        let powers = everyPower.map { watts(entity($0)) }
        let power: Double? = powers.isEmpty || powers.contains(nil) ? nil : powers.reduce(0) { $0 + ($1 ?? 0) }
        guard let soc else { return Now(soc: nil, state: nil) }
        let limits = limits(registries, soc: list.compactMap(\.soc), power: everyPower, entity: entity)
        let state = state(soc, power, full: limits.full, reserve: limits.reserve)
        return Now(soc: soc, state: power != nil || state == .full || state == .reserve ? state : nil)
    }

    private static func finite(_ s: String) -> Double? { JSCompare.parseFloat(s).flatMap { $0.isFinite ? $0 : nil } }

    private static func watts(_ e: HAEntity?) -> Double? {
        guard let e, let v = finite(e.state) else { return nil }
        guard let unit = e.attributes["unit_of_measurement"]?.string else { return v }
        return factors[unit].map { v * $0 }
    }

    /// Weighted by capacity when every battery has one, else the plain mean.
    private static func combined(_ values: [Double?], _ capacities: [Double]?) -> Double? {
        let known = values.compactMap { $0 }
        guard !known.isEmpty, known.count == values.count else { return nil }
        let w = capacities ?? known.map { _ in 1 }
        return zip(known, w).reduce(0) { $0 + $1.0 * $1.1 } / w.reduce(0, +)
    }

    /// "Full" from half a point below the charge limit (100 % without one), "reserve reached" the same way above the
    /// reserve; a battery at rest can sit 1.5 points beside its own limits and still counts as there.
    static func state(_ soc: Double, _ power: Double?, full limit: Double?, reserve: Double?) -> State {
        let charging = (power ?? 0) <= -flowMin, discharging = (power ?? 0) >= flowMin
        let full = limit ?? 100, atLimit = 1.5
        let resting = power != nil && !charging && !discharging && (reserve.map { full - $0 > 2 * atLimit } ?? true)
        if !discharging, soc >= full - 0.5 || (limit != nil && resting && soc >= full - atLimit) { return .full }
        if let reserve, !charging, soc <= reserve + 0.5 || (resting && soc <= reserve + atLimit) { return .reserve }
        return charging ? .charging : discharging ? .discharging : .idle
    }

    /// The one battery's own limits: on the device of its charge (else power) sensor, the integration's settings with the
    /// known ending; nothing for more than one battery, another integration or two settings that match.
    static func limits(_ registries: Registries?, soc: [String], power: [String],
                       entity: (String) -> HAEntity?) -> (full: Double?, reserve: Double?) {
        guard let registries, soc.count == 1 else { return (nil, nil) }
        func device(_ id: String) -> String? {
            registries.entities.first { $0.entityId == id }?.deviceId.flatMap { $0.isEmpty ? nil : $0 }
        }
        guard let device = device(soc[0]) ?? (power.count == 1 ? device(power[0]) : nil) else { return (nil, nil) }
        let on = registries.entities.filter { $0.deviceId == device && ($0.disabledBy ?? "").isEmpty }
        guard let profile = profiles.first(where: { p in on.contains { $0.platform == p.platform } }) else { return (nil, nil) }
        func value(_ end: String) -> Double? {
            let hits = on.filter { $0.platform == profile.platform && $0.entityId.hasPrefix("number.") && ($0.uniqueId ?? "").hasSuffix(end) }
            return hits.count == 1 ? entity(hits[0].entityId).flatMap { Double($0.state) }.flatMap { $0.isFinite ? $0 : nil } : nil
        }
        let full = value(profile.full).flatMap { $0 > 0 && $0 <= 100 ? $0 : nil }
        return (full, value(profile.reserve).flatMap { $0 >= 0 && $0 < (full ?? 100) ? $0 : nil })
    }
}
