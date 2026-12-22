import Foundation

/// The energy page's periods (web `EnergyPeriod`): calendar periods, unlike the overview card's last 7 / 30 days.
public enum EnergyPagePeriod: String, CaseIterable, Sendable { case today, week, month, year }

/// Home Assistant's energy settings as the energy page reads them (web `EnergyPreferences`, `energy/get_prefs`): every
/// source with its prices, gas, water and the devices. Both grid formats: the lists `flow_from`/`flow_to` and the flat
/// one, where a connection names its import, export and their prices itself.
public struct EnergySetup: Equatable, Sendable {
    /// One import or export of a grid connection: its statistic, a cost (import) or compensation (export) statistic,
    /// and a price as a number or an entity.
    public struct Leg: Equatable, Sendable {
        public var stat: String?
        public var cost: String?
        public var priceEntity: String?
        public var price: Double?
    }

    public struct Grid: Equatable, Sendable {
        public var fromIds: [String] = [], toIds: [String] = []
        /// What `energyStatisticIds` adds for the costs, in its order.
        var costIds: [String] = []
        public var from: [Leg] = [], to: [Leg] = []
    }

    public struct Meter: Equatable, Sendable {
        public var stat: String?
        public var cost: String?
        /// Gas only: the unit the settings name.
        public var unit: JSONValue?
    }

    public struct Device: Equatable, Sendable {
        public var stat: String
        public var name: String?
    }

    public var grids: [Grid] = []
    public var solar: [String?] = []
    public var batteryOut: [String?] = [], batteryIn: [String?] = []
    public var gas: [Meter] = [], water: [Meter] = []
    public var devices: [Device] = [], waterDevices: [Device] = []
    /// Every source of a known kind, in the settings' order (for the statistics' order).
    private var order: [Source] = []
    private var sourceCount = 0

    private enum Source: Equatable, Sendable { case grid(Int), solar(Int), battery(Int), gas(Int), water(Int) }

    public init(_ json: JSONValue) {
        /// A JavaScript-truthy string: present and not empty.
        func str(_ v: JSONValue?) -> String? { v?.string.flatMap { $0.isEmpty ? nil : $0 } }
        func list(_ v: JSONValue?) -> [JSONValue] { v?.array ?? [] }
        let sources = list(json["energy_sources"])
        sourceCount = sources.count
        for s in sources {
            switch s["type"]?.string {
            case "grid":
                var g = Grid()
                let flowFrom = list(s["flow_from"]), flowTo = list(s["flow_to"])
                g.fromIds = flowFrom.isEmpty ? (str(s["stat_energy_from"]).map { [$0] } ?? []) : flowFrom.compactMap { str($0["stat_energy_from"]) }
                g.toIds = flowTo.isEmpty ? (str(s["stat_energy_to"]).map { [$0] } ?? []) : flowTo.compactMap { str($0["stat_energy_to"]) }
                // the import legs: the list, or the flat format's import
                if !flowFrom.isEmpty {
                    g.from = flowFrom.map { Leg(stat: str($0["stat_energy_from"]), cost: str($0["stat_cost"]),
                                                priceEntity: str($0["entity_energy_price"]), price: $0["number_energy_price"]?.number) }
                } else if let from = str(s["stat_energy_from"]) {
                    g.from = [Leg(stat: from, cost: str(s["stat_cost"]), priceEntity: str(s["entity_energy_price"]), price: s["number_energy_price"]?.number)]
                }
                // the export legs (web `gridFlowToLegs`): the list, or the flat format's export with its compensation
                if !flowTo.isEmpty {
                    g.to = flowTo.map { Leg(stat: str($0["stat_energy_to"]), cost: str($0["stat_compensation"]),
                                            priceEntity: str($0["entity_energy_price"]), price: $0["number_energy_price"]?.number) }
                } else if let to = str(s["stat_energy_to"]) {
                    g.to = [Leg(stat: to, cost: str(s["stat_compensation"]), priceEntity: str(s["entity_energy_price_export"]),
                                price: s["number_energy_price_export"]?.number)]
                }
                g.costIds = flowFrom.compactMap { str($0["stat_cost"]) } + g.to.compactMap(\.cost) + (str(s["stat_cost"]).map { [$0] } ?? [])
                order.append(.grid(grids.count))
                grids.append(g)
            case "solar":
                order.append(.solar(solar.count))
                solar.append(s["stat_energy_from"]?.string)
            case "battery":
                order.append(.battery(batteryOut.count))
                batteryOut.append(s["stat_energy_from"]?.string)
                batteryIn.append(s["stat_energy_to"]?.string)
            case "gas":
                order.append(.gas(gas.count))
                gas.append(Meter(stat: s["stat_energy_from"]?.string, cost: str(s["stat_cost"]), unit: s["unit_of_measurement"]))
            case "water":
                order.append(.water(water.count))
                water.append(Meter(stat: s["stat_energy_from"]?.string, cost: str(s["stat_cost"])))
            default: break
            }
        }
        func devs(_ v: JSONValue?) -> [Device] {
            list(v).compactMap { d in d["stat_consumption"]?.string.map { Device(stat: $0, name: d["name"]?.string) } }
        }
        devices = devs(json["device_consumption"])
        waterDevices = devs(json["device_consumption_water"])
    }

