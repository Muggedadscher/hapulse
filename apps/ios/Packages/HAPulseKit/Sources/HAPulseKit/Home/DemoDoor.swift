import Foundation

/// The front-door controller of the demo home ("Gartentor"), the web's `doorDemo.ts` plus a door contact, fingers and
/// guests: the sign-in demo always has it, screenshots and UI tests ask for it (`-hp-door`).
public struct DemoDoor: Sendable {
    /// How the demo door behaves (`-hp-door …`).
    public enum Scene: String, Sendable {
        /// everything in order
        case on
        /// the door has stood open for a quarter of an hour
        case open
        /// the finger sensor is locked after wrong fingers
        case locked
        /// the controller has no connection
        case offline
        /// an enrolment waits for the finger / the first one fails on the second touch / runs into the time limit
        case waiting, mismatch, timeout
        /// no activity automation, no door contact chosen: as right after the installation
        case bare
    }

    static let stem = "garden_gate"
    static let actions = ["finger_anlernen", "anlernen_abbrechen", "finger_loeschen", "person_loeschen", "finger_umbenennen", "person_umbenennen",
                          "person_ablauf", "finger_loeschen_fach", "sperre_aufheben", "licht_probe", "tuer_oeffnen", "finger_liste"]
    static let device = "dev_gate_controller"
    static let contactDevice = "dev_gate_contact"

    enum ID {
        static let lock = "lock.garden_gate"
        static let enroll = "sensor.garden_gate_anlernen"
        static let progress = "sensor.garden_gate_anlernen_fortschritt"
        static let lastOpened = "sensor.garden_gate_zuletzt_geoeffnet"
        static let lockout = "binary_sensor.garden_gate_fingersperre"
        static let lockoutUntil = "sensor.garden_gate_fingersperre_bis"
        static let brightness = "number.garden_gate_helligkeit"
        static let count = "sensor.garden_gate_anzahl_finger"
        static let button = "event.garden_gate_klingeltaster"
        static let uptime = "sensor.garden_gate_laufzeit"
        static let ip = "sensor.garden_gate_ip_adresse"
        static let restart = "button.garden_gate_neustart"
        static let health = "sensor.garden_gate_zustand"
        static let log = "automation.garden_gate_verlauf_fur_hapulse"
        static let contact = "binary_sensor.garden_gate_contact"
        static let battery = "sensor.garden_gate_contact_battery"
        /// what the controller itself sends (all but the automation and the contact)
        static let own = [lock, enroll, progress, lastOpened, lockout, lockoutUntil, brightness, count, button, uptime, ip, restart, health]
    }

    struct Names {
        var gate: String, contact: String, grandma: String, painter: String
        init(_ locale: AppLocale) {
            (gate, contact, grandma, painter) = switch locale {
            case .de: ("Gartentor", "Gartentor Kontakt", "Oma Ruth", "Maler Weber")
            case .es: ("Puerta del jardín", "Contacto de la puerta del jardín", "Abuela Ruth", "Pintor Weber")
            case .fr: ("Portail du jardin", "Contact du portail", "Mamie Ruth", "Peintre Weber")
            case .it: ("Cancello del giardino", "Contatto del cancello", "Nonna Ruth", "Imbianchino Weber")
            case .pt: ("Portão do jardim", "Contacto do portão", "Avó Ruth", "Pintor Weber")
            case .sv: ("Trädgårdsgrind", "Grindkontakt", "Mormor Ruth", "Målare Weber")
            default: ("Garden Gate", "Garden Gate Contact", "Grandma Ruth", "Painter Weber")
            }
        }
    }

    struct Finger: Sendable { var name: String, slot: Int, at: Date }
    struct Person: Sendable { var name: String, until: Int, fingers: [Finger] }

