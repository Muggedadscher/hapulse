import Foundation

/// The battery's past for its window (port of core `batteryHistory.ts`, `combinedSocSeries`, `demoBatterySoc` and the
/// dashboard's `EnergyBatteryHistory` / `EnergyBatteryParts` texts): the charge over 24 hours or 7 days and its phases,
/// when it charged, discharged and rested.
public enum BatteryHistory {
    public struct Point: Equatable, Sendable {
        public var t: Int64
        public var v: Double
        public init(t: Int64, v: Double) { self.t = t; self.v = v }
    }

    /// `correct`: the battery set its estimate of the charge right in one go, without the energy that would take
    public enum Kind: String, Sendable { case charge, discharge, rest, correct }

    /// The energy counted into and out of the batteries (kWh) per 5 minutes, by the slot's start (ms). A slot missing here
    /// was not measured: nothing is claimed about it (core `BatteryEnergy`).
    public struct Counted: Equatable, Sendable {
        /// all batteries together (kWh)
        public var capacity: Double
        public var charged: [Int64: Double]
        public var discharged: [Int64: Double]
        public init(capacity: Double, charged: [Int64: Double], discharged: [Int64: Double]) {
            self.capacity = capacity; self.charged = charged; self.discharged = discharged
        }
    }

    public struct Phase: Equatable, Identifiable, Sendable {
        public var kind: Kind
        /// when the phase was first seen (ms)
        public var from: Int64
        /// when it ended (ms); nil while it still lasts
        public var to: Int64?
        /// the charge at its start and end (%); the same for a rest
        public var fromSoc: Double
        public var toSoc: Double
        /// it runs from the series' first reading: it may have begun before the series
        public var cut: Bool
        /// a row's identity: a move of one step and the rest after it begin at the same time
        public var id: String { "\(kind.rawValue)-\(from)" }
    }

    public static let day: Int64 = 86_400_000
    /// how far back the phases are found (one day more than shown, for the real start of the oldest phase)
    public static let loadDays: Int64 = 8
    /// the phases' series: a point a minute
    public static let phaseStep: Int64 = 60_000

    private struct Turn { var v: Double; var first: Int; var last: Int }

    /// The readings where the value changes (the first one always stays).
    static func changes(_ points: [Point]) -> [Point] {
        var out: [Point] = []
        for p in points where p.v.isFinite {
            if let prev = out.last {
                if p.t < prev.t { continue }
                if prev.v == p.v { continue }
            }
            out.append(p)
        }
        return out
    }

    /// Home Assistant's short-term statistics: a row per 5 minutes, at whole 5 minutes.
    static let slot: Int64 = 300_000
    /// the smallest jump that is looked at (points)
    private static let minJump = 3.0

    /// A quick move of the charge: from the step at index `a` to the one at `b`, in the slots `s0` to `s1`.
    private struct Jump { var a: Int; var b: Int; var up: Bool; var s0: Int64; var s1: Int64 }

    private static func slotOf(_ t: Int64) -> Int64 { t - ((t % slot) + slot) % slot }

    /// The quick moves of `pts` (changes only) that the counted energy does not explain; without `energy` all quick moves,
    /// as if nothing had been counted (core `jumps`, which says how).
    private static func jumps(_ pts: [Point], _ energy: Counted?) -> [Jump] {
        let point = energy.map { $0.capacity / 100 } ?? 1
        guard point > 0, pts.count > 1 else { return [] }
        func counted(_ s: Int64, _ up: Bool) -> Double? {
            guard let energy else { return 0 }
            return up ? energy.charged[s] : energy.discharged[s]
        }
        var out: [Jump] = []
        var from = 1
        for i in 1..<pts.count {
            let s = slotOf(pts[i].t)
            if i + 1 < pts.count, slotOf(pts[i + 1].t) == s { continue }
            let a = from
            from = i + 1
            let d = pts[i].v - pts[a - 1].v
            if d == 0 { continue }
            let up = d > 0
            guard let kwh = counted(s, up), abs(d) * point - kwh > 0.6 * point else { continue }
            if let prev = out.last, prev.up == up, s - prev.s1 <= 2 * slot {
                out[out.count - 1].s1 = s
                out[out.count - 1].b = i
            } else {
                out.append(Jump(a: a, b: i, up: up, s0: s, s1: s))
            }
        }
        let quick = out.filter { abs(pts[$0.b].v - pts[$0.a - 1].v) >= minJump }
        guard energy != nil else { return quick }
        return quick.filter { j in
            // over the jump and a slot on either side: less than half of the energy that the charge says, and at least 2.5
            // points missing
            var kwh = 0.0
            for s in stride(from: j.s0 - slot, through: j.s1 + slot, by: Int(slot)) {
                guard let c = counted(s, j.up) else { return false }
                kwh += c
            }
            var a = j.a - 1
            while a > 0, pts[a].t >= j.s0 - slot { a -= 1 }
            var b = j.b
            while b + 1 < pts.count, pts[b + 1].t < j.s1 + 2 * slot { b += 1 }
            let said = abs(pts[b].v - pts[a].v) * point
            return kwh < said / 2 && said - kwh >= 2.5 * point
        }
    }

