import Foundation
import Testing
@testable import HAPulseKit

@Suite("Door texts")
struct DoorTextTests {
    static let berlin: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }()
    let de = DoorText(Localizer(locale: .de), calendar: berlin)
    let en = DoorText(Localizer(locale: .en), calendar: berlin)
    /// Wed 23 Dec 2026, 18:00 in Berlin
    let now = ISO8601DateFormatter().date(from: "2026-12-23T17:00:00Z")!
    func at(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    @Test func times() {
        #expect(de.when(at("2026-12-23T07:42:00Z"), now: now) == "08:42")
        #expect(de.when(at("2026-12-21T07:42:00Z"), now: now) == "Mo. 08:42")
        #expect(de.when(at("2026-12-12T07:42:00Z"), now: now) == "12. Dez., 08:42")
        #expect(de.day(now, now: now) == "Heute")
        #expect(de.day(at("2026-12-22T22:59:00Z"), now: now) == "Gestern")
        #expect(de.day(at("2026-12-21T12:00:00Z"), now: now) == "Montag, 21. Dezember")
        #expect(de.date(at("2026-12-22T12:00:00Z"), now: now) == "22. Dezember")
        #expect(de.date(at("2027-01-06T12:00:00Z"), now: now) == "6. Januar 2027")
        #expect(de.duration(30) == "30 Sekunden")
        #expect(de.duration(120) == "2 Minuten")
        #expect(en.duration(60) == "1 minute")
    }

    @Test func fingerNamesStayTheSameFingerInEveryLanguage() {
        #expect(en.finger("Zeigefinger rechts") == "Right index finger")
        #expect(en.finger("Pflaster") == "Pflaster")
        #expect(de.fingerWith("Mittelfinger rechts") == "dem rechten Mittelfinger")
        #expect(en.storedFinger(" right  index finger ") == "Zeigefinger rechts")
        #expect(en.storedFinger("Pflaster") == "Pflaster")
    }

    @Test func activityRows() {
        func a(_ kind: Door.EventKind, _ set: (inout Door.Activity) -> Void = { _ in }) -> Door.Activity {
            var x = Door.Activity(at: now.timeIntervalSince1970 * 1000, kind: kind)
            set(&x)
            return x
        }
        let names = ["person.alex": "Alex"]
        #expect(de.row(a(.erkannt) { $0.person = "person.alex"; $0.finger = "Daumen rechts" }, names: names)
            == .init(lead: .person("Alex"), title: "Alex", sub: "Finger · Daumen rechts"))
        #expect(de.row(a(.geoeffnet) { $0.person = "Georg (HAPulse)" }, names: names) == .init(lead: .person("Georg"), title: "Georg", sub: "In HAPulse geöffnet"))
        #expect(de.row(a(.geoeffnet) { $0.person = "Home Assistant" }, names: names) == .init(lead: .app, title: "Geöffnet", sub: "In Home Assistant geöffnet"))
        #expect(de.row(a(.ring), names: names).sub == "Nicht geöffnet")
        #expect(de.row(a(.ring) { $0.openedBy = "" }, names: names).sub == "Geöffnet")
        #expect(de.row(a(.ring) { $0.openedBy = "person.alex" }, names: names).sub == "Geöffnet von Alex")
        #expect(de.row(a(.unbekannt) { $0.count = 3 }, names: names).sub == "3 Versuche")
        #expect(de.row(a(.gesperrt), names: names).sub == "Während der Sperre")
        #expect(de.row(a(.sperre) { $0.seconds = 60 }, names: names).sub == "1 Minute nach 5 falschen Fingern")
        #expect(de.row(a(.abgelaufen) { $0.person = "Putzhilfe" }, names: names).guest)
        let open = de.row(a(.doorOpen) { $0.from = $0.at - 12 * 60_000 }, names: names)
        #expect(open.title == "Tür 12 Minuten offen" && open.sub == "Ab 17:48")
    }

    @Test func enrolment() {
        var e = Door.Enroll()
        e.step = .done
        #expect(de.enroll(e, finger: "Mittelfinger rechts", person: "Jannick", you: true).text == "Du kannst jetzt mit dem rechten Mittelfinger öffnen.")
        #expect(de.enroll(e, finger: "Mittelfinger rechts", person: "Oma", you: false).text == "Oma kann jetzt mit dem rechten Mittelfinger öffnen.")
        e.step = .failed
        e.reason = .timeout
        #expect(de.enroll(e, finger: "", person: "", you: true).title == "Zeit abgelaufen")
    }
}
