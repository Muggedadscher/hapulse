import Foundation
import Testing
@testable import HAPulseKit

/// Heating plan, setpoints and room climate against the web (`Fixtures/heating.json`).
@Suite struct HeatingTests {
    let g: JSONValue
    let utc: Calendar

    init() throws {
        g = try Golden.load("heating", as: JSONValue.self)
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        utc = c
    }

    static func blocks(_ v: JSONValue?) -> [TimePeriod] {
        (v?.array ?? []).map { TimePeriod(from: $0["from"]?.string ?? "?", to: $0["to"]?.string ?? "?") }
    }

    static func week(_ v: JSONValue?) -> HeatingWeek? {
        guard let o = v?.object else { return nil }
        var w = HeatingWeek()
        for d in HeatingWeekday.allCases { w[d] = blocks(o[d.rawValue]) }
        return w
    }

    static func days(_ v: JSONValue?) -> [HeatingWeekday] { (v?.array ?? []).compactMap { HeatingWeekday(rawValue: $0.string ?? "") } }

    @Test func statusLineLikeTheWeb() throws {
        let cases = try #require(g["status"]?.array)
        #expect(cases.count > 500)
        for c in cases {
            let now = try #require(ISO8601.parse(c["now"]?.string ?? ""))
            let s = HeatingPlans.status(automationOn: c["automationOn"]?.bool ?? false, scheduleOn: c["scheduleOn"]?.bool,
                                        windowOpen: c["windowOpen"]?.bool ?? false, week: Self.week(c["week"]),
                                        nextEvent: c["nextEvent"]?.string, now: now, calendar: utc)
            let want = c["result"]
            #expect(s.phase.rawValue == want?["phase"]?.string, "\(c)")
            #expect(s.until?.time == want?["until"]?["time"]?.string, "\(c)")
            #expect(s.until?.dayOffset == want?["until"]?["dayOffset"]?.number.map(Int.init), "\(c)")
            #expect(s.until?.weekday.rawValue == want?["until"]?["weekday"]?.string, "\(c)")
        }
    }

