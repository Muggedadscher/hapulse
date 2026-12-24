import Foundation
import Testing
@testable import HAPulseKit

@Suite struct WeatherTextTests {
    private let berlin: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }()
    private func at(_ s: String) -> Date { ISO8601.parse(s)! }
    private func entity(_ state: String, _ a: [String: JSONValue]) -> HAEntity {
        HAEntity(entityId: "weather.home", state: state, attributes: a, context: [:], lastChangedMs: 0, lastUpdatedMs: 0)
    }
    private func plain(_ s: String?) -> String? {
        s?.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
    }

    @Test func whatComes() {
        let de = WeatherText(Localizer(locale: .de), calendar: berlin), en = WeatherText(Localizer(locale: .en), calendar: berlin)
        let now = at("2026-12-24T08:55:00+01:00")
        let e = entity("cloudy", ["temperature": 7.7])
        let hourly = [Weather.Entry(date: at("2026-12-24T08:00:00+01:00"), condition: "cloudy", temperature: 8),
                      .init(date: at("2026-12-24T21:00:00+01:00"), condition: "rainy", temperature: 8, precipitation: 0.2),
                      .init(date: at("2026-12-24T22:00:00+01:00"), condition: "cloudy", temperature: 7)]
        let daily = [Weather.Entry(date: at("2026-12-24T00:00:00+01:00"), condition: "cloudy", temperature: 10.2, low: 7.6),
                     .init(date: at("2026-12-25T00:00:00+01:00"), condition: "rainy", temperature: 10, low: 7, precipitation: 6.1)]
        #expect(plain(de.temperature(e)) == "8 °C")
        #expect(plain(de.next(e, hourly, now: now)) == "Regen ab 21 Uhr")
        #expect(plain(en.next(e, hourly, now: now)) == "Rain from 9 PM")
        #expect(plain(de.sentence(e, hourly, daily, now: now)) == "Ab 21 Uhr leichter Regen. Morgen 6,1 mm Regen.")
        #expect(de.highLow(daily.first) == "Höchstens 10°, mindestens 8°")
        #expect(de.highLow(nil) == nil)
        // heavier, and an amount not known: just rain
        var more = hourly
        more[1].precipitation = 4
        #expect(plain(de.sentence(e, more, [], now: now)) == "Ab 21 Uhr Regen.")
        more[1].precipitation = nil
        #expect(plain(de.sentence(e, more, [], now: now)) == "Ab 21 Uhr Regen.")
        // it rains now
        #expect(plain(de.next(entity("rainy", [:]), Array(hourly.dropFirst()), now: at("2026-12-24T21:30:00+01:00"))) == "Trocken ab 22 Uhr")
        // nothing changes, nothing falls tomorrow
        #expect(de.sentence(e, [], [.init(date: at("2026-12-25T00:00:00+01:00"), condition: "sunny", temperature: 5, precipitation: 0)], now: now) == nil)
        // snow is not called rain
        #expect(plain(de.sentence(e, [], [.init(date: at("2026-12-25T00:00:00+01:00"), condition: "snowy", temperature: 0, precipitation: 12.4)], now: now))
                == "Morgen 12 mm Niederschlag.")
    }

    @Test func amountsHoursAndTheSun() {
        let de = WeatherText(Localizer(locale: .de), calendar: berlin), en = WeatherText(Localizer(locale: .en), calendar: berlin)
        let e = entity("sunny", [:])
        #expect(de.amount(nil, e) == nil && de.amount(0, e) == nil && de.amount(0.04, e) == nil)
        #expect(plain(de.amount(0.05, e)) == "0,1 mm" && plain(de.amount(4, e)) == "4 mm" && plain(de.amount(12.4, e)) == "12 mm")
        #expect(plain(en.amount(0.2, entity("sunny", ["precipitation_unit": "in"]))) == "0.2 in")
        let nine = at("2026-12-24T09:00:00+01:00")
        #expect(de.shortHour(nine) == "09" && plain(en.shortHour(nine)) == "9 AM" && de.clock(nine) == "09:00")
        #expect(de.day(nine, now: nine) == "Heute" && de.day(at("2026-12-25T00:00:00+01:00"), now: nine).hasPrefix("Fr"))
        let sun = Weather.Sun(HAEntity(entityId: "sun.sun", state: "above_horizon", attributes: [
            "next_rising": "2026-12-25T07:15:00+00:00", "next_setting": "2026-12-24T15:41:00+00:00",
        ], context: [:], lastChangedMs: 0, lastUpdatedMs: 0), now: nine, calendar: berlin)
        #expect(plain(sun.flatMap { de.daylight($0, now: nine) }) == "Noch 7 Std. 41 Min. hell")
        #expect(sun.flatMap { de.daylight($0, now: at("2026-12-24T20:00:00+01:00")) } == nil)
    }

    @Test func tiles() {
        let de = WeatherText(Localizer(locale: .de), calendar: berlin)
        let all = de.tiles(entity("cloudy", [
            "temperature": 7.7, "humidity": 79, "wind_speed": 27.4, "wind_gust_speed": 46.1, "wind_bearing": 225, "dew_point": 4.5, "uv_index": 1,
            "pressure": 1028.2, "visibility": 47, "apparent_temperature": 4, "cloud_coverage": 88,
        ]))
        #expect(all.map(\.kind) == [.wind, .humidity, .uvIndex, .pressure, .feelsLike, .cloudCover])
        #expect(all.map { plain($0.value) } == ["27", "79 %", "1", "1028", "4 °C", "88 %"])
        #expect(all.map { plain($0.unit) } == ["km/h aus Südwest", nil, "Niedrig", "hPa", nil, nil])
        #expect(all.map { plain($0.note) } == ["Böen 46 km/h", "Taupunkt 4,5 °C", nil, "Sichtweite 47 km", nil, nil])
        // a figure without its partner stands alone, so nothing the web shows is lost
        #expect(de.tiles(entity("cloudy", ["wind_gust_speed": 46, "dew_point": 4.5, "visibility": 47])).map(\.kind) == [.gusts, .dewPoint, .visibility])
        #expect(de.tiles(entity("cloudy", ["wind_speed": 5, "wind_bearing": "SW"])).first?.number == 225)
        #expect(de.tiles(entity("cloudy", ["wind_speed": 5])).first?.unit == "km/h")
        #expect(de.tiles(entity("cloudy", [:])).isEmpty)
    }
}
