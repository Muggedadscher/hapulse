import Foundation

/// The door's activity (core `doorController.ts`, "Activity"): the lines the activity automation writes into the
/// lock's logbook, the rings, openings without such a line, and the times the door stood open.
extension Door {
    /// The firmware's event kinds, and what HAPulse adds.
    public enum EventKind: String, CaseIterable, Sendable {
        case erkannt, unbekannt, ohneName = "ohne_name", gesperrt, abgelaufen, ohneUhrzeit = "ohne_uhrzeit"
        case geoeffnet, sperre, sperreAufgehoben = "sperre_aufgehoben", angelernt, geloescht
        /// the button
        case ring
        /// opened, who is unknown (no activity automation yet)
        case openedUnknown = "opened-unknown"
        /// the door stood open for a while (door contact)
        case doorOpen = "door-open"

        /// The logbook line, German like the firmware; nil for HAPulse's own kinds. A change here changes the
        /// automation (`logAutomation`).
        var line: String? {
            switch self {
            case .erkannt: "mit Finger geöffnet: {p} · {f}"
            case .unbekannt: "unbekannter Finger"
            case .ohneName: "Finger ohne Namen in Fach {n}"
            case .gesperrt: "Finger während der Sperre: {p}"
            case .abgelaufen: "Gast abgelaufen: {p}"
            case .ohneUhrzeit: "Gast ohne Uhrzeit abgewiesen: {p}"
            case .geoeffnet: "geöffnet von {p}"
            case .sperre: "Fingersensor gesperrt für {s} s"
            case .sperreAufgehoben: "Sperre aufgehoben"
            case .angelernt: "Finger angelernt: {p} · {f}"
            case .geloescht: "Finger gelöscht: {p} · {f}"
            case .ring, .openedUnknown, .doorOpen: nil
            }
        }

        public var opened: Bool { self == .erkannt || self == .geoeffnet || self == .openedUnknown }
        var wrong: Bool { self == .unbekannt || self == .ohneName || self == .gesperrt }
        /// management (enrolled, deleted) and "lock released" stay in Home Assistant's logbook
        var shown: Bool { self != .angelernt && self != .geloescht && self != .sperreAufgehoben }
    }

    public struct Activity: Equatable, Sendable {
        /// ms, with the fraction Home Assistant sends
        public var at: Double
        public var kind: EventKind
        /// `doorOpen`: when the door opened, `at` is when it closed again
        public var from: Double?
        public var person: String?
        public var finger: String?
        public var slot: Int?
        public var seconds: Int?
        /// wrong fingers in a row shown as one row
        public var count: Int?
        /// a ring: who opened within a few minutes after it ("" = opened, who is unknown), nil = nobody
        public var openedBy: String?

        public init(at: Double, kind: EventKind) {
            self.at = at
            self.kind = kind
        }

        public var date: Date { Date(timeIntervalSince1970: at / 1000) }
    }

    public enum ActivityFilter: String, CaseIterable, Sendable { case all, opened, rings }

    public static func matches(_ a: Activity, _ filter: ActivityFilter) -> Bool {
        switch filter {
        case .all: true
        case .opened: a.kind.opened
        case .rings: a.kind == .ring
        }
    }

    // MARK: the automation's lines

    private struct Pattern { let kind: EventKind; let re: NSRegularExpression; let keys: [Character] }

    private static let patterns: [Pattern] = EventKind.allCases.compactMap { kind in
        guard let line = kind.line else { return nil }
        var src = "", keys: [Character] = []
        var rest = Substring(line)
        // " · {f}" is optional (a finger without a label), so is the person after a colon (an unknown finger)
        while !rest.isEmpty {
            if rest.hasPrefix(" · {f}") { keys.append("f"); src += "(?: · (.+))?"; rest = rest.dropFirst(6) }
            else if rest.hasPrefix(": {p}") { keys.append("p"); src += ":(?: (.+?))?"; rest = rest.dropFirst(5) }
            else if rest.first == "{", let k = rest.dropFirst().first {
                keys.append(k)
                src += k == "n" || k == "s" ? "([0-9]+)" : "(.+?)"
                rest = rest.dropFirst(3)
            } else {
                src += NSRegularExpression.escapedPattern(for: String(rest.removeFirst()))
            }
        }
        return Pattern(kind: kind, re: try! NSRegularExpression(pattern: "^\(src)$"), keys: keys)
    }

