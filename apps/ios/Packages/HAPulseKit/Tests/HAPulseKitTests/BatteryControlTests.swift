import Foundation
import Testing
@testable import HAPulseKit

/// Setting and steering the battery against the web (`golden: battery control` in the generator).
@Suite struct BatteryControlTests {
    let g = try! Golden.load("battery-control", as: JSONValue.self)
    typealias B = BatteryControl

    // MARK: as the web serializes

    static func n(_ v: Double?) -> JSONValue { v.map { .number($0) } ?? .null }
    static func s(_ v: String?) -> JSONValue { v.map { .string($0) } ?? .null }

    static func json(_ ids: B.Ids?) -> JSONValue {
        guard let ids else { return .null }
        return .object(["chargeLimit": s(ids.chargeLimit), "reserve": s(ids.reserve), "mode": s(ids.mode), "setpoint": s(ids.setpoint),
                        "modes": .object(ids.modes.mapValues { .string($0) })])
    }

    static func json(_ c: B.Controls) -> JSONValue {
        func limit(_ l: B.Limit?) -> JSONValue {
            guard let l else { return .null }
            let range: JSONValue = l.range.map { .object(["min": .number($0.min), "max": .number($0.max), "step": .number($0.step)]) } ?? .null
            return .object(["entityId": .string(l.entityId), "value": .number(l.value), "range": range])
        }
        let mode: JSONValue = c.mode.map { m in
            .object(["entityId": .string(m.entityId), "raw": .string(m.raw), "key": s(m.key), "options": .array(m.options.map(json))])
        } ?? .null
        return .object(["chargeLimit": limit(c.chargeLimit), "reserve": limit(c.reserve), "mode": mode])
    }

    static func json(_ o: B.ModeOption) -> JSONValue { .object(["raw": .string(o.raw), "key": s(o.key)]) }

    static func json(_ p: [B.PlanPeriod]) -> JSONValue {
        .array(p.map { .object(["from": .string($0.from), "to": .string($0.to), "setpoint": .number($0.setpoint)]) })
    }

    static func json(_ st: B.Steer?) -> JSONValue {
        guard let st else { return .null }
        let sp = st.setpoint
        let plan: JSONValue = st.plan.map { p in
            .object(["entityId": .string(p.entityId), "state": .string(p.state), "on": .bool(p.on), "periods": json(p.periods),
                     "foreign": .bool(p.foreign), "others": .array(p.others.map { .string($0) }),
                     "now": p.now.map { .object(["setpoint": .number($0.setpoint), "until": .string($0.until)]) } ?? .null])
        } ?? .null
        return .object(["setpoint": .object(["entityId": .string(sp.entityId), "value": n(sp.value), "maxCharge": .number(sp.maxCharge),
                                             "maxDischarge": .number(sp.maxDischarge)]),
                        "plan": plan, "rivals": .array(st.rivals.map { .string($0) })])
    }

    static func json(_ c: B.Steering?) -> JSONValue {
        switch c {
        case nil: .null
        case .command(let cmd)?: .object(["kind": "command", "command": .object(["kind": .string(cmd.kind.rawValue), "watts": .number(cmd.watts)])])
        case .plan(let p)?: .object(["kind": "plan", "periods": json(p)])
        }
    }

    static func json(_ d: B.Draft) -> JSONValue {
        .object(["mode": s(d.mode), "chargeLimit": n(d.chargeLimit), "reserve": n(d.reserve), "control": json(d.control)])
    }

    static func json(_ calls: [B.Call]) -> JSONValue { .array(calls.map(\.json)) }

    static func steering(_ v: JSONValue?) -> B.Steering? {
        guard let v, v != .null else { return nil }
        if v["kind"]?.string == "command" {
            let c = v["command"]
            return .command(B.Command(kind: B.CommandKind(rawValue: c?["kind"]?.string ?? "") ?? .idle, watts: c?["watts"]?.number ?? 0))
        }
        return .plan((v["periods"]?.array ?? []).map {
            B.PlanPeriod(from: $0["from"]?.string ?? "", to: $0["to"]?.string ?? "", setpoint: $0["setpoint"]?.number ?? 0)
        })
    }