    @Test func schedulesReadAndChecked() throws {
        for c in try #require(g["responses"]?.array) {
            #expect(HeatingPlans.parseWeek(c["response"], "schedule.x") == Self.week(c["week"]), "\(c)")
        }
        for c in try #require(g["valid"]?.array) {
            #expect(HeatingPlans.valid(Self.blocks(c["blocks"])) == c["valid"]?.bool, "\(c)")
        }
    }

    @Test func periodsEditedLikeTheWeb() throws {
        for c in try #require(g["edits"]?.array) {
            let blocks = Self.blocks(c["blocks"])
            for m in c["moves"]?.array ?? [] {
                let i = Int(m["index"]?.number ?? 0)
                let edge = try #require(TimePeriods.Edge(rawValue: m["edge"]?.string ?? ""))
                let r = TimePeriods.edgeRange(blocks, i, edge)
                #expect(Double(r.lowerBound) == m["range"]?["min"]?.number && Double(r.upperBound) == m["range"]?["max"]?.number, "\(m)")
                #expect(TimePeriods.move(blocks, i, edge, to: m["minutes"]?.number ?? 0) == Self.blocks(m["result"]), "\(blocks) \(m)")
            }
            #expect(HeatingPlans.addBlock(blocks) == c["added"]?.array.map { Self.blocks(.array($0)) }, "\(blocks)")
            #expect(blocks.map { Double(TimePeriods.length($0)) } == c["lengths"]?.array?.compactMap(\.number))
        }
    }

    @Test func weeksGroupedAndSaved() throws {
        let compare = Self.blocks(g["compare"])
        for c in try #require(g["weeks"]?.array) {
            let w = try #require(Self.week(c["week"]))
            let groups = HeatingPlans.dayGroups(w)
            let want = c["groups"]?.array ?? []
            #expect(groups.map(\.days) == want.map { Self.days($0["days"]) })
            #expect(groups.map(\.blocks) == want.map { Self.blocks($0["blocks"]) })
            #expect(groups.map { HeatingPlans.groupKind($0.days).rawValue } == want.map { $0["kind"]?.string ?? "" })
            #expect(HeatingPlans.saveDays(w, [.sunday, .monday, .wednesday]) == c["save"])
            #expect(HeatingPlans.changedDays(w, [.sunday, .monday, .tuesday], compare) == Self.days(c["changed"]))
        }
    }

    @Test func plansFoundByLabelAndArea() throws {
        func check(_ got: [String: HeatingPlanEntities], _ want: JSONValue?) throws {
            let want = try #require(want?.object)
            #expect(Set(got.keys) == Set(want.keys))
            for (area, p) in got {
                let w = want[area]
                #expect(p.automation == w?["automation"]?.string)
                #expect(p.schedule == w?["schedule"]?.string)
                #expect(p.comfort == w?["comfort"]?.string)
                #expect(p.eco == w?["eco"]?.string)
                #expect(p.thermostats == w?["thermostats"]?.array?.compactMap(\.string))
            }
        }
        let r = try #require(g["plans"]?["registries"])
        try check(HeatingPlans.find(Registries(areas: r["areas"]!, devices: r["devices"]!, entities: r["entities"]!)), g["plans"]?["result"])
        let demo = try DemoHome.load().registries
        try check(HeatingPlans.find(Registries(areas: demo["areas"]!, devices: demo["devices"]!, entities: demo["entities"]!)), g["demoPlans"])
    }

    @Test func thermostatFollows() throws {
        for c in try #require(g["follow"]?.array) {
            let got = HeatingPlans.deviates(phase: HeatingPlans.Phase(rawValue: c["phase"]?.string ?? "") ?? .unknown, expected: c["expected"]?.number,
                                            thermostats: (c["thermostats"]?.array ?? []).map(SecurityTests.entity),
                                            changedAt: Date(timeIntervalSince1970: 0), now: Date(timeIntervalSince1970: (c["now"]?.number ?? 0) / 1000))
            #expect(got == c["result"]?.bool, "\(c)")
        }
    }

    @Test func setpointsLikeTheWeb() throws {
        for c in try #require(g["climate"]?.array) {
            let sp = ClimateSetpoint(c["attributes"]?.object ?? [:], unit: c["unit"]?.string.flatMap(TemperatureUnit.init(rawValue:)))
            let want = c["setpoint"]
            #expect(sp.value == want?["value"]?.number, "\(c)")
            #expect([sp.step, sp.min, sp.max, Double(sp.decimals)] == ["step", "min", "max", "decimals"].map { want?[$0]?.number }, "\(c)")
            #expect(sp.value.map { sp.stepped(from: $0, up: true) } == c["up"]?.number, "\(c)")
            #expect(sp.value.map { sp.stepped(from: $0, up: false) } == c["down"]?.number, "\(c)")
            #expect(ClimateTone(climate: SecurityTests.entity(c["entity"]!)).rawValue == c["tone"]?.string)
            let h = HumiditySetpoint(c["humidity"]?.object ?? [:])
            #expect([h.step, h.min, h.max] == ["step", "min", "max"].map { c["humiditySetpoint"]?[$0]?.number }, "\(c)")
            #expect(h.value == c["humiditySetpoint"]?["value"]?.number)
            #expect(h.value.map { h.stepped(from: $0, up: true) } == c["humidityUp"]?.number, "\(c)")
            #expect(h.value.map { h.stepped(from: $0, up: false) } == c["humidityDown"]?.number, "\(c)")
            #expect(HumidifierTone(SecurityTests.entity(c["humidifier"]!)).rawValue == c["humidifierTone"]?.string)
        }
        for c in try #require(g["helpers"]?.array) {
            var h = try #require(HeatingPlans.Helper(HAEntity(entityId: "input_number.x", state: "20", attributes: ["step": c["step"]!], context: [:], lastChangedMs: 0, lastUpdatedMs: 0)))
            h.max = 30
            let v = c["value"]?.number ?? 0
            #expect(h.stepped(v, 1) == c["up"]?.number, "\(c)")
            #expect(h.stepped(v, -1) == c["down"]?.number, "\(c)")
        }
    }

    @Test func roomGlancesLikeTheWeb() throws {
        for c in try #require(g["glances"]?.array) {
            let map = Dictionary(uniqueKeysWithValues: (c["entities"]?.array ?? []).map { ($0["entity_id"]?.string ?? "", SecurityTests.entity($0)) })
            let room = Room(id: "a", name: "A", icon: nil, picture: nil, entityIds: [],
                            domains: ["sensor": SecurityTests.ids(c["sensors"]), "climate": SecurityTests.ids(c["climates"])], domainOrder: [])
            let got = RoomGlance.list(room, temperatureSource: c["source"]?.string) { map[$0] }
            let want = c["result"]?.array ?? []
            #expect(got.map(\.kind.rawValue) == want.map { $0["kind"]?.string ?? "" }, "\(c)")
            #expect(got.map(\.entityId) == want.map { $0["entityId"]?.string ?? "" }, "\(c)")
            #expect(got.map(\.value) == want.map { $0["value"]?.number ?? .nan }, "\(c)")
            #expect(got.map(\.unit) == want.map { $0["unit"]?.string }, "\(c)")
        }
    }

    /// Three quick taps build on the value just sent; after the hold Home Assistant's value counts again.
    @Test func pendingSetpointHolds() {
        var p = PendingSetpoint()
        let t = Date(timeIntervalSince1970: 1000)
        #expect(p.shown(20, now: t) == 20)
        p.sent(20.5, now: t)
        #expect(p.shown(20, now: t.addingTimeInterval(3.9)) == 20.5)
        #expect(p.shown(20, now: t.addingTimeInterval(4)) == 20)
        p.clear()
        #expect(p.shown(nil, now: t) == nil)
    }
}