    /// Something set up at all (web `isEnergyConfigured`): a source or a device.
    public var isConfigured: Bool { sourceCount > 0 || !devices.isEmpty }

    public var hasGrid: Bool { !grids.isEmpty }
    public var hasSolar: Bool { !solar.isEmpty }
    public var hasBattery: Bool { !batteryOut.isEmpty }

    /// The statistics to ask for, each once, in the web's order (`energyStatisticIds`).
    public var statisticIds: [String] {
        var seen: Set<String> = [], out: [String] = []
        func add(_ id: String?) { if let id, seen.insert(id).inserted { out.append(id) } }
        for s in order {
            switch s {
            case .grid(let i): (grids[i].fromIds + grids[i].toIds + grids[i].costIds).forEach(add)
            case .solar(let i): add(solar[i])
            case .battery(let i): add(batteryOut[i]); add(batteryIn[i])
            case .gas(let i): add(gas[i].stat); add(gas[i].cost)
            case .water(let i): add(water[i].stat); add(water[i].cost)
            }
        }
        devices.forEach { add($0.stat) }
        waterDevices.forEach { add($0.stat) }
        return out
    }

    /// Only the electricity: what the home's consumption comes from (the comparison needs no gas, water or devices).
    public var electricity: EnergySetup {
        var e = self
        e.gas = []
        e.water = []
        e.devices = []
        e.waterDevices = []
        e.order = order.filter { if case .gas = $0 { return false }; if case .water = $0 { return false }; return true }
        e.sourceCount = e.order.count
        return e
    }
}

/// The energy page's figures (web `EnergyDashboard`, `computeEnergyDashboard`).
public struct EnergyDashboard: Equatable, Sendable {
    public struct Usage: Equatable, Sendable {
        public var id: String
        public var name: String
        public var consumed: Double
    }

    public struct Point: Equatable, Sendable {
        public var start: Date
        public var gridConsumed = 0.0, gridReturned = 0.0, solar = 0.0, batteryIn = 0.0, batteryOut = 0.0
    }

    public var hasGrid = false, gridConsumed = 0.0, gridReturned = 0.0
    public var hasSolar = false, solarProduced = 0.0, solarSelfConsumed = 0.0
    public var hasBattery = false, batteryIn = 0.0, batteryOut = 0.0
    public var hasGas = false, gasConsumed = 0.0, gasUnit = "m³"
    public var hasWater = false, water: [Usage] = [], waterConsumed = 0.0, waterUnit = "m³"
    public var devices: [Usage] = [], devicesTotal = 0.0
    public var homeConsumption = 0.0
    /// The grid's cost over the period, or nil when no price is known.
    public var cost: Double?
    public var series: [Point] = []

    /// Units of Home Assistant's energy class: their statistics arrive in kWh (asked for so).
    static let energyUnits: Set<String> = ["mWh", "Wh", "kWh", "MWh", "GWh", "TWh", "J", "kJ", "MJ", "GJ", "cal", "kcal", "Mcal", "Gcal"]

    /// The unit gas is shown in: kWh for a gas meter that counts energy, else its own.
    public static func gasDisplayUnit(_ unit: String) -> String { energyUnits.contains(unit) ? "kWh" : unit }

