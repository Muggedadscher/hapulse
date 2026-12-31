import Foundation
import Testing
@testable import HAPulseKit

/// The security page: its tafel against the web's rendered `SecurityTafel` (`Fixtures/securityTafel.json`), its lists
/// and cards against the rules of `pages/Security.tsx`.
@Suite struct SecurityPageTests {
    let g: JSONValue
    let l: Localizer
    let states: [String: String]

    init() throws {
        g = try Golden.load("securityTafel", as: JSONValue.self)
        l = Localizer(locale: .en)
        states = (g["states"]?.object ?? [:]).compactMapValues(\.string)
    }

    @Test func tafelAsTheWeb() throws {
        let homes = try #require(g["homes"]?.array)
        #expect(homes.count == 300)
        for (i, h) in homes.enumerated() {
            func list(_ key: String) -> [HAEntity] { (h[key]?.array ?? []).map(SecurityTests.entity) }
            let alarm = h["alarm"].flatMap { $0 == .null ? nil : SecurityTests.entity($0) }
            let lists = SecurityPage.Lists(alarm: alarm, people: list("people"), cameras: list("cameras"), locks: list("locks"),
                                           garages: list("garages"), doors: list("doorSensors"), windows: list("windowSensors"),
                                           motion: list("motionSensors"))
            let t = SecurityPage.tafel(lists, cameraCount: lists.cameras.count, l, states)
            let head = try #require(h["head"])
            #expect(t.tone.rawValue == head["tone"]?.string, "home \(i)")
            #expect(t.icon == "lucide.\(head["icon"]?.string ?? "")", "home \(i)")
            // an empty name draws no kicker
            #expect((t.kicker.isEmpty ? nil : t.kicker) == head["kicker"]?.string, "home \(i)")
            #expect(t.title == head["title"]?.string, "home \(i)")
            let faces = h["faces"]?.array ?? []
            #expect(t.faces.map(\.home) == faces.map { $0["home"]?.bool ?? false }, "home \(i)")
            #expect(t.faces.map(\.label) == faces.map { $0["label"]?.string ?? "" }, "home \(i)")
            #expect(t.faces.map(\.initial) == faces.map { $0["initial"]?.string ?? "" }, "home \(i)")
            #expect(t.peopleText == h["peopleText"]?.string, "home \(i)")
            let figures = h["figures"]?.array ?? []
            #expect(t.figures.map(\.id) == figures.map { $0["id"]?.string ?? "" }, "home \(i)")
            #expect(t.figures.map(\.label) == figures.map { $0["label"]?.string ?? "" }, "home \(i)")
            #expect(t.figures.map(\.value) == figures.map { $0["value"]?.string ?? "" }, "home \(i)")
            #expect(t.figures.map(\.tone.rawValue) == figures.map { $0["tone"]?.string ?? "" }, "home \(i)")
            for (a, b) in zip(t.figures, figures) where a.id != "garage" { // the web draws the garage's MDI icon itself
                #expect(a.icon == "lucide.\(b["icon"]?.string ?? "")", "home \(i)")
            }
        }
    }

    /// The user's own names from the settings stand in the tafel too (web `useEntityName`).
    @Test func tafelWithOwnNames() {
        let lists = SecurityPage.lists(Self.home, hidden: ["alarm_control_panel.b"], editing: false, sentinel: false, cameraOrder: nil)
        let own = ["alarm_control_panel.a": "Haus", "person.a": "Mama"]
        let t = SecurityPage.tafel(lists, cameraCount: 0, l, states) { own[$0.entityId] ?? $0.friendlyName }
        #expect(t.kicker == "Haus")
        #expect(t.faces.contains { $0.name == "Mama" && $0.home })
        #expect(t.peopleText == l.t("security.hero.personIsHome", ["name": .text("Mama")]))
    }

    private static func e(_ id: String, _ state: String, _ attrs: JSONObject = [:]) -> HAEntity {
        HAEntity(entityId: id, state: state, attributes: attrs, context: [:], lastChangedMs: 0, lastUpdatedMs: 0)
    }