    let scene: Scene
    var persons: [Person]
    /// the automation's lines, newest last
    var lines: [(at: Date, text: String)] = []
    var contactRows: [(at: Date, state: String)] = []
    /// an enrolment under way (its number), nil = none
    var enrolling: Int?
    var runs = 0
    /// how fast the demo's steps follow (tests)
    var pace = 1.0

    init(_ scene: Scene, names: Names, now: Date) {
        self.scene = scene
        func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
        let day = 1440.0
        persons = [
            Person(name: "person.alice", until: 0, fingers: [
                Finger(name: Door.stored(.thumb, .right), slot: 0, at: ago(9 * day)), Finger(name: Door.stored(.index, .right), slot: 1, at: ago(9 * day))]),
            Person(name: "person.bob", until: 0, fingers: [
                Finger(name: Door.stored(.index, .right), slot: 2, at: ago(8 * day)), Finger(name: Door.stored(.thumb, .right), slot: 3, at: ago(8 * day)),
                Finger(name: Door.stored(.index, .left), slot: 4, at: ago(3 * day))]),
            Person(name: names.grandma, until: Door.until(.date, now: now, date: now.addingTimeInterval(14 * 86_400)),
                   fingers: [Finger(name: Door.stored(.index, .right), slot: 5, at: ago(1800))]),
            Person(name: names.painter, until: Door.until(.date, now: now, date: now.addingTimeInterval(-3 * 86_400)),
                   fingers: [Finger(name: Door.stored(.thumb, .right), slot: 6, at: ago(12 * day))]),
        ]
        guard scene != .bare else { return }
        let index = Door.stored(.index, .right), thumb = Door.stored(.thumb, .right)
        lines = [
            (ago(9.5 * day), Self.line(.geoeffnet, "Home Assistant")), (ago(3000), Self.line(.geoeffnet, "Home Assistant")), (ago(2640), Self.line(.erkannt, "Bob", thumb)),
            (ago(1800), Self.line(.angelernt, names.grandma, index)), (ago(1320), Self.line(.erkannt, names.grandma, index)),
            (ago(1201), Self.line(.unbekannt)), (ago(1200), Self.line(.unbekannt)), (ago(180), Self.line(.erkannt, "Alice", thumb)),
            (ago(52), Self.line(.geoeffnet, Door.openSource("Alice"))), (ago(42), Self.line(.erkannt, "Bob", index)),
        ]
        contactRows = [(ago(1506), "on"), (ago(1500), "off")]
        switch scene {
        case .open: contactRows.append((ago(16), "on"))
        case .locked:
            for s in 0..<5 { lines.append((ago(2 - Double(s) / 10), Self.line(.unbekannt))) }
            lines.append((ago(1.4), Self.line(.sperre, seconds: 240)))
        default: break
        }
    }

    static func line(_ kind: Door.EventKind, _ person: String = "", _ finger: String = "", seconds: Int = 0) -> String {
        (kind.line ?? "").replacingOccurrences(of: " · {f}", with: finger.isEmpty ? "" : " · \(finger)")
            .replacingOccurrences(of: "{p}", with: person).replacingOccurrences(of: "{s}", with: String(seconds))
    }

    // MARK: what the actions do

    /// The first free slot of the sensor.
    var freeSlot: Int {
        let used = Set(persons.flatMap(\.fingers).map(\.slot))
        return (0..<200).first { !used.contains($0) } ?? 199
    }

    var fingerCount: Int { persons.reduce(0) { $0 + $1.fingers.count } }

    /// `finger_liste`
    var list: JSONValue {
        .object([
            "faecher": 200, "frei": .number(Double(200 - fingerCount)), "finger_gesamt": .number(Double(fingerCount)), "teil": 1, "teile": 1,
            "personen": .array(persons.map { p in
                .object(["name": .string(p.name), "bis": .number(Double(p.until)), "finger": .array(p.fingers.map { f in
                    .object(["name": .string(f.name), "fach": .number(Double(f.slot)), "abdruck": true,
                             "angelernt": .number(f.at.timeIntervalSince1970.rounded())])
                })])
            }),
            "ohne_name": .array([]),
        ])
    }