    public init(_ p: EnergySetup, _ stats: EnergyStatistics, entities: [String: HAEntity] = [:]) {
        func sum(_ id: String?) -> Double { id.flatMap { stats.rows[$0] }?.reduce(0) { $0 + $1.change } ?? 0 }
        func sum(_ ids: [String?]) -> Double { ids.reduce(0) { $0 + sum($1) } }
        func unit(_ id: String?, _ fallback: String) -> String {
            guard let id, let u = entities[id]?.attributes["unit_of_measurement"]?.string, !u.isEmpty else { return fallback }
            return u
        }
        func price(_ entity: String?) -> Double? {
            guard let entity, let e = entities[entity], let v = JSCompare.parseFloat(e.state), v.isFinite else { return nil }
            return v
        }

        let fromIds = p.grids.flatMap(\.fromIds), toIds = p.grids.flatMap(\.toIds)
        hasGrid = p.hasGrid
        gridConsumed = sum(fromIds)
        gridReturned = sum(toIds)
        hasSolar = p.hasSolar
        solarProduced = sum(p.solar)
        hasBattery = p.hasBattery
        batteryOut = sum(p.batteryOut)
        batteryIn = sum(p.batteryIn)

        hasGas = !p.gas.isEmpty
        gasConsumed = sum(p.gas.map(\.stat))
        if let first = p.gas.first {
            // the settings' unit when there is one (also an empty one, as `??` keeps it), else the sensor's
            let named: String? = first.unit.flatMap { $0 == .null ? nil : ($0.string ?? nil) }
            gasUnit = Self.gasDisplayUnit(named ?? unit(first.stat, "m³"))
        }

        hasWater = !p.water.isEmpty
        water = p.water.map { Usage(id: $0.stat ?? "", name: "", consumed: sum($0.stat)) }
        waterConsumed = water.reduce(0) { $0 + $1.consumed }
        if let first = p.water.first { waterUnit = unit(first.stat, "m³") }

        // by consumption, the settings' order among equals (JavaScript's sort is stable)
        devices = p.devices.enumerated().map { i, d in (i, Usage(id: d.stat, name: Self.deviceName(d, entities), consumed: sum(d.stat))) }
            .sorted { $0.1.consumed != $1.1.consumed ? $0.1.consumed > $1.1.consumed : $0.0 < $1.0 }.map(\.1)
        devicesTotal = devices.reduce(0) { $0 + $1.consumed }

        homeConsumption = gridConsumed + solarProduced + batteryOut - gridReturned - batteryIn
        solarSelfConsumed = max(0, solarProduced - gridReturned)

        var cost: Double?
        for g in p.grids {
            for leg in g.from {
                if let c = leg.cost {
                    cost = (cost ?? 0) + sum(c)
                } else if let pr = leg.price ?? price(leg.priceEntity) {
                    cost = (cost ?? 0) + sum(leg.stat) * pr
                }
            }
            for leg in g.to {
                if let c = leg.cost {
                    cost = (cost ?? 0) - sum(c)
                } else if let pr = leg.price ?? price(leg.priceEntity) {
                    cost = (cost ?? 0) - sum(leg.stat) * pr
                }
            }
        }
        self.cost = cost

        func series(_ ids: [String?]) -> [Date: Double] {
            var out: [Date: Double] = [:]
            for id in ids { for r in id.flatMap({ stats.rows[$0] }) ?? [] { out[r.start, default: 0] += r.change } }
            return out
        }
        let from = series(fromIds), to = series(toIds), sun = series(p.solar), into = series(p.batteryIn), out = series(p.batteryOut)
        let starts = Set(from.keys).union(to.keys).union(sun.keys).union(into.keys).union(out.keys).sorted()
        self.series = starts.map {
            Point(start: $0, gridConsumed: from[$0] ?? 0, gridReturned: to[$0] ?? 0, solar: sun[$0] ?? 0, batteryIn: into[$0] ?? 0,
                  batteryOut: out[$0] ?? 0)
        }
    }

    /// The settings' name, else the sensor's, else the id's second part with spaces.
    static func deviceName(_ d: EnergySetup.Device, _ entities: [String: HAEntity]) -> String {
        if let name = d.name, !JSString.trim(name).isEmpty { return name }
        if let fn = entities[d.stat]?.attributes["friendly_name"]?.string, !fn.isEmpty { return fn }
        let parts = d.stat.components(separatedBy: ".")
        return (parts.count > 1 ? parts[1] : d.stat).replacingOccurrences(of: "_", with: " ")
    }
}