/// The calls the heating plan sends, their order, the read-back and the refused save, through the demo home.
@MainActor
@Suite(.serialized)
struct HeatingServiceTests {
    static let schedule = "schedule.heating_living_room"
    static let automation = "automation.advanced_heating_living_room"
    static let comfort = "input_number.heating_plan_living_room_comfort"
    static let eco = "input_number.heating_plan_living_room_eco"

    private func session(_ ha: any HATransport, token: String = DemoHA.token) async throws -> HomeSession {
        var o = HAClient.Options()
        o.pingInterval = .seconds(3600)
        let s = HomeSession(client: try HAClient(baseURL: URL(string: "https://demo.invalid")!, transport: ha, token: { token }, options: o))
        await s.start()
        return s
    }

    private func demo() async throws -> (HomeSession, DemoHA) {
        let ha = DemoHA(home: try DemoHome.load())
        let s = try await session(ha)
        try await eventuallyMain("loaded") { s.loaded && s.registries != nil && s.temperatureUnit != nil }
        return (s, ha)
    }

    private func plan(_ s: HomeSession) throws -> HeatingPlanState {
        let plan = try #require(s.heatingPlans["living_room"])
        return try #require(HeatingPlanState(plan, roomEntityIds: [], week: nil, weekFailed: false, now: .now) { s.entities[$0] })
    }

    /// "domain.service entity data"
    private func lines(_ calls: [JSONValue]) -> [String] {
        calls.map { c in
            let value = c["service_data"]?["value"]?.number.map { " \($0)" } ?? ""
            return "\(c["domain"]?.string ?? "").\(c["service"]?.string ?? "") \(c["target"]?["entity_id"]?.string ?? "")\(value)"
        }
    }

    @Test func switchingOnAppliesAtOnceOffDoesNot() async throws {
        let (s, ha) = try await demo()
        #expect(s.temperatureUnit == .celsius)
        try await s.setHeatingPlan(Self.automation, on: false)
        try await s.setHeatingPlan(Self.automation, on: true)
        #expect(lines(await ha.calls) == ["automation.turn_off \(Self.automation)", "automation.turn_on \(Self.automation)", "automation.trigger \(Self.automation)"])
        await s.stop()
    }