    static func draft(_ v: JSONValue?) -> B.Draft {
        B.Draft(mode: v?["mode"]?.string, chargeLimit: v?["chargeLimit"]?.number, reserve: v?["reserve"]?.number, control: steering(v?["control"]))
    }

    // MARK: golden

    @Test func homesAsTheWeb() throws {
        let homes = try #require(g["homes"]?.array)
        #expect(homes.count == 168)
        for (i, h) in homes.enumerated() {
            let entities = (h["entities"]?.object ?? [:]).mapValues(SecurityTests.entity)
            let registries = Registries(areas: .array([]), devices: .array([]), entities: h["registry"] ?? .array([]))
            let ids = B.ids(registries, soc: (h["soc"]?.array ?? []).compactMap(\.string), power: (h["power"]?.array ?? []).compactMap(\.string))
            #expect(Self.json(ids) == h["ids"], "home \(i): ids")
            let controls = B.controls(ids, entities)
            #expect(Self.json(controls) == h["controls"], "home \(i): controls")
            let steer = B.steer(ids?.setpoint, entities)
            #expect(Self.json(steer) == h["steer"], "home \(i): steer")
            let modeKey = B.modeKey(controls)
            #expect(Self.s(modeKey) == h["modeKey"], "home \(i): mode key")
            #expect([B.mismatch(steer, modeKey: "manual"), B.mismatch(steer, modeKey: modeKey)].map(JSONValue.bool) == h["mismatch"]?.array, "home \(i)")
            for (j, d) in (h["drafts"]?.array ?? []).enumerated() {
                let draft = Self.draft(d["draft"])
                let at = "home \(i) draft \(j)"
                // `batteryWrites` names the entity `entityId` (a `BatteryWrite`, not yet a call)
                let writes = JSONValue.array(B.writes(controls, draft).map { w in
                    .object(["part": .string(w.part.rawValue), "domain": .string(w.domain), "service": .string(w.service),
                             "entityId": Self.s(w.target), "data": .object(w.data)])
                })
                #expect(writes == d["writes"], "\(at): writes")
                #expect(Self.json(B.saveCalls(controls, steer, draft)) == d["calls"], "\(at): calls")
                let saved = B.saved(controls, steer, draft)
                #expect(Self.s(saved.modeKey) == d["saved"]?["modeKey"] && Self.json(saved.control) == d["saved"]?["control"], "\(at): saved")
                #expect(Self.json(B.recheck(controls, steer, saved)) == d["recheck"], "\(at): recheck")
                let w = B.window(controls, steer, draft), e = d["window"]
                let mine: JSONObject = [
                    "modeSettable": .bool(w.modeSettable), "modeRows": .array(w.modeRows.map(Self.json)), "shownMode": .string(w.shownMode),
                    "newMode": w.newMode.map(Self.json) ?? .null, "shownKey": Self.s(w.shownKey), "steering": .bool(w.steering),
                    "reachable": .bool(w.reachable), "controlNow": Self.json(w.controlNow), "shownControl": Self.json(w.shownControl),
                    "controlChanged": .bool(w.controlChanged), "planCut": .bool(w.planCut), "saveDraft": Self.json(w.saveDraft),
                    "changed": .bool(w.changed), "calls": Self.json(w.calls), "planProblem": Self.s(w.planProblem?.rawValue),
                    "steerWaits": .bool(w.steerWaits), "blocked": .bool(w.blocked), "canSet": .bool(w.canSet),
                    "planStillOn": .bool(w.planStillOn), "rivalsAuto": .bool(w.rivalsAuto),
                ]
                for (k, v) in mine { #expect(v == e?[k], "\(at): window \(k)") }
                #expect(B.window(controls, steer, draft, quickBusy: true).blocked == d["windowBusy"]?.bool, "\(at): busy")
            }
            for (j, sl) in (h["sliders"]?.array ?? []).enumerated() {
                let r = sl["range"]
                let range = B.Range(min: r?["min"]?.number ?? 0, max: r?["max"]?.number ?? 0, step: r?["step"]?.number ?? 0)
                let got = B.slider(B.Knob(rawValue: sl["knob"]?.string ?? "") ?? .reserve, range, keep: sl["keep"]?.number, other: sl["other"]?.number)
                let mine: JSONValue = got.map { .object(["stops": .array($0.stops.map(JSONValue.number)), "first": .number(Double($0.first)),
                                                         "last": .number(Double($0.last))]) } ?? .null
                #expect(mine == sl["slider"], "home \(i) slider \(j)")
            }
        }
    }

    @Test func plansAsTheWeb() throws {
        let plans = try #require(g["plans"]?.array)
        #expect(plans.count == 200)
        for (i, p) in plans.enumerated() {
            guard case .plan(let periods)? = Self.steering(.object(["kind": "plan", "periods": p["periods"] ?? .array([])])) else { continue }
            let slots = B.timeslots(periods, "number.b_sp")
            #expect(JSONValue.array(slots.map(\.json)) == p["timeslots"], "plan \(i): timeslots")
            if !periods.isEmpty {
                let at = B.planAt(periods, Int(p["minute"]?.number ?? 0))
                #expect(JSONValue.object(["setpoint": .number(at.setpoint), "until": .string(at.until)]) == p["at"], "plan \(i): at")
            }
            #expect(Self.s(B.planProblem(periods)?.rawValue) == p["problem"], "plan \(i): problem")
            let sp = p["sp"]
            let setpoint = B.Setpoint(entityId: "number.b_sp", value: 0, maxCharge: sp?["maxCharge"]?.number ?? 0,
                                      maxDischarge: sp?["maxDischarge"]?.number ?? 0)
            #expect(B.outOfRange(periods, setpoint) == p["outOfRange"]?.bool, "plan \(i): out of range")
            #expect(JSONValue.array(periods.map { .number(B.clamp($0.setpoint, setpoint)) }) == p["clamp"], "plan \(i): clamp")
            #expect(B.addPeriod(periods, setpoint: -350).map(Self.json) ?? .null == p["add"], "plan \(i): add")
        }
    }

    @Test func powerAndCommandsAsTheWeb() throws {
        for p in try #require(g["power"]?.array) {
            let most = p["most"]?.number ?? 0
            #expect(JSONValue.array(B.powerStops(most, keep: p["keep"]?.number).map(JSONValue.number)) == p["stops"], "most \(most)")
            #expect(B.startPower(most) == p["start"]?.number, "most \(most)")
        }
        for c in try #require(g["commands"]?.array) {
            let cmd = B.command(of: c["setpoint"]?.number ?? .nan)
            #expect(JSONValue.object(["kind": .string(cmd.kind.rawValue), "watts": .number(cmd.watts)]) == c["command"], "\(c)")
        }
    }

    // MARK: by hand

    @Test func roundsHalvesUpAsJavaScript() {
        #expect(B.jsRound(-2.5) == -2)
        #expect(B.jsRound(2.5) == 3)
        #expect(B.jsRound(-0.4).sign == .plus)
    }
}

