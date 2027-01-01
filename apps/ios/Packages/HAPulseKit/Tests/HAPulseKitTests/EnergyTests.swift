import Foundation
import Testing
@testable import HAPulseKit

/// The overview's energy card against the web's core (`Fixtures/energy.json`): random settings and statistics in several
/// time zones, with days of 23, 24 and 25 hours, both grid formats, and the battery line over random batteries.
@Suite struct EnergyTests {
    let g: JSONValue

    init() throws { g = try Golden.load("energy", as: JSONValue.self) }

    private static func date(_ v: JSONValue?) -> Date { Date(timeIntervalSince1970: (v?.number ?? .nan) / 1000) }
    private static func near(_ a: Double, _ b: Double?) -> Bool { abs(a - (b ?? .nan)) < 1e-9 }

    @Test func windowsBarsAndComparison() throws {
        let cases = try #require(g["cases"]?.array)
        #expect(cases.count == 150)
        for (i, c) in cases.enumerated() {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try #require(TimeZone(identifier: c["zone"]?.string ?? ""))
            let now = Self.date(c["now"]), period = try #require(EnergyPeriod(rawValue: c["period"]?.string ?? ""))
            let prefs = EnergyPrefs(try #require(c["prefs"]))
            let stats = EnergyStatistics(try #require(c["stats"]))
            let window = Energy.window(period, now: now, calendar: calendar)
            #expect(window.bounds == (c["bounds"]?.array ?? []).map { Self.date($0) }, "case \(i)")
            let spans = Energy.compare(window, now: now, calendar: calendar)
            #expect(spans.current.upperBound == Self.date(c["compare"]?["current"]?["end"]), "case \(i)")
            #expect(spans.previous.lowerBound == Self.date(c["compare"]?["previous"]?["start"]), "case \(i)")
            #expect(spans.previous.upperBound == max(spans.previous.lowerBound, Self.date(c["compare"]?["previous"]?["end"])), "case \(i)")
            #expect((prefs.hasGrid, prefs.hasSolar, prefs.hasBattery) == (c["hasGrid"]?.bool, c["hasSolar"]?.bool, c["hasBattery"]?.bool), "case \(i)")
            #expect(Self.near(Energy.home(prefs, stats), c["home"]?.number), "case \(i)")
            #expect(Self.near(stats.sum(prefs.solar), c["produced"]?.number), "case \(i)")

            let bars = Energy.bars(window, prefs, stats, now: now)
            let want = c["bars"]?.array ?? []
            #expect(bars.count == want.count, "case \(i)")
            for (b, w) in zip(bars, want) {
                #expect(b.start == Self.date(w["start"]) && b.end == Self.date(w["end"]), "case \(i)")
                #expect(b.hasData == w["hasData"]?.bool && b.future == w["future"]?.bool && b.current == w["current"]?.bool, "case \(i)")
                #expect(Self.near(b.grid, w["grid"]?.number) && Self.near(b.battery, w["battery"]?.number), "case \(i)")
                #expect(Self.near(b.solar, w["solar"]?.number) && Self.near(b.total, w["total"]?.number), "case \(i)")
            }
            #expect(Self.near(Energy.axisStep(bars.map(\.total).max() ?? 0), c["axisStep"]?.number), "case \(i)")
            if let average = c["average"]?.number { #expect(Self.near(Energy.average(bars) ?? .nan, average), "case \(i)") }
            else { #expect(Energy.average(bars) == nil, "case \(i)") }

            let change: Int? = c["previous"].flatMap { $0 == .null ? nil : EnergyStatistics($0) }.flatMap {
                Energy.change(Energy.home(prefs, stats.before(spans.current.upperBound)), Energy.home(prefs, $0.before(spans.previous.upperBound)))
            }
            #expect(change == c["change"]?.number.map { Int($0) }, "case \(i)")
        }
    }

    @Test func batteryNow() throws {
        let cases = try #require(g["battery"]?.array)
        #expect(cases.count == 250)
        for (i, c) in cases.enumerated() {
            let prefs = EnergyPrefs(try #require(c["prefs"]))
            let entities = (c["entities"]?.object ?? [:]).mapValues(SecurityTests.entity)
            let registries = Registries(areas: .array([]), devices: .array([]), entities: c["registry"] ?? .array([]))
            let got = EnergyBattery.now(prefs, entities, registries)
            guard let want = c["now"], want != .null else {
                #expect(got == nil, "case \(i)")
                continue
            }
            #expect(got?.soc == want["soc"]?.number, "case \(i)")
            #expect(got?.state?.rawValue == want["state"]?.string, "case \(i)")
        }
    }

    @Test func nothingConfigured() {
        #expect(!EnergyPrefs(.object(["energy_sources": .array([]), "device_consumption": .array([])])).isConfigured)
        // only devices or gas: the web shows a card of zeros, the app none
        #expect(!EnergyPrefs(.object(["energy_sources": .array([.object(["type": "gas", "stat_energy_from": "sensor.gas"])])])).isConfigured)
        #expect(EnergyStatistics(.object(["sensor.a": .array([.object(["start": 0, "change": .null])])])).rows["sensor.a"]?.first?.change == 0)
    }

    @Test func words() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let now = ISO8601.parse("2026-12-16T09:41:00Z")!
        let de = EnergyText(Localizer(locale: .de), calendar: calendar), en = EnergyText(Localizer(locale: .en), calendar: calendar)
        let day = Energy.bars(Energy.window(.day, now: now, calendar: calendar), EnergyPrefs(.null), EnergyStatistics(), now: now)
        #expect(de.marks(day, .day).map(\.text) == ["0", "6", "12", "18 Uhr"])
        #expect(en.marks(day, .day).map(\.text).last == "6\u{202F}PM")
        #expect(de.marks(day, .day).map(\.index) == [0, 6, 12, 18])
        let week = Energy.bars(Energy.window(.week, now: now, calendar: calendar), EnergyPrefs(.null), EnergyStatistics(), now: now)
        #expect(de.marks(week, .week).map(\.text) == ["Do", "Fr", "Sa", "So", "Mo", "Di", "Heute"])
        let month = Energy.bars(Energy.window(.month, now: now, calendar: calendar), EnergyPrefs(.null), EnergyStatistics(), now: now)
        #expect(de.marks(month, .month).map(\.text) == ["18.11.", "25.11.", "2.12.", "9.12."])
        #expect(de.compare(12, .day) == "+12 % ggü. gestern" || de.compare(12, .day) == "+12\u{00A0}% ggü. gestern")
        #expect(de.compare(-5, .week)?.hasPrefix("−5") == true)
        #expect(de.compare(nil, .month) == nil)
        #expect(de.figure(12.345) == "12,3" && de.figure(123.4) == "123" && en.figure(0) == "0.0")
        #expect(de.when(day[9], .day) == "09–10 Uhr" && de.when(day[10], .day) == "10–11 Uhr (läuft noch)")
        #expect(en.when(day[9], .day) == "9–10\u{202F}AM" && en.when(day[11], .day) == "11\u{202F}AM – 12\u{202F}PM")
        // the energy page's bars, a year's bar is its month
        func bar(_ from: String, _ to: String, current: Bool = false) -> EnergyPage.Bar {
            EnergyPage.Bar(flows: Energy.Allocation(), start: ISO8601.parse(from)!, end: ISO8601.parse(to)!, produced: 0, hasData: true, future: false,
                           current: current)
        }
        #expect(de.when(bar("2026-12-16T08:00:00Z", "2026-12-16T09:00:00Z"), .today) == "09–10 Uhr")
        #expect(de.when(bar("2026-12-11T23:00:00Z", "2026-12-12T23:00:00Z"), .month).hasSuffix("12. Dez."))
        #expect(de.when(bar("2026-12-15T23:00:00Z", "2026-12-16T23:00:00Z", current: true), .week) == "Heute (läuft noch)")
        #expect(de.when(bar("2026-02-28T23:00:00Z", "2026-03-31T22:00:00Z"), .year) == "März 2026")
        #expect(de.when(week[6], .week) == "Heute (läuft noch)" && de.when(week[2], .week).hasSuffix("12. Dez."))
    }
}

/// The demo's made-up statistics against the web's demo, and the demo server's answers.
@MainActor @Suite struct DemoEnergyTests {
    @Test func sameNumbersAsTheWeb() throws {
        let g = try Golden.load("energy", as: JSONValue.self)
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

    @Test func theDemoServerAnswers() async throws {
        var o = HAClient.Options()
        o.pingInterval = .seconds(3600)
        let s = HomeSession(client: try HAClient(baseURL: URL(string: "https://demo.invalid")!, transport: DemoHA(home: try DemoHome.load()),
                                                 token: { DemoHA.token }, options: o))
        await s.start()
        try await eventuallyMain("loaded") { s.loaded }
        let store = EnergyStore()
        let wait = await store.step(s, .week)
        let shown = try #require(store.shown(.week))
        #expect(!shown.stale && shown.data.bars.count == 7 && shown.data.home > 0 && shown.data.prefs.hasBattery)
        #expect(shown.data.bars.filter(\.hasData).count >= 6 && wait > 0 && wait <= 3600 + 90)
        #expect(EnergyBattery.now(shown.data.prefs, s.entities.entities, s.registries)?.soc == 71)
        await s.stop()
    }

    /// A cold start over a slow line: connected, but nothing of the home is there yet.
    @Test func theDemoHomeCanKeepSilentAtFirst() async throws {
        let s = try HomeSession.demo(.de, startWait: 0.5)
        await s.start()
        #expect(!s.loaded && s.registryFetches == 0 && s.registries == nil)
        try await eventuallyMain("ready") { s.ready }
        #expect(s.registries != nil && !s.rooms.isEmpty)
    }

    /// The overview shows the card in its place before the statistics are in, and none where energy is not set up.
    @Test func theCardHasItsPlaceFromTheStart() async throws {
        var o = HAClient.Options()
        o.pingInterval = .seconds(3600)
        for configured in [true, false] {
            var home = try DemoHome.load()
            let prefs = EnergyPrefs(home.energyPrefs)
            if !configured { home.energyPrefs = .null }
            let ha = DemoHA(home: home)
            await ha.delayStatistics(.milliseconds(200))
            let s = HomeSession(client: try HAClient(baseURL: URL(string: "https://demo.invalid")!, transport: ha, token: { DemoHA.token }, options: o))
            await s.start()
            try await eventuallyMain("ready") { s.ready }
            #expect(s.energyAtStart == (configured ? prefs : nil))
            let store = EnergyStore()
            let before = store.shown(.day, start: s.energyAtStart)
            #expect((before != nil) == configured)
            if let before {
                #expect(before.data.blank && !before.stale && before.data.prefs == prefs && before.data.period == .day)
                #expect(before.data.bars.count >= 23 && !before.data.bars.contains(where: \.hasData))
                // a home with nothing to compare with keeps no place for it
                #expect(before.data.change == EnergyStore.usualChange)
                #expect(store.shown(.day, start: prefs, change: nil).map { $0.data.change == nil } == true)
            }
            #expect(store.shown(.day) == nil && store.day == nil)
            // a load that ends after the period was changed: the other period still has its place
            let load = Task { await store.step(s, .day) }
            load.cancel()
            _ = await load.value
            #expect(store.shown(.week, start: prefs)?.data.blank == (configured ? true : nil))
            _ = await store.step(s, .day)
            #expect(store.shown(.day, start: prefs)?.data.blank == (configured ? false : nil))
            #expect((store.day != nil) == configured)
            #expect(store.shown(.week, start: prefs)?.stale == (configured ? true : nil))
            await s.stop()
        }
    }
}