    private static let home: [String: HAEntity] = {
        let list = [
            e("alarm_control_panel.a", "disarmed"), e("alarm_control_panel.b", "triggered"),
            e("person.b", "not_home"), e("person.a", "home"),
            e("camera.y", "idle"), e("camera.x", "idle"),
            e("lock.front", "locked"), e("cover.garage", "closed", ["device_class": "garage"]), e("cover.blind", "open", ["device_class": "blind"]),
            e("binary_sensor.door", "on", ["device_class": "door"]), e("binary_sensor.gdoor", "off", ["device_class": "garage_door"]),
            e("binary_sensor.window", "off", ["device_class": "window"]), e("binary_sensor.opening", "on", ["device_class": "opening"]),
            e("binary_sensor.motion", "on", ["device_class": "motion"]), e("binary_sensor.presence", "off", ["device_class": "presence"]),
            e("binary_sensor.smoke", "on", ["device_class": "smoke"]),
        ]
        return Dictionary(uniqueKeysWithValues: list.map { ($0.entityId, $0) })
    }()

    @Test func listsAsThePage() {
        let all = SecurityPage.lists(Self.home, hidden: [], editing: false, sentinel: false, cameraOrder: ["camera.y"])
        // the alarm by severity, cameras in the stored order, doors and windows by class (opening is a window here)
        #expect(all.alarm?.entityId == "alarm_control_panel.b")
        #expect(all.cameras.map(\.entityId) == ["camera.y", "camera.x"])
        #expect(all.garages.map(\.entityId) == ["cover.garage"])
        #expect(all.doors.map(\.entityId) == ["binary_sensor.door", "binary_sensor.gdoor"])
        #expect(all.windows.map(\.entityId) == ["binary_sensor.opening", "binary_sensor.window"])
        #expect(all.motion.map(\.entityId) == ["binary_sensor.motion", "binary_sensor.presence"])
        #expect(all.total == 2 + 2 + 1 + 1 + 2 + 2 + 2 + 1)
        // a hidden alarm does not count, a hidden lock stays in edit mode; with Sentinel no Home Assistant cameras
        let hidden = SecurityPage.lists(Self.home, hidden: ["alarm_control_panel.b", "lock.front"], editing: false, sentinel: true, cameraOrder: nil)
        #expect(hidden.alarm?.entityId == "alarm_control_panel.a")
        #expect(hidden.locks.isEmpty && hidden.cameras.isEmpty)
        let editing = SecurityPage.lists(Self.home, hidden: ["lock.front"], editing: true, sentinel: false, cameraOrder: nil)
        #expect(editing.locks.map(\.entityId) == ["lock.front"])
        #expect(SecurityPage.isEmpty(SecurityPage.lists([:], hidden: [], editing: false, sentinel: false, cameraOrder: nil), nvr: false))
        #expect(!SecurityPage.isEmpty(SecurityPage.lists([:], hidden: [], editing: false, sentinel: false, cameraOrder: nil), nvr: true))
    }