/// Saving through the demo (`ha/battery.ts`): the order, the undo when a call fails, and the look once more.
@MainActor
@Suite(.serialized)
struct BatterySaveTests {
    typealias B = BatteryControl
    let mode = "select.demo_battery_work_mode", limit = "number.demo_battery_charge_limit", reserve = "number.demo_battery_discharge_limit"
    let setpoint = "number.demo_battery_power_setpoint"

    func connected() async throws -> (DemoHA, HomeSession) {
        let ha = DemoHA(home: try DemoHome.load())
        var o = HAClient.Options()
        o.pingInterval = .seconds(3600)
        let client = try HAClient(baseURL: URL(string: "https://demo.invalid")!, transport: ha, token: { DemoHA.token }, options: o)
        let s = HomeSession(client: client)
        await s.start()
        try await eventuallyMain("loaded") { s.loaded && s.registries != nil }
        return (ha, s)
    }

    func sent(_ ha: DemoHA) async -> [String] {
        await ha.calls.compactMap { c in
            guard let d = c["domain"]?.string, let sv = c["service"]?.string else { return nil }
            return "\(d).\(sv) \(c["target"]?["entity_id"]?.string ?? "")"
        }
    }

    @Test func theDemoBatteryIsFound() async throws {
        let (_, s) = try await connected()
        let ids = try #require(B.ids(s.registries, soc: ["sensor.demo_battery_soc"], power: ["sensor.demo_battery_power"]))
        #expect(ids.chargeLimit == limit && ids.reserve == reserve && ids.mode == mode && ids.setpoint == setpoint)
        let c = B.controls(ids, s.entities.entities)
        #expect(c.mode?.key == "auto" && c.chargeLimit?.value == 98 && c.reserve?.value == 10)
        #expect(B.steer(ids.setpoint, s.entities.entities)?.setpoint.value == 0)
        await s.stop()
    }