    /// The event behind one of the automation's logbook lines, nil for any other line.
    static func parse(line message: String, at: Double = 0) -> Activity? {
        let msg = message.trimmingCharacters(in: .whitespacesAndNewlines)
        for p in patterns {
            guard let groups = match(p.re, msg) else { continue }
            var a = Activity(at: at, kind: p.kind)
            for (k, v) in zip(p.keys, groups) {
                guard let v, !v.isEmpty else { continue }
                switch k {
                case "p": a.person = v
                case "f": a.finger = v
                case "n": a.slot = Int(v)
                default: a.seconds = Int(v)
                }
            }
            return a
        }
        return nil
    }

    // MARK: building

    static let sameOpeningMs = 5000.0
    /// A door open for less than this is somebody walking through, no row of its own.
    static let leftOpenMs = 5 * 60_000.0
    /// Wrong fingers this close together are one row.
    static let wrongMergeMs = 2 * 60_000.0
    /// An opening this soon after a ring answers it.
    static let ringAnswerMs = 3 * 60_000.0
    /// Days of activity the page reads (Home Assistant keeps 10 by default).
    public static let activityDays = 10

    private static func changes(_ rows: JSONValue?) -> [(at: Double, state: String)] {
        (rows?.array ?? []).compactMap { r in
            guard let w = r["when"]?.number, let s = r["state"]?.string else { return nil }
            return (w * 1000, s)
        }.enumerated().sorted { $0.element.at != $1.element.at ? $0.element.at < $1.element.at : $0.offset < $1.offset }.map(\.element)
    }

    /// The times the door stood open for `leftOpenMs` or longer and was closed again.
    static func leftOpen(_ rows: JSONValue?) -> [Activity] {
        var out: [Activity] = []
        var from: Double?
        for c in changes(rows) {
            if c.state == "on" { from = from ?? c.at }
            else if c.state == "off" {
                if let f = from, c.at - f >= leftOpenMs {
                    var a = Activity(at: c.at, kind: .doorOpen)
                    a.from = f
                    a.seconds = Int(((c.at - f) / 1000).rounded())
                    out.append(a)
                }
                from = nil
            }
            // a lost connection in between says nothing: the door may still stand open
        }
        return out
    }

    /// The activity, newest first, from raw logbook rows (core `buildDoorActivity`): the automation's lines on the
    /// lock, the rings, and every unlock without such a line, named by "Zuletzt geöffnet".
    static func activity(lockRows: JSONValue?, rings: [Double], lastOpenedRows: JSONValue? = nil, contactRows: JSONValue? = nil,
                         since: Double? = nil) -> (items: [Activity], fromAutomation: Bool) {
        var items: [Activity] = []
        for r in lockRows?.array ?? [] {
            guard let w = r["when"]?.number, let m = r["message"]?.string, r["state"]?.string == nil,
                  let a = parse(line: m, at: w * 1000) else { continue }
            items.append(a)
        }
        let fromAutomation = !items.isEmpty
        let logged = items.filter(\.kind.opened).map(\.at)
        let names = changes(lastOpenedRows)
        for r in lockRows?.array ?? [] {
            guard let w = r["when"]?.number, r["state"]?.string == "unlocked" else { continue }
            let at = w * 1000
            if logged.contains(where: { abs($0 - at) <= sameOpeningMs }) { continue }
            // the change that came with this opening, else the last one before it
            let who = (names.first { abs($0.at - at) <= sameOpeningMs } ?? names.last { $0.at < at })?
                .state.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            var a = Activity(at: at, kind: .openedUnknown)
            if !who.isEmpty, who != "unknown", who != "unavailable" {
                a.kind = .geoeffnet
                a.person = who
            }
            items.append(a)
        }
        items += rings.map { Activity(at: $0, kind: .ring) }
        items += leftOpen(contactRows)
        let kept = items.filter { $0.kind.shown && $0.at >= since ?? -.infinity }
        let sorted = kept.enumerated().sorted { $0.element.at != $1.element.at ? $0.element.at > $1.element.at : $0.offset < $1.offset }
        return (sorted.map(\.element), fromAutomation)
    }

    /// The rows (newest first): wrong fingers merged, rings with who opened (core `groupDoorActivity`).
    static func grouped(_ items: [Activity]) -> [Activity] {
        var rows: [Activity] = []
        for it in items {
            if let last = rows.last, it.kind.wrong, last.kind.wrong, last.at - it.at <= wrongMergeMs {
                rows[rows.count - 1].count = (last.count ?? 1) + 1
                continue
            }
            rows.append(it)
        }
        for i in rows.indices where rows[i].kind == .ring {
            // newer rows come first: back towards the top for the first opening after the ring
            for o in rows[..<i].reversed() {
                if o.at - rows[i].at > ringAnswerMs || o.kind == .ring { break }
                if o.kind.opened {
                    rows[i].openedBy = o.kind == .openedUnknown ? "" : splitSource(o.person ?? "").name ?? ""
                    break
                }
            }
        }
        return rows
    }

