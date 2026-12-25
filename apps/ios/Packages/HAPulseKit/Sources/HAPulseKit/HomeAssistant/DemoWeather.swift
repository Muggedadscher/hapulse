import Foundation

/// The demo home's weather: forecasts counted from the real clock, as Home Assistant sends them, and today's sun.
enum DemoWeather {
    /// The entity as Home Assistant has it: the forecast comes by subscription (`supported_features` 3: days and hours)
    /// instead of in an attribute, and there is a value for every tile of the window.
    static func entity(_ e: JSONObject) -> JSONValue {
        var o = e
        var a = o["attributes"]?.object ?? [:]
        a["forecast"] = nil
        a["supported_features"] = 3
        let usual: JSONObject = ["pressure": 1016, "pressure_unit": "hPa", "wind_speed_unit": "km/h", "wind_bearing": 225, "wind_gust_speed": 24,
                                 "dew_point": 11.1, "visibility": 30, "visibility_unit": "km", "uv_index": 4, "precipitation_unit": "mm"]
        o["attributes"] = .object(usual.merging(a) { $1 })
        return .object(o)
    }

    /// Today's sunrise and sunset as `sun.sun` tells them: always the next ones.
    static func sunTimes(_ now: Date, calendar: Calendar = .current) -> JSONObject {
        func next(_ hour: Int, _ minute: Int) -> JSONValue {
            let today = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now) ?? now
            let at = today > now ? today : calendar.date(byAdding: .day, value: 1, to: today) ?? today
            return .string(ISO8601.string(at))
        }
        return ["next_rising": next(6, 42), "next_setting": next(19, 48)]
    }

    /// Light rain in five hours for four hours, more of it tomorrow; the days get a little warmer after that.
    static func forecast(_ kind: String, of e: JSONValue, at now: Date, calendar: Calendar = .current) -> JSONValue? {
        guard let a = e["attributes"]?.object, let temperature = a["temperature"]?.number else { return nil }
        let entries: [JSONValue]
        switch kind {
        case "hourly":
            let start = calendar.dateInterval(of: .hour, for: now)?.start ?? now
            func curve(_ d: Date) -> Double { cos(Double(calendar.component(.hour, from: d) - 15) / 24 * 2 * .pi) * 2.5 }
            let rain: [Int: Double] = [5: 0.4, 6: 1.2, 7: 0.9, 8: 0.3]
            entries = (0..<48).map { h in
                let at = start.addingTimeInterval(Double(h) * 3600)
                let dark = !(6..<20).contains(calendar.component(.hour, from: at))
                let sky = h < 5 ? e["state"]?.string ?? "cloudy" : h < 12 ? "cloudy" : "partlycloudy"
                return entry(at, rain[h] != nil ? "rainy" : dark && sky != "cloudy" ? "clear-night" : sky, temperature + curve(at) - curve(start), rain: rain[h] ?? 0)
            }
        case "daily":
            let days: [(String, Double, Double, Double)] = [
                ("rainy", 2, 0, 2.8), ("rainy", 1, -1, 6), ("cloudy", 0, -3, 0.2), ("partlycloudy", 1, -4, 0), ("sunny", 3, -3, 0),
                ("sunny", 4, -2, 0), ("partlycloudy", 5, 0, 0), ("lightning-rainy", 3, 1, 9), ("cloudy", 2, -1, 0), ("snowy", -4, -7, 3)]
            entries = days.enumerated().map { i, d in
                let day = calendar.date(byAdding: .day, value: i, to: calendar.startOfDay(for: now)) ?? now
                return entry(day, d.0, temperature + d.1, low: temperature + d.2, rain: d.3)
            }
        default: return nil
        }
        return .object(["type": .string(kind), "forecast": .array(entries)])
    }

    private static func entry(_ at: Date, _ condition: String, _ temperature: Double, low: Double? = nil, rain: Double) -> JSONValue {
        var o: JSONObject = ["datetime": .string(ISO8601.string(at)), "condition": .string(condition),
                             "temperature": .number((temperature * 10).rounded() / 10), "precipitation": .number(rain)]
        if let low { o["templow"] = .number((low * 10).rounded() / 10) }
        return .object(o)
    }
}