    /// Changes to the list; the reason when the controller refuses one, in its own words.
    mutating func change(_ action: String, _ d: JSONObject) -> String? {
        if enrolling != nil { return "Es wird gerade ein Finger angelernt" }
        let name = d["person"]?.string ?? "", finger = d["finger"]?.string ?? "", new = d["neu"]?.string ?? ""
        guard let i = persons.firstIndex(where: { Door.sameName($0.name, name) }) else { return "Diese Person gibt es nicht" }
        switch action {
        case "person_loeschen": persons.remove(at: i)
        case "person_ablauf": persons[i].until = Int(d["bis"]?.number ?? 0)
        case "person_umbenennen":
            if persons.indices.contains(where: { $0 != i && Door.sameName(persons[$0].name, new) }) { return "Den Namen gibt es schon" }
            persons[i].name = new
        case "finger_loeschen", "finger_umbenennen":
            guard let k = persons[i].fingers.firstIndex(where: { Door.sameName($0.name, finger) }) else { return "Diesen Finger gibt es nicht" }
            if action == "finger_loeschen" {
                persons[i].fingers.remove(at: k)
                if persons[i].fingers.isEmpty { persons.remove(at: i) }
            } else {
                if persons[i].fingers.indices.contains(where: { $0 != k && Door.sameName(persons[i].fingers[$0].name, new) }) { return "Den Namen gibt es schon" }
                persons[i].fingers[k].name = new
            }
        default: return "Unbekannte Aktion"
        }
        return nil
    }

    mutating func add(_ d: JSONObject, now: Date) {
        let name = d["person"]?.string ?? "", finger = d["finger"]?.string ?? ""
        let i = persons.firstIndex { Door.sameName($0.name, name) } ?? {
            persons.append(Person(name: name, until: 0, fingers: []))
            return persons.count - 1
        }()
        persons[i].until = Int(d["bis"]?.number ?? 0)
        let f = Finger(name: finger.isEmpty ? "Finger \(persons[i].fingers.count + 1)" : finger, slot: freeSlot, at: now)
        persons[i].fingers.append(f)
    }

    /// An enrolment's states with the seconds before each: put on, lift, put on again, lift, done, and ready again.
    func steps() -> [(wait: Double, state: String, percent: Double)] {
        switch scene {
        case .waiting: [(0.3, "auflegen", 0), (1, "abheben", 50), (0.6, "nochmal_auflegen", 50), (58, "zeit_abgelaufen", 50), (10, "bereit", 0)]
        case .mismatch where runs == 1: [(0.3, "auflegen", 0), (1, "abheben", 50), (0.6, "nochmal_auflegen", 50), (1, "passt_nicht", 50), (10, "bereit", 0)]
        case .timeout: [(0.3, "auflegen", 0), (2, "zeit_abgelaufen", 0), (10, "bereit", 0)]
        default: [(0.3, "auflegen", 0), (2.5, "abheben", 50), (1.5, "nochmal_auflegen", 50), (2, "abheben", 100), (0.4, "fertig", 100), (10, "bereit", 0)]
        }
    }
}

