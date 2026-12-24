import Foundation

/// The weather of the overview: its entity, what it says now, and Home Assistant's forecast.
///
/// The forecast does not come with the entity: Home Assistant removed the `forecast` attribute, so it is asked for
/// (`weather/subscribe_forecast`, one subscription for hours and one for days). Reading it is a port of
/// `weatherForecast.ts`.
public enum Weather {
    /// The admin's choice (`customization.weatherEntity`), else the first `weather.*` (web `useWeatherEntity`; the web
    /// takes the first one it was sent, the app the first by id, so that it stays the same one).
    public static func entity(_ entities: [String: HAEntity], preferred: String?) -> HAEntity? {
        if let preferred, let e = entities[preferred] { return e }
        return entities.values.filter { $0.domain == "weather" }.min { $0.entityId < $1.entityId }
    }

    /// The symbol of a condition (web `weatherIcon.ts`); unknown ones get the plain cloud.
    public static func icon(_ condition: String?) -> String {
        switch condition {
        case "clear-night": "moon"
        case "exceptional": "triangle-alert"
        case "fog": "cloud-fog"
        case "hail": "cloud-hail"
        case "lightning", "lightning-rainy": "cloud-lightning"
        case "partlycloudy": "cloud-sun"
        case "pouring": "cloud-rain-wind"
        case "rainy": "cloud-rain"
        case "snowy", "snowy-rainy": "cloud-snow"
        case "sunny": "sun"
        case "windy", "windy-variant": "wind"
        default: "cloud"
        }
    }

    /// What falls from the sky.
    public enum Wet: String, Sendable {
        case rain, snow, hail, thunder

        public init?(_ condition: String?) {
            switch condition {
            case "rainy", "pouring": self = .rain
            case "snowy", "snowy-rainy": self = .snow
            case "hail": self = .hail
            case "lightning", "lightning-rainy": self = .thunder
            default: return nil
            }
        }
    }

    /// The kinds of forecast, with Home Assistant's `WeatherEntityFeature` flags.
    public enum ForecastKind: String, CaseIterable, Sendable {
        case daily, hourly
        case twiceDaily = "twice_daily"

        var flag: Int {
            switch self {
            case .daily: 1
            case .hourly: 2
            case .twiceDaily: 4
            }
        }
    }

    /// One hour or one day of the forecast.
    public struct Entry: Equatable, Sendable {
        public var date: Date
        public var condition: String?
        public var temperature: Double
        public var low: Double?
        /// Amount in the entity's precipitation unit.
        public var precipitation: Double?

        public init(date: Date, condition: String? = nil, temperature: Double, low: Double? = nil, precipitation: Double? = nil) {
            self.date = date
            self.condition = condition
            self.temperature = temperature
            self.low = low
            self.precipitation = precipitation
        }

        init?(_ v: JSONValue) {
            guard let text = v["datetime"]?.string, let date = ISO8601.parse(text), let temperature = v["temperature"]?.number else { return nil }
            self.init(date: date, condition: v["condition"]?.string, temperature: temperature,
                      low: v["templow"]?.number, precipitation: v["precipitation"]?.number)
        }
    }

    /// The message that keeps a forecast coming.
    public static func subscription(_ entityId: String, _ kind: ForecastKind) -> [String: JSONValue] {
        ["type": "weather/subscribe_forecast", "entity_id": .string(entityId), "forecast_type": .string(kind.rawValue)]
    }

    /// The forecast in one of its events (`{type, forecast}`; null while the source has none). Entries without a valid
    /// time or temperature are dropped; of day and night the days stay, with the following night's temperature as the low.
    public static func entries(_ event: JSONValue?, _ kind: ForecastKind) -> [Entry] {
        var out: [Entry] = []
        for v in event?["forecast"]?.array ?? [] {
            guard let e = Entry(v) else { continue }
            if kind == .twiceDaily, v["is_daytime"]?.bool == false {
                if let day = out.indices.last, out[day].low == nil { out[day].low = e.temperature }
                continue
            }
            out.append(e)
        }
        return out
    }

    /// Whether the entity delivers this kind; Home Assistant refuses to be asked for another.
    public static func offers(_ e: HAEntity, _ kind: ForecastKind) -> Bool {
        guard let f = e.attributes["supported_features"]?.number, let bits = Int(exactly: f) else { return false }
        return bits & kind.flag != 0
    }

    /// The kind the list of days is made from: daily, else day and night.
    public static func daysKind(_ e: HAEntity) -> ForecastKind? {
        [.daily, .twiceDaily].first { offers(e, $0) }
    }

    // MARK: what comes next