    @Test func cardsInTheUsersOrder() {
        let lists = SecurityPage.lists(Self.home, hidden: ["lock.front"], editing: false, sentinel: false, cameraOrder: nil)
        func cards(_ order: [String]?, editing: Bool = false, hidden: [String] = [], mobile: [String] = [], compact: Bool = false,
                   alarmCard: Bool = true, nvr: Bool = true) -> [String] {
            let l = editing ? SecurityPage.lists(Self.home, hidden: ["lock.front"], editing: true, sentinel: false, cameraOrder: nil) : lists
            return SecurityPage.sections(l, editing: editing, nvr: nvr, alarmCard: alarmCard, nvrCard: true, order: order,
                                         hidden: hidden, mobileHidden: mobile, compact: compact)
        }
        // the web's order; the hidden lock takes its card away, edit mode brings it back
        #expect(cards(nil) == ["security_hero", "alarm_panel", "cameras", "nvr", "people", "garage", "doors", "windows", "motion"])
        #expect(cards(nil, editing: true).contains("locks"))
        // the garage after the locks when the stored order does not have it
        #expect(cards(["motion", "locks", "security_hero"], editing: true).prefix(4) == ["motion", "locks", "garage", "security_hero"])
        // hidden only in edit mode, hidden on phones only on a phone, no alarm card while the app has none
        #expect(!cards(nil, hidden: ["people"]).contains("people"))
        #expect(cards(nil, editing: true, hidden: ["people"]).contains("people"))
        #expect(cards(nil, mobile: ["doors"]).contains("doors"))
        #expect(!cards(nil, mobile: ["doors"], compact: true).contains("doors"))
        #expect(!cards(nil, alarmCard: false).contains("alarm_panel"))
        #expect(!cards(nil, nvr: false).contains("nvr"))
        // the front-door controller: its row after the tafel, also with an order stored before it existed, and its
        // opener no longer among the locks (the tafel goes on counting it)
        let door = SecurityPage.lists(Self.home, hidden: [], editing: false, sentinel: false, cameraOrder: nil, door: "lock.front")
        #expect(door.doorLock?.entityId == "lock.front" && door.listedLocks.isEmpty && door.locks.count == 1)
        func withDoor(_ l: SecurityPage.Lists, _ order: [String]?) -> [String] {
            SecurityPage.sections(l, editing: false, nvr: false, alarmCard: true, nvrCard: true, order: order, hidden: [], mobileHidden: [], compact: true)
        }
        #expect(withDoor(door, nil).prefix(2) == ["security_hero", "door"] && !withDoor(door, nil).contains("locks"))
        #expect(withDoor(door, ["motion", "security_hero", "people"]).prefix(4) == ["motion", "security_hero", "door", "people"])
        #expect(!withDoor(lists, nil).contains("door"))
        let doorHidden = SecurityPage.lists(Self.home, hidden: ["lock.front"], editing: false, sentinel: false, cameraOrder: nil, door: "lock.front")
        #expect(!withDoor(doorHidden, nil).contains("door"))
        #expect(SecurityPage.sectionIds.map { SecurityPage.span($0, cameras: 1) } == Array(repeating: 1, count: SecurityPage.sectionIds.count))
        #expect(SecurityPage.sectionIds.filter { SecurityPage.span($0, cameras: 2) > 1 } == ["cameras", "nvr"])
        #expect(SecurityPage.sectionIds.filter(SecurityPage.isHalf) == ["windows", "motion"])
    }

    @Test func cameraStills() {
        let base = URL(string: "https://ha.local:8123/")
        let cam = Self.e("camera.a", "idle", ["entity_picture": "/api/camera_proxy/camera.a?token=abc"])
        #expect(SecurityPage.cameraURL(cam, base: base, tick: 3)?.absoluteString == "https://ha.local:8123/api/camera_proxy/camera.a?token=abc&_ts=3")
        #expect(SecurityPage.cameraURL(Self.e("camera.b", "idle", ["entity_picture": "/local/x.jpg"]), base: base, tick: 0)?.absoluteString
                == "https://ha.local:8123/local/x.jpg?_ts=0")
        #expect(SecurityPage.cameraURL(cam, base: nil, tick: 0) == nil)
        #expect(SecurityPage.cameraURL(Self.e("camera.c", "idle"), base: base, tick: 0) == nil)
    }

    @Test func sensorCardHeads() {
        let open = [Self.e("binary_sensor.a", "on"), Self.e("binary_sensor.b", "off")]
        #expect(SecurityPage.sensorCount(l, open, motion: false) == l.t("security.sensorSection.open", ["count": .number(1)]))
        #expect(SecurityPage.sensorCount(l, open, motion: true) == l.t("security.sensorSection.detected", ["count": .number(1)]))
        #expect(SecurityPage.sensorCount(l, [Self.e("binary_sensor.b", "off")], motion: true) == l.t("security.sensorSection.total", ["count": .number(1)]))
        #expect(SecurityPage.onFirst(open.reversed()).map(\.entityId) == ["binary_sensor.a", "binary_sensor.b"])
    }
}