    /// The time (ms) whose counted energy tells whether the quick moves of `points` were real, nil when there are none:
    /// only then, and only for this time, the statistics are worth asking for (core `batteryJumpSpan`).
    public static func jumpSpan(_ points: [Point]) -> Range<Int64>? {
        let all = jumps(changes(points), nil)
        guard let first = all.first, let last = all.last else { return nil }
        return (first.s0 - slot)..<(last.s1 + 2 * slot)
    }

    /// The counted energy out of an answer of 5-minute statistics (`change` in kWh); a slot counts only when every battery
    /// has it, and a missing `change` is no zero (core `batteryEnergy`).
    public static func energy(_ stats: JSONValue, charged: [String], discharged: [String], capacities: [Double]?) -> Counted? {
        guard let capacities, !capacities.isEmpty, !charged.isEmpty, !discharged.isEmpty else { return nil }
        func sum(_ ids: [String]) -> [Int64: Double] {
            var found: [Int64: (kwh: Double, n: Int)] = [:]
            for id in ids {
                for row in stats[id]?.array ?? [] {
                    guard let start = row["start"]?.number, let kwh = row["change"]?.number, kwh.isFinite, kwh >= 0 else { continue }
                    let e = found[Int64(start)] ?? (kwh: 0, n: 0)
                    found[Int64(start)] = (kwh: e.kwh + kwh, n: e.n + 1)
                }
            }
            return found.filter { $0.value.n == ids.count }.mapValues { $0.kwh }
        }
        return Counted(capacity: capacities.reduce(0, +), charged: sum(charged), discharged: sum(discharged))
    }