/// The energy page's time rules (web `energyFlow.ts`): its buckets, the comparison, the flows per bucket and the shares.
public enum EnergyPage {
    public struct Window: Equatable, Sendable {
        public var period: EnergyPagePeriod
        /// Bucket boundaries, n + 1 values (local calendar).
        public var bounds: [Date]
        /// `recorder/statistics_during_period`'s period: hour, day or month.
        public var bucket: String
    }

    /// One bucket's flows (web `EnergyOriginBar`).
    public struct Bar: Equatable, Sendable {
        public var flows: Energy.Allocation
        public var start: Date
        public var end: Date
        /// Solar produced (kWh).
        public var produced: Double
        public var hasData: Bool
        public var future: Bool
        public var current: Bool
    }

    /// The period's sums by origin and by destination (web `EnergyShares`), with whole percents that add up to 100.
    public struct Shares: Equatable, Sendable {
        public var home = 0.0, fromSolar = 0.0, fromBattery = 0.0, fromGrid = 0.0
        public var homePct = (solar: 0, battery: 0, grid: 0, own: 0)
        public var produced = 0.0, toHome = 0.0, toBattery = 0.0, toGrid = 0.0
        public var solarPct = (home: 0, battery: 0, grid: 0, selfUsed: 0)

        public static func == (a: Shares, b: Shares) -> Bool {
            a.home == b.home && a.fromSolar == b.fromSolar && a.fromBattery == b.fromBattery && a.fromGrid == b.fromGrid
                && a.homePct == b.homePct && a.produced == b.produced && a.toHome == b.toHome && a.toBattery == b.toBattery
                && a.toGrid == b.toGrid && a.solarPct == b.solarPct
        }
    }

    /// `new Date(y, m, d, h, min)` of JavaScript in `calendar`'s zone: overflowing months and days roll over, a time in a
    /// clock change's gap moves forward by the gap, a repeated time is its first occurrence.
    static func local(_ y: Int, _ m0: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0, _ calendar: Calendar) -> Date {
        let year = y + Int((Double(m0) / 12).rounded(.down)), month = ((m0 % 12) + 12) % 12
        // the day's noon first: day overflow without a clock change in the way, then the time from that day's start
        let first = calendar.date(from: DateComponents(year: year, month: month + 1, day: 1, hour: 12)) ?? Date()
        let noon = calendar.date(byAdding: .day, value: d - 1, to: first) ?? first
        let c = calendar.dateComponents([.year, .month, .day], from: noon)
        return calendar.date(from: DateComponents(year: c.year, month: c.month, day: c.day, hour: h, minute: min)) ?? noon
    }