    @Test func draftIsSentInTheWebsOrder() async throws {
        let (s, ha) = try await demo()
        // going off: the switch first; what did not change is not sent
        try await s.saveHeatingDraft(try plan(s), .init(on: false, comfort: 21, eco: 17.5))
        try await eventuallyMain("off") { s.entities[Self.automation]?.state == "off" && s.entities[Self.eco]?.state == "17.5" }
        #expect(lines(await ha.calls) == ["automation.turn_off \(Self.automation)", "input_number.set_value \(Self.eco) 17.5"])
        // going on: the temperatures first, then the switch and one start
        try await s.saveHeatingDraft(try plan(s), .init(on: true, comfort: 22, eco: 18))
        #expect(Array(lines(await ha.calls).dropFirst(2)) == [
            "input_number.set_value \(Self.comfort) 22.0", "input_number.set_value \(Self.eco) 18.0",
            "automation.turn_on \(Self.automation)", "automation.trigger \(Self.automation)",
        ])
        await s.stop()
    }

    @Test func scheduleIsSavedThroughTheAutomationAndReadBack() async throws {
        let (s, ha) = try await demo()
        let before = try #require(await s.heatingWeek(Self.schedule))
        #expect(before[.monday].count == 2)
        let blocks = [TimePeriod(from: "07:00", to: "09:00"), TimePeriod(from: "17:00", to: "24:00")]
        let next = HeatingPlans.week(before, days: [.saturday, .monday], blocks: blocks)
        let r = await s.saveHeatingWeek(Self.schedule, next, days: [.saturday, .monday])
        #expect(r.ok)
        #expect(r.week == next)
        let call = try #require(await ha.calls.first { $0["service"]?.string == "trigger" })
        #expect(call["target"]?["entity_id"]?.string == "automation.heizplan_speichern")
        let want: JSONValue = .array([.object(["from": "07:00", "to": "09:00"]), .object(["from": "17:00", "to": "24:00"])])
        #expect(call["service_data"] == .object(["variables": .object([
            "zeitplan": .string(Self.schedule),
            "tage": .array([.object(["tag": "monday", "bloecke": want]), .object(["tag": "saturday", "bloecke": want])]),
        ])]))
        await s.stop()
    }

    /// The automation refuses silently: the call succeeds, the read-back does not match.
    @Test func refusedSaveIsNoticed() async throws {
        let (s, ha) = try await demo()
        let week = HeatingPlans.week(HeatingWeek(), days: [.monday], blocks: [TimePeriod(from: "07:00", to: "09:00")])
        let r = await s.saveHeatingWeek("schedule.nicht_da", week, days: [.monday], retry: .milliseconds(1))
        #expect(r == .init(ok: false, week: nil))
        // invalid periods are never sent
        let count = await ha.calls.count
        let bad = HeatingPlans.week(HeatingWeek(), days: [.monday], blocks: [TimePeriod(from: "09:00", to: "07:00")])
        #expect(await s.saveHeatingWeek(Self.schedule, bad, days: [.monday]).ok == false)
        #expect(await ha.calls.count == count)
        await s.stop()
    }

    /// Home Assistant refuses the call: nothing after it is sent and the caller hears of it.
    @Test func refusedCallStopsTheRest() async throws {
        let ha = FakeHA()
        await ha.setRefuseService(true)
        let s = try await session(ha, token: "good")
        try await eventuallyMain("connected") { if case .connected = s.status { true } else { false } }
        await #expect(throws: (any Error).self) { try await s.setHeatingPlan(Self.automation, on: true) }
        let services = await ha.received.compactMap { $0["service"]?.string }
        #expect(services == ["turn_on"])
        #expect(await s.heatingWeek(Self.schedule) == nil)
        await s.stop()
    }

    @Test func weekStoreKeepsTheSavedWeek() async throws {
        let (s, _) = try await demo()
        let store = HeatingWeekStore()
        await store.load(Self.schedule, s)
        #expect(store.week?[.sunday].count == 1 && !store.failed)
        let saved = HeatingPlans.week(HeatingWeek(), days: [.sunday], blocks: [TimePeriod(from: "01:00", to: "02:00")])
        store.adopt(saved)
        // another schedule never shows this one's periods
        let other = HeatingWeekStore()
        await other.load(Self.schedule, s)
        await other.load("schedule.nicht_da", s)
        #expect(other.week == nil && other.failed)
        // the confirming read fails: the saved week stays; the next failure shows
        await s.stop()
        await store.load(Self.schedule, s)
        #expect(store.week == saved && !store.failed)
        await store.load(Self.schedule, s)
        #expect(store.week == nil && store.failed)
    }

    /// Switched on but not started (`automation.trigger` refused): said so, and the retry starts it.
    @Test func startingIsMadeUpFor() async throws {
        let ha = FakeHA()
        await ha.setRefuse("trigger")
        let s = try await session(ha, token: "good")
        try await eventuallyMain("connected") { if case .connected = s.status { true } else { false } }
        func entity(_ id: String, _ state: String) -> HAEntity {
            HAEntity(entityId: id, state: state, attributes: [:], context: [:], lastChangedMs: 0, lastUpdatedMs: 0)
        }
        func plan(_ state: String) throws -> HeatingPlanState {
            try #require(HeatingPlanState(.init(areaId: "a", automation: Self.automation, thermostats: []), roomEntityIds: [], week: nil, weekFailed: false, now: .now) {
                $0 == Self.automation ? entity($0, state) : nil
            })
        }
        var draft = HomeSession.HeatingDraft(on: true)
        await #expect(throws: HomeSession.HeatingPlanNotApplied.self) { try await s.saveHeatingDraft(try plan("off"), draft) }
        draft.apply = true
        #expect(!draft.changes(try plan("on")).isEmpty)
        await ha.setRefuse(nil)
        try await s.saveHeatingDraft(try plan("on"), draft)
        let services = await ha.received.compactMap { $0["service"]?.string }
        #expect(services == ["turn_on", "trigger", "trigger"])
        // switched off after all: nothing left to start
        #expect(HomeSession.HeatingDraft(on: false, apply: true).changes(try plan("on")) == .init(on: false))
        // Home Assistant does not reach the automation: "off" is not done, and not claimed
        #expect(!HomeSession.HeatingDraft(on: false).changes(try plan("unavailable")).isEmpty)
        await #expect(throws: HAError.self) { try await s.saveHeatingDraft(try plan("unavailable"), .init(on: false)) }
        #expect(await ha.received.compactMap { $0["service"]?.string }.count == 3)
        await s.stop()
    }

    /// The schedule was changed elsewhere since it was shown: every chosen day is compared with what holds now.
    @Test func timesStartFromTheScheduleAsItIs() async throws {
        let (s, ha) = try await demo()
        let shown = try #require(await s.heatingWeek(Self.schedule))
        let late = [TimePeriod(from: "10:00", to: "11:00")]
        #expect(await s.saveHeatingWeek(Self.schedule, HeatingPlans.week(shown, days: [.monday, .sunday], blocks: late), days: [.monday, .sunday]).ok)
        // monday's old times are set again: the stale week would say "nothing to do"
        let r = await s.saveHeatingTimes(Self.schedule, days: [.monday], blocks: shown[.monday])
        #expect(r.ok && r.week?[.monday] == shown[.monday] && r.week?[.sunday] == late)
        // nothing differs: nothing is sent
        let count = await ha.calls.filter { $0["service"]?.string == "trigger" }.count
        #expect(await s.saveHeatingTimes(Self.schedule, days: [.monday], blocks: shown[.monday]).ok)
        #expect(await ha.calls.filter { $0["service"]?.string == "trigger" }.count == count)
        await s.stop()
        // the schedule cannot be read: not saved, also when the shown week says nothing would change
        #expect(await s.saveHeatingTimes(Self.schedule, days: [.monday], blocks: shown[.monday]) == .init(ok: false, week: nil))
    }

    /// The proposal for days without times is saved as it is; an existing group untouched is not.
    @Test func proposalIsSavedUntouched() {
        let week = HeatingPlans.week(HeatingWeek(), days: [.monday], blocks: [TimePeriod(from: "07:00", to: "09:00")])
        let proposal = HeatingPlans.draft(week, nil)
        #expect(proposal.days.count == 6 && proposal.edited(proposal.days, proposal.blocks))
        let group = HeatingPlans.draft(week, HeatingPlans.dayGroups(week)[0])
        #expect(group.days == [.monday] && !group.edited(group.days, group.blocks))
        #expect(group.edited([.monday, .tuesday], group.blocks) && group.edited(group.days, []))
    }

    /// No answer to the start of the automation: fine when it says it has started, else not applied.
    @Test func lateAnswerOfTheAutomation() async throws {
        let ha = FakeHA()
        var o = HAClient.Options()
        o.pingInterval = .seconds(3600)
        o.commandTimeout = .seconds(2) // room for a busy machine: the news below has to arrive within it
        let s = HomeSession(client: try HAClient(baseURL: URL(string: "https://demo.invalid")!, transport: ha, token: { "good" }, options: o))
        await s.start()
        try await eventuallyMain("connected") { if case .connected = s.status { true } else { false } }
        try await eventuallyMainAsync("subscribed") { await ha.subscriptions["subscribe_entities"] != nil }
        func push(_ triggered: String) async {
            await ha.push("subscribe_entities", .object(["a": .object([Self.automation: .object([
                "s": "on", "a": .object(["last_triggered": .string(triggered)]), "c": "x", "lc": 1])])]))
        }
        await push("2026-12-16T10:00:00+00:00")
        try await eventuallyMain("there") { s.entities[Self.automation] != nil }
        await ha.setHoldOnly("trigger")
        await #expect(throws: HomeSession.HeatingPlanNotApplied.self) { try await s.setHeatingPlan(Self.automation, on: true) }
        async let on: Void = s.setHeatingPlan(Self.automation, on: true)
        try await eventuallyMainAsync("started again") { await ha.received.filter { $0["service"]?.string == "trigger" }.count == 2 }
        await push("2026-12-16T11:00:00+00:00")
        try await on
        await s.stop()
    }

    @Test func onlyAnAnswerIsARefusal() {
        #expect(HAError.refused(HAError("home_assistant_error", "wrong code")))
        for e in [HAError.notConnected, .timeout, .protocolError, HAError("closed", "")] { #expect(!HAError.refused(e)) }
        #expect(!HAError.refused(CancellationError()))
    }
}