    /// The phases of `points` (sorted by time) up to `now`, oldest first (core `batteryPhases`). A move without a step for
    /// `minPauseMs` stops there and goes on as a new phase after the rest: the sun's charging reads day by day, a discharge
    /// past midnight stays one. With `energy` a jump that the counters do not explain is a phase of its own (`correct`),
    /// which never lasts: it is known only once it is over.
    public static func phases(_ points: [Point], now: Int64, minSwing: Double = 3, minRestMs: Int64 = 3_600_000,
                              minPauseMs: Int64 = 3 * 3_600_000, energy: Counted? = nil) -> [Phase] {
        let pts = changes(points)
        guard let p0 = pts.first, let end = pts.last else { return [] }
        let lastIdx = pts.count - 1
        var turns: [Turn] = []
        var hi = Turn(v: p0.v, first: 0, last: 0), lo = Turn(v: p0.v, first: 0, last: 0)
        var dir = 0
        for i in pts.indices.dropFirst() {
            let v = pts[i].v
            if dir >= 0 {
                if v > hi.v { hi = Turn(v: v, first: i, last: i) } else if v == hi.v { hi.last = i }
            }
            if dir <= 0 {
                if v < lo.v { lo = Turn(v: v, first: i, last: i) } else if v == lo.v { lo.last = i }
            }
            if dir >= 0, v <= hi.v - minSwing {
                turns.append(hi)
                dir = -1
                lo = Turn(v: v, first: i, last: i)
            } else if dir <= 0, v >= lo.v + minSwing {
                turns.append(lo)
                dir = 1
                hi = Turn(v: v, first: i, last: i)
            }
        }
        if dir == 0 {
            // no turn in the whole series: at its first value again it is one rest, else the little it moved is the move
            if end.v == p0.v {
                return now - p0.t >= minRestMs ? [Phase(kind: .rest, from: p0.t, to: nil, fromSoc: p0.v, toSoc: p0.v, cut: true)] : []
            }
            turns.append(Turn(v: p0.v, first: 0, last: 0))
            dir = end.v > p0.v ? 1 : -1
        }
        turns.append(dir > 0 ? hi : lo)

        let fixes = energy.map { jumps(pts, $0) } ?? []
        var out: [Phase] = []
        func rest(_ from: Int64, _ to: Int64?, _ v: Double, cut: Bool = false) {
            if (to ?? now) - from >= minRestMs { out.append(Phase(kind: .rest, from: from, to: to, fromSoc: v, toSoc: v, cut: cut)) }
        }
        // the series begins with a rest; without one the first move may have begun before it
        rest(p0.t, pts[turns[0].last + 1].t, turns[0].v, cut: true)
        let cutMove = out.isEmpty && turns[0].last == 0
        for k in 0..<(turns.count - 1) {
            let a = turns[k], b = turns[k + 1]
            let up = b.v > a.v
            // the move from a to b, a new phase after every pause and where a correction begins or ends
            var phase: Phase?
            var at: Int64 = 0
            var v = a.v
            func close(_ to: Int64?) {
                if var p = phase { p.to = to; out.append(p) }
                phase = nil
            }
            for i in (a.last + 1)...b.first where up ? pts[i].v > v : pts[i].v < v {
                let p = pts[i]
                let kind: Kind = fixes.contains { $0.up == up && i >= $0.a && i <= $0.b } ? .correct : up ? .charge : .discharge
                if let was = phase, was.kind != kind || p.t - at >= minPauseMs {
                    close(at)
                    rest(at, p.t, v)
                }
                if phase == nil { phase = Phase(kind: kind, from: p.t, to: nil, fromSoc: v, toSoc: p.v, cut: cutMove && out.isEmpty) }
                phase?.toSoc = p.v
                at = p.t
                v = p.v
            }
            let left = b.last < lastIdx ? pts[b.last + 1].t : nil
            if k + 1 < turns.count - 1 {
                close(at)
                rest(at, left, b.v)
            } else if let left, now - end.t < minRestMs {
                // it has just left the last turn by less than minSwing: a rest there, and the move that runs now
                close(at)
                rest(at, left, b.v)
                out.append(Phase(kind: end.v > b.v ? .charge : .discharge, from: left, to: nil, fromSoc: b.v, toSoc: end.v, cut: false))
            } else if now - at >= minRestMs {
                // it rests, also when it lost or gained a point or two since: at the charge it has now
                close(at)
                rest(at, nil, end.v)
            } else {
                close(phase?.kind == .correct ? at : nil)
            }
        }
        return out
    }

    /// The batteries' charge as one series, a point every `step` from `start` to `end`: each the reading in force then,
    /// weighted by capacity when every battery names one (core `combinedSocSeries`).
    public static func combined(_ series: [[Point]], capacities: [Double]?, start: Int64, end: Int64, step: Int64) -> [Point] {
        let sorted = series.map { s in s.filter { $0.v.isFinite }.enumerated().sorted { $0.element.t != $1.element.t ? $0.element.t < $1.element.t : $0.offset < $1.offset }.map(\.element) }
        var at = sorted.map { _ in -1 }
        var out: [Point] = []
        var t = start
        while t <= end {
            var sum = 0.0, weight = 0.0
            for (i, s) in sorted.enumerated() {
                while at[i] + 1 < s.count, s[at[i] + 1].t <= t { at[i] += 1 }
                guard at[i] >= 0 else { continue }
                let w = capacities.flatMap { $0.count == sorted.count ? $0[i] : nil } ?? 1
                sum += s[at[i]].v * w
                weight += w
            }
            if weight > 0 { out.append(Point(t: t, v: sum / weight)) }
            t += step
        }
        return out
    }

    /// The readings of a `history/history_during_period` answer in the minimal shape (core `parseNumericHistory`).
    public static func points(_ raw: JSONValue?) -> [Point] {
        var out: [Point] = []
        for item in raw?.array ?? [] {
            guard let s = item["s"]?.string, let v = JSCompare.parseFloat(s), !v.isNaN else { continue }
            guard let sec = item["lu"]?.number ?? item["lc"]?.number, !sec.isNaN else { continue }
            out.append(Point(t: Int64((sec * 1000 + 0.5).rounded(.down)), v: v))
        }
        return out.enumerated().sorted { $0.element.t != $1.element.t ? $0.element.t < $1.element.t : $0.offset < $1.offset }.map(\.element)
    }

