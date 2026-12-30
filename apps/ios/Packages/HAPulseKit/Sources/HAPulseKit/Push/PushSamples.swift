import Foundation
import HAPulsePush

/// The notifications of the demo home: the app shows them itself, with the service's own words, so everything about them
/// can be seen without a server and without Apple's key.
public struct PushSample: Equatable, Sendable {
    public var title: String
    public var body: String
    public var note: PushNote
    /// how loud: the service's level of this kind
    public var level: Level

    public enum Level: String, Sendable { case critical, timeSensitive, active, passive }

    public init(title: String, body: String, note: PushNote, level: Level) {
        self.title = title
        self.body = body
        self.note = note
        self.level = level
    }

    public static let kinds: [PushNote.Kind] = [.ring, .leak, .smoke, .alarm, .rain, .waste, .person, .fault]

    /// A sample's note: nobody but the app itself knows about it.
    public static func isSample(_ note: PushNote) -> Bool { note.id.hasPrefix("\(note.kind.rawValue)-demo-") }

    /// The same notification after a button: somebody has opened the door, or takes care of it. Silent, as from the
    /// service, and with nothing left to press.
    public static func settled(_ note: PushNote, title: String, by name: String, now: Date, _ l: Localizer) -> PushSample {
        var note = note
        note.done = true
        let body = note.kind == .ring ? l.t("push.ring.openedBy", ["name": .text(name), "time": .text(clock(now, l))])
            : l.t("push.danger.taken", ["name": .text(name)])
        return .init(title: title, body: body, note: note, level: .passive)
    }

    private static func clock(_ d: Date, _ l: Localizer) -> String {
        d.formatted(Date.FormatStyle(locale: Locale(identifier: l.locale.rawValue)).hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits))
    }

    /// What a ring of this doorbell carries, as the service sends it (without its picture). `options`: the doorbell's
    /// quick replies, `off`: those this person does not want.
    public static func ring(_ bell: Doorbell.Config, _ options: [String], off: [String], id: String = "", at: Double = 0) -> PushNote {
        var note = PushNote(kind: .ring, id: id, at: at)
        note.entityId = bell.entityId
        note.cameraId = bell.cameraId
        note.lockEntity = bell.lockEntity
        let replies = PushText.replies(options, off: off).filter(\.on).map(\.text)
        if !replies.isEmpty, let entity = bell.quickReplyEntity {
            note.replyEntity = entity
            note.replies = replies
        }
        return note
    }

    /// What the home offers for a sample.
    public struct Home: Equatable, Sendable {
        public var doorbell: Doorbell.Config?
        public var replies: [String] = []
        public var camera: (id: String, name: String)?
        /// a danger sensor's id, name and room by kind
        public var dangers: [PushNote.Kind: (entity: String, name: String, area: String?, room: String?)] = [:]
        /// the rooms of the other water sensors
        public var dry: [String] = []
        public var windows: [String] = []
        public var bin: String?
        public var fault: (entity: String, name: String)?

        public init() {}

        public static func == (a: Home, b: Home) -> Bool {
            a.doorbell == b.doorbell && a.replies == b.replies && a.camera?.id == b.camera?.id && a.dangers.keys == b.dangers.keys
                && a.dry == b.dry && a.windows == b.windows && a.bin == b.bin && a.fault?.entity == b.fault?.entity
        }
    }

    /// nil: this home has nothing that could report this.
    public static func make(_ kind: PushNote.Kind, _ home: Home, prefs: Push.Prefs = .init(), now: Date, _ l: Localizer) -> PushSample? {
        let ms = (now.timeIntervalSince1970 * 1000).rounded()
        var note = PushNote(kind: kind, id: "\(kind.rawValue)-demo-\(Int64(ms))", at: ms)
        func sample(_ level: Level, _ title: String, _ body: String) -> PushSample { .init(title: title, body: body, note: note, level: level) }
        switch kind {
        case .ring:
            guard let bell = home.doorbell else { return nil }
            note = ring(bell, home.replies, off: prefs.ringRepliesOff, id: note.id, at: ms)
            return sample(.timeSensitive, bell.name, l.t("push.ring.body"))
        case .smoke, .gas, .leak, .alarm:
            guard let d = home.dangers[kind] else { return nil }
            note.entityId = d.entity
            note.areaId = d.area
            note.room = d.room
            if kind == .leak, !home.dry.isEmpty { note.dry = home.dry }
            let title = d.room.map { l.t("push.\(kind.rawValue).room", ["room": .text($0)]) } ?? l.t("push.\(kind.rawValue).title")
            return sample(.critical, title, l.t("push.\(kind.rawValue).body", ["name": .text(d.name)]))
        case .rain:
            guard !home.windows.isEmpty else { return nil }
            let hour = Calendar.current.dateInterval(of: .hour, for: now)?.start ?? now
            note.rainFrom = hour.timeIntervalSince1970 * 1000
            note.rain = [0, 1.2, 2.6, 4.1, 3.4, 2.2, 1.4, 0.8, 0.9, 0.4, 0, 0]
            note.windows = home.windows
            return sample(.active, l.t("push.rain.rain", ["count": .number(Double(home.windows.count)),
                                                          "time": .text(hour.addingTimeInterval(3600).formatted(Date.FormatStyle(locale: Locale(identifier: l.locale.rawValue)).hour()))]),
                          l.t("push.rain.body", ["windows": .text(PushText.list(home.windows, l))]))
        case .waste:
            guard let bin = home.bin else { return nil }
            return sample(.active, bin, l.t("push.waste.body", ["count": 1]))
        case .person:
            guard let camera = home.camera else { return nil }
            note.cameraId = camera.id
            return sample(.active, l.t("push.person.title"), l.t("push.person.body", ["camera": .text(camera.name)]))
        case .fault:
            guard let f = home.fault else { return nil }
            note.entityId = f.entity
            return sample(.active, l.t("push.fault.title", ["name": .text(f.name)]), l.t("push.fault.since", ["time": .text(clock(now, l))]))
        case .camera, .message, .test: return nil
        }
    }
}