    private static func parts(_ t: Date, _ calendar: Calendar) -> (y: Int, m0: Int, d: Int, h: Int, min: Int, weekday: Int) {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: t)
        return (c.year ?? 1970, (c.month ?? 1) - 1, c.day ?? 1, c.hour ?? 0, c.minute ?? 0, (c.weekday ?? 1) - 1)
    }

    /// Today's hours (23 or 25 on a clock change), the days of this week from Monday, the days of this month, the months
    /// of this year (web `energyPageWindow`). Future buckets belong to the window.
    public static func window(_ period: EnergyPagePeriod, now: Date, calendar: Calendar = .current) -> Window {
        let p = parts(now, calendar)
        switch period {
        case .today:
            let start = local(p.y, p.m0, p.d, 0, 0, calendar), next = local(p.y, p.m0, p.d + 1, 0, 0, calendar)
            var bounds: [Date] = [], t = start.timeIntervalSince1970 * 1000
            let end = next.timeIntervalSince1970 * 1000
            while t < end { bounds.append(Date(timeIntervalSince1970: t / 1000)); t += 3_600_000 }
            bounds.append(next)
            return Window(period: period, bounds: bounds, bucket: "hour")
        case .week:
            let monday = p.d - (p.weekday + 6) % 7
            return Window(period: period, bounds: (0...7).map { local(p.y, p.m0, monday + $0, 0, 0, calendar) }, bucket: "day")
        case .month:
            let days = parts(local(p.y, p.m0 + 1, 0, 0, 0, calendar), calendar).d
            return Window(period: period, bounds: (1...(days + 1)).map { local(p.y, p.m0, $0, 0, 0, calendar) }, bucket: "day")
        case .year:
            return Window(period: period, bounds: (0...12).map { local(p.y, $0, 1, 0, 0, calendar) }, bucket: "month")
        }
    }

    /// The two spans the head compares (web `energyPageCompare`): from the period's start up to the last full hour, and
    /// the same span of the period before (the day, week, month or year before).
    public static func compare(_ period: EnergyPagePeriod, now: Date, calendar: Calendar = .current) -> (current: Range<Date>, previous: Range<Date>) {
        let start = window(period, now: now, calendar: calendar).bounds[0]
        let hour = (now.timeIntervalSince1970 * 1000 / 3_600_000).rounded(.down) * 3_600_000
        let end = Date(timeIntervalSince1970: max(start.timeIntervalSince1970 * 1000, hour) / 1000)
        func shifted(_ t: Date, _ days: Int, _ months: Int, _ years: Int) -> Date {
            let q = parts(t, calendar)
            return local(q.y + years, q.m0 + months, q.d + days, q.h, q.min, calendar)
        }
        let e = parts(end, calendar)
        let prevStart: Date, prevEnd: Date
        switch period {
        case .today:
            prevStart = shifted(start, -1, 0, 0)
            prevEnd = shifted(end, -1, 0, 0)
        case .week:
            prevStart = shifted(start, -7, 0, 0)
            prevEnd = shifted(end, -7, 0, 0)
        case .month:
            prevStart = shifted(start, 0, -1, 0)
            // the same day of the month before; past its last day (31 → 30) the month before ends at its end
            let sameDay = local(e.y, e.m0 - 1, e.d, e.h, e.min, calendar)
            prevEnd = parts(sameDay, calendar).m0 == parts(prevStart, calendar).m0 ? sameDay : start
        case .year:
            prevStart = shifted(start, 0, 0, -1)
            // 29 February: the year before ends on 1 March 00:00 (its 28 February is complete)
            let sameDay = local(e.y - 1, e.m0, e.d, e.h, e.min, calendar)
            prevEnd = parts(sameDay, calendar).m0 == e.m0 ? sameDay : local(e.y - 1, 2, 1, 0, 0, calendar)
        }
        return (start..<end, prevStart..<max(prevStart, prevEnd))
    }

    /// What the comparison asks Home Assistant for (web `useEnergyCompare`): nil in the first 90 s of a period, and
    /// where a span is empty. The year compares whole days (up to midnight), the others full hours.
    public static func compareLoad(_ period: EnergyPagePeriod, now: Date, calendar: Calendar = .current)
        -> (current: Range<Date>, previous: Range<Date>, bucket: String)? {
        let lagged = now.addingTimeInterval(-90)
        guard lagged >= window(period, now: now, calendar: calendar).bounds[0] else { return nil }
        let (cur, prev) = compare(period, now: lagged, calendar: calendar)
        func midnight(_ t: Date) -> Date { let q = parts(t, calendar); return local(q.y, q.m0, q.d, 0, 0, calendar) }
        let curEnd = period == .year ? midnight(cur.upperBound) : cur.upperBound
        let prevEnd = period == .year ? midnight(prev.upperBound) : prev.upperBound
        guard curEnd > cur.lowerBound, prevEnd > prev.lowerBound else { return nil }
        return (cur.lowerBound..<curEnd, prev.lowerBound..<prevEnd, period == .year ? "day" : "hour")
    }

    /// One bar per bucket; a series point adds to the bucket that contains its start, one before the window is left out.
    public static func bars(_ window: Window, _ series: [EnergyDashboard.Point], now: Date) -> [Bar] {
        let bounds = window.bounds, n = bounds.count - 1
        guard n > 0 else { return [] }
        var raw = Array(repeating: (gi: 0.0, go: 0.0, s: 0.0, bi: 0.0, bo: 0.0, has: false), count: n)
        for p in series {
            var lo = 0, hi = n - 1
            while lo < hi {
                let mid = (lo + hi + 1) >> 1
                if bounds[mid] <= p.start { lo = mid } else { hi = mid - 1 }
            }
            if p.start < bounds[lo] || p.start >= bounds[lo + 1] { continue }
            raw[lo].has = true
            raw[lo].gi += Energy.positive(p.gridConsumed)
            raw[lo].go += Energy.positive(p.gridReturned)
            raw[lo].s += Energy.positive(p.solar)
            raw[lo].bi += Energy.positive(p.batteryIn)
            raw[lo].bo += Energy.positive(p.batteryOut)
        }
        return raw.enumerated().map { i, r in
            Bar(flows: Energy.allocation(solar: r.s, batteryOut: r.bo, gridIn: r.gi, batteryIn: r.bi, gridOut: r.go),
                start: bounds[i], end: bounds[i + 1], produced: r.s, hasData: r.has, future: bounds[i] > now,
                current: bounds[i] <= now && now < bounds[i + 1])
        }
    }

    /// The page's cards in the user's order (web `Energy.tsx` `availableSections`, `energyDefaultSlots`): the tafel
    /// always, "Now" and "Battery" when their sensors are there (a newer card goes after "hero" or "now" in an older
    /// stored order), usage with grid or solar, solar, devices, water and gas when set up. Hidden ones
    /// (`hiddenEnergySections`) are left out, on the phone (`compact`) also `mobileHiddenEnergySections`.
    public static func sections(_ d: EnergyDashboard, now: Bool, battery: Bool, order: [String]?, hidden: [String],
                                mobileHidden: [String], compact: Bool) -> [String] {
        var ids = ["hero"]
        if now { ids.append("now") }
        if battery { ids.append("battery") }
        if d.hasGrid || d.hasSolar { ids.append("usage") }
        if d.hasSolar { ids.append("solar") }
        if !d.devices.isEmpty { ids.append("devices") }
        if d.hasWater { ids.append("water") }
        if d.hasGas { ids.append("gas") }
        let stored = RoomSections.withDefaultSlot(RoomSections.withDefaultSlot(order, id: "now", anchor: "hero"), id: "battery", anchor: "now")
        let hiddenSet = Set(hidden), mobileSet = Set(mobileHidden)
        return RoomSections.applyStoredOrder(ids, stored).filter { ids.contains($0) && !hiddenSet.contains($0) && !(compact && mobileSet.contains($0)) }
    }

    /// A card's columns in the grid (web `getSpan`): the stored one, else two for the tafel, usage and "Now".
    public static func span(_ id: String, stored: JSONValue?) -> Int {
        if let own = stored?[id]?.number, own.isFinite { return min(HomeGrid.maxColumns, max(1, Int(own))) }
        return ["hero", "usage", "now"].contains(id) ? 2 : 1
    }

    /// Whole percents that add up to exactly 100 (largest remainder, the earlier among equals); all 0 for a total of 0.
    public static func percents(_ values: [Double]) -> [Int] {
        let v = values.map(Energy.positive)
        let total = v.reduce(0, +)
        guard total > 0 else { return v.map { _ in 0 } }
        let exact = v.map { $0 / total * 100 }
        var out = exact.map { Int($0.rounded(.down)) }
        var rest = 100 - out.reduce(0, +)
        let order = exact.enumerated().map { ($0.element - $0.element.rounded(.down), $0.offset) }
            .sorted { $0.0 != $1.0 ? $0.0 > $1.0 : $0.1 < $1.1 }
        for (_, i) in order {
            if rest <= 0 { break }
            out[i] += 1
            rest -= 1
        }
        return out
    }

    public static func shares(_ bars: [Energy.Allocation]) -> Shares {
        func sum(_ k: KeyPath<Energy.Allocation, Double>) -> Double { bars.reduce(0) { $0 + $1[keyPath: k] } }
        var s = Shares()
        s.fromSolar = sum(\.solarHome)
        s.fromBattery = sum(\.batteryHome)
        s.fromGrid = sum(\.gridHome)
        s.toBattery = sum(\.solarBattery)
        s.toGrid = sum(\.solarGrid)
        let h = percents([s.fromSolar, s.fromBattery, s.fromGrid]), p = percents([s.fromSolar, s.toBattery, s.toGrid])
        s.home = s.fromSolar + s.fromBattery + s.fromGrid
        s.homePct = (h[0], h[1], h[2], h[0] + h[1])
        s.produced = s.fromSolar + s.toBattery + s.toGrid
        s.toHome = s.fromSolar
        s.solarPct = (p[0], p[1], p[2], p[0] + p[1])
        return s
    }
}
