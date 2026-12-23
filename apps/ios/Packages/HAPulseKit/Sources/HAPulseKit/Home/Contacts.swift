import Foundation

/// Door and window contacts (port of `contacts.ts` and `contactText.ts`): one rule for the chip, its window, the
/// overview's card and the security page. A contact without a connection says nothing about its door, so it never
/// counts as closed.
public enum Contacts {
    public enum Status: String, Sendable { case open, unavailable, closed }

    public struct Summary: Equatable, Sendable {
        public var total = 0
        public var open = 0
        public var unavailable = 0

        public init(total: Int = 0, open: Int = 0, unavailable: Int = 0) {
            self.total = total
            self.open = open
            self.unavailable = unavailable
        }
    }

    public static func status(_ state: String) -> Status {
        switch state {
        case "on": .open
        case "unavailable", "unknown": .unavailable
        default: .closed
        }
    }

    public static func summary(_ contacts: [HAEntity]) -> Summary {
        var s = Summary(total: contacts.count)
        for c in contacts {
            switch status(c.state) {
            case .open: s.open += 1
            case .unavailable: s.unavailable += 1
            case .closed: break
            }
        }
        return s
    }

    /// One open contact → open; otherwise one without a connection → unavailable (never "all closed").
    public static func tone(_ s: Summary) -> Status { s.open > 0 ? .open : s.unavailable > 0 ? .unavailable : .closed }

    /// Open ones first, then the ones without a connection, then the closed ones; otherwise as they come.
    public static func sorted(_ contacts: [HAEntity]) -> [HAEntity] {
        [Status.open, .unavailable, .closed].flatMap { s in contacts.filter { status($0.state) == s } }
    }

    /// "2 offen", "1 nicht erreichbar" or the calm text; each place keeps its own key for the open ones.
    public static func text(_ l: Localizer, _ s: Summary, openKey: String, calm: String) -> String {
        switch tone(s) {
        case .open: l.t(openKey, ["count": .number(Double(s.open))])
        case .unavailable: unavailableText(l, s.unavailable)
        case .closed: calm
        }
    }

    public static func unavailableText(_ l: Localizer, _ n: Int) -> String {
        l.t("garage.unavailableCount", ["count": .number(Double(n))])
    }
}