    // MARK: the demo's battery

    private static func line(_ t: Double, _ t0: Double, _ v0: Double, _ t1: Double, _ v1: Double) -> Double {
        v0 + (v1 - v0) * (t - t0) / max(1, t1 - t0)
    }

    private static func jsRound(_ v: Double) -> Double { (v + 0.5).rounded(.down) }

    /// Today's demo charge (core `demoBatterySoc`): from 48 % at `start` down to 20 % at 09:00, then to `nowSoc` now, a
    /// point every 15 minutes.
    public static func demoDay(start: Int64, now: Int64, nowSoc: Double, calendar: Calendar = .current) -> [Point] {
        let low = Double(localHour(start, 9, calendar))
        let s = Double(start), n = Double(now)
        func value(_ t: Double) -> Double {
            n <= low ? line(t, s, 48, n, nowSoc) : t <= low ? line(t, s, 48, low, 20) : line(t, low, 20, n, nowSoc)
        }
        var out: [Point] = []
        var t = start
        while t < now {
            out.append(Point(t: t, v: jsRound(value(Double(t)) * 10) / 10))
            t += 900_000
        }
        out.append(Point(t: now, v: nowSoc))
        return out
    }

    /// The demo's last days (core `demoBatteryDays`): each past day down overnight from 48 % to 20 % at 09:00, charged to
    /// a peak between 88 and 95 % at 13:00, then down to 48 % at midnight; today as `demoDay`. Yesterday the last 9 points up
    /// to the peak came as a correction, from 12:50 on. A point every 5 min.
    public static func demoDays(start: Int64, now: Int64, nowSoc: Double, calendar: Calendar = .current) -> [Point] {
        let today = localHour(now, 0, calendar)
        var out: [Point] = []
        var t = start
        while t < min(today, now) {
            let date = Date(timeIntervalSince1970: Double(t) / 1000)
            let peak = Double(88 + (calendar.component(.day, from: date) * 5) % 8)
            func at(_ h: Int) -> Double { Double(localHour(t, h, calendar)) }
            let x = Double(t)
            let yesterday = at(24) == Double(today)
            let jump = yesterday ? at(13) - Double(demoJump) : at(13), before = yesterday ? peak - 9 : peak
            let v = x <= at(9) ? line(x, at(0), 48, at(9), 20) : x <= jump ? line(x, at(9), 20, jump, before)
                : x <= at(13) ? line(x, jump, before, at(13), peak) : line(x, at(13), peak, at(24), 48)
            out.append(Point(t: t, v: jsRound(v)))
            t += 300_000
        }
        if now > today {
            let day = demoDay(start: today, now: now, nowSoc: nowSoc, calendar: calendar)
            var j = 0
            var t = today
            while t < now {
                while j + 1 < day.count, day[j + 1].t <= t { j += 1 }
                let a = day[j], b = j + 1 < day.count ? day[j + 1] : a
                if t >= start { out.append(Point(t: t, v: jsRound(line(Double(t), Double(a.t), a.v, Double(b.t), b.v)))) }
                t += 300_000
            }
            out.append(Point(t: now, v: nowSoc))
        }
        return out
    }

    private static let demoJump: Int64 = 600_000

    /// The demo battery's counters as 5-minute statistics (kWh): what `demoDays` charged and discharged; of yesterday's
    /// correction nothing was counted (core `demoBatteryStatistics`).
    public static func demoStatistics(_ ids: [String], start: Int64, end: Int64, now: Int64, nowSoc: Double, capacity: Double,
                                      calendar: Calendar = .current) -> JSONValue {
        let peak = localHour(localHour(now, 0, calendar) - 1, 13, calendar)
        let first = slotOf(start)
        let slots = Array(stride(from: first, to: end, by: Int(slot)).prefix(while: { $0 + slot <= now }))
        let known = Set(slots)
        var up: [Int64: Double] = [:], down: [Int64: Double] = [:]
        let pts = demoDays(start: first - slot, now: now, nowSoc: nowSoc, calendar: calendar)
        for (a, b) in zip(pts, pts.dropFirst()) {
            let s = slotOf(b.t)
            guard known.contains(s), !(b.t > peak - demoJump && b.t <= peak) else { continue }
            let kwh = (b.v - a.v) * capacity / 100
            if kwh > 0 { up[s, default: 0] += kwh } else { down[s, default: 0] -= kwh }
        }
        var out: JSONObject = [:]
        for id in ids {
            let kwh = id.hasSuffix("_in") ? up : down
            out[id] = .array(slots.map { .object(["start": .number(Double($0)), "end": .number(Double($0 + slot)), "change": .number(kwh[$0] ?? 0)]) })
        }
        return .object(out)
    }

