import Foundation
import Testing
@testable import HAPulseKit

/// The pool against the web (`golden: pool` in the generator: core's rules, and the web's cards over random homes).
@Suite struct PoolTests {
    let g = try! Golden.load("pool", as: JSONValue.self)
    let de = Localizer(locale: .de)

    static func date(_ v: JSONValue?) -> Date { Date(timeIntervalSince1970: (v?.number ?? .nan) / 1000) }
    static func calendar(_ v: JSONValue?) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: v?.string ?? "")!
        return c
    }
    static func periods(_ v: JSONValue?) -> [TimePeriod] {
        (v?.array ?? []).map { TimePeriod(from: $0["from"]?.string ?? "", to: $0["to"]?.string ?? "") }
    }
    static func days(_ v: JSONValue?) -> [HeatingWeekday] {
        (v?.array ?? []).compactMap { t in HeatingWeekday.allCases.first { $0.schedulerToken == t.string } }
    }
    static func s(_ v: String?) -> JSONValue { v.map { .string($0) } ?? .null }

    @Test func entitiesAreTheWebs() throws {
        let web = try #require(g["ids"]?.object)
        let app = [Pool.ID.mode, Pool.ID.pump, Pool.ID.bypass, Pool.ID.restartButton, Pool.ID.manualTimer, Pool.ID.manualDuration, Pool.ID.manualRestart,
                   Pool.ID.siriDuration, Pool.ID.runtimeToday, Pool.ID.consumptionToday, Pool.ID.consumptionWeek, Pool.ID.consumptionMonth,
                   Pool.ID.dailyTarget, Pool.ID.finishBy, Pool.ID.mustRunFrom, Pool.ID.reason, Pool.ID.batterySoc, Pool.ID.batteryChargeLimit,
                   Pool.ID.surplusOn, Pool.ID.surplusOff, Pool.ID.surplusActive, Pool.ID.zeroFeedIn, Pool.ID.solarPower, Pool.ID.solarThreshold,
                   Pool.ID.schedule, Pool.ID.scheduleBoolean]
        #expect(Set(web.values.compactMap(\.string)) == Set(app))
    }

    @Test func modesAsTheWeb() throws {
        for c in try #require(g["tones"]?.array) {
            #expect(Pool.ModeTone(c["option"]?.string ?? "").rawValue == c["tone"]?.string, "\(c)")
        }
    }

    @Test func lengthsAsTheWeb() throws {
        for c in try #require(g["durations"]?.array) {
            let t = PoolText(Localizer(locale: AppLocale(rawValue: c["locale"]?.string ?? "")!))
            #expect(t.duration(Int(c["m"]?.number ?? 0)) == c["short"]?.string, "\(c)")
        }
        let t = PoolText(de)
        for c in try #require(g["seconds"]?.array) {
            let sec = Int(c["s"]?.number ?? -1), ring = t.countdown(sec)
            #expect(ring.value == c["ring"]?["value"]?.string && t.clock(sec) == c["clock"]?.string, "\(c)")
            #expect(ring.unit == (c["ring"]?["unit"]?.string == "h" ? "Std. übrig" : "Min. übrig"))
        }
        for c in try #require(g["clamps"]?.array) { #expect(Pool.clampManual(c["v"]?.number) == Int(c["out"]?.number ?? -1), "\(c)") }
        #expect(Pool.clampManual(nil) == 5 && Pool.clampManual(.nan) == 5)
        #expect(Pool.nextManual(5, up: false) == nil && Pool.nextManual(1440, up: true) == nil && Pool.nextManual(30, up: true) == 35)
        for c in try #require(g["lengths"]?.array) {
            let l = Localizer(locale: AppLocale(rawValue: c["locale"]?.string ?? "")!)
            #expect(PoolText(l).perDay(Self.periods(c["periods"])) == l.t("pool.times.perDay", ["duration": .text(c["text"]?.string ?? "")]), "\(c)")
        }
        #expect(t.length(65) == "1 Std. 5 Min." && t.length(1440) == "24 Std.")
    }

    @Test func finishedByAsTheWeb() throws {
        for c in try #require(g["finish"]?.array) {
            let m = Int(c["m"]?.number ?? 0)
            #expect(Pool.clockState(m) == c["state"]?.string && Pool.clockMinutes(Pool.clockState(m)) == m)
            #expect(Pool.shiftFinishBy(m, later: false).map(Double.init) == c["earlier"]?.number, "\(c)")
            #expect(Pool.shiftFinishBy(m, later: true).map(Double.init) == c["later"]?.number, "\(c)")
        }
        #expect(Pool.clockMinutes("24:00") == nil && Pool.clockMinutes("unknown") == nil && Pool.clockMinutes(nil) == nil)
    }

    @Test func theEndOfARunAsTheWeb() throws {
        let cases = try #require(g["until"]?.array)
        #expect(Set(cases.compactMap { $0["kind"]?.string }) == ["today", "tomorrow", "day"])
        for c in cases {
            let t = PoolText(de, calendar: Self.calendar(c["tz"])), end = Self.date(c["end"])
            let u = t.until(end, now: Self.date(c["now"]))
            let kind = switch u { case .today: "today"; case .tomorrow: "tomorrow"; case .day: "day" }
            #expect(kind == c["kind"]?.string && t.time(end) == c["time"]?.string, "\(c)")
            if case .day(let d) = u { #expect(t.plan.day(d, .short) == c["day"]?.string, "\(c)") }
        }
    }

    @Test func runtimePerDayAsTheWeb() throws {
        for c in try #require(g["days"]?.array) {
            let starts = Pool.dayStarts(Self.date(c["now"]), days: 14, calendar: Self.calendar(c["tz"]))
            #expect(starts.map { JSONValue.number($0.timeIntervalSince1970 * 1000) } == c["starts"]?.array, "\(c["tz"]!) \(c["now"]!)")
            let points = (c["points"]?.array ?? []).map { BatteryHistory.Point(t: Int64($0["t"]?.number ?? 0), v: $0["v"]?.number ?? 0) }
            let bars = Pool.runtimes(points, dayStarts: starts).map {
                JSONValue.object(["start": .number($0.start.timeIntervalSince1970 * 1000), "value": .number($0.value), "hasData": .bool($0.hasData)])
            }
            #expect(bars == c["bars"]?.array, "\(c["tz"]!) \(c["now"]!)")
        }
        // a day without 00:00: the day before still begins at midnight
        let santiago = Pool.dayStarts(ISO8601.parse("2026-09-06T04:30:00Z")!, days: 3, calendar: Self.calendar("America/Santiago"))
        #expect(santiago.map(ISO8601.string) == ["2026-09-04T04:00:00Z", "2026-09-05T04:00:00Z", "2026-09-06T04:00:00Z"])
        let t = PoolText(de, calendar: Self.calendar("Europe/Berlin"))
        let wed = Pool.DayRuntime(start: ISO8601.parse("2026-06-16T22:00:00Z")!, value: 5.47, hasData: true)
        // Foundation's own order and punctuation ("Mi. 17.6.", the web "Mi., 17.06.")
        let text = t.day(wed, now: wed.start.addingTimeInterval(86_400))
        #expect(text.hasPrefix("Mi") && text.hasSuffix("17.6."), "\(text)")
        #expect(t.dayShort(wed) == "Mi")
        #expect(t.day(wed, now: wed.start.addingTimeInterval(3600)) == "Heute")
        #expect(t.runtime(5.47) == "5,5" && t.runtime(12.3) == "12")
    }

    @Test func schedulesAsTheWeb() throws {
        for (i, c) in try #require(g["schedules"]?.array).enumerated() {
            let plan = Pool.Schedule(attributes: c["attributes"]?.object ?? [:])
            #expect(plan.days == Self.days(c["days"]) && plan.periods == Self.periods(c["periods"]), "schedule \(i)")
            #expect(plan.repeats.rawValue == c["repeats"]?.string && Double(plan.minutes) == c["minutes"]?.number, "schedule \(i)")
            var draft = Pool.ScheduleDraft(plan)
            #expect(!draft.changed)
            for d in HeatingWeekday.allCases where draft.days.contains(d) != Self.days(c["chosen"]).contains(d) { draft.toggle(d) }
            draft.periods = Self.periods(c["edited"])
            #expect(draft.changed == c["changed"]?.bool && draft.valid == !Self.days(c["chosen"]).isEmpty, "schedule \(i)")
            #expect(JSONValue.object(draft.result.editData(Pool.ID.schedule, switches: Pool.ID.scheduleBoolean)) == c["call"]?["data"], "schedule \(i)")
        }
        var empty = Pool.ScheduleDraft(Pool.Schedule(days: [.monday], periods: []))
        #expect(empty.added == [TimePeriod(from: "12:00", to: "14:00")])
        empty.periods = (0..<10).map { TimePeriod(from: TimePeriods.time($0 * 60), to: TimePeriods.time($0 * 60 + 30)) }
        #expect(empty.added == nil)
    }

    // MARK: the cards

    /// What a stepper's button sends, as the web's call.
    static func call(_ id: String, _ value: Double?) -> JSONValue {
        value.map { .object(["domain": "input_number", "service": "set_value", "data": .object(["value": .number($0)]), "target": .object(["entity_id": .string(id)])]) } ?? .null
    }

    static func call(finish m: Int?) -> JSONValue {
        m.map { .object(["domain": "input_datetime", "service": "set_datetime", "data": .object(["time": .string(Pool.clockState($0))]),
                         "target": .object(["entity_id": .string(Pool.ID.finishBy)])]) } ?? .null
    }

    static func step(_ label: String, _ value: String, _ step: String, _ down: JSONValue, _ up: JSONValue) -> JSONValue {
        .object(["label": .string(label), "value": .string(value), "step": .string(step), "down": down, "up": up])
    }

    @Test func thePageAsTheWebsCards() throws {
        var unreachable = 0, held = 0
        for (i, h) in try #require(g["homes"]?.array).enumerated() {
            let entities = Dictionary(uniqueKeysWithValues: (h["entities"]?.array ?? []).map(SecurityTests.entity).map { ($0.entityId, $0) })
            let p = try #require(PoolState(entities)), t = PoolText(de, calendar: Self.calendar(h["tz"])), now = Self.date(h["now"])

            // the pump: the web says "Aus" also for one it cannot reach
            if p.reachable { #expect(Self.s(t.pump(p.pump)) == h["hero"]?["status"], "home \(i)") } else {
                unreachable += 1
                #expect(t.pump(p.pump) == "Nicht verfügbar" && h["hero"]?["status"] == "Aus" && !p.canStartManual, "home \(i)")
            }
            #expect(Self.s(p.reason.map(t.reason)) == h["hero"]?["reason"], "home \(i)")

            let target = try #require(p.target)
            #expect(Self.s(t.status(target.status(now))) == h["target"]?["chip"], "home \(i)")
            let line = Self.s(p.targetLine(now).map(t.line))
            if !p.reachable, line != h["target"]?["line"] {
                // no promise of a start for a pump that cannot start
                held += 1
                #expect(line == .null && h["target"]?["line"]?.string?.hasPrefix("Startet spätestens") == true, "home \(i)")
            } else { #expect(line == h["target"]?["line"], "home \(i)") }
            #expect(Self.s(t.note(p)) == h["target"]?["hint"], "home \(i)")
            var steps = [Self.step("Ziel pro Tag", t.hours(target.hours), t.hours(target.range.step),
                                   Self.call(Pool.ID.dailyTarget, target.next(up: false)), Self.call(Pool.ID.dailyTarget, target.next(up: true)))]
            if entities[Pool.ID.finishBy] != nil {
                steps.append(Self.step("Fertig bis", t.finishBy(target.finishBy), t.duration(Pool.finishStep),
                                       Self.call(finish: Pool.shiftFinishBy(target.finishBy, later: false)), Self.call(finish: Pool.shiftFinishBy(target.finishBy, later: true))))
            }
            #expect(.array(steps) == h["target"]?["steps"], "home \(i)")

            let b = try #require(p.battery), web = h["battery"]
            #expect(Self.s(t.battery(b.status)) == web?["chip"], "home \(i)")
            var hints: [String] = []
            if !b.meter { hints.append(de.t("pool.battery.noMeter")) }
            if b.overLimit { hints.append(de.t("pool.battery.overLimit", ["limit": .text(t.percent(b.chargeLimit))])) }
            #expect(JSONValue.array(hints.map(JSONValue.string)) == web?["hints"], "home \(i)")
            steps = [Self.step("An ab", t.percent(b.limits.on), t.percent(b.limits.onRange.step),
                               Self.call(Pool.ID.surplusOn, b.limits.next(.on, up: false)), Self.call(Pool.ID.surplusOn, b.limits.next(.on, up: true))),
                     Self.step("Aus unter", t.percent(b.limits.off), t.percent(b.limits.offRange.step),
                               Self.call(Pool.ID.surplusOff, b.limits.next(.off, up: false)), Self.call(Pool.ID.surplusOff, b.limits.next(.off, up: true)))]
            if let sun = p.sun {
                steps.append(Self.step("Sonne ab", t.power(sun.threshold, unit: sun.unit), t.power(sun.range.step, unit: sun.unit),
                                       Self.call(Pool.ID.solarThreshold, sun.next(up: false)), Self.call(Pool.ID.solarThreshold, sun.next(up: true))))
            }
            #expect(.array(steps) == web?["steps"], "home \(i)")
            #expect(Self.s(p.sun.map { de.t("pool.battery.sunNow", ["power": .text(t.power($0.power, unit: $0.unit))]) }) == web?["now"], "home \(i)")

            let plan = try #require(p.schedule), sched = h["schedule"]
            #expect(Self.s(plan.next.map { t.time($0.at) }) == sched?["next"] && Self.s(plan.next.flatMap(t.action)) == sched?["action"], "home \(i)")
            #expect(JSONValue.array(HeatingWeekday.allCases.map { .bool(plan.plan.days.contains($0)) }) == sched?["days"], "home \(i)")
            // the web's card writes the end of the day as 00:00
            #expect(JSONValue.array(plan.plan.periods.map { .string(t.range($0).replacingOccurrences(of: "24:00", with: "00:00")) }) == sched?["windows"], "home \(i)")
            #expect(Self.s(plan.plan.periods.isEmpty ? nil : t.perDay(plan.plan.periods)) == sched?["perDay"], "home \(i)")

            let ring = p.timer.state == .idle ? nil : t.countdown(p.timer.remaining(now))
            #expect(Self.s(ring?.value) == h["manual"]?["ring"] && Self.s(ring?.unit) == h["manual"]?["unit"], "home \(i)")
            #expect(Self.s(p.timer.finishesAt.map { t.runsUntil($0, now: now) }) == h["manual"]?["until"], "home \(i)")
            if ring != nil { #expect((p.mode.option(.auto) != nil) == h["manual"]?["stop"]?.bool, "home \(i)") }
        }
        #expect(unreachable > 10 && held > 0)
    }

    @Test func partsWithoutTheirEntitiesAreLeftOut() throws {
        func e(_ id: String, _ state: String, _ a: [String: JSONValue] = [:]) -> (String, HAEntity) {
            (id, HAEntity(entityId: id, state: state, attributes: a, context: [:], lastChangedMs: 0, lastUpdatedMs: 0))
        }
        #expect(PoolState([:]) == nil)
        #expect(PoolState(Dictionary(uniqueKeysWithValues: [e(Pool.ID.pump, "on")])) == nil)
        let bare = try #require(PoolState(Dictionary(uniqueKeysWithValues: [e(Pool.ID.pump, "off"), e(Pool.ID.mode, "Automatik")])))
        #expect(bare.target == nil && bare.battery == nil && bare.sun == nil && bare.schedule == nil && bare.figures.isEmpty)
        #expect(bare.siriMinutes == nil && bare.bypass == nil && bare.canRestart == nil && bare.timer.state == .idle && bare.manualMinutes == 30)
        // the controller away: as the real home has been since 23 November
        let away = try #require(PoolState(Dictionary(uniqueKeysWithValues: [
            e(Pool.ID.pump, "unavailable"), e(Pool.ID.bypass, "unavailable"), e(Pool.ID.restartButton, "unavailable"),
            e(Pool.ID.mode, "Ausgeschalten", ["options": .array(["Ausgeschalten", "Automatik", "Manuell"])]), e(Pool.ID.runtimeToday, "0.0")])))
        #expect(away.pump == .unreachable && away.bypass == .unreachable && away.canRestart == false && !away.canStartManual && away.mode.tone == .off)
        // a button nobody has pressed yet can be pressed
        #expect(PoolState(Dictionary(uniqueKeysWithValues: [e(Pool.ID.pump, "on"), e(Pool.ID.mode, "Automatik"), e(Pool.ID.restartButton, "unknown")]))?.canRestart == true)
    }
}