extension PushSample.Home {
    /// What there is in a home. `entities` in a fixed order, so the same sample comes every time; `rooms` name the room of
    /// a danger sensor.
    public init(entities: [HAEntity], rooms: [Room], doorbell: Doorbell.Config?, cameras: [(id: String, name: String)], bin: String?,
                name: (HAEntity) -> String) {
        self.init()
        func room(_ e: HAEntity) -> Room? { rooms.first { $0.entityIds.contains(e.entityId) } }
        func ofClass(_ classes: String...) -> [HAEntity] {
            entities.filter { $0.domain == "binary_sensor" && classes.contains($0.attributes["device_class"]?.string ?? "") }
        }
        self.doorbell = doorbell
        replies = Doorbell.quickReplyOptions(doorbell?.quickReplyEntity.flatMap { id in entities.first { $0.entityId == id } })
        camera = cameras.first
        let water = ofClass("moisture")
        for (kind, sensor) in [(PushNote.Kind.smoke, ofClass("smoke").first), (.gas, ofClass("gas", "carbon_monoxide").first), (.leak, water.first),
                               (.alarm, entities.first { $0.domain == "alarm_control_panel" })] {
            guard let sensor else { continue }
            let place = room(sensor)
            dangers[kind] = (sensor.entityId, name(sensor), place?.id, place?.name)
        }
        for sensor in water.dropFirst() {
            if let place = room(sensor)?.name, place != dangers[.leak]?.room, !dry.contains(place) { dry.append(place) }
        }
        windows = Array(ofClass("window").prefix(2).map { room($0)?.name ?? name($0) })
        self.bin = bin
        let faulty = ofClass("problem").first ?? entities.first { $0.domain == "sensor" && $0.attributes["device_class"]?.string == "battery" }
        fault = faulty.map { ($0.entityId, name($0)) }
    }
}