    // MARK: when a finger opened last

    public enum FingerUse: Equatable, Sendable {
        case at(Date)
        /// not once since it was enrolled
        case notYet
        /// not in the days Home Assistant keeps
        case notLately
    }

    /// What the automation's lines say about fingers: the openings, newest first, and how far back the lines reach (ms).
    struct FingerLog: Equatable, Sendable {
        var openings: [Activity] = []
        var since: Double?
    }

    static func fingerLog(_ lockRows: JSONValue?) -> FingerLog {
        var log = FingerLog()
        for r in lockRows?.array ?? [] {
            guard let w = r["when"]?.number, let m = r["message"]?.string, r["state"]?.string == nil, let a = parse(line: m, at: w * 1000) else { continue }
            log.since = min(log.since ?? a.at, a.at)
            if a.kind == .erkannt { log.openings.append(a) }
        }
        log.openings.sort { $0.at > $1.at }
        return log
    }

    /// When a finger opened last; nil when the lines cannot tell. `person`: as the lines name them, `fingers`: all of
    /// that person's fingers.
    static func use(of finger: StoredFinger, person: String, fingers: [String], in log: FingerLog, now: Date) -> FingerUse? {
        // a finger enrolled again under the same name starts anew; the controller's clock may be a little off
        let enrolled = finger.enrolledAt.map { $0 - 60_000 } ?? -.infinity
        let own = log.openings.filter { $0.person == person && $0.at >= enrolled }
        if let last = own.first(where: { sameName($0.finger ?? "", finger.name) }) { return .at(Date(timeIntervalSince1970: last.at / 1000)) }
        // an opening under a name none of the fingers has: one of them was renamed, it could be this one
        if own.contains(where: { a in !fingers.contains { sameName($0, a.finger ?? "") } }) { return nil }
        guard let since = log.since else { return nil }
        if let at = finger.enrolledAt, since <= at + 60_000 { return .notYet }
        return since <= now.timeIntervalSince1970 * 1000 - Double(activityDays - 1) * 86_400_000 ? .notLately : nil
    }

    // MARK: the activity automation

    /// The automation's id (HA config id) for a controller.
    public static func logAutomationId(_ stem: String) -> String {
        // one "_" per UTF-16 unit like the web's regular expression
        "hapulse_haustuer_verlauf_" + stem.utf16.map { u in
            (0x61...0x7A).contains(u) || (0x30...0x39).contains(u) || u == 0x5F ? String(UnicodeScalar(UInt8(u))) : "_"
        }.joined()
    }

    private static var messageTemplate: String {
        let branches = EventKind.allCases.compactMap { k in k.line.map { (k, $0) } }.enumerated().map { i, e in
            let line = e.1.replacingOccurrences(of: " · {f}", with: "{{ (' · ' ~ f) if f else '' }}")
                .replacingOccurrences(of: "{p}", with: "{{ p }}")
                .replacingOccurrences(of: "{n}", with: "{{ n }}")
                .replacingOccurrences(of: "{s}", with: "{{ s }}")
            return "{% \(i == 0 ? "if" : "elif") a == '\(e.0.rawValue)' %}\(line)"
        }
        return "{% set d = trigger.event.data %}{% set a = d.art | default('') %}{% set p = d.person | default('') %}"
            + "{% if p is string and p.startswith('person.') %}{% set p = state_attr(p, 'friendly_name') or p %}{% endif %}"
            + "{% set f = d.finger | default('') %}{% set n = d.fach | default('') %}{% set s = d.sekunden | default('') %}"
            + branches.joined() + "{% else %}{{ a }}{% endif %}"
    }

    /// The automation that writes every finger event of the controller into the lock's logbook (Home Assistant keeps
    /// `esphome.*` events neither in the logbook nor in the history), word for word the web's.
    static func logAutomation(_ c: Controller, stem: String) -> JSONValue {
        .object([
            "alias": .string("\(c.name): Verlauf für HAPulse"),
            "description": .string("Schreibt jedes Ereignis des Türcontrollers (Finger, Öffnen, Sperre) ins Logbuch der Tür. Angelegt von HAPulse "
                + "(Seite Haustür); die Seite liest daraus ihre Aktivität. Löschen beendet nur diesen Verlauf."),
            "mode": "queued", "max": 20,
            "triggers": .array([.object(["trigger": "event", "event_type": .string("esphome.\(stem)_finger")])]),
            "conditions": .array([]),
            "actions": .array([.object([
                "action": "logbook.log",
                "data": .object(["name": .string(c.name), "entity_id": .string(c.lock), "message": .string(messageTemplate)]),
            ])]),
        ])
    }
}
