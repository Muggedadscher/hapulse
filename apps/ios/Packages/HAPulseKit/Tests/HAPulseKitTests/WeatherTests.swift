import Foundation
import Testing
@testable import HAPulseKit

@Suite struct WeatherTests {
    private func entity(_ id: String, _ state: String, _ a: [String: JSONValue] = [:]) -> HAEntity {
        HAEntity(entityId: id, state: state, attributes: a, context: [:], lastChangedMs: 0, lastUpdatedMs: 0)
    }
    private let berlin: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }()
    private func at(_ s: String) -> Date { ISO8601.parse(s)! }

    @Test func whichEntity() {
        let all = ["weather.b": entity("weather.b", "sunny"), "weather.a": entity("weather.a", "rainy"), "sun.sun": entity("sun.sun", "x")]
        #expect(Weather.entity(all, preferred: nil)?.entityId == "weather.a")
        #expect(Weather.entity(all, preferred: "weather.b")?.entityId == "weather.b")
        #expect(Weather.entity(all, preferred: "weather.gone")?.entityId == "weather.a")
        #expect(Weather.entity([:], preferred: nil) == nil)
    }

    /// Reading Home Assistant's forecast against the web (`Fixtures/weatherForecast.json`).
    @Test func forecastLikeTheWeb() throws {
        let g = try Golden.load("weatherForecast", as: JSONValue.self)
        let features = try #require(g["features"]?.array)
        for c in features {
            let e = entity("weather.a", "sunny", c["attributes"]?.object ?? [:])
            #expect(Weather.ForecastKind.allCases.filter { Weather.offers(e, $0) }.map(\.rawValue).sorted() == (c["offers"]?.array ?? []).compactMap(\.string), "\(c)")
            // the web falls back to hours in its one list; the app has a list of its own for them
            let web = c["preferred"]?.string
            #expect(Weather.daysKind(e)?.rawValue == (web == "hourly" ? nil : web), "\(c)")
        }
        var utc = berlin
        utc.timeZone = .gmt // the generator runs in UTC
        let now = at(try #require(g["now"]?.string))
        func same(_ got: [Weather.Entry], _ want: JSONValue?, _ note: String) {
            let want = want?.array ?? []
            #expect(got.map { ($0.date.timeIntervalSince1970 * 1000).rounded() } == want.map { $0["ms"]?.number }, "\(note)")
            #expect(got.map(\.temperature) == want.map { $0["temperature"]?.number }, "\(note)")
            #expect(got.map(\.low) == want.map { $0["templow"]?.number }, "\(note)")
            #expect(got.map(\.precipitation) == want.map { $0["precipitation"]?.number }, "\(note)")
            #expect(got.map { $0.condition ?? "" } == want.map { $0["condition"]?.string }, "\(note)")
        }
        let lists = try #require(g["lists"]?.array)
        #expect(lists.count > 100)
        for (i, c) in lists.enumerated() {
            let kind = try #require(c["type"]?.string.flatMap(Weather.ForecastKind.init))
            let list = Weather.entries(["type": .string(kind.rawValue), "forecast": c["raw"] ?? .null], kind)
            same(list, c["parsed"], "list \(i)")
            let upcoming = kind == .hourly ? Weather.hours(list, from: now, count: 999) : Weather.days(list, from: now, calendar: utc, count: 999)
            same(upcoming, c["upcoming"], "upcoming \(i)")
        }
        #expect(Weather.entries(nil, .daily).isEmpty)
    }

    private func hours(_ conditions: [String]) -> [Weather.Entry] {
        conditions.enumerated().map { .init(date: at("2026-12-24T12:00:00.000Z").addingTimeInterval(Double($0.offset) * 3600), condition: $0.element, temperature: 7) }
    }

    @Test func nextChange() {
        let now = at("2026-12-24T12:20:00.000Z")
        let h = hours(["cloudy", "cloudy", "partlycloudy", "rainy", "rainy", "cloudy"])
        #expect(Weather.outlook(now: "cloudy", h, at: now) == .starts(.rain, at("2026-12-24T15:00:00.000Z")))
        #expect(Weather.outlook(now: "rainy", h, at: now) == .dry(at("2026-12-24T13:00:00.000Z")))
        #expect(Weather.outlook(now: "cloudy", h, at: now, hours: 2) == nil)
        #expect(Weather.outlook(now: "sunny", hours(["sunny", "cloudy"]), at: now) == nil)
        // the running hour says rain, the state does not yet: no "rain from 12" in the past
        #expect(Weather.outlook(now: "cloudy", hours(["rainy", "cloudy", "snowy"]), at: now) == .starts(.snow, at("2026-12-24T14:00:00.000Z")))
        #expect(Weather.outlook(now: "pouring", hours(["rainy", "rainy"]), at: now) == nil)
        #expect(Weather.outlook(now: "unavailable", h, at: now) == nil)
        #expect(Weather.outlook(now: "cloudy", [], at: now) == nil)
    }

    @Test func whatIsDrawn() {
        let h = hours(Array(repeating: "cloudy", count: 30))
        let shown = Weather.hours(h, from: at("2026-12-24T14:20:00.000Z"))
        #expect(shown.count == 24 && shown.first?.date == at("2026-12-24T14:00:00.000Z"))
        // days start at local midnight or at noon, depending on the source
        let days = [at("2026-12-23T11:00:00.000Z"), at("2026-12-23T23:00:00.000Z"), at("2026-12-25T11:00:00.000Z")].map { Weather.Entry(date: $0, temperature: 7) }
        #expect(Weather.days(days, from: at("2026-12-24T12:00:00.000Z"), calendar: berlin).count == 2)
    }

    @Test func rangeBars() {
        let d = Date()
        let days = [Weather.Entry(date: d, temperature: 10, low: 5), .init(date: d, temperature: 15, low: 7), .init(date: d, temperature: 9)]
        #expect(Weather.bars(days, current: 8) == [.init(from: 0, to: 0.5, now: 0.3), .init(from: 0.2, to: 1, now: nil), nil])
        // colder now than forecast: the span grows, the marker stays on it
        #expect(Weather.bars(days, current: -5).first! == .init(from: 0.5, to: 0.75, now: 0))
        #expect(Weather.bars([.init(date: d, temperature: 4, low: 4)], current: nil) == [.init(from: 0.5, to: 0.5, now: nil)])
        #expect(Weather.bars([.init(date: d, temperature: 4)], current: 3) == [nil])
        #expect(Weather.bars([], current: 3).isEmpty)
    }

    @Test func sunToday() throws {
        func sun(_ rise: String, _ set: String) -> HAEntity {
            entity("sun.sun", "x", ["next_rising": .string(rise), "next_setting": .string(set)])
        }
        // noon: the next sunrise is tomorrow's
        let noon = at("2026-12-24T11:00:00.000Z")
        let day = try #require(Weather.Sun(sun("2026-12-25T07:16:00+00:00", "2026-12-24T15:41:00+00:00"), now: noon, calendar: berlin))
        #expect(day.rise == at("2026-12-24T07:16:00.000Z") && day.remaining(noon) == 4 * 3600 + 41 * 60)
        // evening: both are tomorrow's
        let evening = at("2026-12-24T20:00:00.000Z")
        let late = try #require(Weather.Sun(sun("2026-12-25T07:16:00+00:00", "2026-12-25T15:42:00+00:00"), now: evening, calendar: berlin))
        #expect(late.set == at("2026-12-24T15:42:00.000Z") && late.remaining(evening) == nil)
        // early morning: both still come
        let early = at("2026-12-24T03:00:00.000Z")
        let dawn = try #require(Weather.Sun(sun("2026-12-24T07:16:00+00:00", "2026-12-24T15:41:00+00:00"), now: early, calendar: berlin))
        #expect(dawn.rise == at("2026-12-24T07:16:00.000Z") && dawn.remaining(early) == nil)
        #expect(Weather.Sun(nil, now: noon, calendar: berlin) == nil)
        #expect(Weather.Sun(entity("sun.sun", "x"), now: noon, calendar: berlin) == nil)
    }

    @Test func windAndUV() {
        #expect([0, 22, 23, 90, 337, 338, 360, 720, -45].map { Weather.compass($0) } == [.n, .n, .ne, .e, .nw, .n, .n, .n, .nw])
        #expect(Weather.compass(.nan) == nil)
        #expect([0, 2.4, 2.5, 5, 6, 8, 10.4, 11].map { Weather.UV($0) } == [.low, .low, .moderate, .moderate, .high, .veryHigh, .veryHigh, .extreme])
    }

    @Test func symbols() {
        #expect(Weather.icon("pouring") == "cloud-rain-wind" && Weather.icon("unavailable") == "cloud" && Weather.icon(nil) == "cloud")
        #expect(Weather.Wet("lightning-rainy") == .thunder && Weather.Wet("fog") == nil)
    }
}
