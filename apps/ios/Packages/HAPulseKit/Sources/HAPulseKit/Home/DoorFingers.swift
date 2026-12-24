import Foundation

/// Fingerprints and guests of the front-door controller (core `doorFingers.ts`): the list as the page shows it, who
/// may change what, names, a guest's last day, the steps of enrolling.
extension Door {
    // MARK: finger names

    public enum Finger: String, CaseIterable, Sendable, Identifiable {
        case thumb, index, middle, ring, little
        public var id: String { rawValue }
    }

    public enum Hand: String, CaseIterable, Sendable { case left, right }

    /// The label the controller stores, in the firmware's language ("Zeigefinger rechts").
    public static func stored(_ finger: Finger, _ hand: Hand) -> String {
        let f = switch finger {
        case .thumb: "Daumen"
        case .index: "Zeigefinger"
        case .middle: "Mittelfinger"
        case .ring: "Ringfinger"
        case .little: "Kleiner Finger"
        }
        return f + (hand == .left ? " links" : " rechts")
    }

    /// Which finger a stored label names (locale key below `door.fingerName`), nil for a label somebody wrote.
    public static func fingerKey(_ label: String) -> String? {
        for f in Finger.allCases {
            for h in Hand.allCases where sameName(label, stored(f, h)) { return "\(f.rawValue)_\(h.rawValue)" }
        }
        return nil
    }

    /// The firmware compares names like this: A–Z without case, everything else exactly.
    static func sameName(_ a: String, _ b: String) -> Bool {
        func low(_ s: String) -> [UInt8] { s.utf8.map { (0x41...0x5A).contains($0) ? $0 + 32 : $0 } }
        return low(a) == low(b)
    }

    /// The firmware's limit for a person's and a finger's name.
    static let nameMaxBytes = 32

    public enum NameProblem: String, Sendable { case empty, long, taken, reserved }

    /// A typed name as it is sent: without spaces around it, inner ones single.
    public static func tidyName(_ name: String) -> String {
        name.split { $0.isWhitespace }.joined(separator: " ")
    }

    /// What is wrong with a new name, nil = fine. `taken`: the names it must not repeat (without its own).
    public static func nameProblem(_ name: String, taken: [String], guest: Bool) -> NameProblem? {
        let n = tidyName(name)
        if n.isEmpty { return .empty }
        if n.utf8.count > nameMaxBytes { return .long }
        if guest, n.lowercased().hasPrefix("person.") { return .reserved }
        return taken.contains { sameName($0, n) } ? .taken : nil
    }

    // MARK: the list

    public struct StoredFinger: Equatable, Sendable, Identifiable {
        public var id: Int { slot }
        /// as stored
        public var name: String
        public var slot: Int
        /// ms, nil = unknown (no clock while it was enrolled)
        public var enrolledAt: Double?
        /// false = the sensor holds no print for it (exchanged sensor): it does not open
        public var print: Bool
    }

    public struct StoredPerson: Equatable, Sendable {
        public var name: String
        /// last moment the fingers open (ms), nil = no end
        public var until: Double?
        public var fingers: [StoredFinger]
    }

    public struct FingerList: Equatable, Sendable {
        public var slots: Int
        public var used: Int
        public var persons: [StoredPerson]
        /// slots with a print without a name
        public var unnamed: [Int]
    }

    /// One answer of `finger_liste` (at most 50 fingers each), nil when it is not one.
    static func part(_ raw: JSONValue?) -> (list: FingerList, part: Int, parts: Int)? {
        func num(_ v: JSONValue?) -> Double? { v?.number.flatMap { $0.isFinite && abs($0) < 1e15 ? $0 : nil } }
        guard let slots = num(raw?["faecher"]), let people = raw?["personen"]?.array else { return nil }
        let persons = people.compactMap { p -> StoredPerson? in
            guard let name = p["name"]?.string, !name.isEmpty else { return nil }
            let until = num(p["bis"]) ?? 0
            return StoredPerson(name: name, until: until > 0 ? until * 1000 : nil, fingers: (p["finger"]?.array ?? []).compactMap { f in
                guard let n = f["name"]?.string, let slot = num(f["fach"]) else { return nil }
                let at = num(f["angelernt"]) ?? 0
                return StoredFinger(name: n, slot: Int(slot), enrolledAt: at > 0 ? at * 1000 : nil, print: f["abdruck"] != .bool(false))
            })
        }
        let used = num(raw?["frei"]).map { max(0, slots - $0) } ?? num(raw?["finger_gesamt"]) ?? 0
        let list = FingerList(slots: Int(slots), used: Int(used), persons: persons,
                              unnamed: (raw?["ohne_name"]?.array ?? []).compactMap { num($0).map { Int($0) } })
        return (list, Int(num(raw?["teil"]) ?? 1), max(1, Int(num(raw?["teile"]) ?? 1)))
    }

