import Foundation

/// The energy card's words and numbers (web `EnergyGlas.tsx`), in the app's language.
public struct EnergyText: Sendable {
    let l: Localizer
    let calendar: Calendar
    let locale: Locale

    public init(_ l: Localizer, calendar: Calendar = .current) {
        self.l = l
        self.calendar = calendar
        locale = Locale(identifier: l.locale.rawValue)
    }

    private var style: Date.FormatStyle { Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone) }

    /// The big figures: one decimal below 100, whole numbers above.
    public func figure(_ v: Double) -> String { v >= 100 ? l.number(v, maxDecimals: 0) : one(v) }
    public func one(_ v: Double) -> String { l.number(v, maxDecimals: 1, minDecimals: 1) }

    /// "+12 % ggü. gestern"; nil with nothing to compare with.
    public func compare(_ change: Int?, _ period: EnergyPeriod) -> String? {
        guard let change else { return nil }
        let percent = (Double(change) / 100).formatted(.percent.precision(.fractionLength(0)).sign(strategy: .always(includingZero: false)).locale(locale))
        let key = switch period {
        case .day: "glas.energy.compare.day"
        case .week: "glas.energy.compare.week"
        case .month: "glas.energy.compare.month"
        }
        return l.t(key, ["change": .text(percent.replacingOccurrences(of: "-", with: "−"))])
    }

    /// A bar's time: "9–10 Uhr", "Di., 16. Dez.", "Heute"; a running one says so.
    public func when(_ bar: Energy.Bar, _ period: EnergyPeriod) -> String {
        let text = period == .day ? hours(bar.start, bar.end)
            : bar.current ? l.t("glas.energy.today") : bar.start.formatted(style.weekday(.abbreviated).day().month(.abbreviated))
        return bar.current ? l.t("glas.energy.running", ["when": .text(text)]) : text
    }

    /// The same for a bar of the energy page; a year's bar is its month ("März 2026").
    public func when(_ bar: EnergyPage.Bar, _ period: EnergyPagePeriod) -> String {
        let text = switch period {
        case .today: hours(bar.start, bar.end)
        case .week, .month: bar.current ? l.t("glas.energy.today") : bar.start.formatted(style.weekday(.abbreviated).day().month(.abbreviated))
        case .year: bar.start.formatted(style.month(.wide).year())
        }
        return bar.current ? l.t("glas.energy.running", ["when": .text(text)]) : text
    }

    private var twelveHours: Bool { locale.hourCycle == .oneToTwelve || locale.hourCycle == .zeroToEleven }

    /// "09–10 Uhr", "9–10 AM", "11 AM – 12 PM" (iOS's interval style leaves the "Uhr" out).
    func hours(_ start: Date, _ end: Date) -> String {
        let to = end.formatted(style.hour())
        if twelveHours, (calendar.component(.hour, from: start) < 12) != (calendar.component(.hour, from: end) < 12) {
            return start.formatted(style.hour()) + " – " + to
        }
        return bareHour(start) + "–" + to
    }

    /// The hour alone, padded as the language's clock pattern says ("09" in German, "9" in English). Built by hand:
    /// `.hour(.defaultDigits(amPM: .omitted))` keeps the "Uhr" and pads English on Linux.
    func bareHour(_ date: Date) -> String {
        let pattern = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale) ?? "H"
        let unquoted = pattern.split(separator: "'", omittingEmptySubsequences: false).enumerated().filter { $0.offset % 2 == 0 }.map(\.element).joined()
        let symbol = unquoted.first { "HhKk".contains($0) } ?? "H"
        let width = unquoted.filter { $0 == symbol }.count
        let h = calendar.component(.hour, from: date)
        let value = switch symbol {
        case "h": h % 12 == 0 ? 12 : h % 12
        case "K": h % 12
        case "k": h == 0 ? 24 : h
        default: h
        }
        let digits = String(value)
        return String(repeating: "0", count: max(0, width - digits.count)) + digits
    }

    /// What a bar says to VoiceOver.
    public func spoken(_ bar: Energy.Bar, _ period: EnergyPeriod, solar: Bool, battery: Bool) -> String {
        let when = I18nArg.text(when(bar, period))
        guard bar.hasData else { return l.t("glas.energy.barAriaNoData", ["when": when]) }
        let base = solar ? l.t("glas.energy.barAria", ["when": when, "value": .text(one(bar.total)), "solar": .text(one(bar.solar))])
            : l.t("glas.energy.barAriaGrid", ["when": when, "value": .text(one(bar.total))])
        return battery ? base + ", " + l.t("glas.energy.barAriaBatteryPart", ["battery": .text(one(bar.battery))]) : base
    }

    public struct Mark: Equatable, Sendable {
        /// The bar it belongs to.
        public var index: Int
        public var text: String
    }

    /// The words under the bars: 0, 6, 12, 18 Uhr ("6 AM" with a 12-hour clock); the weekdays, the last one "Heute";
    /// every seventh date.
    public func marks(_ bars: [Energy.Bar], _ period: EnergyPeriod) -> [Mark] {
        switch period {
        case .day:
            let hours = [0, 6, 12, 18].compactMap { h in bars.firstIndex { calendar.component(.hour, from: $0.start) == h }.map { (h, $0) } }
            return hours.enumerated().map { k, m in
                let whole = twelveHours || k == hours.count - 1
                return Mark(index: m.1, text: whole ? bars[m.1].start.formatted(style.hour()) : String(m.0))
            }
        case .week:
            return bars.enumerated().map { i, b in
                if b.current { return Mark(index: i, text: l.t("glas.energy.today")) }
                let day = b.start.formatted(style.weekday(.abbreviated))
                return Mark(index: i, text: day.hasSuffix(".") ? String(day.dropLast()) : day)
            }
        case .month:
            return [1, 8, 15, 22].filter(bars.indices.contains).map {
                Mark(index: $0, text: bars[$0].start.formatted(style.day().month(.defaultDigits)))
            }
        }
    }
}
