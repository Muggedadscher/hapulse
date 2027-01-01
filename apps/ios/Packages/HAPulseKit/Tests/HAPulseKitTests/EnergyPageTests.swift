import Foundation
import Testing
@testable import HAPulseKit

/// The energy page against the web's core (`Fixtures/energyPage.json`): random settings with prices, gas, water and
/// devices, random statistics, in several time zones with clock changes, month and year ends and a leap day.
@Suite struct EnergyPageTests {
    let g: JSONValue

    init() throws { g = try Golden.load("energyPage", as: JSONValue.self) }

    private static func date(_ v: JSONValue?) -> Date { Date(timeIntervalSince1970: (v?.number ?? .nan) / 1000) }
    private static func near(_ a: Double, _ b: Double?) -> Bool {
        guard let b else { return false }
        return abs(a - b) <= 1e-9 * max(1, abs(b))
    }
    private static func ms(_ d: Date) -> Double { (d.timeIntervalSince1970 * 1000).rounded() }

    private static func entities(_ v: JSONValue?) -> [String: HAEntity] {
        (v?.object ?? [:]).mapValues {
            HAEntity(entityId: $0["entity_id"]?.string ?? "", state: $0["state"]?.string ?? "", attributes: $0["attributes"]?.object ?? [:],
                     context: [:], lastChangedMs: 0, lastUpdatedMs: 0)
        }
    }