/// What the page sends, on the demo's Home Assistant.
@MainActor
@Suite struct PoolServiceTests {
    func connected() async throws -> (DemoHA, HomeSession) {
        let ha = DemoHA(home: try DemoHome.load())
        var o = HAClient.Options()
        o.pingInterval = .seconds(3600)
        let client = try HAClient(baseURL: URL(string: "https://demo.invalid")!, transport: ha, token: { DemoHA.token }, options: o)
        let s = HomeSession(client: client)
        await s.start()
        try await eventuallyMain("loaded") { s.loaded }
        return (ha, s)
    }

    /// The calls as the web's golden cases write them.
    func sent(_ ha: DemoHA) async -> [JSONValue] {
        await ha.calls.map { c in
            var o: JSONObject = ["domain": c["domain"] ?? .null, "service": c["service"] ?? .null]
            if let d = c["service_data"] { o["data"] = d }
            if let t = c["target"] { o["target"] = t }
            return .object(o)
        }
    }

    /// `HomeSession` on the small fake, with these entities; what is sent changes nothing there.
    func home(_ states: [String: (String, JSONObject)]) async throws -> (FakeHA, HomeSession) {
        let ha = FakeHA()
        let s = HomeSession(client: try HAClient(baseURL: URL(string: "https://ha.example")!, transport: ha, token: { "good" }))
        await s.start()
        try await eventuallyMainAsync("subscribed") { await ha.subscriptions["subscribe_entities"] != nil }
        await ha.push("subscribe_entities", .object(["a": .object(states.mapValues { .object(["s": .string($0.0), "a": .object($0.1), "c": "c", "lc": 1]) })]))
        try await eventuallyMain("loaded") { s.loaded }
        return (ha, s)
    }