    /// The parts as one list; a person whose fingers fall into two parts is one person again.
    static func merge(_ parts: [FingerList]) -> FingerList {
        var out = FingerList(slots: parts.first?.slots ?? 0, used: parts.first?.used ?? 0, persons: [], unnamed: [])
        for part in parts {
            for p in part.persons {
                if let i = out.persons.firstIndex(where: { $0.name == p.name }) {
                    let known = Set(out.persons[i].fingers.map(\.slot))
                    out.persons[i].fingers += p.fingers.filter { !known.contains($0.slot) }
                } else {
                    out.persons.append(p)
                }
            }
            let known = Set(out.unnamed)
            out.unnamed += part.unnamed.filter { !known.contains($0) }
        }
        return out
    }

    // MARK: residents and guests

    static func isResident(_ name: String) -> Bool {
        guard name.hasPrefix("person."), name.utf8.count > 7 else { return false }
        return name.utf8.dropFirst(7).allSatisfy { (0x61...0x7A).contains($0) || (0x30...0x39).contains($0) || $0 == 0x5F }
    }

    public struct Resident: Equatable, Sendable, Identifiable {
        /// `person.<id>`, what the controller stores
        public var id: String
        public var name: String
        public var fingers: [StoredFinger]
        /// the person linked to the signed-in account
        public var me: Bool
        public var canEdit: Bool
    }