    /// JS `new Date(y, m, d, h).getTime()` for the local day of `ms`: hours past 23 roll into the next days, an hour the
    /// clock skips moves forward.
    static func localHour(_ ms: Int64, _ hour: Int, _ calendar: Calendar) -> Int64 {
        let d = Date(timeIntervalSince1970: Double(ms) / 1000)
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        let days = hour / 24, h = hour % 24
        guard let base = calendar.date(from: DateComponents(year: c.year, month: c.month, day: (c.day ?? 1) + days)) else { return ms }
        // the day's start may itself not be 00:00 where midnight is skipped; JS then gives the first valid time too
        let wanted = DateComponents(year: calendar.component(.year, from: base), month: calendar.component(.month, from: base),
                                    day: calendar.component(.day, from: base), hour: h)
        let date = calendar.date(from: wanted) ?? base
        return Int64((date.timeIntervalSince1970 * 1000).rounded())
    }
}

/// The battery window's words (web `EnergyBatteryParts`, `EnergyBatteryHistory`), in the app's language.
public struct BatteryText: Sendable {
    let l: Localizer
    let energy: EnergyText
    let calendar: Calendar
    let locale: Locale

    public init(_ l: Localizer, calendar: Calendar = .current) {
        self.l = l
        self.calendar = calendar
        energy = EnergyText(l, calendar: calendar)
        locale = Locale(identifier: l.locale.rawValue)
    }

    private func date(_ ms: Int64) -> Date { Date(timeIntervalSince1970: Double(ms) / 1000) }
    private var twelveHours: Bool { locale.hourCycle == .oneToTwelve || locale.hourCycle == .zeroToEleven }

    /// A clock time as `Intl` writes `{hour: 'numeric', minute: '2-digit'}`: "8:00", "08:00", "8:00 AM". Built by hand
    /// (Linux Foundation pads and words it otherwise).
    public func time(_ ms: Int64) -> String {
        let d = date(ms)
        let minute = calendar.component(.minute, from: d)
        var out = energy.bareHour(d) + ":" + (minute < 10 ? "0" : "") + String(minute)
        if twelveHours {
            let symbols = calendar.component(.hour, from: d) < 12 ? (locale.identifier.hasPrefix("en") ? "AM" : DateFormatter.amSymbol(locale))
                : (locale.identifier.hasPrefix("en") ? "PM" : DateFormatter.pmSymbol(locale))
            out += " " + symbols // as the web's Intl in Node writes it
        }
        return out
    }

    /// Local midnight `days` after the day of `ms`.
    public func midnight(_ ms: Int64, days: Int = 0) -> Int64 { BatteryHistory.localHour(ms, 24 * days, calendar) }

    /// "Full at about" only while that is still today (`fullAtToday`).
    public func fullAt(_ at: Int64?, now: Int64) -> String? {
        guard let at, at < midnight(now, days: 1) else { return nil }
        return l.t("energy.battery.fullAt", ["time": .text(time(at))])
    }

    /// "Lasts until about 8:00", "… tomorrow …"; nil on the day after tomorrow (`lastsUntilText`).
    public func lastsUntil(_ until: Int64?, now: Int64) -> String? {
        guard let until, until < midnight(now, days: 2) else { return nil }
        let key = until < midnight(now, days: 1) ? "energy.battery.lastsUntil" : "energy.battery.lastsUntilTomorrow"
        return l.t(key, ["time": .text(time(until))])
    }

    /// The key of `lastsUntil` (for the golden cases).
    func lastsUntilKey(_ until: Int64, now: Int64) -> String? {
        guard until < midnight(now, days: 2) else { return nil }
        return until < midnight(now, days: 1) ? "energy.battery.lastsUntil" : "energy.battery.lastsUntilTomorrow"
    }

    /// "420 W", "1,2 kW", without the sign (`formatBatteryPower`).
    public func power(_ watts: Double) -> String {
        let w = abs(watts)
        return (w + 0.5).rounded(.down) < 1000 ? l.number((w + 0.5).rounded(.down), maxDecimals: 0) + " W"
            : l.number(w / 1000, maxDecimals: 1, minDecimals: 1) + " kW"
    }

