import Foundation

/// The front-door controller (ESPHome, repo tuercontroller), port of core `doorController.ts`: finding it among Home
/// Assistant's devices, its state, the door contact beside it. Activity in `DoorActivity.swift`, fingers and guests in
/// `DoorFingers.swift`. Times are milliseconds since 1970 like in the web.
public enum Door {
    /// The firmware's entity names (`original_name`) and what kind each is.
    enum Role: String, CaseIterable {
        case enroll = "Anlernen", enrollProgress = "Anlernen Fortschritt", lastOpened = "Zuletzt geöffnet"
        case lockout = "Fingersperre", lockoutUntil = "Fingersperre bis", brightness = "Helligkeit"
        case fingerCount = "Anzahl Finger", button = "Klingeltaster", uptime = "Laufzeit", ip = "IP-Adresse"
        case restart = "Neustart", health = "Zustand"

        var domain: String {
            switch self {
            case .lockout: "binary_sensor"
            case .brightness: "number"
            case .button: "event"
            case .restart: "button"
            default: "sensor"
            }
        }
    }

    public struct Controller: Equatable, Sendable, Identifiable {
        public var id: String { deviceId }
        public var deviceId: String
        /// The device's name ("Haustür").
        public var name: String
        /// The opener (ESPHome lock: unlocked while the buzzer runs).
        public var lock: String
        public var enroll: String
        public var enrollProgress: String?
        public var lastOpened: String
        public var lockout: String?
        public var lockoutUntil: String?
        public var brightness: String?
        public var fingerCount: String?
        public var button: String?
        public var uptime: String?
        public var ip: String?
        public var restart: String?
        public var health: String?
        public var firmware: String?

        public init(deviceId: String, name: String, lock: String, enroll: String, lastOpened: String) {
            self.deviceId = deviceId
            self.name = name
            self.lock = lock
            self.enroll = enroll
            self.lastOpened = lastOpened
        }
    }

    /// The door controllers among Home Assistant's devices, by name (core `findDoorControllers`): an ESPHome device
    /// with a lock and the entities "Anlernen" and "Zuletzt geöffnet"; disabled entities are left out.
    public static func find(_ registries: Registries?, locale: Locale = .current) -> [Controller] {
        guard let registries else { return [] }
        var order: [String] = []
        var byDevice: [String: [EntityEntry]] = [:]
        for r in registries.entities {
            guard let d = r.deviceId, !d.isEmpty, r.disabledBy == nil, r.platform == "esphome" else { continue }
            if byDevice[d] == nil { order.append(d) }
            byDevice[d, default: []].append(r)
        }
        var out: [Controller] = []
        for deviceId in order {
            let list = byDevice[deviceId] ?? []
            guard let lock = list.first(where: { $0.entityId.hasPrefix("lock.") }) else { continue }
            func role(_ r: Role) -> String? {
                list.first { $0.entityId.hasPrefix(r.domain + ".") && $0.originalName == r.rawValue }?.entityId
            }
            guard let enroll = role(.enroll), let lastOpened = role(.lastOpened) else { continue }
            let dev = registries.devices.first { $0.id == deviceId }
            let own = dev?.nameByUser.flatMap { $0.isEmpty ? nil : $0 } ?? dev?.name ?? ""
            let name = own.trimmingCharacters(in: .whitespacesAndNewlines)
            var c = Controller(deviceId: deviceId, name: name.isEmpty ? lock.entityId : name, lock: lock.entityId, enroll: enroll, lastOpened: lastOpened)
            c.enrollProgress = role(.enrollProgress)
            c.lockout = role(.lockout)
            c.lockoutUntil = role(.lockoutUntil)
            c.brightness = role(.brightness)
            c.fingerCount = role(.fingerCount)
            c.button = role(.button)
            c.uptime = role(.uptime)
            c.ip = role(.ip)
            c.restart = role(.restart)
            c.health = role(.health)
            let fw = dev?.swVersion?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            c.firmware = fw.isEmpty ? nil : fw
            out.append(c)
        }
        // equal names keep their order like the web's sort
        return out.enumerated().sorted { a, b in
            let c = JSCompare.locale(a.element.name, b.element.name, locale)
            return c == .orderedSame ? a.offset < b.offset : c == .orderedAscending
        }.map(\.element)
    }

    /// ESPHome's node name from a device name, as people write it ("Haustür" → "haustuer").
    static func nodeNameGuess(_ name: String) -> String {
        var s = name.lowercased()
        for (a, b) in [("ä", "ae"), ("ö", "oe"), ("ü", "ue"), ("ß", "ss")] { s = s.replacingOccurrences(of: a, with: b) }
        var out = ""
        for u in s.decomposedStringWithCompatibilityMapping.unicodeScalars where !(0x300...0x36F).contains(u.value) {
            if u.isASCII, CharacterSet.alphanumerics.contains(u) { out.unicodeScalars.append(u) }
            else if !out.hasSuffix("_") { out.append("_") }
        }
        return out.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
    }

    /// The node name in the controller's action names (`esphome.<stem>_tuer_oeffnen`; core `doorServiceStem`): one stem
    /// and one controller → that one, else the one that matches the device's name. A second door's button must never
    /// open the first; none → nil (the door then opens with the lock and has no controller actions).
    public static func serviceStem(name: String, services: [String], controllers: Int = 1) -> String? {
        let names = Set(services), tail = "_tuer_oeffnen"
        let stems = JSString.sortUTF16(services.filter { $0.hasSuffix(tail) }.map { String($0.dropLast(tail.count)) }
            .filter { !$0.isEmpty && names.contains($0 + "_finger_liste") })
        guard let first = stems.first else { return nil }
        if stems.count == 1, controllers <= 1 { return first }
        let guess = nodeNameGuess(name)
        return stems.first { $0 == guess }
    }

