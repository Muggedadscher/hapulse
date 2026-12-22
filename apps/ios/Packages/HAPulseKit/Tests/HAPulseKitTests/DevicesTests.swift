import Foundation
import Testing
@testable import HAPulseKit

/// The Devices page against the golden cases of the web code (`Fixtures/devices.json`).
@Suite struct DevicesTests {
    private static let golden = Result { try Golden.load("devices", as: JSONValue.self) }
    private static let en = Locale(identifier: "en")

    private static func entity(_ id: String, _ raw: JSONValue) -> HAEntity {
        HAEntity(entityId: id, state: raw["state"]?.string ?? "", attributes: raw["attributes"]?.object ?? [:],
                 context: [:], lastChangedMs: 0, lastUpdatedMs: 0)
    }

    private static func registries(_ r: JSONValue?) -> Registries {
        Registries(areas: r?["areas"] ?? .null, devices: r?["devices"] ?? .null, entities: r?["entities"] ?? .null)
    }

    private static func opt(_ s: String?) -> JSONValue { s.map(JSONValue.string) ?? .null }
    private static func strings(_ v: JSONValue?) -> [String] { (v?.array ?? []).compactMap(\.string) }

    private static func json(_ d: DeviceModel) -> JSONValue {
        .object([
            "id": .string(d.id), "name": .string(d.name), "areaId": opt(d.areaId), "areaName": opt(d.areaName),
            "manufacturer": opt(d.manufacturer), "model": opt(d.model), "integration": opt(d.integration),
            "integrations": .array(d.integrations.map(JSONValue.string)), "primaryDomain": opt(d.primaryDomain),
            "entityCount": .number(Double(d.entities.count)),
            "entities": .array(d.entities.map {
                .object(["entity_id": .string($0.entityId), "domain": .string($0.domain), "name": .string($0.name),
                         "category": .string($0.category.rawValue)])
            }),
        ])
    }

    private static func options(_ list: [DeviceSearch.Option]) -> JSONValue {
        .array(list.map { .object(["id": .string($0.id), "label": .string($0.label)]) })
    }

