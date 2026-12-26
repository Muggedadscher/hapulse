import Foundation

/// The weather's words and numbers, in the app's language: the line under the overview's title and the weather window.
public struct WeatherText: Sendable {
    let l: Localizer
    let calendar: Calendar
    let locale: Locale
    let states: EntityDisplay.StateTranslations

    public init(_ l: Localizer, _ states: EntityDisplay.StateTranslations = [:], calendar: Calendar = .current) {
        self.l = l
        self.calendar = calendar
        self.states = states
        locale = Locale(identifier: l.locale.rawValue)
    }

    private var style: Date.FormatStyle { Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone) }

    // MARK: single values

    /// "8°"
    public func degrees(_ v: Double) -> String { l.number(v, maxDecimals: 0) + "°" }

    /// "8 °C"; nil when the source reports none.
    public func temperature(_ e: HAEntity) -> String? {
        e.attributes["temperature"]?.number.map { l.number($0, maxDecimals: 0) + "\u{00A0}" + Self.unit(e) }
    }

    static func unit(_ e: HAEntity) -> String { e.attributes["temperature_unit"]?.string ?? "°C" }

    /// "Bewölkt", in Home Assistant's words.
    public func condition(_ state: String) -> String { EntityDisplay.label(l, states, domain: "weather", state: state) }

    /// "21 Uhr", "9 PM"
    public func hour(_ d: Date) -> String { d.formatted(style.hour()) }

    /// Over a column of the hours: "21"; with a twelve-hour clock "9 PM".
    public func shortHour(_ d: Date) -> String {
        let clock = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale) ?? "H"
        return clock.contains("a") ? hour(d) : EnergyText(l, calendar: calendar).bareHour(d)
    }

    /// "08:15"
    public func clock(_ d: Date) -> String { d.formatted(style.hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits)) }

    /// "Heute", "Fr"
    public func day(_ d: Date, now: Date) -> String {
        calendar.isDate(d, inSameDayAs: now) ? l.t("home.chipmodals.weather.today") : d.formatted(style.weekday(.abbreviated))
    }

    /// "0,2 mm", "12 mm"; nil when nothing falls, or so little that it would read as zero.
    public func amount(_ v: Double?, _ e: HAEntity) -> String? {
        guard let v, v >= 0.05 else { return nil }
        return l.number(v, maxDecimals: v < 10 ? 1 : 0) + "\u{00A0}" + (e.attributes["precipitation_unit"]?.string ?? "mm")
    }

    // MARK: what comes

    /// "Regen ab 21 Uhr", for the line; nil when the sky stays as it is.
    public func next(_ e: HAEntity, _ hourly: [Weather.Entry], now: Date) -> String? {
        switch Weather.outlook(now: e.state, hourly, at: now) {
        case .starts(let wet, let at): l.t("glas.weather.line.\(wet.rawValue)", ["time": .text(hour(at))])
        case .dry(let at): l.t("glas.weather.line.dry", ["time": .text(hour(at))])
        case nil: nil
        }
    }

    /// "Ab 21 Uhr leichter Regen. Morgen 6 mm Regen."; nil when there is nothing to tell.
    public func sentence(_ e: HAEntity, _ hourly: [Weather.Entry], _ daily: [Weather.Entry], now: Date) -> String? {
        var out: [String] = []
        switch Weather.outlook(now: e.state, hourly, at: now) {
        case .starts(let wet, let at):
            let mm = hourly.first { $0.date == at }?.precipitation
            // the weather services call it light below 2.5 mm an hour
            let light = wet == .rain && mm.map { $0 < 2.5 } == true && e.attributes["precipitation_unit"]?.string != "in"
            out.append(l.t("glas.weather.next.\(light ? "lightRain" : wet.rawValue)", ["time": .text(hour(at))]))
        case .dry(let at):
            out.append(l.t("glas.weather.next.dry", ["time": .text(hour(at))]))
        case nil: break
        }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           let day = daily.first(where: { calendar.isDate($0.date, inSameDayAs: tomorrow) }),
           let falls = amount(day.precipitation, e) {
            let rain = Weather.Wet(day.condition) == .rain || Weather.Wet(day.condition) == .thunder
            out.append(l.t("glas.weather.tomorrow.\(rain ? "rain" : "any")", ["amount": .text(falls)]))
        }
        return out.isEmpty ? nil : out.joined(separator: " ")
    }

    /// "Höchstens 10°, mindestens 8°"; nil without today's forecast.
    public func highLow(_ today: Weather.Entry?) -> String? {
        guard let today, let low = today.low else { return nil }
        return l.t("glas.weather.highLow", ["high": .text(degrees(today.temperature)), "low": .text(degrees(low))])
    }

    /// "Noch 7 Std. 41 Min. hell"; nil at night.
    public func daylight(_ sun: Weather.Sun, now: Date) -> String? {
        guard let left = sun.remaining(now), left >= 60 else { return nil }
        let text = Duration.seconds(Int(left / 60) * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated).locale(locale))
        // "Std., 41" reads like a list
        return l.t("glas.weather.daylight", ["duration": .text(text.replacingOccurrences(of: ", ", with: " "))])
    }

    // MARK: tiles

    public struct Tile: Equatable, Identifiable, Sendable {
        public enum Kind: String, Sendable { case wind, humidity, uvIndex, pressure, feelsLike, cloudCover, visibility, dewPoint, gusts }
        public var kind: Kind
        public var title: String
        public var value: String
        /// Beside the value: "hPa", "Niedrig"; for the wind below it: "km/h aus Südwest".
        public var unit: String?
        /// The last line: "Böen 46 km/h".
        public var note: String?
        /// The wind's bearing or the UV index, for the picture.
        public var number: Double?
        public var id: Kind { kind }
        public var icon: String {
            switch kind {
            case .wind, .gusts: "lucide.wind"
            case .humidity: "lucide.droplets"
            case .uvIndex: "lucide.sun"
            case .pressure: "lucide.gauge"
            case .feelsLike, .dewPoint: "lucide.thermometer"
            case .cloudCover: "lucide.cloud"
            case .visibility: "lucide.eye"
            }
        }
    }

    /// Everything the source reports (the web's nine figures): what belongs together shares a tile, and a figure whose
    /// partner is missing gets one of its own.
    public func tiles(_ e: HAEntity) -> [Tile] {
        func number(_ key: String) -> Double? { e.attributes[key]?.number }
        func title(_ k: Tile.Kind) -> String { l.t("home.chipmodals.weather.stat.\(k.rawValue)") }
        func unit(_ key: String, _ fallback: String) -> String { e.attributes[key]?.string ?? fallback }
        func whole(_ v: Double) -> String { l.number(v, maxDecimals: 0) }
        func one(_ v: Double) -> String { l.number(v, maxDecimals: 1) }
        func note(_ k: Tile.Kind, _ text: String?) -> String? { text.map { title(k) + " " + $0 } }
        let speed = unit("wind_speed_unit", "km/h")
        let gusts = number("wind_gust_speed").map { whole($0) + "\u{00A0}" + speed }
        let dew = number("dew_point").map { one($0) + "\u{00A0}" + Self.unit(e) }
        let sight = number("visibility").map { one($0) + "\u{00A0}" + unit("visibility_unit", "km") }
        var out: [Tile] = []
        if let v = number("wind_speed") {
            let bearing = Self.bearing(e.attributes["wind_bearing"])
            let from = bearing.flatMap(Weather.compass)
            out.append(Tile(kind: .wind, title: title(.wind), value: whole(v),
                            unit: from.map { l.t("glas.weather.windFrom.\($0)", ["unit": .text(speed)]) } ?? speed,
                            note: note(.gusts, gusts), number: bearing))
        } else if let gusts {
            out.append(Tile(kind: .gusts, title: title(.gusts), value: gusts))
        }
        if let v = number("humidity") {
            out.append(Tile(kind: .humidity, title: title(.humidity), value: whole(v) + "\u{00A0}%", note: note(.dewPoint, dew)))
        } else if let dew {
            out.append(Tile(kind: .dewPoint, title: title(.dewPoint), value: dew))
        }
        if let v = number("uv_index") {
            out.append(Tile(kind: .uvIndex, title: title(.uvIndex), value: whole(v), unit: l.t("glas.weather.uv.\(Weather.UV(v).rawValue)"), number: v))
        }
        if let v = number("pressure") {
            // inches of mercury say nothing without their decimals
            let u = unit("pressure_unit", "hPa")
            out.append(Tile(kind: .pressure, title: title(.pressure), value: v < 100 ? l.number(v, maxDecimals: 2) : String(Int(v.rounded())), // no "1.028"
                            unit: u, note: note(.visibility, sight)))
        } else if let sight {
            out.append(Tile(kind: .visibility, title: title(.visibility), value: sight))
        }
        if let v = number("apparent_temperature") {
            out.append(Tile(kind: .feelsLike, title: title(.feelsLike), value: whole(v) + "\u{00A0}" + Self.unit(e)))
        }
        if let v = number("cloud_coverage") {
            out.append(Tile(kind: .cloudCover, title: title(.cloudCover), value: whole(v) + "\u{00A0}%"))
        }
        return out
    }

    /// Degrees, or the letters some sources send ("SW").
    static func bearing(_ v: JSONValue?) -> Double? {
        if let n = v?.number { return n }
        let points = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"]
        return v?.string.flatMap { points.firstIndex(of: $0.uppercased()) }.map { Double($0) * 22.5 }
    }
}