    /// "{stored} von {capacity} kWh geladen".
    public func stored(soc: Double, capacity: Double) -> String {
        l.t("energy.battery.stored", ["stored": .text(kwh(soc / 100 * capacity)), "capacity": .text(kwh(capacity))])
    }

    /// kWh as the battery's window writes them (web `kwh`: one or two decimals, "3,64").
    public func kwh(_ v: Double) -> String { l.number(v, maxDecimals: 2, minDecimals: 1) }

    private func pct(_ v: Double) -> String { l.number(v, maxDecimals: 0) + " %" }

    /// "Heute", "Gestern", else "Mo., 14.12." (`dayName`).
    public func dayName(_ ms: Int64, now: Int64) -> String {
        let today = midnight(now)
        let d = midnight(ms)
        if d == today { return l.t("energy.battery.dayToday") }
        if d == midnight(today - 1) { return l.t("energy.battery.dayYesterday") }
        return date(ms).formatted(Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).weekday(.abbreviated).day().month(.defaultDigits))
    }

    /// What a phase did ("Entladen von 88 % auf 20 %").
    public func what(_ p: BatteryHistory.Phase) -> String {
        let lasting = p.to == nil
        switch p.kind {
        case .rest: return l.t(lasting ? "energy.battery.phaseResting" : "energy.battery.phaseRested", ["value": .text(pct(p.toSoc))])
        case .correct: return l.t("energy.battery.phaseCorrected", ["from": .text(pct(p.fromSoc)), "to": .text(pct(p.toSoc))])
        case .charge: return l.t(lasting ? "energy.battery.phaseCharging" : "energy.battery.phaseCharged", ["from": .text(pct(p.fromSoc)), "to": .text(pct(p.toSoc))])
        case .discharge: return l.t(lasting ? "energy.battery.phaseDischarging" : "energy.battery.phaseDischarged", ["from": .text(pct(p.fromSoc)), "to": .text(pct(p.toSoc))])
        }
    }

    /// When a phase was ("Heute 08:10 – 13:05", "Gestern seit …"); `start` is where the shown span begins.
    public func when(_ p: BatteryHistory.Phase, start: Int64, now: Int64) -> String {
        guard let to = p.to else {
            return l.t("energy.battery.historySince", ["day": .text(dayName(p.from, now: now)), "time": .text(time(p.from))])
        }
        if p.cut, p.from < start {
            return l.t("energy.battery.historyUntil", ["day": .text(dayName(to, now: now)), "time": .text(time(to))])
        }
        // a move of a single step: the moment it was seen
        if p.from == to {
            return l.t("energy.battery.historyAt", ["day": .text(dayName(to, now: now)), "time": .text(time(to))])
        }
        if midnight(p.from) == midnight(to) {
            return l.t("energy.battery.historyRange", ["day": .text(dayName(p.from, now: now)), "from": .text(time(p.from)), "to": .text(time(to))])
        }
        return l.t("energy.battery.historyRangeDays", ["fromDay": .text(dayName(p.from, now: now)), "from": .text(time(p.from)),
                                                      "toDay": .text(dayName(to, now: now)), "to": .text(time(to))])
    }

    /// What a correction is, for the note under the shown phases; nil without one among them.
    public func correctedNote(_ phases: [BatteryHistory.Phase]) -> String? {
        let fixes = phases.filter { $0.kind == .correct }
        guard !fixes.isEmpty else { return nil }
        return l.t(fixes.contains { $0.toSoc < $0.fromSoc } ? "energy.battery.correctedNoteDown" : "energy.battery.correctedNote")
    }

    /// What the end means: the reserve or the charge limit reached (within half a point).
    public func tag(_ p: BatteryHistory.Phase, reserve: Double?, chargeLimit: Double?) -> String? {
        if p.kind == .discharge, let reserve, p.toSoc <= reserve + 0.5 { return l.t("energy.battery.reserve") }
        if p.kind == .charge, let chargeLimit, p.toSoc >= chargeLimit - 0.5 { return l.t("energy.battery.full") }
        return nil
    }
}

private extension DateFormatter {
    static func amSymbol(_ locale: Locale) -> String { let f = DateFormatter(); f.locale = locale; return f.amSymbol }
    static func pmSymbol(_ locale: Locale) -> String { let f = DateFormatter(); f.locale = locale; return f.pmSymbol }
}
