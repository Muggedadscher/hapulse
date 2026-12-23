import Foundation
import Testing
@testable import HAPulseKit

/// The System page against the golden cases of the web code (`Fixtures/system.json`), and the app's own additions.
@Suite struct SystemPageTests {
    private static let golden = Result { try Golden.load("system", as: JSONValue.self) }
    private static let now = ISO8601.parse("2026-06-15T09:41:00.000Z")!
    private static let en = Locale(identifier: "en")

    private static func entity(_ id: String, _ state: String, _ attributes: [String: JSONValue] = [:]) -> HAEntity {
        HAEntity(entityId: id, state: state, attributes: attributes, context: [:], lastChangedMs: 0, lastUpdatedMs: 0)
    }

    private static func home(_ c: JSONValue) -> (entities: [String: HAEntity], registries: Registries) {
        let raw = c["entities"]?.object ?? [:]
        let r = c["registries"]
        return (Dictionary(uniqueKeysWithValues: raw.map { ($0.key, entity($0.key, $0.value["state"]?.string ?? "", $0.value["attributes"]?.object ?? [:])) }),
                Registries(areas: r?["areas"] ?? .null, devices: r?["devices"] ?? .null, entities: r?["entities"] ?? .null))
    }

    private static func strings(_ v: JSONValue?) -> [String] { (v?.array ?? []).compactMap(\.string) }

    private static func text(_ v: SystemPage.Metric.Value, _ l: Localizer) -> String {
        switch v {
        case .missing: "–"
        case .text(let s): s
        // the web's short form; the app words it itself
        case .started(let d, let h): d > 0 ? l.t("system.monitor.uptimeDaysHours", ["days": .number(Double(d)), "hours": .number(Double(h))])
            : l.t("system.monitor.uptimeHoursAgo", ["hours": .number(Double(h))])
        }
    }

    // MARK: Like the web

    @Test func tafelLikeTheWeb() throws {
        let homes = try Self.golden.get()["homes"]?.array ?? []
        #expect(homes.count == 90)
        for c in homes {
            let (entities, registries) = Self.home(c)
            let tafel = SystemPage.tafel(entities, registries)
            #expect(tafel.level.rawValue == c["health"]?.string)
            for lang in [AppLocale.en, .de] {
                let l = Localizer(locale: lang)
                let want = Self.strings(c[lang.rawValue]?["rings"])
                let none = tafel.gauges.isEmpty ? [l.t("system.hero.noMetrics")] : []
                #expect([l.t(tafel.titleKey)] + tafel.gauges.map { l.t($0.kind.titleKey) + $0.text(l) } + none == want)
            }
        }
    }

    @Test func monitorLikeTheWeb() throws {
        for c in try Self.golden.get()["homes"]?.array ?? [] {
            let (entities, registries) = Self.home(c)
            for lang in [AppLocale.en, .de] {
                let l = Localizer(locale: lang), want = c[lang.rawValue]
                let metrics = SystemPage.metrics(entities, registries, l, now: Self.now)
                #expect(metrics.map(\.name) == Self.strings(want?["names"]))
                // the one deliberate difference: the web cuts an address to its first number
                #expect(metrics.map { Self.text($0.value, l) } == Self.strings(want?["values"]).map { $0 == "192" ? "192.0.2.7" : $0 })
                let bars = metrics.filter { $0.percent != nil }
                #expect(bars.map(\.percent) == want?["bars"]?.array?.map { $0["width"]?.number })
                #expect(bars.map { $0.load == .warning ? "warn" : $0.load.rawValue } == want?["bars"]?.array?.compactMap { $0["tone"]?.string })
            }
        }
    }

