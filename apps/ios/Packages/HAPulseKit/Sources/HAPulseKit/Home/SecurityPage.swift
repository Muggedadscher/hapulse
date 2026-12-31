import Foundation

/// The security page (web `pages/Security.tsx` in Glas): which entities it shows, which cards in which order, and the
/// tafel at its head (`SecurityTafel.tsx`). The web keeps Home Assistant's order of the entities; the app has none and
/// goes by entity id, the lists sort like the web over that.
public enum SecurityPage {
    /// The cards, in the web's own order (`SECTION_IDS`).
    public static let sectionIds = ["security_hero", "door", "alarm_panel", "cameras", "nvr", "people", "locks", "garage", "doors", "windows", "motion"]

    static let doorClasses: Set<String> = ["door", "garage_door"]
    static let windowClasses: Set<String> = ["window", "opening"]
    static let motionClasses: Set<String> = ["motion", "occupancy", "presence"]

    /// What the page shows: the lists after the hidden entities (in edit mode with them), the alarm without them.
    public struct Lists: Equatable, Sendable {
        public var alarm: HAEntity?
        public var people: [HAEntity] = []
        public var cameras: [HAEntity] = []
        public var locks: [HAEntity] = []
        /// the front-door controller's opener: it has a row and a page of its own, the tafel goes on counting it
        public var doorLock: HAEntity?
        /// what the locks' card lists: every other lock
        public var listedLocks: [HAEntity] { locks.filter { $0.entityId != doorLock?.entityId } }
        public var garages: [HAEntity] = []
        public var doors: [HAEntity] = []
        public var windows: [HAEntity] = []
        public var motion: [HAEntity] = []
        /// before the hidden ones went: in edit mode a card stays when everything in it is hidden
        var all: [String: Int] = [:]
        /// how many entities the page knows at all (`totalEntities`): none and no Sentinel, "nothing here"
        public var total = 0
    }

    /// `sentinel`: Sentinel is set up (web `cameraSource === 'sentinel'`), Home Assistant's cameras are left out.
    /// `cameraOrder`: the stored order of the cameras (`entityOrder['__security:cameras']`).
    /// `door`: the front-door controller's lock.
    public static func lists(_ entities: [String: HAEntity], hidden: [String], editing: Bool, sentinel: Bool,
                             cameraOrder: [String]?, door: String? = nil) -> Lists {
        let hiddenSet = Set(hidden)
        let list = entities.keys.sorted().compactMap { entities[$0] }
        func dc(_ e: HAEntity) -> String? { e.attributes["device_class"]?.string }
        let binary = list.filter { $0.entityId.hasPrefix("binary_sensor.") }
        let people = list.filter { $0.entityId.hasPrefix("person.") }
        let cameraIds = sentinel ? [] : list.filter { $0.entityId.hasPrefix("camera.") }.map(\.entityId)
        let cameras = RoomSections.applyStoredOrder(cameraIds, cameraOrder).compactMap { entities[$0] }
        let locks = list.filter { $0.entityId.hasPrefix("lock.") }
        let garages = list.filter(Garage.isGarageDoor)
        let doors = binary.filter { dc($0).map(doorClasses.contains) ?? false }
        let windows = binary.filter { dc($0).map(windowClasses.contains) ?? false }
        let motion = binary.filter { dc($0).map(motionClasses.contains) ?? false }
        func visible(_ l: [HAEntity]) -> [HAEntity] { editing ? l : l.filter { !hiddenSet.contains($0.entityId) } }
        let alarm = Alarm.pickPanel(list.filter { !hiddenSet.contains($0.entityId) })
        var out = Lists(alarm: alarm, people: visible(people), cameras: visible(cameras), locks: visible(locks),
                        garages: visible(garages), doors: visible(doors), windows: visible(windows), motion: visible(motion))
        out.doorLock = out.locks.first { $0.entityId == door }
        out.all = ["cameras": cameras.count, "people": people.count, "locks": out.listedLocks.count, "garage": garages.count,
                   "doors": doors.count, "windows": windows.count, "motion": motion.count]
        out.total = cameras.count + people.count + locks.count + garages.count + doors.count + windows.count + motion.count
            + (alarm == nil ? 0 : 1)
        return out
    }

    /// The page has nothing to show (web: no entities and no Sentinel): "Keine Sicherheitsgeräte".
    public static func isEmpty(_ lists: Lists, nvr: Bool) -> Bool { lists.total == 0 && !nvr }