    /// The next change within the hours ahead: it starts to rain (snow, …), or it stops.
    public enum Outlook: Equatable, Sendable {
        case starts(Wet, Date)
        case dry(Date)
    }

    /// nil when nothing changes in `hours`, or without an hourly forecast. The running hour counts as now: what it
    /// says is the state's business, so the next change is looked for from the next full hour on.
    public static func outlook(now condition: String, _ hourly: [Entry], at now: Date, hours: Double = 24) -> Outlook? {
        guard !["unavailable", "unknown"].contains(condition) else { return nil }
        let ahead = hourly.filter { $0.date > now && $0.date <= now.addingTimeInterval(hours * 3600) && $0.condition != nil }
        if Wet(condition) == nil {
            for e in ahead { if let wet = Wet(e.condition) { return .starts(wet, e.date) } }
            return nil
        }
        return ahead.first { Wet($0.condition) == nil }.map { .dry($0.date) }
    }

    /// The hours to draw: the running one first.
    public static func hours(_ hourly: [Entry], from now: Date, count: Int = 24) -> [Entry] {
        Array(hourly.filter { $0.date > now.addingTimeInterval(-3600) }.prefix(count))
    }

    /// The days to draw: today first, a past one is left out.
    public static func days(_ daily: [Entry], from now: Date, calendar: Calendar, count: Int = 10) -> [Entry] {
        let today = calendar.startOfDay(for: now)
        return Array(daily.filter { $0.date >= today }.prefix(count))
    }

    /// A day's bar within the span of all days (0…1), and where the current temperature sits on it.
    public struct Bar: Equatable, Sendable {
        public var from: Double
        public var to: Double
        public var now: Double?
    }

    /// One bar per day, nil for a day without a low. `current` marks the first day and widens the span:
    /// it can be colder now than the day's forecast says.
    public static func bars(_ days: [Entry], current: Double?) -> [Bar?] {
        let ranges = days.map { d in d.low.map { (Swift.min($0, d.temperature), Swift.max($0, d.temperature)) } }
        let marked = ranges.first.flatMap { $0 } != nil ? current : nil
        let all = ranges.compactMap { $0 }.flatMap { [$0.0, $0.1] } + (marked.map { [$0] } ?? [])
        guard let lo = all.min(), let hi = all.max() else { return days.map { _ in nil } }
        let span = hi - lo
        func at(_ v: Double) -> Double { span > 0 ? (v - lo) / span : 0.5 }
        return ranges.enumerated().map { i, r in
            r.map { Bar(from: at($0.0), to: at($0.1), now: i == 0 ? marked.map(at) : nil) }
        }
    }

    // MARK: sun, wind, UV

    /// Today's sunrise and sunset from `sun.sun`, which only knows the next ones: one that already was today is
    /// tomorrow's a day earlier (off by at most a few minutes).
    public struct Sun: Equatable, Sendable {
        public var rise: Date
        public var set: Date

        public init?(_ sun: HAEntity?, now: Date, calendar: Calendar) {
            guard let sun,
                  let rise = sun.attributes["next_rising"]?.string.flatMap(ISO8601.parse),
                  let set = sun.attributes["next_setting"]?.string.flatMap(ISO8601.parse) else { return nil }
            func today(_ d: Date) -> Date {
                calendar.isDate(d, inSameDayAs: now) || d < now ? d : calendar.date(byAdding: .day, value: -1, to: d) ?? d
            }
            self.rise = today(rise)
            self.set = today(set)
            guard self.rise < self.set else { return nil }
        }

        /// Daylight still to come today; nil at night.
        public func remaining(_ now: Date) -> TimeInterval? {
            now >= rise && now < set ? set.timeIntervalSince(now) : nil
        }
    }

    public enum Compass: Int, CaseIterable, Sendable { case n, ne, e, se, s, sw, w, nw }

    /// The wind's direction out of a bearing in degrees (web `windBearingLabel`).
    public static func compass(_ bearing: Double) -> Compass? {
        guard bearing.isFinite else { return nil }
        let turn = bearing.truncatingRemainder(dividingBy: 360)
        return Compass(rawValue: Int(((turn < 0 ? turn + 360 : turn) / 45 + 0.5).rounded(.down)) % 8)
    }

    /// The WHO's classes of the UV index.
    public enum UV: String, Sendable {
        case low, moderate, high, veryHigh, extreme

        public init(_ index: Double) {
            switch index.rounded() {
            case ..<3: self = .low
            case ..<6: self = .moderate
            case ..<8: self = .high
            case ..<11: self = .veryHigh
            default: self = .extreme
            }
        }
    }
}