    private static func check(_ registries: Registries, _ states: [String: JSONValue], _ want: JSONValue, _ name: String) {
        let devices = Devices.build(registries, hidden: Set(strings(want["hidden"])), locale: en) { id in states[id].map { entity(id, $0) } }
        #expect(devices.map(json) == want["devices"]?.array ?? [], "\(name)")
        let s = Devices.summary(devices)
        #expect([s.integrations, s.devices, s.entities, s.rooms].map(Double.init)
            == ["integrations", "devices", "entities", "rooms"].compactMap { want["summary"]?[$0]?.number }, "\(name)")
        for lang in [AppLocale.en, .de] {
            let search = DeviceSearch(devices, Localizer(locale: lang), locale: en)
            #expect(options(search.rooms) == want["rooms"], "\(name)")
            #expect(options(search.integrations) == want["integrations"]?[lang.rawValue], "\(name) \(lang)")
            for f in want["filters"]?.array ?? [] {
                let filter = DeviceSearch.Filter(text: f["text"]?.string ?? "", room: Devices.nonEmpty(f["room"]?.string),
                                                 integration: Devices.nonEmpty(f["integration"]?.string))
                #expect(search.matches(filter).map(\.id) == strings(f[lang.rawValue]), "\(name) \(lang) \(filter)")
            }
        }
    }

    @Test func devicesLikeTheWeb() throws {
        let homes = try Self.golden.get()["homes"]?.array ?? []
        #expect(homes.count == 40)
        for (i, home) in homes.enumerated() {
            Self.check(Self.registries(home["registries"]), home["entities"]?.object ?? [:], home, "home \(i)")
        }
    }

    @Test func demoHomeLikeTheWeb() throws {
        let demo = try DemoHome.load()
        Self.check(Self.registries(demo.registries), demo.entities, try #require(Self.golden.get()["demo"]), "demo")
    }

    @Test func integrationNames() throws {
        for c in try Self.golden.get()["labels"]?.array ?? [] {
            for lang in [AppLocale.en, .de] {
                #expect(Devices.integrationLabel(c["id"]?.string, Localizer(locale: lang)) == c[lang.rawValue]?.string)
            }
        }
    }

    // MARK: Rows

    @Test func rowControlsLikeTheWeb() throws {
        let l = Localizer(locale: .en)
        func row(_ key: String) -> String { l.t("devices.row.\(key)", ["name": .text("X")]) }
        let rows = try Self.golden.get()["rows"]?.array ?? []
        #expect(rows.count > 80)
        for c in rows {
            let e = Self.entity(c["entity"]?["entity_id"]?.string ?? "", c["entity"] ?? .null)
            var toggle: (on: Bool, label: String)?, buttons: [(label: String, enabled: Bool)] = []
            var stepper: String?, action: String?, options: [String]?, isState = false
            switch DeviceRowControl(e) {
            case .toggle(let on): toggle = (on, row("toggleAria"))
            case .lock(let locked, _): toggle = (locked, row(locked ? "unlockLabel" : "lockLabel"))
            case .climate(let t): (stepper, buttons) = (l.number(t, maxDecimals: 2) + "°", [(row("decreaseAria"), true), (row("increaseAria"), true)])
            case .number(let n): (stepper, buttons) = (n.text(n.value, l), [(row("decreaseAria"), true), (row("increaseAria"), true)])
            case .garage(let open, let stop, let close):
                buttons = [(row("openAria"), open)] + (stop ? [(row("stopAria"), true)] : []) + [(row("closeAria"), close)]
            case .cover: buttons = ["openAria", "stopAria", "closeAria"].map { (row($0), true) }
            case .media(let playing): buttons = ["previousAria", playing ? "pauseAria" : "playAria", "nextAria"].map { (row($0), true) }
            case .vacuum(let cleaning): buttons = [cleaning ? "pauseAria" : "startAria", "returnToDockAria"].map { (row($0), true) }
            case .choice(_, let o): options = o
            case .press: action = row("pressLabel")
            case .activate: action = row("activateLabel")
            case .run: action = row("runLabel")
            case .state: isState = true
            }
            #expect(toggle?.on == c["toggle"]?["on"]?.bool, "\(e)")
            #expect(toggle?.label == c["toggle"]?["label"]?.string, "\(e)")
            #expect(buttons.map(\.label) == (c["buttons"]?.array ?? []).compactMap { $0["label"]?.string }, "\(e)")
            #expect(buttons.map(\.enabled) == (c["buttons"]?.array ?? []).compactMap { $0["enabled"]?.bool }, "\(e)")
            #expect(stepper == c["stepper"]?.string, "\(e)")
            #expect(action == c["action"]?.string, "\(e)")
            #expect(options == c["options"]?.array?.compactMap(\.string), "\(e)")
            #expect(isState == (c["text"]?.string != nil), "\(e)")
        }
    }

    @Test func aBusyLockSendsNothing() {
        func lock(_ s: String) -> DeviceRowControl { DeviceRowControl(Self.entity("lock.x", .object(["state": .string(s)]))) }
        #expect(lock("locked") == .lock(locked: true, busy: false))
        #expect(lock("unlocking") == .lock(locked: false, busy: true))
        #expect(lock("unavailable") == .lock(locked: false, busy: true))
    }

    @Test func numberStepsStayOnTheGrid() throws {
        func number(_ state: String, _ a: [String: JSONValue]) -> NumberStep? {
            NumberStep(Self.entity("number.x", .object(["state": .string(state), "attributes": .object(a)])))
        }
        let n = try #require(number("0.2", ["step": .number(0.1), "min": .number(0), "max": .number(0.35)]))
        #expect(n.stepped(from: 0.2, up: true) == 0.3)
        #expect(n.stepped(from: 0.3, up: true) == 0.35)
        #expect(n.stepped(from: 0.05, up: false) == 0)
        // no limits, step 1
        let free = try #require(number("-1.5", [:]))
        #expect(free.stepped(from: -1.5, up: false) == -2.5)
        #expect(number("unavailable", [:]) == nil)
    }

    // MARK: Page and window

    @Test func roomsAndGroupsOfTheList() {
        func device(_ id: String, _ area: String?, _ name: String?, _ entities: [DeviceEntityRef] = []) -> DeviceModel {
            DeviceModel(id: id, name: id, areaId: area, areaName: name, integrations: [], entities: entities)
        }
        let sections = DeviceSearch.sections([device("a", "k", "Küche"), device("b", "k", "Küche"), device("c", "gone", nil), device("d", nil, nil)])
        #expect(sections.map(\.name) == ["Küche", nil])
        #expect(sections.map { $0.devices.map(\.id) } == [["a", "b"], ["c", "d"]])
        let refs = [("sensor.a", DeviceCategory.sensors), ("light.a", .controls), ("sensor.b", .diagnostic)]
            .map { DeviceEntityRef(entityId: $0.0, domain: "x", name: "x", category: $0.1) }
        #expect(Devices.groups(device("x", nil, nil, refs)).map(\.category) == [.controls, .sensors, .diagnostic])
    }

    @Test func stateOfADevice() {
        let refs = ["light.a", "sensor.b"].map { DeviceEntityRef(entityId: $0, domain: "x", name: "x", category: .controls) }
        let d = DeviceModel(id: "x", name: "x", integrations: [], entities: refs)
        func states(_ a: String, _ b: String) -> (String) -> HAEntity? {
            { Self.entity($0, .object(["state": .string($0 == "light.a" ? a : b)])) }
        }
        #expect(Devices.isActive(d, entity: states("on", "5")))
        #expect(!Devices.isActive(d, entity: states("off", "5")))
        #expect(!Devices.isUnavailable(d, entity: states("unavailable", "5")))
        #expect(Devices.isUnavailable(d, entity: states("unavailable", "unavailable")))
        #expect(Devices.isUnavailable(d) { _ in nil })
    }

    @Test func symbolAndColourByTheMainPart() {
        func look(_ states: [(String, String, [String: JSONValue])], config: Set<String> = [], integration: String = "mqtt") -> DeviceLook {
            let refs = states.map { id, _, _ in
                let domain = EntityDisplay.domainOf(id)
                return DeviceEntityRef(entityId: id, domain: domain, name: id,
                                       category: Devices.category(domain: domain, entityCategory: config.contains(id) ? "config" : nil))
            }
            let controls = refs.map(\.domain).filter(Devices.controlDomains.contains)
            let d = DeviceModel(id: "x", name: "x", integrations: [integration],
                                primaryDomain: Devices.mostCommon(controls.isEmpty ? refs.map(\.domain) : controls), entities: refs)
            return DeviceLook(d) { id in
                states.first { $0.0 == id }.map { Self.entity(id, .object(["state": .string($0.1), "attributes": .object($0.2)])) }
            }
        }
        // a thermostat with more number fields than thermostats, heating
        let thermostat = look([("number.a", "1", [:]), ("number.b", "1", [:]), ("climate.a", "heat", ["hvac_action": "heating"])])
        #expect(thermostat.icon == "thermometer" && thermostat.tone == .heat)
        // set to heat, but warm enough: no colour
        #expect(look([("climate.a", "heat", ["hvac_action": "idle"])]).tone == nil)
        #expect(look([("light.a", "off", [:]), ("light.b", "on", [:])]).tone == .light)
        #expect(look([("light.a", "unavailable", [:])]).tone == nil)
        // the status light of a loudspeaker is a setting
        let speaker = look([("light.led", "on", [:]), ("media_player.a", "idle", [:])], config: ["light.led"])
        #expect(speaker.icon == "speaker" && speaker.tone == nil)
        // a router's access switch is a setting: the plug, without a colour
        let access = look([("switch.net", "on", [:])], config: ["switch.net"])
        #expect(access.icon == "plug" && access.tone == nil)
        #expect(look([("cover.a", "open", ["device_class": "garage"])]) == look([("cover.a", "opening", ["device_class": "garage"])]))
        #expect(look([("cover.a", "open", ["device_class": "garage"])]).tone == .open)
        #expect(look([("cover.a", "open", [:])]).tone == nil)
        #expect(look([("lock.a", "unlocked", [:])]).tone == .open)
        #expect(look([("sensor.a", "5", [:])]).icon == "gauge")
        #expect(look([("sensor.a", "5", [:])], integration: "mobile_app").icon == "smartphone")
        #expect(look([("select.a", "x", [:])]).icon == "cpu")
        for d in DeviceLook.parts + ["switch", "sensor", "button", "x"] {
            #expect(IconLibrary.all["lucide.\(DeviceLook.icon(d))"] != nil, "\(d)")
        }
    }

    @Test func entityNamesWithoutTheDevice() {
        #expect(Devices.rowName("Luftfilter Kindersicherung", device: "Luftfilter") == "Kindersicherung")
        #expect(Devices.rowName("luftfilter - filter", device: "Luftfilter") == "Filter")
        #expect(Devices.rowName("Luftfilter", device: "Luftfilter") == "Luftfilter")
        #expect(Devices.rowName("Lampenschirm", device: "Lampe") == "Lampenschirm")
        #expect(Devices.rowName("Lamp 2", device: "Lamp") == "2")
        #expect(Devices.rowName("Akku", device: "") == "Akku")
    }

    // MARK: Hiding

    @Test func hidingLikeTheWeb() {
        #expect(Devices.hiding(["b", "c", "b"], true, in: ["a", "b"]) == ["a", "b", "c"])
        #expect(Devices.hiding(["a", "c"], false, in: ["a", "b", "c"]) == ["b"])
        #expect(Devices.hiding([], true, in: ["a"]) == ["a"])
    }

    /// Editing a device's window: with its hidden entities, and the page leaves the device out once all are hidden.
    @Test func aDeviceWithItsHiddenEntities() throws {
        let home = try DemoHome.load().localized(.de).withAirFilter()
        let r = home.registries
        let registries = Registries(areas: r["areas"] ?? .null, devices: r["devices"] ?? .null, entities: r["entities"] ?? .null)
        let entity: (String) -> HAEntity? = { id in home.entities[id].map { Self.entity(id, $0) } }
        let all = Devices.build(registries, entity: entity)
        for d in all { #expect(Devices.device(d.id, registries, entity: entity) == d) }
        #expect(Devices.device("gone", registries, entity: entity) == nil)

        let filter = try #require(all.first { $0.id == "dev_air_filter" })
        let ids = filter.entities.map(\.entityId)
        #expect(!Devices.isHidden(filter, []) && !Devices.isHidden(filter, Array(ids.dropLast())) && Devices.isHidden(filter, ["x"] + ids))
        #expect(!Devices.build(registries, hidden: Set(ids), entity: entity).contains { $0.id == filter.id })
        #expect(Devices.build(registries, hidden: Set(ids.dropLast()), entity: entity).first { $0.id == filter.id }?.entities.count == 1)
    }

    /// Hiding is written over the list Home Assistant holds at that moment, and only by an admin.
    @MainActor @Test func hidingKeepsWhatAnotherAdminHid() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setSystemData(HomeSession.globalKey, SettingsWriteTests.globalDoc)
        let s = try SettingsWriteTests().session(ha)
        await s.start()
        try await eventuallyMain("managed") { s.canEditLayout && s.managed }
        #expect(!s.setHidden([], true))
        #expect(s.setHidden(["sensor.a", "sensor.b"], true))
        #expect(s.running == 1) // going into the background waits for it (`AppController.pause`)
        #expect(Set(s.settings.hiddenEntities).isSuperset(of: ["sensor.a", "sensor.b"])) // at once
        await s.flushSettings()
        #expect(s.running == 0)
        func stored() async throws -> [String] {
            let v = await ha.systemValue(HomeSession.globalKey)
            return try #require(v?["settings"]?["customization"]?["hiddenEntities"]?.array).compactMap(\.string)
        }
        #expect(try await Set(stored()).isSuperset(of: ["sensor.a", "sensor.b"]))

        // between this app's two writes another admin's document lands, with one more hidden
        var other = try #require(await ha.systemValue(HomeSession.globalKey)?.object)
        other["rev"] = 99
        other["settings"] = .object(SettingsRules.mergeGlobal(other["settings"]?.object ?? [:],
                                                              ["customization": ["hiddenEntities": ["sensor.b", "sensor.other"]]]))
        await ha.injectAfterSystemWrite(.object(other))
        s.setHidden(["sensor.a"], false)
        s.setHidden(["sensor.c"], true)
        #expect(!s.settings.hiddenEntities.contains("sensor.other"))
        await s.flushSettings()
        #expect(try await stored() == ["sensor.b", "sensor.other", "sensor.c"])
        try await eventuallyMain("settled") { s.settings.hiddenEntities == ["sensor.b", "sensor.other", "sensor.c"] }
        await s.stop()
    }

    @MainActor @Test func hidingWithoutManagementAndWithoutRights() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        await ha.setUserData(HomeSession.snapshotKey, .object([
            "theme": "ocean", "mode": "dark", "language": "auto",
            "customization": .object(["favorites": ["light.a"], "hiddenEntities": ["sensor.x"], "futureField": 7]),
        ]))
        let s = try SettingsWriteTests().session(ha)
        await s.start()
        try await eventuallyMain("ready") { s.canEditLayout && !s.managed }
        s.setHidden(["sensor.a"], true)
        s.toggleFavorite("sensor.a")
        await s.flushSettings()
        let c = try #require(await ha.userValue(HomeSession.snapshotKey)?["customization"]?.object)
        #expect(c["hiddenEntities"] == ["sensor.x", "sensor.a"] && c["favorites"] == ["light.a", "sensor.a"] && c["futureField"] == 7)
        await s.stop()

        let ha2 = DemoHA(home: try DemoHome.load())
        await ha2.setAdmin(false)
        let s2 = try SettingsWriteTests().session(ha2)
        await s2.start()
        try await eventuallyMain("ready") { s2.canSaveSettings && s2.user != nil }
        #expect(!s2.setHidden(["sensor.a"], true))
        await s2.flushSettings()
        #expect(s2.settings.hiddenEntities.isEmpty)
        #expect(await ha2.userValue(HomeSession.snapshotKey) == nil)
        await s2.stop()
    }

    // MARK: Health

    @Test func healthLikeTheWeb() throws {
        let cases = try Self.golden.get()["health"]?.array ?? []
        #expect(cases.count == 300)
        for (i, c) in cases.enumerated() {
            var entities: [String: HAEntity] = [:]
            for (id, raw) in c["entities"]?.object ?? [:] { entities[id] = Self.entity(id, raw) }
            let h = SystemHealth(entities, registries: Registries(areas: .null, devices: .null, entities: c["registry"] ?? .null),
                                 hidden: Set(Self.strings(c["hidden"])))
            #expect(h.level.rawValue == c["out"]?["health"]?.string, "case \(i)")
            #expect(h.titleKey == c["out"]?["titleKey"]?.string, "case \(i)")
            #expect(h.count.map(Double.init) == c["out"]?["titleCount"]?.number, "case \(i)")
        }
    }

    // MARK: Demo

    /// The demo's air filter (`-hp-airfilter`) has the rows the UI test works with.
    @Test func demoAirFilter() throws {
        let home = try DemoHome.load().localized(.de).withAirFilter()
        let r = home.registries
        let registries = Registries(areas: r["areas"] ?? .null, devices: r["devices"] ?? .null, entities: r["entities"] ?? .null)
        let entity: (String) -> HAEntity? = { id in home.entities[id].map { Self.entity(id, $0) } }
        let devices = Devices.build(registries, locale: Locale(identifier: "de"), entity: entity)
        #expect(devices.count == 27)
        let filter = try #require(devices.first { $0.id == "dev_air_filter" })
        #expect(filter.areaName == "Wohnzimmer")
        #expect(Devices.groups(filter).map(\.entities.count) == [4, 2, 2, 1])
        #expect(DeviceLook(filter, entity: entity).icon == "fan")
        func control(_ id: String) throws -> DeviceRowControl { DeviceRowControl(try #require(entity(id))) }
        #expect(try control("switch.demo_filter_backlight") == .toggle(on: true))
        #expect(try control("select.demo_filter_index") == .choice(current: "PM2.5", options: ["PM2.5", "Allergene"]))
        #expect(try control("button.demo_filter_reset") == .press)
        guard case .number(let n) = try control("number.demo_filter_brightness") else { Issue.record("no number"); return }
        #expect(n.stepped(from: n.value, up: true) == 75)
    }
}
