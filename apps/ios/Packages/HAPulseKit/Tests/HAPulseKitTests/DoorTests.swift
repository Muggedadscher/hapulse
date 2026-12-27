import Foundation
import Testing
@testable import HAPulseKit

/// The front-door controller against the web (`Fixtures/door.json`, core `doorController.ts` and `doorFingers.ts`).
@Suite struct DoorTests {
    let g: JSONValue
    let en = Locale(identifier: "en")

    init() throws { g = try Golden.load("door", as: JSONValue.self) }

    private func cases(_ key: String, atLeast n: Int) throws -> [JSONValue] {
        let c = try #require(g[key]?.array)
        #expect(c.count >= n, "\(key)")
        return c
    }

    private static func entity(_ v: JSONValue?) -> HAEntity? {
        v.flatMap { $0 == .null ? nil : SecurityTests.entity($0) }
    }

    private static func num(_ v: JSONValue?) -> Double? { v?.number }

    @Test func findsTheController() throws {
        var seen = 0
        for (i, c) in try cases("find", atLeast: 100).enumerated() {
            let r = try #require(c["registries"])
            let reg = Registries(areas: .array([]), devices: r["devices"] ?? .null, entities: r["entities"] ?? .null)
            let got = Door.find(reg, locale: en), want = c["found"]?.array ?? []
            #expect(got.count == want.count, "case \(i)")
            for (a, w) in zip(got, want) {
                seen += 1
                func s(_ k: String) -> String? { w[k]?.string }
                #expect(a.deviceId == s("deviceId") && a.name == s("name") && a.lock == s("lock") && a.enroll == s("enroll")
                    && a.lastOpened == s("lastOpened"), "case \(i)")
                #expect(a.enrollProgress == s("enrollProgress") && a.lockout == s("lockout") && a.lockoutUntil == s("lockoutUntil")
                    && a.brightness == s("brightness") && a.fingerCount == s("fingerCount") && a.button == s("button"), "case \(i)")
                #expect(a.uptime == s("uptime") && a.ip == s("ip") && a.restart == s("restart") && a.health == s("health")
                    && a.firmware == s("firmware"), "case \(i)")
            }
        }
        #expect(seen > 10)
    }

    @Test func namesAndSources() throws {
        for c in try cases("stems", atLeast: 50) {
            let got = Door.serviceStem(name: c["name"]?.string ?? "", services: SecurityTests.ids(c["services"]), controllers: Int(c["controllers"]?.number ?? 1))
            #expect(got == c["stem"]?.string, "\(c)")
        }
        for c in try cases("sources", atLeast: 5) {
            #expect(Door.openSource(c["name"]?.string ?? "") == c["source"]?.string, "\(c)")
        }
        for c in try cases("splits", atLeast: 5) {
            let got = Door.splitSource(c["source"]?.string ?? "")
            #expect(got.name == c["split"]?["name"]?.string && got.via == c["split"]?["via"]?.string, "\(c)")
        }
    }

    @Test func stateOfTheDoor() throws {
        for c in try cases("states", atLeast: 300) {
            let ago = Int64(c["ago"]?.number ?? 0)
            func e(_ k: String, _ id: String) -> HAEntity? {
                c[k]?.string.map { HAEntity(entityId: id, state: $0, attributes: [:], context: [:], lastChangedMs: 1_000_000 - ago, lastUpdatedMs: 0) }
            }
            let lock = e("lock", "lock.x"), contact = e("contact", "binary_sensor.x")
            #expect(Door.lockState(lock).rawValue == c["state"]?.string, "\(c)")
            #expect(Door.view(lock, contact).rawValue == c["view"]?.string, "\(c)")
            #expect(Door.contactState(contact)?.rawValue == c["contactState"]?.string, "\(c)")
            let total = Door.buzzTime(contact)
            #expect(Double(total) == c["total"]?.number, "\(c)")
            #expect(Double(Door.buzzLeft(lock, now: 1_000_000, total: total)) == c["left"]?.number, "\(c)")
        }
        func e(_ state: String?) -> HAEntity? {
            state.map { HAEntity(entityId: "sensor.x", state: $0, attributes: [:], context: [:], lastChangedMs: 0, lastUpdatedMs: 0) }
        }
        for c in try cases("health", atLeast: 5) {
            let h = Door.health(e(c["state"]?.string)), w = c["health"]
            #expect(h.ok == w?["ok"]?.bool && h.sensor == w?["sensor"]?.bool && h.button == w?["button"]?.bool && h.buzzer == w?["buzzer"]?.bool, "\(c)")
        }
        for c in try cases("lockouts", atLeast: 10) {
            let got = Door.lockout(e(c["state"]?.string), until: e(c["until"]?.string))
            #expect(got.locked == c["result"]?["locked"]?.bool && got.until.map(Double.init) == c["result"]?["until"]?.number, "\(c)")
        }
    }

    private static func same(_ a: Door.Activity, _ w: JSONValue?, at: Bool = true) -> Bool {
        (!at || abs(a.at - (w?["at"]?.number ?? 0)) < 0.01) && a.kind.rawValue == w?["kind"]?.string && a.person == w?["person"]?.string
            && a.finger == w?["finger"]?.string && a.slot.map(Double.init) == num(w?["slot"]) && a.seconds.map(Double.init) == num(w?["seconds"])
            && a.count.map(Double.init) == num(w?["count"]) && a.openedBy == w?["openedBy"]?.string
            && (a.from == nil) == (num(w?["from"]) == nil) && abs((a.from ?? 0) - (num(w?["from"]) ?? 0)) < 0.01
    }

    @Test func activityLikeTheWeb() throws {
        for c in try cases("messages", atLeast: 50) {
            let got = Door.parse(line: c["message"]?.string ?? ""), want = c["event"]
            if want == nil || want == .null { #expect(got == nil, "\(c)"); continue }
            #expect(got.map { Self.same($0, want, at: false) } ?? false, "\(c) \(String(describing: got))")
        }
        var rows = 0
        for (i, c) in try cases("activity", atLeast: 100).enumerated() {
            let ringRows = (c["rings"]?.array ?? []).compactMap(\.number)
            let got = Door.activity(lockRows: c["lockRows"], rings: ringRows, lastOpenedRows: c["lastOpenedRows"], contactRows: c["contactRows"],
                                    since: c["since"]?.number)
            let want = c["items"]?.array ?? []
            #expect(got.fromAutomation == c["fromAutomation"]?.bool, "case \(i)")
            #expect(got.items.count == want.count && zip(got.items, want).allSatisfy { Self.same($0, $1) }, "case \(i)")
            let grouped = Door.grouped(got.items), w = c["rows"]?.array ?? []
            rows += w.count
            #expect(grouped.count == w.count && zip(grouped, w).allSatisfy { Self.same($0, $1) }, "case \(i) rows")
            for (key, f) in [("opened", Door.ActivityFilter.opened), ("ringRows", .rings)] {
                #expect(Double(grouped.filter { Door.matches($0, f) }.count) == c[key]?.number, "case \(i) \(key)")
            }
        }
        #expect(rows > 200)
    }

    @Test func whenAFingerOpenedLast() {
        let now = Date(timeIntervalSince1970: 1_790_000_000), day = 86_400.0
        func rows(_ lines: [(days: Double, text: String)]) -> JSONValue {
            .array(lines.map { .object(["when": .number(now.timeIntervalSince1970 - $0.days * day), "message": .string($0.text)]) })
        }
        func use(_ name: String, enrolled: Double?, fingers: [String] = ["Daumen rechts", "Zeigefinger rechts"], _ lines: [(days: Double, text: String)]) -> Door.FingerUse? {
            let f = Door.StoredFinger(name: name, slot: 1, enrolledAt: enrolled.map { (now.timeIntervalSince1970 - $0 * day) * 1000 }, print: true)
            return Door.use(of: f, person: "Alice", fingers: fingers, in: Door.fingerLog(rows(lines)), now: now)
        }
        let old = (days: 9.5, text: "Sperre aufgehoben")
        let thumb = (days: 2.0, text: "mit Finger geöffnet: Alice · Daumen rechts")
        #expect(use("Daumen rechts", enrolled: 30, [old, (3, thumb.text), thumb]) == .at(now.addingTimeInterval(-2 * day)))
        #expect(use("Zeigefinger rechts", enrolled: 30, [old, thumb]) == .notLately)
        #expect(use("Zeigefinger rechts", enrolled: nil, [old, thumb]) == .notLately)
        #expect(use("Zeigefinger rechts", enrolled: 3, [old, thumb]) == .notYet)
        // the lines do not reach back far enough (the automation is new), or there are none
        #expect(use("Zeigefinger rechts", enrolled: 30, [thumb]) == nil)
        #expect(use("Zeigefinger rechts", enrolled: 30, []) == nil)
        // the line of its own enrolment is far enough
        #expect(use("Zeigefinger rechts", enrolled: 3, [(3, "Finger angelernt: Alice · Zeigefinger rechts"), thumb]) == .notYet)
        // the same name before it was enrolled again, another person, a wrong moment
        #expect(use("Daumen rechts", enrolled: 1, [old, thumb]) == .notYet)
        #expect(use("Daumen rechts", enrolled: 30, [old, (2, "mit Finger geöffnet: Bob · Daumen rechts")]) == .notLately)
        #expect(use("Daumen rechts", enrolled: 30, [old, (2, "Finger während der Sperre: Alice")]) == .notLately)
        // one of the fingers was renamed since: which one cannot be told
        #expect(use("Zeigefinger rechts", enrolled: 30, fingers: ["Rechter Daumen", "Zeigefinger rechts"], [old, thumb]) == nil)
    }

    @Test func theAutomationWordForWord() throws {
        let a = try #require(g["automation"])
        #expect(Door.logAutomationId("haustür-1") == a["id"]?.string)
        let c = Door.Controller(deviceId: "d", name: "Haustür", lock: "lock.haustuer", enroll: "", lastOpened: "")
        #expect(Door.logAutomation(c, stem: "haustuer") == a["config"])
    }

    @Test func fingerNames() throws {
        for c in try cases("labels", atLeast: 10) {
            let f = try #require(Door.Finger(rawValue: c["finger"]?.string ?? "")), h = try #require(Door.Hand(rawValue: c["hand"]?.string ?? ""))
            #expect(Door.stored(f, h) == c["stored"]?.string)
        }
        for c in try cases("keys", atLeast: 10) { #expect(Door.fingerKey(c["label"]?.string ?? "") == c["key"]?.string, "\(c)") }
        for c in try cases("problems", atLeast: 15) {
            let name = c["name"]?.string ?? ""
            #expect(Door.tidyName(name) == c["tidy"]?.string, "\(c)")
            #expect(Door.nameProblem(name, taken: ["Oma Ruth", "Ümit"], guest: c["guest"]?.bool ?? false)?.rawValue == c["problem"]?.string, "\(c)")
        }
    }

    private static func fingers(_ a: [Door.StoredFinger], _ w: JSONValue?) -> Bool {
        let want = w?.array ?? []
        return a.count == want.count && zip(a, want).allSatisfy {
            $0.name == $1["name"]?.string && Double($0.slot) == $1["slot"]?.number && $0.enrolledAt == $1["enrolledAt"]?.number && $0.print == $1["print"]?.bool
        }
    }

    @Test func peopleAndGuests() throws {
        let now = Double(try #require(ISO8601.parse(g["now"]?.string ?? "2026-06-15T09:41:00Z")).timeIntervalSince1970 * 1000)
        for (i, c) in try cases("homes", atLeast: 100).enumerated() {
            let parts = c["parts"]?.array ?? [], w = c["list"]
            // no list yet: the people stand there without fingers
            let known = w != .null
            let list = Door.merge(parts.compactMap { Door.part($0)?.list })
            if known {
            #expect(Double(list.slots) == w?["slots"]?.number && Double(list.used) == w?["used"]?.number, "home \(i)")
            #expect(list.unnamed.map(Double.init) == (w?["unnamed"]?.array ?? []).compactMap(\.number), "home \(i)")
            let ps = w?["persons"]?.array ?? []
            #expect(list.persons.count == ps.count && zip(list.persons, ps).allSatisfy {
                $0.name == $1["name"]?.string && $0.until == $1["until"]?.number && Self.fingers($0.fingers, $1["fingers"])
            }, "home \(i)")
            }
            let user = c["user"].flatMap { $0 == .null ? nil : HAUser(id: $0["id"]?.string ?? "", name: "", isAdmin: $0["is_admin"]?.bool ?? false, isOwner: false) }
            let residents = Door.residents(known ? list : nil, persons: (c["persons"]?.array ?? []).map(SecurityTests.entity), hidden: Set(SecurityTests.ids(c["hidden"])),
                                           user: user, locale: en)
            let wr = c["residents"]?.array ?? []
            #expect(residents.map(\.id) == wr.compactMap { ($0["entityId"] ?? $0["id"])?.string }, "home \(i)")
            #expect(residents.count == wr.count && zip(residents, wr).allSatisfy {
                $0.name == $1["name"]?.string && $0.me == $1["me"]?.bool && $0.canEdit == $1["canEdit"]?.bool && Self.fingers($0.fingers, $1["fingers"])
            }, "home \(i) \(residents) \(wr)")
            let guests = Door.guests(known ? list : nil, now: now, locale: en), wg = c["guests"]?.array ?? []
            #expect(guests.map(\.name) == wg.compactMap { $0["name"]?.string }, "home \(i)")
            #expect(guests.count == wg.count && zip(guests, wg).allSatisfy {
                $0.until == $1["until"]?.number && $0.expired == $1["expired"]?.bool && Self.fingers($0.fingers, $1["fingers"])
            }, "home \(i)")
        }
    }

    @Test func termsAndEnrolling() throws {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try #require(TimeZone(identifier: "UTC"))
        func date(_ v: JSONValue?) -> Date { Date(timeIntervalSince1970: (v?.number ?? 0) / 1000) }
        for c in try cases("terms", atLeast: 8) {
            let term = try #require(Door.Term(rawValue: c["term"]?.string ?? ""))
            #expect(Double(Door.until(term, now: date(c["at"]), date: date(c["date"]), calendar: utc)) == c["until"]?.number, "\(c)")
        }
        // a day of 23 or 25 hours still ends at 23:59:59
        var berlin = utc
        berlin.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        for day in ["2027-03-28T08:00:00Z", "2027-10-31T08:00:00Z"] {
            let at = try #require(ISO8601.parse(day))
            let end = Date(timeIntervalSince1970: Double(Door.until(.tonight, now: at, date: at, calendar: berlin)))
            #expect(berlin.dateComponents([.hour, .minute, .second], from: end) == DateComponents(hour: 23, minute: 59, second: 59))
            #expect(berlin.isDate(end, inSameDayAs: at))
        }
        for (i, run) in try cases("enrolls", atLeast: 100).enumerated() {
            var e = Door.Enroll()
            for (k, s) in (run.array ?? []).enumerated() {
                e = e.next(s["state"]?.string, percent: s["percent"]?.number)
                #expect(e.step.rawValue == s["step"]?.string && e.reason?.rawValue == s["reason"]?.string
                    && abs(e.progress - (s["progress"]?.number ?? 0)) < 1e-9, "run \(i).\(k)")
            }
        }
        let t = Date(timeIntervalSince1970: 1000)
        #expect(Door.enrollLeft(since: t, now: t.addingTimeInterval(-3)) == 60)
        #expect(Door.enrollLeft(since: t, now: t.addingTimeInterval(18.2)) == 42)
        #expect(Door.enrollLeft(since: t, now: t.addingTimeInterval(99)) == 0)
    }
}
