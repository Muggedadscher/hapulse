import Foundation

/// The rows of the overview's security card (port of `SecurityCard.tsx` in Glas), over the entities without the hidden
/// ones. Its counting is its own: opening sensors count as windows and garage door sensors as doors here, unlike in
/// the hints, and a door counts as soon as it is open or without a connection.
public enum SecurityOverview {
    public enum Kind: String, Sendable, CaseIterable { case alarm, locks, garage, windows, doors, motion, cameras }

    /// Only a deviation has one: something open that should be shut or the alarm going off; a warning; movement.
    public enum Tone: String, Sendable { case alarm, warn, info }

    public struct Row: Equatable, Sendable, Identifiable {
        public var kind: Kind
        public var tone: Tone?
        public var icon: String
        public var label: String
        public var value: String
        public var id: Kind { kind }
    }

    public struct Card: Equatable, Sendable {
        public var rows: [Row]
        /// Nothing open, unlocked, unreachable or moving: "All sensors normal" below the rows.
        public var allNormal: Bool
    }

    /// nil when the home has nothing of it: no card. `sentinel`: Sentinel is the source of the cameras (web
    /// `useCameraCount`), how many it has and how many of them record; nil = Home Assistant's `camera.*` count.
    public static func card(_ entities: [HAEntity], _ l: Localizer, _ res: EntityDisplay.StateTranslations,
                            sentinel: (total: Int, active: Int)? = nil, name: (HAEntity) -> String? = { $0.friendlyName }) -> Card? {
        func sensors(_ classes: Set<String>) -> [HAEntity] {
            entities.filter { $0.entityId.hasPrefix("binary_sensor.") && classes.contains($0.attributes["device_class"]?.string ?? "") }
        }
        func count(_ key: String, _ n: Int) -> String { l.t(key, ["count": .number(Double(n))]) }
        var rows: [Row] = []

        let alarm = Alarm.pickPanel(entities)
        let ringing = alarm?.state == "triggered" || alarm?.state == "pending"
        if let alarm {
            rows.append(Row(kind: .alarm, tone: ringing ? .alarm : alarm.state == "arming" ? .warn : nil, icon: "lucide.shield",
                            label: l.t("home.security.alarmLabel"),
                            value: EntityDisplay.label(l, res, domain: "alarm_control_panel", state: alarm.state)))
        }

        let locks = entities.filter { $0.entityId.hasPrefix("lock.") }
        let lock = Locks.summary(locks), lockTone = Locks.tone(lock)
        if let first = locks.first {
            let own = (name(first) ?? l.t("home.security.doorFallback")).replacingOccurrences(of: "_", with: " ")
            rows.append(Row(kind: .locks, tone: lockTone == .open ? .alarm : lockTone == .problem ? .warn : nil,
                            icon: lockTone == .open ? "lucide.lock-open" : "lucide.lock",
                            label: locks.count == 1 ? own : l.t("home.security.locksLabel"),
                            value: lock.open > 0 ? count("home.security.unlockedCount", lock.open)
                                : lock.problem > 0 ? Locks.problemText(l, lock) : l.t("home.security.allLocked")))
        }

        let garages = entities.filter(Garage.isGarageDoor)
        let garage = Garage.summary(garages)
        if let first = garages.first {
            rows.append(Row(kind: .garage, tone: garage.open > 0 ? .alarm : garage.unavailable > 0 ? .warn : nil,
                            icon: garage.open > 0 ? "mdi.mdiGarageOpen" : garage.unavailable > 0 ? "mdi.mdiGarageAlert" : "mdi.mdiGarage",
                            label: garages.count == 1 ? name(first) ?? l.t("garage.title") : l.t("garage.title"),
                            value: garage.open > 0 ? count("garage.openCount", garage.open)
                                : garage.unavailable > 0 ? count("garage.unavailableCount", garage.unavailable) : l.t("home.security.allClosed")))
        }

        let windows = sensors(["window", "opening"]), doors = sensors(["door", "garage_door"]), motion = sensors(["motion"])
        func opening(_ s: Contacts.Summary) -> String {
            Contacts.text(l, s, openKey: "home.security.openCount", calm: l.t("home.security.allClosed"))
        }
        let window = Contacts.summary(windows), door = Contacts.summary(doors)
        let windowTone = Contacts.tone(window), doorTone = Contacts.tone(door)
        if window.total > 0 {
            rows.append(Row(kind: .windows, tone: windowTone == .closed ? nil : .warn, icon: "lucide.columns-2",
                            label: l.t("home.security.windowsLabel"), value: opening(window)))
        }
        if door.total > 0 {
            rows.append(Row(kind: .doors, tone: doorTone == .closed ? nil : .warn, icon: doorTone == .open ? "lucide.door-open" : "lucide.door-closed",
                            label: l.t("home.security.doorsLabel"), value: opening(door)))
        }
        let moving = motion.filter { $0.state == "on" }.count
        if !motion.isEmpty {
            rows.append(Row(kind: .motion, tone: moving > 0 ? .info : nil, icon: "lucide.activity", label: l.t("home.security.motionLabel"),
                            value: moving > 0 ? count("home.security.detectedCount", moving) : l.t("home.security.noMotion")))
        }
        let own = entities.count { $0.entityId.hasPrefix("camera.") }
        let cameras = sentinel ?? (own, own)
        if cameras.total > 0 {
            // the web says "2 aktiv" with an amber dot; the app says out of how many
            let missing = cameras.active < cameras.total
            rows.append(Row(kind: .cameras, tone: missing ? .warn : nil, icon: "lucide.camera", label: l.t("home.security.camerasLabel"),
                            value: missing ? l.t("glas.nvr.activeOf", ["active": .number(Double(cameras.active)), "total": .number(Double(cameras.total))])
                                : count("home.security.activeCount", cameras.active)))
        }
        guard !rows.isEmpty else { return nil }
        let alert = lockTone != .locked || (garage.total > 0 && (garage.open > 0 || garage.unavailable > 0))
            || moving > 0 || doorTone != .closed || windowTone != .closed
        return Card(rows: rows, allNormal: !alert && !ringing)
    }
}