    /// The firmware takes at most 64 bytes for `quelle`.
    static let sourceMaxBytes = 64

    /// "Georg (HAPulse)" for "Zuletzt geöffnet" and the activity; a long name is shortened to fit.
    public static func openSource(_ name: String) -> String {
        let app = "HAPulse", tail = " (\(app))"
        var head = Substring(tidyName(name)).unicodeScalars
        while !head.isEmpty, String(head).utf8.count > sourceMaxBytes - tail.utf8.count {
            head.removeLast()
            while let last = head.last, last.properties.isWhitespace { head.removeLast() }
        }
        return head.isEmpty ? app : String(head) + tail
    }

    // MARK: state

    public enum LockState: String, Sendable { case locked, buzzing, offline, unknown }

    public static func lockState(_ lock: HAEntity?) -> LockState {
        switch lock?.state {
        case nil, "unavailable": .offline
        case "locked", "locking": .locked
        case "unlocked", "unlocking", "open", "opening": .buzzing
        default: .unknown
        }
    }

    /// How long the firmware buzzes without a door contact; with one that reports a closed door it buzzes until the
    /// door opens, `buzzContactSeconds` at most.
    public static let buzzSeconds = 4
    public static let buzzContactSeconds = 10

    public enum ContactState: String, Sendable { case open, closed, offline }

    /// nil = no contact chosen or it is gone.
    public static func contactState(_ contact: HAEntity?) -> ContactState? {
        guard let contact else { return nil }
        return contact.state == "on" ? .open : contact.state == "off" ? .closed : .offline
    }

    /// The longest time an opening buzzes now.
    public static func buzzTime(_ contact: HAEntity?) -> Int {
        contactState(contact) == .closed ? buzzContactSeconds : buzzSeconds
    }

    /// Seconds the buzzer still runs, 0 when it is not buzzing or for longer than `total`.
    public static func buzzLeft(_ lock: HAEntity?, now: Int64, total: Int = buzzSeconds) -> Int {
        guard let lock, lockState(lock) == .buzzing else { return 0 }
        let left = Double(total) - Double(now - lock.lastChangedMs) / 1000
        // a clock behind Home Assistant's never shows more than the whole time
        return min(total, max(0, Int(left.rounded(.up))))
    }

    /// What the page and its row show: the door standing open matters more than the bolt, the buzzer more than both.
    public enum View: String, Sendable { case locked, buzzing, offline, unknown, open }

    public static func view(_ lock: HAEntity?, _ contact: HAEntity?) -> View {
        let s = lockState(lock)
        if contactState(contact) == .open, s == .locked || s == .unknown { return .open }
        return View(rawValue: s.rawValue) ?? .unknown
    }

    /// Is this a sensor an admin can choose as the door contact?
    public static func isContact(_ e: HAEntity) -> Bool {
        e.entityId.hasPrefix("binary_sensor.") && ["door", "opening"].contains(e.attributes["device_class"]?.string ?? "")
    }

    /// The contact chosen for this controller (`customization.doorContacts`).
    public static func contact(of c: Controller, chosen: JSONValue?) -> String? {
        chosen?[c.deviceId]?.string.flatMap { $0.hasPrefix("binary_sensor.") ? $0 : nil }
    }

    /// What the controller can find wrong with itself ("Zustand").
    public struct Health: Equatable, Sendable {
        /// the finger sensor does not answer
        public var sensor = false
        /// the bell button is pressed for more than 30 s
        public var button = false
        /// the guard had to cut the buzzer's relay
        public var buzzer = false
        public var ok: Bool { !sensor && !button && !buzzer }
    }

    public static func health(_ e: HAEntity?) -> Health {
        let found = Set((e?.state ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) })
        return Health(sensor: found.contains("sensor_antwortet_nicht"), button: found.contains("taster_haengt"),
                      buzzer: found.contains("summer_abgeschaltet"))
    }

    /// The finger lockout; `until` nil = the end is unknown (no clock yet).
    public static func lockout(_ lockout: HAEntity?, until: HAEntity?) -> (locked: Bool, until: Int64?) {
        guard lockout?.state == "on" else { return (false, nil) }
        return (true, until.flatMap { Doorbell.stamp($0.state) })
    }

    /// A resident is stored as `person.<id>` and shown with the person's current name, anybody else as written.
    public static func personName(_ value: String, _ names: [String: String]) -> String {
        guard isResident(value), let n = names[value], !n.isEmpty else { return value }
        return n
    }

    /// "Zuletzt geöffnet": the name, nil after a restart.
    public static func lastOpened(_ e: HAEntity?) -> String? {
        let s = (e?.state ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty || s == "unknown" || s == "unavailable" ? nil : s
    }

    /// "Georg (HAPulse)" → Georg via HAPulse; "Home Assistant" (the lock in HA) → via only; "Georg" → the name only.
    public static func splitSource(_ source: String) -> (name: String?, via: String?) {
        let s = source.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty || s == "Home Assistant" { return (nil, s.isEmpty ? nil : s) }
        guard let m = match(sourcePattern, s), let name = m[0], let via = m[1] else { return (s, nil) }
        return (name, via)
    }

    private static let sourcePattern = try! NSRegularExpression(pattern: #"^(.*\S)\s+\(([^()]+)\)$"#)

    /// The groups of a match over the whole string, nil without one.
    static func match(_ re: NSRegularExpression, _ s: String) -> [String?]? {
        guard let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (1..<max(1, m.numberOfRanges)).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } }
    }
}