    /// The cards in the user's order (`securitySectionOrder`, the garage after the locks and the door after the tafel
    /// when not stored): a card
    /// only with something in it (in edit mode also when all of it is hidden); hidden cards only in edit mode, cards
    /// hidden on phones not on a phone (the web hides them below 768 px).
    /// `nvr`: Sentinel's card (web `useNvrConfigured`). `alarmCard`: the app draws the alarm card (it comes with the
    /// alarm's controls); the tafel shows the alarm either way.
    public static func sections(_ lists: Lists, editing: Bool, nvr: Bool, alarmCard: Bool, nvrCard: Bool, order: [String]?,
                                hidden: [String], mobileHidden: [String], compact: Bool) -> [String] {
        func has(_ id: String, _ shown: [HAEntity]) -> Bool { editing ? (lists.all[id] ?? 0) > 0 : !shown.isEmpty }
        let exists: [String: Bool] = [
            "security_hero": true,
            "door": lists.doorLock != nil,
            "alarm_panel": lists.alarm != nil && alarmCard,
            "cameras": has("cameras", lists.cameras),
            "nvr": nvr && nvrCard,
            "people": has("people", lists.people),
            "locks": has("locks", lists.listedLocks),
            "garage": has("garage", lists.garages),
            "doors": has("doors", lists.doors),
            "windows": has("windows", lists.windows),
            "motion": has("motion", lists.motion),
        ]
        let ids = sectionIds.filter { exists[$0] == true }
        let ordered = RoomSections.applyStoredOrder(ids, RoomSections.withDefaultSlot(
            RoomSections.withDefaultSlot(order, id: "garage", anchor: "locks"), id: "door", anchor: "security_hero"))
            .filter { ids.contains($0) }
        if editing { return ordered }
        let hiddenSet = Set(hidden), mobileSet = Set(mobileHidden)
        return ordered.filter { !hiddenSet.contains($0) && !(compact && mobileSet.contains($0)) }
    }

    /// A card's columns of two: several cameras a full row, everything else one.
    public static func span(_ id: String, cameras: Int) -> Int {
        ["cameras", "nvr"].contains(id) && cameras > 1 ? HomeGrid.maxColumns : 1
    }

    /// Cards short enough to stand side by side in one column (`OverviewGrid.halves`).
    public static func isHalf(_ id: String) -> Bool { ["windows", "motion"].contains(id) }

    /// A long list of sensors shows at least so many lines, the last one leading to the rest.
    public static let leastSensors = 4

    // MARK: lists in the cards

    /// The ones that are on first, otherwise as they come (`MotionList`); doors and windows go by `Contacts.sorted`.
    public static func onFirst(_ sensors: [HAEntity]) -> [HAEntity] {
        sensors.filter { $0.state == "on" } + sensors.filter { $0.state != "on" }
    }

    /// The people at home first (`PeopleList`).
    public static func homeFirst(_ people: [HAEntity]) -> [HAEntity] {
        people.filter { $0.state == "home" } + people.filter { $0.state != "home" }
    }

    public static func isWindow(_ e: HAEntity) -> Bool { windowClasses.contains(e.attributes["device_class"]?.string ?? "") }

    /// A sensor card's head: how many are open (motion: detected), else how many doors or windows have no connection,
    /// else how many there are (`SensorSectionCard`).
    public static func sensorCount(_ l: Localizer, _ sensors: [HAEntity], motion: Bool) -> String {
        let on = sensors.filter { $0.state == "on" }.count
        if on > 0 { return l.t(motion ? "security.sensorSection.detected" : "security.sensorSection.open", ["count": .number(Double(on))]) }
        let gone = motion ? 0 : Contacts.summary(sensors).unavailable
        if gone > 0 { return Contacts.unavailableText(l, gone) }
        return l.t("security.sensorSection.total", ["count": .number(Double(sensors.count))])
    }

    /// A camera's still (`CameraTile`): Home Assistant's signed `entity_picture` on its address, with `_ts=<tick>` so it
    /// loads again every 10 s; nil in the demo or without a picture (the tile shows a camera).
    public static func cameraURL(_ e: HAEntity, base: URL?, tick: Int) -> URL? {
        guard let base, let url = UserAvatar.pictureURL(e.attributes["entity_picture"]?.string, base: base) else { return nil }
        let text = url.absoluteString
        return URL(string: text + (text.contains("?") ? "&" : "?") + "_ts=\(tick)")
    }

    /// A camera shows "Bewegung" while a motion sensor of its room is on (`CameraGrid`).
    public static func cameraMotion(_ camera: HAEntity, motion: [HAEntity], rooms: [Room]) -> Bool {
        guard let room = ChipWindows.roomName(camera.entityId, rooms: rooms) else { return false }
        return motion.contains { $0.state == "on" && ChipWindows.roomName($0.entityId, rooms: rooms) == room }
    }

    // MARK: tafel

    /// The tafel's tones (`TafelTone`): colour only where something differs.
    public enum Tone: String, Sendable { case none, ok, warn, danger }

    public struct Figure: Equatable, Sendable, Identifiable {
        public var id: String
        public var icon: String
        public var label: String
        public var value: String
        public var tone: Tone
    }