    @Test func aSaveSendsItsCallsInOrder() async throws {
        let (ha, s) = try await connected()
        let ids = B.ids(s.registries, soc: ["sensor.demo_battery_soc"], power: [])
        let controls = B.controls(ids, s.entities.entities), steer = B.steer(ids?.setpoint, s.entities.entities)
        // to Manual, the reserve up: both limits, the mode, the setpoint as it is (resting)
        let draft = B.Draft(mode: "Custom / Manual", reserve: 20)
        let calls = B.saveCalls(controls, steer, draft)
        #expect(calls.map(\.part) == [.reserve, .chargeLimit, .mode, .command])
        try await s.runBattery(calls, setpointId: setpoint)
        #expect(await sent(ha) == ["number.set_value \(reserve)", "number.set_value \(limit)", "select.select_option \(mode)",
                                   "number.set_value \(setpoint)"])
        try await eventuallyMain("saved") { s.entities[mode]?.state == "Custom / Manual" && s.entities[reserve]?.state == "20" }
        #expect(s.running == 0)
        await s.stop()
    }

    /// A daily plan saved from the window: the demo's scheduler adds it, it runs, and the window reads it back; edited,
    /// it keeps its schedule; back to a permanent command, the plan is switched off first.
    @Test func aPlanIsAddedEditedAndSwitchedOff() async throws {
        let (ha, s) = try await connected()
        let ids = B.ids(s.registries, soc: ["sensor.demo_battery_soc"], power: [])
        let periods = [B.PlanPeriod(from: "06:00", to: "08:00", setpoint: 300), B.PlanPeriod(from: "18:00", to: "22:00", setpoint: -500)]
        var controls = B.controls(ids, s.entities.entities), steer = B.steer(ids?.setpoint, s.entities.entities)
        var w = B.window(controls, steer, B.Draft(mode: "Custom / Manual", control: .plan(periods)))
        #expect(w.calls.map(\.part) == [.reserve, .chargeLimit, .mode, .planAdd] && !w.blocked)
        try await s.runBattery(w.calls, setpointId: setpoint)
        let plan = try #require(B.planState(s.entities.entities, setpoint))
        #expect(plan.on && !plan.foreign && plan.periods == periods)

        // later times, the same schedule
        controls = B.controls(ids, s.entities.entities)
        steer = B.steer(ids?.setpoint, s.entities.entities)
        let later = [B.PlanPeriod(from: "17:00", to: "21:00", setpoint: -400)]
        w = B.window(controls, steer, B.Draft(control: .plan(later)))
        #expect(w.calls.map(\.part) == [.reserve, .chargeLimit, .mode, .planEdit])
        try await s.runBattery(w.calls, setpointId: setpoint)
        try await eventuallyMain("edited") { B.planState(s.entities.entities, setpoint)?.periods == later }
        #expect(B.planState(s.entities.entities, setpoint)?.entityId == plan.entityId)

        // a permanent command: the plan off, then the setpoint
        controls = B.controls(ids, s.entities.entities)
        steer = B.steer(ids?.setpoint, s.entities.entities)
        w = B.window(controls, steer, B.Draft(control: .command(.init(kind: .charge, watts: 250))))
        #expect(w.calls.map(\.part) == [.planOff, .reserve, .chargeLimit, .mode, .command])
        try await s.runBattery(w.calls, setpointId: setpoint)
        try await eventuallyMain("command") { s.entities[setpoint]?.state == "250" && B.planState(s.entities.entities, setpoint)?.on == false }
        #expect(await sent(ha).filter { $0.hasPrefix("scheduler.") } == ["scheduler.add ", "scheduler.edit "])
        await s.stop()
    }

    @Test func aFailedCallPutsThePlanBackAndSaysWhatHolds() async throws {
        let (ha, s) = try await connected()
        await ha.refuse("select.select_option")
        let calls = [B.planSwitch(.planOff, "switch.schedule_batterie", undo: true),
                     B.Call(.reserve, "number", "set_value", ["value": 20], target: reserve),
                     B.Call(.mode, "select", "select_option", ["option": "Custom / Manual"], target: mode)]
        await #expect(throws: HomeSession.BatterySaveError(kept: 1)) { try await s.runBattery(calls, setpointId: setpoint) }
        // the plan is switched on again, after the failed call
        #expect(await sent(ha) == ["switch.turn_off switch.schedule_batterie", "number.set_value \(reserve)",
                                   "select.select_option \(mode)", "switch.turn_on switch.schedule_batterie"])
        await s.stop()
    }

    @Test func nothingHoldsWhenTheFirstCallFails() async throws {
        let (ha, s) = try await connected()
        await ha.refuse("number.set_value")
        let calls = [B.Call(.reserve, "number", "set_value", ["value": 20], target: reserve),
                     B.Call(.mode, "select", "select_option", ["option": "Custom / Manual"], target: mode)]
        await #expect(throws: HomeSession.BatterySaveError(kept: 0)) { try await s.runBattery(calls, setpointId: nil) }
        #expect(await sent(ha) == ["number.set_value \(reserve)"])
        #expect(s.entities[mode]?.state == "Self-Consumption (AI)")
        await s.stop()
    }

    @Test func aLookOnceMoreSendsWhatDiffers() async throws {
        let (ha, s) = try await connected()
        let ids = B.ids(s.registries, soc: ["sensor.demo_battery_soc"], power: [])
        // the save went to Manual, Home Assistant still shows Automatic
        s.recheckBattery(ids, B.Saved(modeKey: "manual", control: .command(B.Command(kind: .charge, watts: 200))))
        try await eventuallyMain("sent again", timeout: .seconds(5)) { s.entities[mode]?.state == "Custom / Manual" }
        try await eventuallyMain("setpoint", timeout: .seconds(3)) { s.entities[setpoint]?.state == "200" }
        #expect(await sent(ha) == ["select.select_option \(mode)", "number.set_value \(setpoint)"])
        await s.stop()
    }

    @Test func aNewerCallStopsTheLookOnceMore() async throws {
        let (ha, s) = try await connected()
        let ids = B.ids(s.registries, soc: ["sensor.demo_battery_soc"], power: [])
        s.recheckBattery(ids, B.Saved(modeKey: "manual", control: nil))
        try await s.sendBatteryCall(B.Call(.reserve, "number", "set_value", ["value": 15], target: reserve))
        try await Task.sleep(for: .milliseconds(2600))
        #expect(await sent(ha) == ["number.set_value \(reserve)"])
        await s.stop()
    }
}