    @Test func batteriesLikeTheWeb() throws {
        for c in try Self.golden.get()["homes"]?.array ?? [] {
            let (entities, registries) = Self.home(c)
            let hidden = Set(Self.strings(c["hidden"]))
            let list = SystemPage.batteries(entities, registries, hidden: hidden, locale: Self.en)
            let known = list.filter { $0.charge != nil }
            let want = c["batteries"]
            #expect(known.compactMap(\.percent).map(Double.init) == want?["percents"]?.array?.compactMap(\.number))
            #expect(known.compactMap(\.level?.rawValue) == Self.strings(want?["tones"]))
            // equal charges: the web keeps Home Assistant's order, the app sorts by name
            #expect(known.map { "\($0.id) \($0.name)" }.sorted() == zip(Self.strings(want?["ids"]), Self.strings(want?["names"])).map { "\($0) \($1)" }.sorted())
            #expect(Double(list.filter(\.isLow).count) == c["low"]?.number)
            // the rest is what the web leaves out
            #expect(list.dropFirst(known.count).allSatisfy { $0.charge == nil })
            #expect(list.count == entities.values.filter { $0.attributes["device_class"] == "battery" && !hidden.contains($0.entityId) }.count)
        }
    }

    @Test func cardsLikeTheWeb() throws {
        let l = Localizer(locale: .en)
        for c in try Self.golden.get()["homes"]?.array ?? [] {
            let (entities, registries) = Self.home(c)
            let metrics = SystemPage.metrics(entities, registries, l, now: Self.now)
            let batteries = SystemPage.batteries(entities, registries, hidden: Set(Self.strings(c["hidden"]))).contains { $0.charge != nil }
            // the web shows the card for a metric that is "unknown", too
            let monitor = metrics.contains { entities[$0.id]?.state != "unavailable" }
            func cards(editing: Bool) -> [String] {
                SystemPage.sections(monitor: monitor, batteries: batteries, order: c["order"]?.array?.compactMap(\.string),
                                    hidden: Self.strings(c["hiddenCards"]), mobileHidden: [], compact: true, editing: editing)
            }
            #expect(cards(editing: false) == Self.strings(c["cards"]))
            #expect(cards(editing: true) == Self.strings(c["editing"]))
        }
    }

    // MARK: The app's own

    @Test func hiddenOnThePhoneOnly() {
        func cards(_ compact: Bool, _ editing: Bool = false) -> [String] {
            SystemPage.sections(monitor: true, batteries: true, order: nil, hidden: [], mobileHidden: ["activity"], compact: compact, editing: editing)
        }
        #expect(cards(true) == ["system_hero", "system_monitor", "batteries"])
        #expect(cards(false) == SystemPage.cards)
        #expect(cards(true, true) == SystemPage.cards)
    }

    @Test func ringsAreNotRepeatedInTheMonitor() {
        let own = ["processor_use": "1", "memory_use_percent": "45.7", "disk_use_percent": "31", "memory_free": "3215.6"]
        let entities = Dictionary(uniqueKeysWithValues: own.map { ("sensor.\($0)", Self.entity("sensor.\($0)", $1, ["unit_of_measurement": $0 == "memory_free" ? "MiB" : "%"])) })
        let registries = Registries(entities: own.keys.map { Self.entry("sensor.\($0)", platform: "systemmonitor") })
        let l = Localizer(locale: .de)
        let gauges = SystemPage.tafel(entities, registries).gauges
        let metrics = SystemPage.metrics(entities, registries, l, now: Self.now)
        let rows = SystemPage.monitorRows(metrics, gauges: gauges, tafelShown: true)
        #expect(rows.map(\.id) == ["sensor.memory_free"])
        #expect(rows.first?.value == .text("3,4 GB"))
        #expect(SystemPage.monitorRows(metrics, gauges: gauges, tafelShown: false).count == 4)
        // only the rings' values, or nothing that answers: no card
        #expect(SystemPage.monitorRows(metrics.filter { $0.id != "sensor.memory_free" }, gauges: gauges, tafelShown: true).isEmpty)
        let silent = SystemPage.metrics(entities.mapValues { var e = $0; e.state = "unavailable"; return e }, registries, l, now: Self.now)
        #expect(SystemPage.monitorRows(silent, gauges: [], tafelShown: false).isEmpty)
    }