    public struct Face: Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var initial: String
        public var home: Bool
        /// "Anna ist zu Hause" / "… ist unterwegs" (the face's label)
        public var label: String
    }

    public struct Tafel: Equatable, Sendable {
        public var icon: String
        public var tone: Tone
        /// the alarm's name above its state
        public var kicker: String
        public var title: String
        public var faces: [Face]
        /// "2 zu Hause", "Anna ist zu Hause"; nil when nobody is
        public var peopleText: String?
        public var figures: [Figure]
    }

    /// `name`: what an entity is called (the user's own name first).
    /// `cameraCount`: Sentinel's cameras when it is set up, else Home Assistant's (`useCameraCount`).
    public static func tafel(_ lists: Lists, cameraCount: Int, _ l: Localizer, _ res: EntityDisplay.StateTranslations,
                             name: (HAEntity) -> String? = { $0.friendlyName }) -> Tafel {
        func count(_ key: String, _ n: Int) -> String { l.t(key, ["count": .number(Double(n))]) }
        let state = lists.alarm?.state
        let ringing = state == "triggered" || state == "pending"
        let armed = state?.hasPrefix("armed_") ?? false
        let icon = state == nil || state == "disarmed" ? "lucide.shield-off" : ringing ? "lucide.shield-alert"
            : armed ? "lucide.shield-check" : "lucide.shield"
        let kicker = lists.alarm.flatMap(name) ?? l.t("security.hero.alarmFallbackName")
        let title = state.map { EntityDisplay.label(l, res, domain: "alarm_control_panel", state: $0) } ?? l.t("security.hero.notConfigured")

        let faces = lists.people.map { p in
            let n = name(p) ?? p.entityId
            let home = p.state == "home"
            return Face(id: p.entityId, name: n, initial: n.isEmpty ? "?" : ChipWindows.initial(n), home: home,
                        label: l.t(home ? "security.hero.personHomeTitle" : "security.hero.personAwayTitle", ["name": .text(n)]))
        }
        let home = lists.people.filter { $0.state == "home" }
        var peopleText: String?
        if !home.isEmpty {
            if home.count != 1 { peopleText = count("security.hero.peopleHome", home.count) }
            else if let first = name(home[0]), !first.isEmpty {
                peopleText = l.t("security.hero.personIsHome", ["name": .text(first)])
            } else { peopleText = l.t("security.hero.someoneIsHome") }
        }

        var figures: [Figure] = []
        if !lists.locks.isEmpty {
            let s = Locks.summary(lists.locks), t = Locks.tone(s)
            figures.append(Figure(id: "locks", icon: t == .open ? "lucide.lock-open" : "lucide.lock", label: l.t("home.security.locksLabel"),
                                  value: t == .open ? count("security.hero.unlockedCount", s.open)
                                      : t == .problem ? Locks.problemText(l, s) : l.t("security.hero.allLocked"),
                                  tone: t == .locked ? .none : t == .open ? .danger : .warn))
        }
        let garage = Garage.summary(lists.garages)
        if garage.total > 0 {
            let open = garage.open > 0, off = !open && garage.unavailable > 0
            figures.append(Figure(id: "garage", icon: open ? "mdi.mdiGarageOpen" : off ? "mdi.mdiGarageAlert" : "mdi.mdiGarage",
                                  label: l.t("garage.title"),
                                  value: open ? count("security.hero.garageOpenCount", garage.open)
                                      : off ? count("garage.unavailableCount", garage.unavailable) : l.t("glas.tafel.garageClosed"),
                                  tone: open ? .danger : off ? .warn : .none))
        }
        func on(_ l: [HAEntity]) -> Int { l.filter { $0.state == "on" }.count }
        if !lists.doors.isEmpty {
            let s = Contacts.summary(lists.doors)
            figures.append(Figure(id: "doors", icon: "lucide.door-open", label: l.t("home.security.doorsLabel"),
                                  value: Contacts.text(l, s, openKey: "security.hero.openCount", calm: l.t("glas.tafel.doorsClosed")),
                                  tone: Contacts.tone(s) == .closed ? .none : .warn))
        }
        if !lists.windows.isEmpty {
            let s = Contacts.summary(lists.windows)
            figures.append(Figure(id: "windows", icon: "lucide.grid-2x2", label: l.t("home.security.windowsLabel"),
                                  value: Contacts.text(l, s, openKey: "security.hero.openCount", calm: l.t("glas.tafel.windowsClosed")),
                                  tone: Contacts.tone(s) == .closed ? .none : .warn))
        }
        if !lists.motion.isEmpty {
            let n = on(lists.motion)
            figures.append(Figure(id: "motion", icon: "lucide.activity", label: l.t("home.security.motionLabel"),
                                  value: n > 0 ? count("security.hero.detectedCount", n) : l.t("glas.tafel.noMotion"), tone: n > 0 ? .warn : .none))
        }
        if cameraCount > 0 {
            figures.append(Figure(id: "cameras", icon: "lucide.camera", label: l.t("home.security.camerasLabel"),
                                  value: l.number(Double(cameraCount), maxDecimals: 0), tone: .none))
        }
        return Tafel(icon: icon, tone: ringing ? .danger : armed ? .ok : .none, kicker: kicker, title: title,
                     faces: faces, peopleText: peopleText, figures: figures)
    }
}
