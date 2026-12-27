import Foundation

/// The words of the front door's row, page and windows (web `doorText.ts`, `DoorActivityList.tsx`, the head of
/// `pages/Door.tsx`): times, finger names, the lines of the activity, the line above the state, the steps of enrolling.
public struct DoorText: Sendable {
    public let l: Localizer
    public let locale: Locale
    let calendar: Calendar

    public init(_ l: Localizer, calendar: Calendar = .current) {
        self.l = l
        self.locale = Locale(identifier: l.locale.rawValue)
        self.calendar = calendar
    }

    // MARK: times

    private var base: Date.FormatStyle { Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone) }

    public func time(_ date: Date) -> String {
        date.formatted(base.hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits))
    }

    /// "08:42" today, "Mo. 08:42" within a week, "12. Dez., 08:42" before that.
    public func when(_ date: Date, now: Date) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return time(date) }
        let style = now.timeIntervalSince(date) < 6 * 86_400 ? base.weekday(.abbreviated) : base.day().month(.abbreviated)
        return date.formatted(style.hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits))
    }

    /// "Heute", "Gestern", "Montag, 21. Dezember"
    public func day(_ date: Date, now: Date) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return l.t("door.act.today") }
        if let y = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: y) { return l.t("door.act.yesterday") }
        return date.formatted(base.weekday(.wide).day().month(.wide))
    }

    /// "22. Dezember", with the year when it is not this one.
    public func date(_ date: Date, now: Date) -> String {
        let style = base.day().month(.wide)
        return date.formatted(calendar.isDate(date, equalTo: now, toGranularity: .year) ? style : style.year())
    }

    static func date(ms: Double) -> Date { Date(timeIntervalSince1970: ms / 1000) }

    // MARK: fingers

    /// "Heute, 08:46": when the still picture was taken.
    public func picture(_ date: Date, now: Date) -> String { "\(day(date, now: now)), \(time(date))" }

    /// "Heute, 17:00", "Mo. 08:42", "Noch nicht": when a finger opened last.
    public func use(_ use: Door.FingerUse, now: Date) -> String {
        switch use {
        case .at(let date):
            let yesterday = calendar.date(byAdding: .day, value: -1, to: now).map { calendar.isDate(date, inSameDayAs: $0) } ?? false
            return yesterday || calendar.isDate(date, inSameDayAs: now) ? picture(date, now: now) : when(date, now: now)
        case .notYet: return l.t("door.fp.usedNotYet")
        case .notLately: return l.t("door.fp.usedNotLately")
        }
    }

    /// A stored label in the app's language; a name somebody wrote stays.
    public func finger(_ label: String) -> String {
        Door.fingerKey(label).map { l.t("door.fingerName.\($0)") } ?? label
    }

    /// "dem rechten Zeigefinger", for "… öffnen mit …".
    public func fingerWith(_ label: String) -> String {
        Door.fingerKey(label).map { l.t("door.fingerWith.\($0)") } ?? label
    }

    /// A typed name as the controller stores it: one of the usual names in the app's language stays that finger in
    /// every language.
    public func storedFinger(_ name: String) -> String {
        let n = Door.tidyName(name)
        for f in Door.Finger.allCases {
            for h in Door.Hand.allCases {
                let stored = Door.stored(f, h)
                if finger(stored).compare(n, options: .caseInsensitive) == .orderedSame { return stored }
            }
        }
        return n
    }

    public func count(_ n: Int) -> String {
        n == 0 ? l.t("door.fp.none") : l.t("door.fp.count", ["count": .number(Double(n))])
    }

    public func enrolled(_ f: Door.StoredFinger, now: Date) -> String {
        if !f.print { return l.t("door.fp.noPrint") }
        return f.enrolledAt.map { l.t("door.fp.enrolledOn", ["date": .text(date(Self.date(ms: $0), now: now))]) } ?? l.t("door.fp.enrolled")
    }

    public func until(_ g: Door.Guest, now: Date) -> String {
        guard let until = g.until else { return l.t("door.guest.forever") }
        return l.t(g.expired ? "door.guest.expiredOn" : "door.guest.until", ["date": .text(date(Self.date(ms: until), now: now))])
    }

    public func problem(_ p: Door.NameProblem) -> String? { p == .empty ? nil : l.t("door.name.\(p.rawValue)") }

    // MARK: activity

    public struct Row: Equatable, Sendable {
        public enum Lead: Equatable, Sendable {
            /// a person's initial
            case person(String)
            case ring, wrongFinger, lockout, app, door
        }

        public var lead: Lead
        public var title: String
        public var sub = ""
        public var guest = false
    }

    /// "30 Sekunden", "2 Minuten"
    public func duration(_ seconds: Int) -> String {
        let s = max(1, seconds)
        let inMinutes = s >= 60
        let n = inMinutes ? Int((Double(s) / 60).rounded(.toNearestOrAwayFromZero)) : s
        let units: Set<Duration.UnitsFormatStyle.Unit> = inMinutes ? [.minutes] : [.seconds]
        return Duration.seconds(inMinutes ? n * 60 : n).formatted(Duration.UnitsFormatStyle(allowedUnits: units, width: .wide).locale(locale))
    }

    /// `names`: the residents' current names (`HomeSession.personNames`).
    public func row(_ a: Door.Activity, names: [String: String]) -> Row {
        let person = a.person.map { Door.personName($0, names) } ?? ""
        let finger = a.finger.flatMap { $0.isEmpty ? nil : self.finger($0) }
        switch a.kind {
        case .ring:
            let by = a.openedBy.map { Door.personName($0, names) }
            return Row(lead: .ring, title: l.t("door.act.ring"),
                       sub: by == nil ? l.t("door.act.ringNotOpened") : by == "" ? l.t("door.act.ringOpened") : l.t("door.act.ringOpenedBy", ["name": .text(by ?? "")]))
        case .erkannt:
            return Row(lead: .person(person), title: person,
                       sub: finger.map { l.t("door.act.fingerWith", ["finger": .text($0)]) } ?? l.t("door.act.finger"))
        case .geoeffnet:
            let source = Door.splitSource(a.person ?? "")
            guard let name = source.name.map({ Door.personName($0, names) }) else {
                return Row(lead: .app, title: l.t("door.act.opened"),
                           sub: source.via.map { l.t("door.act.openedIn", ["app": .text($0)]) } ?? l.t("door.act.openedUnknown"))
            }
            return Row(lead: .person(name), title: name, sub: source.via.map { l.t("door.act.openedIn", ["app": .text($0)]) } ?? l.t("door.act.opened"))
        case .openedUnknown:
            return Row(lead: .door, title: l.t("door.act.opened"), sub: l.t("door.act.openedUnknown"))
        case .unbekannt, .ohneName, .gesperrt:
            let n = a.count ?? 1
            return Row(lead: .wrongFinger, title: l.t("door.act.wrongFinger"),
                       sub: n > 1 || a.kind == .unbekannt ? l.t("door.act.tries", ["count": .number(Double(n))])
                           : l.t(a.kind == .gesperrt ? "door.act.duringLockout" : "door.act.noName"))
        case .abgelaufen: return Row(lead: .person(person), title: person, sub: l.t("door.act.expired"), guest: true)
        case .ohneUhrzeit: return Row(lead: .person(person), title: person, sub: l.t("door.act.noClock"), guest: true)
        case .sperre:
            return Row(lead: .lockout, title: l.t("door.act.lockout"), sub: l.t("door.act.lockoutFor", ["time": .text(duration(a.seconds ?? 30))]))
        case .doorOpen:
            let minutes = a.from.map { Int((a.at - $0) / 1000) } ?? 0
            return Row(lead: .door, title: l.t("door.act.leftOpen", ["time": .text(duration(minutes))]),
                       sub: a.from.map { l.t("door.act.leftOpenFrom", ["time": .text(time(Self.date(ms: $0)))]) } ?? "")
        case .sperreAufgehoben, .angelernt, .geloescht:
            return Row(lead: .door, title: l.t("door.act.opened"))
        }
    }

    /// The rows by day, newest first; the days keep the rows' order.
    public func days(_ rows: [Door.Activity], now: Date) -> [(title: String, rows: [Door.Activity])] {
        var out: [(title: String, rows: [Door.Activity])] = []
        for r in rows {
            let title = day(r.date, now: now)
            if out.last?.title == title { out[out.count - 1].rows.append(r) } else { out.append((title, [r])) }
        }
        return out
    }

    // MARK: the line above the state

    /// Who opened, since when it stands open, when it was last connected; nil = nothing to say.
    /// - Parameter mine: this device has just opened it
    public func kicker(_ view: Door.View, lock: HAEntity?, contact: HAEntity?, lastOpened: HAEntity?, newest: Door.Activity?,
                       mine: Bool, names: [String: String], now: Date) -> String? {
        func name(_ source: String?) -> String? {
            source.flatMap { Door.splitSource($0).name }.map { Door.personName($0, names) }
        }
        func at(_ ms: Int64) -> Date { Self.date(ms: Double(ms)) }
        switch view {
        case .buzzing:
            guard let lock else { return nil }
            let time = I18nArg.text(when(at(lock.lastChangedMs), now: now))
            if mine { return l.t("door.openedByYou", ["time": time]) }
            // "Zuletzt geöffnet" of this opening, not of the one before
            if let lastOpened, abs(lastOpened.lastUpdatedMs - lock.lastChangedMs) < 5_000, let who = name(Door.lastOpened(lastOpened)) {
                return l.t("door.openedByName", ["name": .text(who), "time": time])
            }
            return l.t("door.openedAt", ["time": time])
        case .offline:
            return lock.map { l.t("door.lastSeen", ["time": .text(when(at($0.lastChangedMs), now: now))]) }
        case .open:
            guard let contact else { return nil }
            let since = at(contact.lastChangedMs), time = I18nArg.text(when(since, now: now))
            // who opened just before the door moved
            if let newest, let who = name(newest.person), since.timeIntervalSince(newest.date) > -5, since.timeIntervalSince(newest.date) < 60 {
                return l.t("door.sinceBy", ["time": time, "name": .text(who)])
            }
            return l.t("door.since", ["time": time])
        case .locked, .unknown:
            guard let newest else { return nil }
            let time = I18nArg.text(when(newest.date, now: now))
            return name(newest.person).map { l.t("door.lastOpened", ["time": time, "name": .text($0)]) } ?? l.t("door.lastOpenedAt", ["time": time])
        }
    }

    // MARK: enrolling

    /// - Parameters:
    ///   - you: the finger is the signed-in person's own
    public func enroll(_ e: Door.Enroll, finger: String, person: String, you: Bool) -> (title: String, text: String) {
        switch e.step {
        case .start: return (l.t("door.enroll.start"), l.t("door.enroll.startSub"))
        case .touch: return (l.t("door.enroll.touch"), l.t("door.enroll.touchSub"))
        case .lift, .again: return (l.t("door.enroll.again"), l.t("door.enroll.againSub"))
        case .done:
            let with = I18nArg.text(fingerWith(finger))
            return (l.t("door.enroll.done"), you ? l.t("door.enroll.doneYou", ["finger": with]) : l.t("door.enroll.doneOther", ["name": .text(person), "finger": with]))
        case .failed:
            if e.reason == .timeout { return (l.t("door.enroll.timeout"), l.t("door.enroll.timeoutSub")) }
            let key = switch e.reason {
            case .mismatch: "mismatch"
            case .unclear: "unclear"
            case .cancelled: "cancelled"
            case .offline: "offline"
            default: "error" // `unseen` never stands here: the list decides
            }
            return (l.t("door.enroll.failed"), l.t("door.enroll.\(key)"))
        }
    }
}