    @Test func settingsAndDashboard() throws {
        let cases = try #require(g["cases"]?.array)
        #expect(cases.count == 260)
        for (i, c) in cases.enumerated() {
            let setup = EnergySetup(try #require(c["prefs"]))
            #expect(setup.isConfigured == c["configured"]?.bool, "case \(i)")
            #expect(setup.statisticIds == (c["ids"]?.array ?? []).compactMap(\.string), "case \(i)")
            #expect(setup.electricity.statisticIds == (c["electricityIds"]?.array ?? []).compactMap(\.string), "case \(i)")

            let d = EnergyDashboard(setup, EnergyStatistics(try #require(c["stats"])), entities: Self.entities(c["entities"]))
            let w = try #require(c["dashboard"])
            #expect((d.hasGrid, d.hasSolar, d.hasBattery, d.hasGas, d.hasWater)
                == (w["hasGrid"]?.bool, w["hasSolar"]?.bool, w["hasBattery"]?.bool, w["hasGas"]?.bool, w["hasWater"]?.bool), "case \(i)")
            for (got, key) in [(d.gridConsumed, "gridConsumed"), (d.gridReturned, "gridReturned"), (d.solarProduced, "solarProduced"),
                               (d.solarSelfConsumed, "solarSelfConsumed"), (d.batteryIn, "batteryIn"), (d.batteryOut, "batteryOut"),
                               (d.gasConsumed, "gasConsumed"), (d.waterConsumed, "waterConsumed"), (d.devicesTotal, "devicesTotal"),
                               (d.homeConsumption, "homeConsumption")] {
                #expect(Self.near(got, w[key]?.number), "case \(i) \(key)")
            }
            #expect(d.gasUnit == w["gasUnit"]?.string && d.waterUnit == w["waterUnit"]?.string, "case \(i)")
            if let cost = w["cost"]?.number { #expect(Self.near(d.cost ?? .nan, cost), "case \(i) cost") }
            else { #expect(d.cost == nil, "case \(i) cost") }
            let water = w["water"]?.array ?? []
            #expect(d.water.count == water.count, "case \(i)")
            for (a, b) in zip(d.water, water) { #expect(a.id == b["id"]?.string && Self.near(a.consumed, b["consumed"]?.number), "case \(i)") }
            let devices = w["devices"]?.array ?? []
            #expect(d.devices.map(\.id) == devices.compactMap { $0["id"]?.string }, "case \(i)")
            #expect(d.devices.map(\.name) == devices.compactMap { $0["name"]?.string }, "case \(i)")
            for (a, b) in zip(d.devices, devices) { #expect(Self.near(a.consumed, b["consumed"]?.number), "case \(i)") }
            let series = w["series"]?.array ?? []
            #expect(d.series.count == series.count, "case \(i)")
            for (a, b) in zip(d.series, series) {
                #expect(Self.ms(a.start) == b["start"]?.number, "case \(i)")
                #expect(Self.near(a.gridConsumed, b["gridConsumed"]?.number) && Self.near(a.gridReturned, b["gridReturned"]?.number)
                    && Self.near(a.solar, b["solar"]?.number) && Self.near(a.batteryIn, b["batteryIn"]?.number)
                    && Self.near(a.batteryOut, b["batteryOut"]?.number), "case \(i)")
            }
        }
    }

    @Test func windowsComparisonBarsAndShares() throws {
        let cases = try #require(g["cases"]?.array)
        for (i, c) in cases.enumerated() {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try #require(TimeZone(identifier: c["zone"]?.string ?? ""))
            let now = Self.date(c["now"]), period = try #require(EnergyPagePeriod(rawValue: c["period"]?.string ?? ""))
            let window = EnergyPage.window(period, now: now, calendar: calendar)
            #expect(window.bounds.map(Self.ms) == (c["bounds"]?.array ?? []).compactMap(\.number), "case \(i) \(period)")
            #expect(window.bucket == c["bucket"]?.string, "case \(i)")

            let spans = EnergyPage.compare(period, now: now, calendar: calendar)
            let cmp = try #require(c["compare"])
            let spanMs: [Double] = [spans.current.lowerBound, spans.current.upperBound, spans.previous.lowerBound, spans.previous.upperBound].map(Self.ms)
            let spanWant: [Double] = [cmp["current"]?["start"], cmp["current"]?["end"], cmp["previous"]?["start"], cmp["previous"]?["end"]].compactMap { $0?.number }
            #expect(spanMs == spanWant, "case \(i) \(period)")

            let setup = EnergySetup(try #require(c["prefs"]))
            let load = setup.isConfigured ? EnergyPage.compareLoad(period, now: now, calendar: calendar) : nil
            if let want = c["load"], want != .null {
                let got = try #require(load, "case \(i)")
                let gotMs: [Double] = [got.current.lowerBound, got.current.upperBound, got.previous.lowerBound, got.previous.upperBound].map(Self.ms)
                let wantMs: [Double] = [want["current"]?["start"], want["current"]?["end"], want["previous"]?["start"], want["previous"]?["end"]].compactMap { $0?.number }
                #expect(gotMs == wantMs, "case \(i) \(period)")
                #expect(got.bucket == want["bucket"]?.string, "case \(i)")
            } else {
                #expect(load == nil, "case \(i) \(period)")
            }

            let d = EnergyDashboard(setup, EnergyStatistics(try #require(c["stats"])), entities: Self.entities(c["entities"]))
            let bars = EnergyPage.bars(window, d.series, now: now)
            let want = c["bars"]?.array ?? []
            #expect(bars.count == want.count, "case \(i)")
            for (b, w) in zip(bars, want) {
                #expect(Self.ms(b.start) == w["start"]?.number && Self.ms(b.end) == w["end"]?.number, "case \(i)")
                #expect(b.hasData == w["hasData"]?.bool && b.future == w["future"]?.bool && b.current == w["current"]?.bool, "case \(i)")
                let f = b.flows
                for (got, key) in [(f.solarHome, "solarHome"), (f.solarBattery, "solarBattery"), (f.solarGrid, "solarGrid"),
                                   (f.batteryHome, "batteryHome"), (f.batteryGrid, "batteryGrid"), (f.gridHome, "gridHome"),
                                   (f.gridBattery, "gridBattery"), (f.home, "home"), (b.produced, "produced")] {
                    #expect(Self.near(got, w[key]?.number), "case \(i) \(key)")
                }
            }

            let s = EnergyPage.shares(bars.map(\.flows)), ws = try #require(c["shares"])
            for (got, key) in [(s.home, "home"), (s.fromSolar, "fromSolar"), (s.fromBattery, "fromBattery"), (s.fromGrid, "fromGrid"),
                               (s.produced, "produced"), (s.toHome, "toHome"), (s.toBattery, "toBattery"), (s.toGrid, "toGrid")] {
                #expect(Self.near(got, ws[key]?.number), "case \(i) \(key)")
            }
            func ints(_ v: JSONValue?, _ keys: [String]) -> [Int] { keys.compactMap { v?[$0]?.number.map { Int($0) } } }
            let homePct: [Int] = [s.homePct.solar, s.homePct.battery, s.homePct.grid, s.homePct.own]
            let solarPct: [Int] = [s.solarPct.home, s.solarPct.battery, s.solarPct.grid, s.solarPct.selfUsed]
            #expect(homePct == ints(ws["homePct"], ["solar", "battery", "grid", "own"]), "case \(i)")
            #expect(solarPct == ints(ws["solarPct"], ["home", "battery", "grid", "self"]), "case \(i)")
            let values = (c["percentsOf"]?.array ?? []).compactMap(\.number)
            #expect(EnergyPage.percents(values) == (c["percents"]?.array ?? []).compactMap { $0.number.map { Int($0) } }, "case \(i)")
        }
    }

    @Test func cardsInTheUsersOrder() throws {
        var d = EnergyDashboard(EnergySetup(.object([:])), EnergyStatistics())
        d.hasGrid = true; d.hasSolar = true; d.hasWater = true
        d.devices = [.init(id: "sensor.a", name: "A", consumed: 1)]
        func run(_ order: [String]?, hidden: [String] = [], mobile: [String] = [], compact: Bool = false, battery: Bool = true) -> [String] {
            EnergyPage.sections(d, now: false, battery: battery, order: order, hidden: hidden, mobileHidden: mobile, compact: compact)
        }
        #expect(run(nil) == ["hero", "battery", "usage", "solar", "devices", "water"])
        #expect(run(nil, battery: false) == ["hero", "usage", "solar", "devices", "water"])
        // an older stored order: "now" goes in after the tafel, the battery after "now"; stale ids dropped
        #expect(run(["water", "hero", "gas", "usage"]) == ["water", "hero", "battery", "usage", "solar", "devices"])
        #expect(run(["usage", "battery", "hero"]) == ["usage", "battery", "hero", "solar", "devices", "water"])
        #expect(run(["water", "hero", "now", "usage"]) == ["water", "hero", "battery", "usage", "solar", "devices"])
        #expect(run(nil, hidden: ["solar"], mobile: ["water"]) == ["hero", "battery", "usage", "devices", "water"])
        #expect(run(nil, hidden: ["solar"], mobile: ["water"], compact: true) == ["hero", "battery", "usage", "devices"])
        #expect(["hero", "now", "battery", "usage", "solar", "devices", "water", "gas"].filter(EnergyPage.isHalf) == ["battery", "devices", "water", "gas"])
    }

    @Test func demoMonthsAsTheWeb() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        for (i, c) in try #require(g["demo"]?.array).enumerated() {
            let want = try #require(c["stats"]?.object)
            let got = DemoEnergy.statistics(Array(want.keys), bucket: c["bucket"]?.string ?? "", start: ISO8601.parse(c["start"]?.string ?? "")!,
                                            end: ISO8601.parse(c["end"]?.string ?? "")!, calendar: calendar)
            for (id, rows) in want {
                let mine = got[id]?.array ?? []
                #expect(mine.count == rows.array?.count, "case \(i) \(id)")
                for (a, b) in zip(mine, rows.array ?? []) {
                    #expect(a["start"] == b["start"] && a["end"] == b["end"], "case \(i) \(id)")
                    #expect(abs((a["change"]?.number ?? .nan) - (b["change"]?.number ?? .nan)) < 0.0015, "case \(i) \(id)")
                }
            }
        }
    }
}

/// The energy page's store against the demo server: every period loads, with devices, water, cost and the comparison.
@MainActor @Suite struct EnergyPageStoreTests {
    @Test func theDemoServerAnswers() async throws {
        var o = HAClient.Options()
        o.pingInterval = .seconds(3600)
        let s = HomeSession(client: try HAClient(baseURL: URL(string: "https://demo.invalid")!, transport: DemoHA(home: try DemoHome.load()),
                                                 token: { DemoHA.token }, options: o))
        await s.start()
        try await eventuallyMain("loaded") { s.loaded }
        let store = EnergyPageStore()
        // a fixed time in the middle of a week, a month and a year: in the first half hour of a period the demo has no
        // consumption yet (red on Monday 28.12.2026 at 00:00)
        let now = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: 17, hour: 15, minute: 20)))
        #expect(store.phase(.week, now: now) == .loading)
        for period in EnergyPagePeriod.allCases {
            let wait = await store.step(s, period, now: { now })
            guard case .ready(let data, let stale) = store.phase(period, now: now) else { Issue.record("\(period) not ready"); continue }
            #expect(!stale && data.period == period && wait > 0 && wait <= 3600 + 90, "\(period)")
            let d = data.dashboard
            #expect(d.hasGrid && d.hasSolar && d.hasBattery && d.hasWater && !d.hasGas, "\(period)")
            #expect(d.homeConsumption > 0 && d.devices.count == 5 && d.cost != nil && data.bars.contains(where: \.hasData), "\(period)")
            #expect(data.window.bounds.count - 1 == data.bars.count, "\(period)")
        }
        try await eventuallyMain("currency") { s.currency == "EUR" }
        await s.stop()
    }

    /// The cards stand there before the statistics are in, from the energy settings; the session keeps the figures.
    @Test func theCardsHaveTheirPlaceFromTheStart() async throws {
        var o = HAClient.Options()
        o.pingInterval = .seconds(3600)
        let now = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: 17, hour: 15, minute: 20)))
        for configured in [true, false] {
            var home = try DemoHome.load()
            if !configured { home.energyPrefs = .null }
            let s = HomeSession(client: try HAClient(baseURL: URL(string: "https://demo.invalid")!, transport: DemoHA(home: home),
                                                     token: { DemoHA.token }, options: o))
            await s.start()
            try await eventuallyMain("ready") { s.ready }
            let store = s.energyPage
            func phase(_ p: EnergyPagePeriod) -> EnergyPageStore.Phase { store.phase(p, start: s.energyStart, entities: s.entities.entities, now: now) }
            func shown(_ d: EnergyDashboard) -> [String] {
                EnergyPage.sections(d, now: false, battery: true, order: nil, hidden: [], mobileHidden: [], compact: false)
            }
            guard configured else {
                #expect(s.energyStart == nil && phase(.today) == .loading)
                _ = await store.step(s, .today, now: { now })
                #expect(phase(.today) == .notConfigured)
                await s.stop()
                continue
            }
            guard case .ready(let blank, false) = phase(.today) else { Issue.record("no shape"); return }
            _ = await store.step(s, .today, now: { now })
            guard case .ready(let real, false) = phase(.today) else { Issue.record("not ready"); return }
            #expect(blank.blank && !real.blank)
            #expect(shown(blank.dashboard) == shown(real.dashboard))
            #expect(blank.bars.count == real.bars.count && !blank.bars.contains(where: \.hasData))
            #expect(Set(blank.dashboard.devices.map(\.name)) == Set(real.dashboard.devices.map(\.name)))
            #expect((blank.change == nil) == (real.change == nil) && (blank.dashboard.cost == nil) == (real.dashboard.cost == nil))
            // another period: the last figures stay, dimmed, no blank cards again
            guard case .ready(let other, true) = phase(.week) else { Issue.record("no last figures"); return }
            #expect(other == real)
            await s.stop()
        }
    }
}