    func services(_ ha: FakeHA) async -> [String] {
        await ha.received.filter { $0["type"] == "call_service" }.map { "\($0["domain"]?.string ?? "").\($0["service"]?.string ?? "")" }
    }

    static let modes: JSONObject = ["options": .array(["Ausgeschalten", "Automatik", "Manuell"])]

    @Test func aManualRunSendsWhatTheWebSends() async throws {
        let g = try Golden.load("pool", as: JSONValue.self)
        for c in try #require(g["manual"]?.array) {
            let (ha, s) = try await connected()
            if c["already"]?.bool == false {
                s.setPoolMode("Automatik")
                try await eventuallyMain("automatic") { s.pool?.mode.tone == .auto && s.pool?.timer.state == .idle && s.running == 0 }
            }
            let before = await ha.calls.count
            if let f = c["fail"]?.string { await ha.refuse(f) }
            let ok = (try? await s.startPoolManual(minutes: 45)) != nil
            #expect(ok == c["ok"]?.bool, "\(c)")
            #expect(await Array(sent(ha).dropFirst(before)) == c["calls"]?.array, "\(c)")
            #expect(s.notices.count == (ok ? 0 : 1) && s.running == 0)
            if ok {
                try await eventuallyMain("runs") { s.pool?.timer.duration == 45 * 60 && s.pool?.pump == .on }
                let left = s.pool?.timer.remaining(.now) ?? 0
                #expect((2690...2700).contains(left) && s.pool?.manualMinutes == 45)
            }
            await s.stop()
        }
    }

    @Test func aRunThatEndsMeanwhileStartsByTheMode() async throws {
        let (ha, s) = try await home([Pool.ID.mode: ("Manuell", Self.modes), Pool.ID.pump: ("on", [:])])
        await ha.setHoldOnly("set_value")
        let start = Task { try await s.startPoolManual(minutes: 60) }
        try await eventuallyMainAsync("length sent") { await services(ha) == ["input_number.set_value"] }
        await ha.push("subscribe_entities", .object(["c": .object([Pool.ID.mode: .object(["+": .object(["s": "Automatik", "lc": 2])])])]))
        try await eventuallyMain("automatic") { s.pool?.mode.tone == .auto }
        await ha.setHoldOnly(nil)
        await ha.answerHeld()
        try await start.value
        #expect(await services(ha) == ["input_number.set_value", "input_select.select_option"])
        await s.stop()
    }

    @Test func nothingIsSentToAPumpThatCannotBeReached() async throws {
        let (ha, s) = try await home([
            Pool.ID.mode: ("Ausgeschalten", Self.modes), Pool.ID.pump: ("unavailable", [:]), Pool.ID.bypass: ("unknown", [:]),
            Pool.ID.restartButton: ("unavailable", [:]), Pool.ID.schedule: ("unavailable", [:])])
        await #expect(throws: HAError("unavailable", "\(Pool.ID.pump) is not available")) { try await s.startPoolManual(minutes: 30) }
        s.setPoolPump(on: true)
        s.setPoolBypass(on: false)
        s.restartPoolController()
        // the schedule's slots are gone with it: saving would write "off all day"
        let draft = Pool.ScheduleDraft(Pool.Schedule(days: [.monday], periods: [TimePeriod(from: "10:00", to: "11:00")]))
        await #expect(throws: HAError.self) { try await s.savePoolSchedule(draft) }
        // the mode still can be chosen
        s.setPoolMode("Automatik")
        try await eventuallyMainAsync("mode") { await services(ha) == ["input_select.select_option"] && s.running == 0 }
        #expect(!s.notices.isEmpty && s.notices.allSatisfy { $0.key == "toast.serviceFailed" })
        await s.stop()
    }

    @Test func settingsReachHomeAssistant() async throws {
        let (ha, s) = try await connected()
        let p = try #require(s.pool)
        #expect(p.pump == .on && p.mode.tone == .manual && p.timer.state == .active && p.canStartManual && !p.targetApplies)
        // the demo's run ends as long after the start as it was drawn
        #expect((5300...5400).contains(p.timer.remaining(.now)))
        s.setPoolTarget(try #require(p.target?.next(up: true)))
        s.setPoolFinishBy(try #require(Pool.shiftFinishBy(p.target?.finishBy, later: true)))
        s.setPoolSurplus(.on, try #require(p.battery?.limits.next(.on, up: true)))
        s.setPoolSurplus(.off, try #require(p.battery?.limits.next(.off, up: false)))
        s.setPoolSunThreshold(try #require(p.sun?.next(up: true)))
        s.setPoolSiriMinutes(try #require(Pool.nextManual(p.siriMinutes ?? 0, up: true)))
        try await eventuallyMain("set") {
            guard let n = s.pool else { return false }
            return n.target?.hours == 8.5 && n.target?.finishBy == 20 * 60 + 30 && n.battery?.limits.on == 95 && n.battery?.limits.off == 75
                && n.sun?.threshold == 450 && n.siriMinutes == 35
        }
        s.setPoolBypass(on: false)
        s.setPoolSchedule(on: false)
        s.restartPoolController()
        try await eventuallyMain("switched") { s.pool?.bypass == .off && s.pool?.schedule?.power == .off && s.entities[Pool.ID.restartButton]?.state != "unknown" }
        #expect(await ha.calls.count == 9 && s.notices.isEmpty)
        await s.stop()
    }

    @Test func stoppingGoesBackToAutomatic() async throws {
        let (ha, s) = try await connected()
        #expect(s.stopPoolManual())
        // 403 W of sun and 400 W asked for
        try await eventuallyMain("automatic") { s.pool?.timer.state == .idle && s.pool?.reason == .sun && s.pool?.pump == .on }
        s.setPoolSunThreshold(450)
        try await eventuallyMain("too little sun") { s.pool?.pump == .off && s.pool?.reason == nil }
        s.setPoolMode("Ausgeschalten")
        try await eventuallyMain("off") { s.pool?.mode.tone == .off }
        #expect(await ha.calls.count == 3)
        await s.stop()
    }

    @Test func theScheduleIsSavedAndReadBack() async throws {
        let (ha, s) = try await connected()
        var draft = Pool.ScheduleDraft(try #require(s.pool?.schedule?.plan))
        #expect(draft.periods == [TimePeriod(from: "12:00", to: "14:00")] && draft.days.count == 7)
        try await s.savePoolSchedule(draft)
        #expect(await ha.calls.isEmpty)
        draft.toggle(.sunday)
        draft.periods = [TimePeriod(from: "08:00", to: "10:00"), TimePeriod(from: "10:00", to: "11:15"), TimePeriod(from: "22:00", to: "24:00")]
        await ha.refuse("scheduler.edit")
        await #expect(throws: HAError.self) { try await s.savePoolSchedule(draft) }
        #expect(s.notices.count == 1 && s.pool?.schedule?.plan == draft.start)
        try await s.savePoolSchedule(draft)
        try await eventuallyMain("saved") { s.pool?.schedule?.plan == draft.result }
        #expect(s.pool?.schedule?.plan.periods == [TimePeriod(from: "08:00", to: "11:15"), TimePeriod(from: "22:00", to: "24:00")])
        #expect(await sent(ha).last?["target"] == nil)
        for d in HeatingWeekday.allCases where draft.days.contains(d) { draft.toggle(d) }
        await #expect(throws: HAError.self) { try await s.savePoolSchedule(draft) }
        #expect(await ha.calls.count == 2)
        await s.stop()
    }

    @Test func theRuntimeOfTheLastDays() async throws {
        let (_, s) = try await connected()
        let store = PoolRuntimeStore()
        #expect(store.phase == .loading)
        await store.load(s)
        #expect(store.phase == .ready && store.days.count == 14 && store.days.last?.value == 5.47)
        #expect(store.days.dropLast().allSatisfy { $0.hasData && (3...9).contains($0.value) })
        // the counter goes on
        var e = try #require(s.entities[Pool.ID.runtimeToday])
        let key = PoolRuntimeStore.key(e)
        e.state = "5.6"
        store.follow(e)
        #expect(store.days.last?.value == 5.47) // the demo's fixed day is not today
        e.lastUpdatedMs = Int64(Date.now.timeIntervalSince1970 * 1000)
        store.follow(e)
        #expect(store.days.last?.value == 5.6 && PoolRuntimeStore.key(e) != key)
        // another load that fails keeps the days, the first one says so
        await s.stop()
        await store.load(s)
        #expect(store.phase == .ready && store.days.count == 14)
        let other = PoolRuntimeStore()
        await other.load(s)
        #expect(other.phase == .failed && other.days.isEmpty)
    }
}