    /// The people of the house with their fingers (core `doorResidents`). Who may change a resident's fingers: the
    /// resident, everyone for a person without an account, and for all of them admins and the wall tablet (an account
    /// without a person).
    public static func residents(_ list: FingerList?, persons: [HAEntity], hidden: Set<String>, user: HAUser?,
                                 locale: Locale = .current) -> [Resident] {
        func account(_ e: HAEntity) -> String? { e.attributes["user_id"]?.string.flatMap { $0.isEmpty ? nil : $0 } }
        let people = persons.filter { isResident($0.entityId) }
        let wall = user.map { u in !people.contains { account($0) == u.id } } ?? false
        let all = user.map { $0.isAdmin || wall } ?? false
        var out: [Resident] = []
        for e in people {
            let fingers = list?.persons.first { $0.name == e.entityId }?.fingers ?? []
            if hidden.contains(e.entityId), fingers.isEmpty { continue }
            let owner = account(e), me = user != nil && owner == user?.id
            let name = (e.friendlyName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            out.append(Resident(id: e.entityId, name: name.isEmpty ? e.entityId : name, fingers: fingers, me: me,
                                canEdit: user != nil && (all || me || owner == nil)))
        }
        // removed from Home Assistant, still in the controller: their fingers still open the door
        for p in list?.persons ?? [] where isResident(p.name) && !people.contains(where: { $0.entityId == p.name }) {
            out.append(Resident(id: p.name, name: p.name, fingers: p.fingers, me: false, canEdit: all))
        }
        return out.sorted { a, b in
            if a.me != b.me { return a.me }
            let c = JSCompare.locale(a.name, b.name, locale)
            return c == .orderedSame ? a.id < b.id : c == .orderedAscending
        }
    }

    public struct Guest: Equatable, Sendable, Identifiable {
        public var id: String { name }
        public var name: String
        public var until: Double?
        public var fingers: [StoredFinger]
        public var expired: Bool
    }

    /// The guests by name, expired ones last (the latest first).
    public static func guests(_ list: FingerList?, now: Double, locale: Locale = .current) -> [Guest] {
        (list?.persons ?? []).filter { !isResident($0.name) }
            .map { Guest(name: $0.name, until: $0.until, fingers: $0.fingers, expired: $0.until.map { $0 <= now } ?? false) }
            .enumerated().sorted { x, y in
                let a = x.element, b = y.element
                if a.expired != b.expired { return b.expired }
                if a.expired, a.until != b.until { return (a.until ?? 0) > (b.until ?? 0) }
                let c = JSCompare.locale(a.name, b.name, locale)
                return c == .orderedSame ? x.offset < y.offset : c == .orderedAscending
            }.map(\.element)
    }

    /// How long a guest may open. `date` = until the end of a chosen day.
    public enum Term: String, CaseIterable, Sendable { case tonight, week, date, never }

    /// What is sent as `bis` (Unix seconds, 0 = no end): the last second of the day in the viewer's time zone.
    public static func until(_ term: Term, now: Date, date: Date, calendar: Calendar = .current) -> Int {
        if term == .never { return 0 }
        let day = calendar.startOfDay(for: term == .date ? date : now)
        let last = calendar.date(byAdding: .day, value: term == .week ? 7 : 0, to: day) ?? day
        let end = calendar.date(bySettingHour: 23, minute: 59, second: 59, of: last) ?? last.addingTimeInterval(86_399)
        return Int(end.timeIntervalSince1970)
    }

    // MARK: enrolling

    /// The firmware ends an enrolment after this.
    public static let enrollSeconds = 60

    public struct Enroll: Equatable, Sendable {
        public enum Step: String, Sendable { case start, touch, lift, again, done, failed }
        /// The firmware's reasons; the controller lost its connection; it ended while nobody was looking (`unseen`).
        public enum Reason: String, Sendable { case mismatch, unclear, cancelled, timeout, failed, offline, unseen }

        public var step = Step.start
        public var reason: Reason?
        /// 0–1, how full the circle is
        public var progress = 0.0
        public var ended: Bool { step == .done || step == .failed }

        public init() {}

        init(_ step: Step, _ reason: Reason? = nil, _ progress: Double) {
            self.step = step
            self.reason = reason
            self.progress = progress
        }

        /// The next step from "Anlernen" and "Anlernen Fortschritt" (core `doorEnrollNext`). The result of the enrolment
        /// before it stands for 10 s: an end counts only once this one has run. An end is final, the circle never runs
        /// backwards.
        public func next(_ state: String?, percent: Double?) -> Enroll {
            if ended { return self }
            let running: Step? = switch state {
            case "auflegen": .touch
            case "abheben": .lift
            case "nochmal_auflegen": .again
            default: nil
            }
            if let running {
                let p = percent.map { $0.isFinite ? min(1, max(0, $0 / 100)) : 0 } ?? 0
                // the first touch: a percentage still there belongs to the enrolment before
                return Enroll(running, nil, running == .touch ? 0 : max(progress, p))
            }
            if step == .start { return self }
            switch state {
            case "fertig": return Enroll(.done, nil, 1)
            case "passt_nicht": return Enroll(.failed, .mismatch, progress)
            case "lesefehler": return Enroll(.failed, .unclear, progress)
            case "abgebrochen": return Enroll(.failed, .cancelled, progress)
            case "zeit_abgelaufen": return Enroll(.failed, .timeout, progress)
            case "fehlgeschlagen": return Enroll(.failed, .failed, progress)
            // "bereit" without an end in between: the end came and went while the connection was lost. Whether the
            // finger was stored is in the controller's list (`HomeSession.settleEnroll`)
            case "bereit": return Enroll(.failed, .unseen, progress)
            case nil, "unavailable": return Enroll(.failed, .offline, progress)
            default: return self
            }
        }
    }

    /// Seconds left of the enrolment.
    public static func enrollLeft(since: Date, now: Date) -> Int {
        min(enrollSeconds, max(0, Int((Double(enrollSeconds) - now.timeIntervalSince(since)).rounded(.up))))
    }
}

extension Door {
    /// The controller's own reasons (`error_message` in the firmware, always German); Home Assistant puts its words around them.
    private static let refusals = [
        "Es wird gerade", "gibt es", "Alle Fächer belegt", "Diese Person hat einen anderen Ablauf", "Der Ablauf liegt", "Bitte ",
        "ließ sich nicht", "Der Fingersensor antwortet nicht", "NICHT gelöscht",
    ]
    /// Home Assistant gives these codes also when it could not reach the controller or did not hear from it in time.
    private static let vagueCodes: Set<String> = ["home_assistant_error", "unknown_error", "timeout"]

    /// Was an action surely not carried out (web core `doorRefused`)? Only when the controller gave its reason, or Home
    /// Assistant turned the call away itself (`not_found`, `unauthorized`, …). Any other error says nothing about the
    /// controller: it may have done it.
    public static func refused(_ error: any Error) -> Bool {
        guard HAError.refused(error), let e = error as? HAError else { return false }
        return !vagueCodes.contains(e.code) || refusals.contains { e.message.contains($0) }
    }

    /// The answer to calling off an enrolment that is over already: no finger is being enrolled at the sensor.
    public static func nothingToCancel(_ error: any Error) -> Bool {
        (error as? HAError)?.message.contains("kein Finger angelernt") ?? false
    }
}
