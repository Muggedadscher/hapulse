import Foundation
import Testing
@testable import HAPulseKit

/// The battery's window against the web (`golden: battery window` in the generator).
@Suite struct BatteryWindowTests {
    let g = try! Golden.load("battery", as: JSONValue.self)

    private func calendar(_ tz: String) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: tz)!
        return c
    }

    private func pts(_ v: JSONValue?) -> [BatteryHistory.Point] {
        (v?.array ?? []).map { p in
            BatteryHistory.Point(t: Int64(p["t"]?.number ?? 0), v: p["v"]?.string == "NaN" ? .nan : p["v"]?.number ?? .nan)
        }
    }

    @Test func now() throws {
        let cases = try #require(g["now"]?.array)
        #expect(cases.count == 250)
        for (i, c) in cases.enumerated() {
            let cal = calendar(c["tz"]?.string ?? "UTC")
            let at = Int64(c["at"]?.number ?? 0)
            let date = Date(timeIntervalSince1970: Double(at) / 1000)
            let prefs = EnergyPrefs(try #require(c["prefs"]))
            let entities = (c["entities"]?.object ?? [:]).mapValues(SecurityTests.entity)
            let registries = Registries(areas: .array([]), devices: .array([]), entities: c["registry"] ?? .array([]))
            let d = try #require(EnergyBattery.detail(prefs, entities, registries, now: date), "case \(i)")
            #expect(d.now.soc == c["soc"]?.number, "case \(i)")
            // the window says what the card's line says
            #expect(d.now == EnergyBattery.now(prefs, entities, registries), "case \(i)")
            #expect(d.power == c["power"]?.number, "case \(i)")
            #expect(d.capacity == c["capacity"]?.number, "case \(i)")
            #expect(d.chargeLimit == c["details"]?["chargeLimit"]?.number, "case \(i)")
            #expect(d.reserve == c["details"]?["reserve"]?.number, "case \(i)")
            #expect(d.modeRaw == c["details"]?["mode"]?["raw"]?.string, "case \(i)")
            #expect(d.modeKey == c["details"]?["mode"]?["key"]?.string, "case \(i)")
            if let s = c["status"], s != .null {
                #expect(d.fullAt.map(Double.init) == s["at"]?.number, "case \(i)")
                #expect(d.until.map(Double.init) == s["until"]?.number, "case \(i)")
            }
            let l = Localizer(locale: AppLocale(rawValue: c["locale"]?.string ?? "en") ?? .en)
            let t = BatteryText(l, calendar: cal)
            if let p = d.power { #expect(t.power(p) == c["powerText"]?.string, "case \(i)") }
            let fullAt = c["fullAt"]?.number.map { Int64($0) }
            #expect(t.fullAt(d.fullAt, now: at) == fullAt.map { l.t("energy.battery.fullAt", ["time": .text(t.time($0))]) }, "case \(i)")
            if let u = c["until"], u != .null {
                #expect(t.lastsUntil(d.until, now: at) == l.t(u["key"]?.string ?? "", ["time": .text(u["time"]?.string ?? "")]), "case \(i)")
            } else {
                #expect(t.lastsUntil(d.until, now: at) == nil, "case \(i)")
            }
        }
    }

    @Test func phases() throws {
        let cases = try #require(g["phases"]?.array)
        #expect(cases.count == 200)
        for (i, c) in cases.enumerated() {
            let o = c["opts"]
            let got = BatteryHistory.phases(pts(c["points"]), now: Int64(c["now"]?.number ?? 0),
                                            minSwing: o?["minSwing"]?.number ?? 3, minRestMs: Int64(o?["minRestMs"]?.number ?? 3_600_000),
                                            minPauseMs: Int64(o?["minPauseMs"]?.number ?? 10_800_000))
            let want = (c["phases"]?.array ?? []).map { p in
                BatteryHistory.Phase(kind: .init(rawValue: p["kind"]?.string ?? "")!, from: Int64(p["from"]?.number ?? 0),
                                     to: p["to"]?.number.map { Int64($0) }, fromSoc: p["fromSoc"]?.number ?? 0,
                                     toSoc: p["toSoc"]?.number ?? 0, cut: p["cut"]?.bool ?? false)
            }
            #expect(got == want, "case \(i)")
        }
    }

    @Test func combinedAndDemo() throws {
        for (i, c) in (g["combined"]?.array ?? []).enumerated() {
            let series = (c["series"]?.array ?? []).map(pts)
            let caps = c["caps"]?.array?.compactMap(\.number)
            let got = BatteryHistory.combined(series, capacities: caps, start: Int64(c["start"]?.number ?? 0),
                                              end: Int64(c["end"]?.number ?? 0), step: Int64(c["step"]?.number ?? 1))
            let want = pts(c["out"])
            #expect(got.count == want.count, "combined \(i)")
            for (a, b) in zip(got, want) { #expect(a.t == b.t && abs(a.v - b.v) < 1e-9, "combined \(i)") }
        }
        let berlin = calendar("Europe/Berlin")
        let demo = try #require(g["demo"]?.array)
        #expect(demo.count == 4)
        for (i, c) in demo.enumerated() {
            let start = Int64(c["start"]?.number ?? 0), end = Int64(c["end"]?.number ?? 0), soc = c["soc"]?.number ?? 0
            let days = BatteryHistory.localHour(start, 0, berlin) < BatteryHistory.localHour(end, 0, berlin)
            let got = days ? BatteryHistory.demoDays(start: start, now: end, nowSoc: soc, calendar: berlin)
                : BatteryHistory.demoDay(start: BatteryHistory.localHour(start, 0, berlin), now: end, nowSoc: soc, calendar: berlin).filter { $0.t >= start }
            let want = pts(c["out"])
            #expect(got.count == want.count, "demo \(i)")
            #expect(got == want, "demo \(i)")
        }
    }

    @Test func readsTheAnswer() throws {
        let cases = try #require(g["parse"]?.array)
        #expect(cases.count == 60)
        for (i, c) in cases.enumerated() {
            let got = BatteryHistory.points(c["raw"])
            // JSON writes Infinity as null
            let want = (c["out"]?.array ?? []).map { BatteryHistory.Point(t: Int64($0["t"]?.number ?? 0), v: $0["v"]?.number ?? .infinity) }
            #expect(got == want, "case \(i)")
        }
    }

    @Test func words() {
        let cal = calendar("Europe/Berlin")
        let now = Int64(ISO8601.parse("2026-12-16T09:41:00Z")!.timeIntervalSince1970 * 1000)
        let de = BatteryText(Localizer(locale: .de), calendar: cal)
        let p = BatteryHistory.Phase(kind: .discharge, from: now - 6 * 3_600_000, to: now - 3_600_000, fromSoc: 48, toSoc: 20, cut: false)
        #expect(de.what(p) == "Entladen von 48 % auf 20 %")
        #expect(de.when(p, start: now - BatteryHistory.day, now: now) == "Heute 04:41 – 09:41")
        #expect(de.tag(p, reserve: 20, chargeLimit: nil) == "Reserve erreicht")
        let y = BatteryHistory.Phase(kind: .rest, from: now - 30 * 3_600_000, to: nil, fromSoc: 50, toSoc: 50, cut: false)
        #expect(de.when(y, start: now - BatteryHistory.day, now: now) == "Gestern seit 04:41")
    }

    /// The household's 25.–28.12.2026: a little sun a day and no discharge. A row per day, not one from 80 to 88 % "today".
    @Test func chargingReadsDayByDay() throws {
        let cal = calendar("Europe/Berlin")
        let de = BatteryText(Localizer(locale: .de), calendar: cal)
        func at(_ iso: String) -> Int64 { Int64(ISO8601.parse(iso)!.timeIntervalSince1970 * 1000) }
        let points: [BatteryHistory.Point] = [
            .init(t: at("2026-12-24T21:49:00Z"), v: 80), .init(t: at("2026-12-25T10:01:00Z"), v: 81), .init(t: at("2026-12-25T10:45:00Z"), v: 82),
            .init(t: at("2026-12-25T11:11:00Z"), v: 83), .init(t: at("2026-12-25T11:42:00Z"), v: 84), .init(t: at("2026-12-25T12:29:00Z"), v: 85),
            .init(t: at("2026-12-25T13:41:00Z"), v: 86), .init(t: at("2026-12-26T13:05:00Z"), v: 87), .init(t: at("2026-12-28T12:13:00Z"), v: 88),
        ]
        let now = at("2026-12-28T22:21:00Z")
        let phases = BatteryHistory.phases(points, now: now)
        let start = now - 7 * BatteryHistory.day
        #expect(phases.reversed().prefix(3).map(de.what) == ["Ruht bei 88 %", "Geladen von 87 % auf 88 %", "Ruhte bei 87 %"])
        #expect(phases.reversed().prefix(2).map { de.when($0, start: start, now: now) } == ["Heute seit 13:13", "Heute um 13:13"])
        #expect(phases.filter { $0.kind == .charge }.map { "\(Int($0.fromSoc))-\(Int($0.toSoc))" } == ["80-86", "86-87", "87-88"])
        // the one step and the rest after it begin at the same time and are still two rows
        #expect(Set(phases.map(\.id)).count == phases.count)
    }
}