    private static func entry(_ id: String, device: String? = nil, area: String? = nil, platform: String? = nil) -> EntityEntry {
        EntityEntry(entityId: id, areaId: area, deviceId: device, entityCategory: nil, hiddenBy: nil, disabledBy: nil, originalName: nil,
                    icon: nil, platform: platform, translationKey: nil, uniqueId: nil, labels: [])
    }

    private static func device(_ id: String, _ name: String, area: String? = nil) -> DeviceEntry {
        DeviceEntry(id: id, areaId: area, name: name, nameByUser: nil, manufacturer: nil, model: nil)
    }

    @Test func batteriesCarryTheDevicesName() {
        let bat: (String, String, String) -> (String, HAEntity) = { id, name, state in
            ("sensor.\(id)", Self.entity("sensor.\(id)", state, ["device_class": "battery", "friendly_name": .string(name)]))
        }
        let entities = Dictionary(uniqueKeysWithValues: [
            bat("thermostat", "Thermostat Bad Batterie", "50"), bat("own", "Fernbedienung", "50"), bat("storage", "Batteriespeicher Ladestand", "79"),
            bat("ear_l", "Kopfhörer Battery Left", "30"), bat("ear_r", "Kopfhörer Battery Right", "31"), bat("gone", "Zaun Batterie", "unavailable"),
            bat("alone", "Klingel Battery", "unknown"), bat("lamp", "Lampenschirm Akku", "80"),
        ])
        let registries = Registries(
            areas: [AreaEntry(areaId: "bad", name: "Bad"), AreaEntry(areaId: "haus", name: "Gartenhaus")],
            devices: [Self.device("d1", "Thermostat Bad", area: "bad"), Self.device("d2", "Drücker", area: "bad"), Self.device("d3", "Batteriespeicher", area: "haus"),
                      Self.device("d4", "Kopfhörer"), Self.device("d5", "Zaun", area: "haus"), Self.device("d6", "Lampe")],
            entities: [Self.entry("sensor.thermostat", device: "d1"), Self.entry("sensor.own", device: "d2"), Self.entry("sensor.storage", device: "d3", area: "bad"),
                       Self.entry("sensor.ear_l", device: "d4"), Self.entry("sensor.ear_r", device: "d4"), Self.entry("sensor.gone", device: "d5"),
                       Self.entry("sensor.lamp", device: "d6")])
        let list = SystemPage.batteries(entities, registries, locale: Self.en, ownName: { $0 == "sensor.lamp" ? "Leselicht" : nil })
        #expect(list.map(\.name) == ["Kopfhörer Left", "Kopfhörer Right", "Fernbedienung", "Thermostat Bad", "Batteriespeicher", "Leselicht", "Klingel", "Zaun"])
        // the room only where the name does not say it; the entity's own room wins over the device's
        #expect(list.map(\.room) == [nil, nil, "Bad", nil, "Bad", nil, nil, "Gartenhaus"])
        #expect(list.suffix(2).allSatisfy { $0.charge == nil && $0.level == nil && !$0.isLow })
    }

    @Test func cardsFillTheColumns() {
        #expect(SystemPage.order(stored: [], columns: 1) == SystemPage.cards)
        #expect(SystemPage.order(stored: ["batteries"], columns: 3) == ["batteries"])
        // tafel 340 with the monitor 130 below, activity and batteries beside (three), or below them (two)
        let heights = ["system_hero": 340.0, "system_monitor": 130, "activity": 660, "batteries": 700]
        func columns(_ n: Int) -> [String: Int] {
            let ids = SystemPage.order(stored: [], columns: n)
            let placed = HomeGrid.place(ids.map { (1, heights[$0]!) }, columns: n).slots.map(\.column)
            return Dictionary(uniqueKeysWithValues: zip(ids, placed))
        }
        #expect(columns(3) == ["system_hero": 0, "system_monitor": 0, "activity": 1, "batteries": 2])
        #expect(columns(2) == ["system_hero": 0, "system_monitor": 0, "activity": 0, "batteries": 1])
        #expect(SystemPage.span("activity", stored: nil) == 1)
        #expect(SystemPage.span("activity", stored: .object(["activity": 9])) == 4)
    }