extension DemoHome {
    /// The demo home with the front-door controller, its contact and its activity automation. The states keep their
    /// distance to the real start (`now`), not to the demo's fixed day: "seit 08:42" is a time of today.
    public func withDoor(_ scene: DemoDoor.Scene = .on, locale: AppLocale, now: Date = Date()) -> DemoHome {
        typealias ID = DemoDoor.ID
        var home = self
        let names = DemoDoor.Names(locale)
        home.door = DemoDoor(scene, names: names, now: now)
        func ago(_ minutes: Double) -> String { ISO8601.string(now.addingTimeInterval(-minutes * 60)) }
        var entries: [JSONValue] = []
        func add(_ id: String, _ role: Door.Role?, _ state: String, _ attributes: JSONObject = [:], minutes: Double = 60, category: String? = nil,
                 name: String? = nil, device: String = DemoDoor.device, platform: String = "esphome") {
            var a = attributes
            a["friendly_name"] = .string(name ?? (role.map { "\(names.gate) \($0.rawValue)" } ?? names.gate))
            let gone = scene == .offline && ID.own.contains(id)
            let at = JSONValue.string(ago(gone ? 15 : minutes))
            home.entities[id] = .object(["entity_id": .string(id), "state": .string(gone ? "unavailable" : state), "attributes": .object(a),
                                         "last_changed": at, "last_updated": at])
            entries.append(.object(["entity_id": .string(id), "device_id": .string(device), "area_id": .null, "disabled_by": .null,
                                    "entity_category": category.map(JSONValue.string) ?? .null, "hidden_by": .null, "platform": .string(platform),
                                    "original_name": role.map { .string($0.rawValue) } ?? .null]))
        }
        let locked = scene == .locked
        // ESPHome's lock with an `open_action`
        add(ID.lock, nil, "locked", ["supported_features": 1], minutes: 42)
        add(ID.enroll, .enroll, "bereit")
        add(ID.progress, .enrollProgress, "0", ["unit_of_measurement": "%"])
        add(ID.lastOpened, .lastOpened, "Bob", minutes: 42)
        add(ID.lockout, .lockout, locked ? "on" : "off", minutes: locked ? 1.4 : 60)
        add(ID.lockoutUntil, .lockoutUntil, locked ? ISO8601.string(now.addingTimeInterval(156)) : "unknown", ["device_class": "timestamp"])
        add(ID.brightness, .brightness, "40", ["min": 10, "max": 100, "step": 5, "mode": "slider", "unit_of_measurement": "%"], category: "config")
        add(ID.count, .fingerCount, String(home.door?.fingerCount ?? 0), ["state_class": "measurement"])
        add(ID.button, .button, ago(54), ["device_class": "button", "event_types": ["gedrueckt"], "event_type": "gedrueckt"], minutes: 54)
        add(ID.uptime, .uptime, "273600", ["unit_of_measurement": "s", "device_class": "duration"], category: "diagnostic")
        add(ID.ip, .ip, "192.0.2.40", category: "diagnostic")
        add(ID.restart, .restart, "unknown", ["device_class": "restart"], category: "diagnostic")
        add(ID.health, .health, "in_ordnung", category: "diagnostic")
        add(ID.contact, nil, scene == .open ? "on" : "off", ["device_class": "door"], minutes: scene == .open ? 16 : 42, name: names.contact,
            device: DemoDoor.contactDevice, platform: "mqtt")
        add(ID.battery, nil, "82", ["device_class": "battery", "unit_of_measurement": "%"], category: "diagnostic", name: names.contact,
            device: DemoDoor.contactDevice, platform: "mqtt")
        if scene != .bare {
            let at = JSONValue.string(ago(2000))
            home.entities[ID.log] = .object(["entity_id": .string(ID.log), "state": "on", "last_changed": at, "last_updated": at, "attributes": .object([
                "friendly_name": .string("\(names.gate): Verlauf für HAPulse"), "id": .string(Door.logAutomationId(DemoDoor.stem))])])
        }
        var r = registries.object ?? [:]
        r["devices"] = .array((r["devices"]?.array ?? []) + [
            .object(["id": .string(DemoDoor.device), "area_id": .null, "name": .string(names.gate), "manufacturer": "Espressif", "model": "esp32-s3",
                     "sw_version": "2026.12.1 (Dec 19 2026, 21:04:10)"]),
            .object(["id": .string(DemoDoor.contactDevice), "area_id": .null, "name": .string(names.contact), "manufacturer": "Demo", "model": "Contact"]),
        ])
        r["entities"] = .array((r["entities"]?.array ?? []) + entries)
        home.registries = .object(r)
        return home
    }
}
