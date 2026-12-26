import Foundation

/// The part of the day the overview greets by (Jannick, 26.12.2026: the greeting is back, with a tint of daylight over
/// the page's top). Until F119 the web said "Guten Morgen" from midnight on; here the night still belongs to the evening.
public enum DayPart: String, CaseIterable, Sendable {
    case morning, day, evening

    /// - Parameter hour: the local hour, 0…23.
    public init(hour: Int) {
        self = switch hour {
        case 5..<12: .morning
        case 12..<17: .day
        default: .evening
        }
    }

    public init(_ date: Date, calendar: Calendar = .current) { self.init(hour: calendar.component(.hour, from: date)) }

    var greetingKey: String {
        switch self {
        case .morning: "home.greeting.morning"
        case .day: "home.greeting.afternoon"
        case .evening: "home.greeting.evening"
        }
    }

    /// "Guten Morgen, Jannick"; only the greeting without a name.
    public func greeting(_ l: Localizer, name: String?) -> String {
        let words = l.t(greetingKey)
        guard let name, !name.isEmpty else { return words }
        return l.t("home.greeting.withName", ["greeting": .text(words), "name": .text(name)])
    }

    /// The sky over the page's top: its colour at the very top and further down, before it runs out into the page's
    /// ground. `label2` keeps 4.5:1 on both (test `DayPartTests`).
    public func sky(dark: Bool) -> (top: RGBA, middle: RGBA) {
        switch (self, dark) {
        case (.morning, false): (RGBA(255, 217, 168, 1), RGBA(255, 233, 208, 1))
        case (.day, false): (RGBA(201, 226, 250, 1), RGBA(226, 239, 251, 1))
        case (.evening, false): (RGBA(214, 220, 243, 1), RGBA(230, 234, 246, 1))
        case (.morning, true): (RGBA(74, 52, 32, 1), RGBA(40, 29, 20, 1))
        case (.day, true): (RGBA(29, 58, 87, 1), RGBA(18, 31, 46, 1))
        case (.evening, true): (RGBA(39, 48, 94, 1), RGBA(23, 27, 56, 1))
        }
    }
}

/// Whom the overview greets.
public enum Greeting {
    /// The first name: the person linked to the account, else the account ("Jannick Muster" is greeted as "Jannick").
    public static func name(user: HAUser?, persons: [String: HAEntity]) -> String? {
        guard let user else { return nil }
        // several persons can carry the same user: the first id in order, so the choice never flips
        let person = persons.keys.sorted().lazy.compactMap { persons[$0] }.first {
            $0.entityId.hasPrefix("person.") && $0.attributes["user_id"]?.string == user.id
        }
        return [person?.friendlyName, user.name].lazy.compactMap { $0.flatMap(first) }.first
    }

    public static func first(_ name: String) -> String? {
        name.split(whereSeparator: \.isWhitespace).first.map(String.init)
    }
}

/// What the overview's climate chip says: from the coldest to the warmest room with a thermostat, and whether one heats
/// or cools now.
public struct ClimateSpan: Equatable, Sendable {
    public var low: Double
    public var high: Double
    public var heating: Bool
    public var cooling: Bool

    /// nil without a room whose temperature is known.
    public init?(_ rooms: [ClimateRoom]) {
        let values = rooms.compactMap(\.temperature?.value)
        guard let low = values.min(), let high = values.max() else { return nil }
        self.low = low
        self.high = high
        let actions = rooms.map { $0.entity.attributes["hvac_action"]?.string }
        heating = actions.contains { $0 == "heating" || $0 == "preheating" }
        cooling = actions.contains("cooling")
    }

    /// "16 bis 21°"; "21°" when all round to the same.
    public func text(_ l: Localizer) -> String {
        let from = l.number(low, maxDecimals: 0), to = l.number(high, maxDecimals: 0) + "°"
        return from + "°" == to ? to : l.t("glas.chips.climateRange", ["from": .text(from), "to": .text(to)])
    }
}