    @Test func theStartInWords() {
        let l = Localizer(locale: .de)
        func text(_ d: Int, _ h: Int) -> String {
            SystemPage.Metric(id: "sensor.last_boot", family: .system, name: "", value: .started(days: d, hours: h)).text(l)
        }
        #expect(text(5, 3) == "Vor 5 Tagen, 3 Std.")
        #expect(text(1, 0) == "Vor 1 Tag, 0 Std.")
        #expect(text(0, 7) == "Vor 7 Std.")
    }

    @Test func unavailableByRoomAndIntegration() {
        let ids = ["light.a", "sensor.a", "light.b", "sensor.b", "switch.b", "sensor.car1", "sensor.car2", "sensor.loose", "sensor.none", "light.hid", "sensor.c"]
        let up: Set<String> = ["switch.b"]
        let entities = Dictionary(uniqueKeysWithValues: ids.map { ($0, Self.entity($0, up.contains($0) ? "on" : "unavailable")) })
        let registries = Registries(
            areas: [AreaEntry(areaId: "bad", name: "Bad"), AreaEntry(areaId: "flur", name: "Flur")],
            devices: [Self.device("a", "Licht", area: "flur"), Self.device("b", "Ofen", area: "bad"), Self.device("car", "Auto"),
                      Self.device("c", "Sensor", area: "flur"), Self.device("gone", "Alt", area: "removed")],
            entities: [Self.entry("light.a", device: "a", platform: "mqtt"), Self.entry("sensor.a", device: "a", platform: "mqtt"),
                       Self.entry("light.b", device: "b", platform: "mqtt"), Self.entry("sensor.b", device: "b", platform: "mqtt"),
                       Self.entry("switch.b", device: "b", platform: "mqtt"), Self.entry("sensor.car1", device: "car", platform: "audi"),
                       Self.entry("sensor.car2", device: "car", platform: "audi"), Self.entry("sensor.loose", device: "gone", platform: "mqtt"),
                       Self.entry("light.hid", device: "a", platform: "mqtt"), Self.entry("sensor.c", device: "c", platform: "zha")])
        let u = SystemPage.unavailable(entities, registries, hidden: ["light.hid"], locale: Self.en)
        #expect(u.rooms.map(\.name) == ["Flur"])
        #expect(u.rooms.first?.devices.map { "\($0.device.name) \($0.down)/\($0.total)" } == ["Licht 2/2", "Sensor 1/1"])
        #expect(u.partly.map { "\($0.device.name) \($0.down)/\($0.total)" } == ["Ofen 2/3"])
        #expect(u.elsewhere.map { "\($0.platform ?? "-") \($0.entityIds.count)" } == ["audi 2", "- 1", "mqtt 1"])
        #expect(u.devicesOut == 2)
        // the same number as in the home's health
        #expect(u.count == SystemHealth(entities, registries: registries, hidden: ["light.hid"]).count)
    }

    @Test func demoHomeAddsUp() throws {
        let demo = try DemoHome.load()
        let registries = Registries(areas: demo.registries["areas"] ?? .null, devices: demo.registries["devices"] ?? .null, entities: demo.registries["entities"] ?? .null)
        var entities = demo.entities.reduce(into: [String: HAEntity]()) { $0[$1.key] = Self.entity($1.key, $1.value["state"]?.string ?? "") }
        #expect(SystemPage.unavailable(entities, registries).count == entities.values.filter { $0.state == "unavailable" }.count)
        for id in entities.keys { entities[id]?.state = "unavailable" }
        #expect(SystemPage.unavailable(entities, registries).count == entities.count)
        #expect(SystemPage.unavailable(entities, registries).partly.isEmpty)
    }
}