/// The overview's activity (port of `ActivityCard.tsx`): the five devices that changed last, in words.
public enum RecentActivity {
    public struct Item: Equatable, Sendable, Identifiable {
        public var id: String
        /// the web's symbol
        public var icon: String
        /// what the app draws: the web's has one wave line for everything that is no switch
        public var symbol: String
        public var name: String
        public var text: String
        public var at: Date
        /// the same device changing again is another change, a row of its own
        public var change: Change { Change(id: id, at: at) }
    }

    public struct Change: Hashable, Sendable {
        public var id: String
        public var at: Date
    }

    static let domains: Set<String> = ["light", "switch", "fan", "media_player", "lock", "climate", "cover", "alarm_control_panel",
                                       "vacuum", "binary_sensor"]

    /// The web takes hidden entities too; the app leaves them out like everywhere else on the overview (the caller).
    /// A switch in a state of its own (a schedule's "triggered") is left out: the web calls it switched off.
    /// `hasCamera`: the entity belongs to a camera, whose motion gets the camera's symbol.
    public static func list(_ entities: [HAEntity], _ l: Localizer, _ res: EntityDisplay.StateTranslations, limit: Int = 5,
                            name: (HAEntity) -> String? = { $0.friendlyName }, hasCamera: (HAEntity) -> Bool = { _ in false }) -> [Item] {
        entities.filter { e in
            if e.state == "unavailable" || e.state == "unknown" { return false }
            if ["light", "switch", "fan"].contains(e.domain), e.state != "on", e.state != "off" { return false }
            if let category = e.attributes["entity_category"], category != .null { return false }
            return domains.contains(e.domain)
        }
        .sorted { $0.lastChangedMs != $1.lastChangedMs ? $0.lastChangedMs > $1.lastChangedMs : $0.entityId < $1.entityId }
        .prefix(limit)
        .map { e in
            Item(id: e.entityId, icon: icon(e), symbol: symbol(e, hasCamera: hasCamera),
                 name: (name(e) ?? String(e.entityId.drop { $0 != "." }.dropFirst())).replacingOccurrences(of: "_", with: " "),
                 text: text(e, l, res), at: e.lastChanged)
        }
    }

    /// Belongs to a device with a camera.
    public static func hasCamera(_ id: String, _ r: Registries) -> Bool {
        guard let device = r.entities.first(where: { $0.entityId == id })?.deviceId else { return false }
        return r.entities.contains { $0.deviceId == device && $0.entityId.hasPrefix("camera.") }
    }

    static func icon(_ e: HAEntity) -> String {
        if Garage.isGarageDoor(e) { return ChipWindows.appIcon(mdi: Garage.mdiIcon(e)) }
        switch e.domain {
        case "light": return "lucide.lightbulb"
        case "switch": return "lucide.plug"
        case "fan": return "lucide.fan"
        case "media_player": return "lucide.speaker"
        case "lock": return "lucide.lock"
        case "climate": return "lucide.thermometer"
        case "alarm_control_panel": return "lucide.shield-alert"
        case "binary_sensor" where ["door", "window"].contains(e.attributes["device_class"]?.string): return "lucide.door-open"
        default: return "lucide.activity"
        }
    }

    static func symbol(_ e: HAEntity, hasCamera: (HAEntity) -> Bool) -> String {
        switch e.domain {
        case "binary_sensor":
            guard let own = DeviceLook.symbol(sensorClass: e.attributes["device_class"]?.string) else { return icon(e) }
            return "lucide.\(own == "person-standing" && hasCamera(e) ? "video" : own)"
        case "media_player" where e.attributes["device_class"]?.string == "tv": return "lucide.tv"
        case "vacuum", "cover": return Garage.isGarageDoor(e) ? "lucide.warehouse" : e.domain == "cover" ? "lucide.blinds" : icon(e)
        default: return icon(e)
        }
    }

    /// The changes by day, the newest first, as they come.
    public static func days(_ items: [Item], calendar: Calendar = .current) -> [(day: Date, items: [Item])] {
        items.reduce(into: []) { out, item in
            let day = calendar.startOfDay(for: item.at)
            if out.last?.day == day { out[out.count - 1].items.append(item) } else { out.append((day, [item])) }
        }
    }

    /// "Heute", "Gestern", then the date ("Sonntag, 20. Dezember").
    public static func dayTitle(_ day: Date, _ l: Localizer, now: Date, calendar: Calendar = .current) -> String {
        let today = calendar.startOfDay(for: now)
        if day >= today { return l.t("entityDetail.today") }
        if day == calendar.date(byAdding: .day, value: -1, to: today) { return l.t("entityDetail.yesterday") }
        var style = Date.FormatStyle(locale: Locale(identifier: l.locale.rawValue), calendar: calendar, timeZone: calendar.timeZone)
            .weekday(.wide).day().month(.wide)
        if !calendar.isDate(day, equalTo: now, toGranularity: .year) { style = style.year() }
        return day.formatted(style)
    }

    /// When a change was, at the end of its row: "Jetzt" in its first minute, then the time; of an earlier day "Gestern" or
    /// the date, where no heading says the day (the web always shows the bare time).
    public static func when(_ at: Date, _ l: Localizer, now: Date, underDay: Bool = false, calendar: Calendar = .current) -> String {
        if now.timeIntervalSince(at) < 60 { return l.t("energy.now.title") }
        let today = calendar.startOfDay(for: now)
        let style = Date.FormatStyle(locale: Locale(identifier: l.locale.rawValue), calendar: calendar, timeZone: calendar.timeZone)
        if underDay || at >= today { return at.formatted(style.hour().minute()) }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: today), at >= yesterday { return l.t("entityDetail.yesterday") }
        return at.formatted(style.day().month(.defaultDigits))
    }

    static func text(_ e: HAEntity, _ l: Localizer, _ res: EntityDisplay.StateTranslations) -> String {
        let deviceClass = e.attributes["device_class"]?.string
        func label(_ deviceClass: String? = nil) -> String {
            EntityDisplay.label(l, res, domain: e.domain, state: e.state, deviceClass: deviceClass)
        }
        func say(_ on: String, _ off: String) -> String { l.t("home.activity.\(e.state == "on" ? on : off)") }
        switch e.domain {
        case "light": return say("lightOn", "lightOff")
        case "switch": return say("switchOn", "switchOff")
        case "fan": return say("fanOn", "fanOff")
        case "media_player":
            return e.state == "playing" ? l.t("home.activity.playing") : e.state == "paused" ? l.t("home.activity.paused") : label()
        case "lock": return l.t(e.state == "locked" ? "home.activity.locked" : "home.activity.unlocked")
        case "climate":
            // half degrees round up like JavaScript's `Math.round`
            guard let t = e.attributes["temperature"]?.number else { return label() }
            return l.t("home.activity.setTo", ["temp": .number((t + 0.5).rounded(.down))])
        case "alarm_control_panel": return label()
        case "binary_sensor":
            switch deviceClass {
            case "motion": return say("motionDetected", "noMotion")
            case "door": return say("doorOpened", "doorClosed")
            case "window": return say("windowOpened", "windowClosed")
            default: return label(deviceClass)
            }
        default: return label(deviceClass)
        }
    }
}
