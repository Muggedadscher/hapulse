import Foundation

/// The demo home of the web (`packages/core/src/demo.ts`), exported at a fixed clock. Used for the demo mode, the
/// screenshots in CI and tests, so app and web show the same home.
public struct DemoHome: Sendable {
    /// The instant the demo data were computed for (ISO 8601).
    public let now: Date
    public var registries: JSONValue
    public var entities: [String: JSONValue]
    public var notifications: [JSONValue]
    /// Home Assistant's energy settings of the demo (`DEMO_ENERGY_PREFS`); its statistics are made up (`DemoEnergy`).
    public var energyPrefs: JSONValue = .null
    /// The front-door controller, when the demo home has one (`withDoor`).
    var door: DemoDoor?
    /// Music Assistant's library of the demo by kind (`DEMO_MA_LIBRARY`)
    public var music: JSONValue = .null
    /// What the demo's user has changed in the settings (`customization`)
    var customization: JSONObject = [:]

    public static func load() throws -> DemoHome {
        guard let url = Resources.url("demo.json") else { throw CocoaErrorShim.missing("demo.json") }
        let raw = try JSONParser.parse(String(decoding: Data(contentsOf: url), as: UTF8.self))
        guard let nowText = raw["now"]?.string, let now = ISO8601.parse(nowText) else { throw CocoaErrorShim.missing("now") }
        var home = DemoHome(now: now, registries: raw["registries"] ?? .null, entities: raw["entities"]?.object ?? [:],
                            notifications: raw["notifications"]?.array ?? [])
        home.energyPrefs = raw["energyPrefs"] ?? .null
        home.music = raw["music"] ?? .null
        return home
    }

    /// A Reolink-style doorbell for screenshots and UI tests (`-hp-doorbell`): the web's demo has none, so the plain demo
    /// stays the web's home. The press sensor (translation key `visitor`) on a device in the hallway.
    public static let doorbellEntity = "binary_sensor.demo_klingel_besucher"
    /// its quick replies; the admin's setting gives it the front door's lock (`DemoHA`)
    public static let doorbellReplies = "select.demo_klingel_schnellantwort"
    public static let doorbellLock = "lock.front_door"
    /// the chime in the hallway that rings with it
    public static let chimeTone = "select.demo_gong_klingelton"
    public static let chimeVolume = "number.demo_gong_lautstaerke"

    public func withDoorbell(name: String = "Klingel Haustür") -> DemoHome {
        var home = self
        let at = JSONValue.string(ISO8601.string(now))
        home.entities[Self.doorbellEntity] = .object([
            "entity_id": .string(Self.doorbellEntity), "state": "off",
            "attributes": .object(["friendly_name": .string(name + " Besucher")]),
            "last_changed": at, "last_updated": at,
        ])
        // the doorbell's quick replies, as a Reolink offers the messages recorded in its app
        home.entities[Self.doorbellReplies] = .object([
            "entity_id": .string(Self.doorbellReplies), "state": "off",
            "attributes": .object(["friendly_name": .string(name + " Schnellantwort"),
                                   "options": ["off", "Komme gleich", "Bitte vor die Tür stellen"]]),
            "last_changed": at, "last_updated": at,
        ])
        home.entities[Self.chimeTone] = .object([
            "entity_id": .string(Self.chimeTone), "state": "originaltune",
            "attributes": .object(["friendly_name": "Gong Flur Klingelton", "options": ["off", "citybird", "originaltune", "pianokey"]]),
            "last_changed": at, "last_updated": at,
        ])
        home.entities[Self.chimeVolume] = .object([
            "entity_id": .string(Self.chimeVolume), "state": "3",
            "attributes": .object(["friendly_name": "Gong Flur Lautstärke", "min": 0, "max": 4, "step": 1]),
            "last_changed": at, "last_updated": at,
        ])
        // the two loudspeakers can play an announcement (PLAY_MEDIA, MEDIA_ANNOUNCE); the TV cannot
        for id in ["media_player.kitchen_speaker", "media_player.bedroom_speaker"] {
            guard var e = home.entities[id]?.object, var a = e["attributes"]?.object, let f = a["supported_features"]?.number else { continue }
            a["supported_features"] = .number(Double(Int64(f) | DoorbellSpeakers.playMedia | DoorbellSpeakers.announce))
            e["attributes"] = .object(a)
            home.entities[id] = .object(e)
        }
        var r = registries.object ?? [:]
        r["devices"] = .array((r["devices"]?.array ?? []) + [.object([
            "id": "dev_doorbell", "area_id": "hallway", "name": .string(name), "manufacturer": "Reolink", "model": "Video Doorbell"]), .object([
            "id": "dev_doorbell_chime", "area_id": "hallway", "name": "Gong Flur", "manufacturer": "Reolink", "model": "Chime", "via_device_id": "dev_doorbell"])])
        r["entities"] = .array((r["entities"]?.array ?? []) + [.object([
            "entity_id": .string(Self.doorbellEntity), "device_id": "dev_doorbell", "area_id": .null, "disabled_by": .null,
            "entity_category": .null, "hidden_by": .null, "platform": "reolink", "translation_key": "visitor"]), .object([
            "entity_id": .string(Self.doorbellReplies), "device_id": "dev_doorbell", "area_id": .null, "disabled_by": .null,
            "entity_category": "config", "hidden_by": .null, "platform": "reolink", "translation_key": "play_quick_reply_message"]), .object([
            "entity_id": .string(Self.chimeTone), "device_id": "dev_doorbell_chime", "area_id": .null, "disabled_by": .null,
            "entity_category": "config", "hidden_by": .null, "platform": "reolink", "translation_key": "visitor_tone"]), .object([
            "entity_id": .string(Self.chimeVolume), "device_id": "dev_doorbell_chime", "area_id": .null, "disabled_by": .null,
            "entity_category": "config", "hidden_by": .null, "platform": "reolink", "translation_key": "volume"])])
        home.registries = .object(r)
        return home
    }

    /// An air filter in the living room with every kind of row a device's window has: switches, choices, numbers,
    /// sensors (`-hp-airfilter`, screenshots and UI tests).
    public func withAirFilter() -> DemoHome {
        var home = self
        let at = JSONValue.string(ISO8601.string(now))
        let device = "Luftfilter"
        var entries: [JSONValue] = []
        func add(_ id: String, _ name: String, _ state: String, _ attributes: JSONObject = [:], category: String? = nil) {
            var a = attributes
            a["friendly_name"] = .string(name.isEmpty ? device : "\(device) \(name)")
            home.entities[id] = .object(["entity_id": .string(id), "state": .string(state), "attributes": .object(a),
                                         "last_changed": at, "last_updated": at])
            entries.append(.object(["entity_id": .string(id), "device_id": "dev_air_filter", "area_id": .null, "disabled_by": .null,
                                    "entity_category": category.map(JSONValue.string) ?? .null, "hidden_by": .null, "platform": "demo_filter"]))
        }
        add("fan.demo_filter", "", "on")
        add("switch.demo_filter_backlight", "Hintergrundbeleuchtung", "on")
        add("select.demo_filter_index", "Bevorzugter Index", "PM2.5", ["options": ["PM2.5", "Allergene"]])
        add("button.demo_filter_reset", "Filter zurücksetzen", "unknown")
        add("sensor.demo_filter_pm25", "PM2.5", "4", ["unit_of_measurement": "µg/m³", "device_class": "pm25"])
        add("sensor.demo_filter_left", "Verbleibende Zeit", "unavailable")
        add("number.demo_filter_brightness", "Helligkeit der Anzeige", "50",
            ["min": 0, "max": 100, "step": 25, "unit_of_measurement": "%"], category: "config")
        add("switch.demo_filter_lock", "Kindersicherung", "off", category: "config")
        add("sensor.demo_filter_rssi", "RSSI", "-41", ["unit_of_measurement": "dBm"], category: "diagnostic")
        var r = registries.object ?? [:]
        r["devices"] = .array((r["devices"]?.array ?? []) + [.object([
            "id": "dev_air_filter", "area_id": "living_room", "name": .string(device), "manufacturer": "Demo", "model": "Air 400"])])
        r["entities"] = .array((r["entities"]?.array ?? []) + entries)
        home.registries = .object(r)
        return home
    }

    /// A home whose overview has something to show in every card (`-hp-overview on`, screenshots and UI tests): heating in
    /// more rooms, one of them without a connection, blinds at different heights, a second dehumidifier, cool weather with
    /// two sources.
    public func withOverview() -> DemoHome {
        var home = self
        // the blinds card is hidden until somebody shows it (web `DEFAULT_CUSTOMIZATION`)
        home.customization["hiddenSections"] = .array([])
        home.customization["weatherEntity"] = "weather.home"
        let at = JSONValue.string(ISO8601.string(now))
        var devices: [JSONValue] = [], entries: [JSONValue] = []
        func set(_ id: String, _ state: String, _ attributes: JSONObject) {
            let old = home.entities[id]?["attributes"]?.object ?? [:]
            home.entities[id] = .object(["entity_id": .string(id), "state": .string(state),
                                         "attributes": .object(old.merging(attributes) { $1 }), "last_changed": at, "last_updated": at])
        }
        func add(_ id: String, _ name: String, area: String, _ state: String, _ attributes: JSONObject) {
            let device = "dev_" + id.replacing(".", with: "_")
            set(id, state, attributes.merging(["friendly_name": .string(name)]) { $1 })
            devices.append(.object(["id": .string(device), "area_id": .string(area), "name": .string(name), "manufacturer": "Demo", "model": "Demo"]))
            entries.append(.object(["entity_id": .string(id), "device_id": .string(device), "area_id": .null, "disabled_by": .null,
                                    "entity_category": .null, "hidden_by": .null, "platform": "demo"]))
        }
        func heating(_ id: String, _ name: String, area: String, now: Double, to: Double, _ action: String, state: String = "heat") {
            add("climate." + id, name, area: area, state, [
                "current_temperature": .number(now), "temperature": .number(to), "hvac_action": .string(action), "hvac_modes": ["off", "heat"],
                "min_temp": 5, "max_temp": 30, "target_temp_step": 0.5])
        }
        heating("demo_kitchen", "Thermostat Küche", area: "kitchen", now: 20.6, to: 21, "heating")
        heating("demo_office", "Thermostat Büro", area: "office", now: 20.1, to: 20, "idle")
        heating("demo_bathroom", "Thermostat Bad", area: "bathroom", now: 22.4, to: 23, "heating")
        heating("demo_hallway", "Thermostat Flur", area: "hallway", now: 18, to: 18, "idle", state: "unavailable")
        func blind(_ id: String, _ name: String, area: String, _ position: Double) {
            add("cover." + id, name, area: area, position > 0 ? "open" : "closed",
                ["device_class": "shutter", "current_position": .number(position), "supported_features": 15])
        }
        blind("demo_living_left", "Rollladen links", area: "living_room", 100)
        blind("demo_living_right", "Rollladen rechts", area: "living_room", 60)
        blind("demo_living_door", "Rollladen Terrassentür", area: "living_room", 100)
        blind("demo_kitchen", "Rollladen Küche", area: "kitchen", 35)
        blind("demo_office", "Rollladen Büro", area: "office", 0)
        set("cover.bedroom_blinds", "closed", ["supported_features": 15])
        add("humidifier.demo_office", "Luftentfeuchter Büro", area: "office", "off",
            ["device_class": "dehumidifier", "current_humidity": 54, "humidity": 55, "min_humidity": 30, "max_humidity": 80])
        set("weather.home", "cloudy", ["friendly_name": "Deutscher Wetterdienst", "temperature": 8, "humidity": 79, "wind_speed": 27,
                                       "wind_gust_speed": 46, "dew_point": 4.5, "pressure": 1028, "visibility": 47, "uv_index": 1])
        add("weather.demo_other", "Forecast Zuhause", area: "hallway", "partlycloudy", ["temperature": 9, "temperature_unit": "°C", "humidity": 74, "wind_speed": 21])
        var r = registries.object ?? [:]
        r["devices"] = .array((r["devices"]?.array ?? []) + devices)
        r["entities"] = .array((r["entities"]?.array ?? []) + entries)
        home.registries = .object(r)
        return home
    }

    /// A home where the System page has something to say (`-hp-system on`, screenshots and UI tests): sensors that do not
    /// report, a room device that is gone, one that answers in part, an integration without rooms; the last changes stand
    /// around `clock` instead of the demo's fixed day. `busy`: the server is loaded and two batteries are low.
    public func withSystem(busy: Bool = false, clock: Date = Date()) -> DemoHome {
        var home = self
        var devices: [JSONValue] = [], entries: [JSONValue] = []
        func set(_ id: String, _ state: String, _ attributes: JSONObject = [:], changed: Double) {
            let old = home.entities[id]
            let at = JSONValue.string(ISO8601.string(clock.addingTimeInterval(-changed * 60)))
            home.entities[id] = .object(["entity_id": .string(id), "state": .string(state),
                                         "attributes": .object((old?["attributes"]?.object ?? [:]).merging(attributes) { $1 }),
                                         "last_changed": at, "last_updated": at])
        }
        func device(_ id: String, _ name: String, area: String?, model: String, platform: String, _ parts: [(id: String, name: String, state: String, kind: String?)]) {
            devices.append(.object(["id": .string(id), "area_id": area.map(JSONValue.string) ?? .null, "name": .string(name),
                                    "manufacturer": "Demo", "model": .string(model)]))
            for p in parts {
                var a: JSONObject = ["friendly_name": .string("\(name) \(p.name)")]
                if let kind = p.kind { a["device_class"] = .string(kind) }
                if p.kind == "battery" { a["unit_of_measurement"] = "%"; a["state_class"] = "measurement" }
                set(p.id, p.state, a, changed: 3000)
                entries.append(.object(["entity_id": .string(p.id), "device_id": .string(id), "area_id": .null, "disabled_by": .null,
                                        "entity_category": .null, "hidden_by": .null, "platform": .string(platform)]))
            }
        }
        device("dev_demo_window", "Fenstersensor Büro", area: "office", model: "Contact", platform: "mqtt",
               [("binary_sensor.demo_window", "Fenster", "unavailable", "window"), ("sensor.demo_window_battery", "Batterie", "unavailable", "battery")])
        device("dev_demo_motion", "Bewegungsmelder Küche", area: "kitchen", model: "Motion", platform: "mqtt",
               [("binary_sensor.demo_motion", "Bewegung", "off", "motion"), ("sensor.demo_motion_battery", "Batterie", "unknown", "battery"),
                ("sensor.demo_motion_light", "Helligkeit", "unavailable", "illuminance")])
        device("dev_demo_tablet", "Tablet Wohnzimmer", area: "living_room", model: "Tablet", platform: "mobile_app",
               [("sensor.demo_tablet_battery", "Batterie", "40", "battery")])
        device("dev_demo_climate", "Klimasensor Bad", area: "bathroom", model: "Climate", platform: "mqtt",
               [("sensor.demo_climate_humidity", "Feuchte", "61", "humidity"), ("sensor.demo_climate_battery", "Batterie", busy ? "9" : "55", "battery")])
        device("dev_demo_car", "Auto", area: nil, model: "Car", platform: "demo_car",
               [("sensor.demo_car_range", "Reichweite", "unavailable", "distance"), ("binary_sensor.demo_car_door", "Tür", "unavailable", "door")])
        for (i, id) in ["light.living_room_ceiling", "binary_sensor.hallway_motion", "light.kitchen_ceiling", "media_player.living_room_tv",
                        "binary_sensor.front_door", "lock.front_door", "switch.coffee_machine", "light.bedroom_ceiling"].enumerated() {
            guard let state = home.entities[id]?["state"]?.string else { continue }
            set(id, state, id == "media_player.living_room_tv" ? ["device_class": "tv"] : [:], changed: Double(i * i) * 11 + 2)
        }
        for (id, name) in [("processor_temperature", "Prozessortemperatur"), ("memory_free", "Freier Arbeitsspeicher"), ("disk_free", "Freier Speicher"),
                           ("network_throughput_in_eth0", "Empfang eth0"), ("network_throughput_out_eth0", "Senden eth0"), ("last_boot", "Letzter Start")] {
            guard let state = home.entities["sensor.\(id)"]?["state"]?.string else { continue }
            set("sensor.\(id)", state, ["friendly_name": .string(name)], changed: 7400)
        }
        set("sensor.last_boot", ISO8601.string(clock.addingTimeInterval(-(5 * 24 + 3.5) * 3600)), changed: 7400)
        if busy {
            set("sensor.processor_use", "82", changed: 1)
            set("sensor.hallway_motion_battery", "18", changed: 90)
        }
        var r = registries.object ?? [:]
        r["devices"] = .array((r["devices"]?.array ?? []) + devices)
        r["entities"] = .array((r["entities"]?.array ?? []) + entries)
        home.registries = .object(r)
        return home
    }

    /// A home in which little changes: only the newest `count` changes are listed (`RecentActivity.list`).
    func withChanges(_ count: Int) -> DemoHome {
        var home = self
        func at(_ id: String) -> Date { home.entities[id]?["last_changed"]?.string.flatMap(ISO8601.parse) ?? .distantPast }
        let listed = home.entities.keys.filter { RecentActivity.domains.contains(String($0.prefix { $0 != "." })) }
            .sorted { at($0) != at($1) ? at($0) > at($1) : $0 < $1 }
        for id in listed.dropFirst(count) {
            guard var entity = home.entities[id]?.object else { continue }
            entity["attributes"] = .object((entity["attributes"]?.object ?? [:]).merging(["entity_category": "diagnostic"]) { $1 })
            home.entities[id] = .object(entity)
        }
        return home
    }

    /// Two smoke and two water sensors, all quiet, for the notifications (`-hp-sensors on`; the sign-in demo has them always,
    /// the web's demo has none).
    public func withSensors(locale: AppLocale) -> DemoHome {
        var home = self
        let l = Localizer(locale: locale)
        let at = JSONValue.string(ISO8601.string(now))
        let areas = Dictionary((registries["areas"]?.array ?? []).compactMap { a in a["area_id"]?.string.flatMap { id in a["name"]?.string.map { (id, $0) } } },
                               uniquingKeysWith: { a, _ in a })
        var entries: [JSONValue] = [], devices: [JSONValue] = []
        for (kind, area) in [("smoke", "hallway"), ("smoke", "bedroom"), ("moisture", "bathroom"), ("moisture", "kitchen")] {
            guard let room = areas[area] else { continue }
            let id = "binary_sensor.demo_\(kind)_\(area)", device = "dev_demo_\(kind)_\(area)"
            let name = l.t(kind == "smoke" ? "notify.demo.smoke" : "notify.demo.leak", ["room": .text(room)])
            home.entities[id] = .object(["entity_id": .string(id), "state": "off", "last_changed": at, "last_updated": at,
                                         "attributes": .object(["friendly_name": .string(name), "device_class": .string(kind)])])
            devices.append(.object(["id": .string(device), "area_id": .string(area), "name": .string(name), "manufacturer": "Demo", "model": "Demo"]))
            entries.append(.object(["entity_id": .string(id), "device_id": .string(device), "area_id": .null, "disabled_by": .null,
                                    "entity_category": .null, "hidden_by": .null, "platform": "demo"]))
        }
        var r = registries.object ?? [:]
        r["devices"] = .array((r["devices"]?.array ?? []) + devices)
        r["entities"] = .array((r["entities"]?.array ?? []) + entries)
        home.registries = .object(r)
        return home
    }

    /// The demo home's alarm in another state (`-hp-alarm triggered`, screenshots and UI tests); `two`: it has gone off
    /// and the garage has a panel of its own.
    public func withAlarm(_ state: String) -> DemoHome {
        var home = self
        let id = "alarm_control_panel.home"
        guard let panel = home.entities[id]?.object else { return home }
        var house = panel
        house["state"] = .string(state == "two" ? "triggered" : state)
        home.entities[id] = .object(house)
        if state == "two" {
            var garage = panel
            var a = garage["attributes"]?.object ?? [:]
            a["friendly_name"] = "Garage"
            garage["attributes"] = .object(a)
            garage["entity_id"] = "alarm_control_panel.garage"
            home.entities["alarm_control_panel.garage"] = .object(garage)
        }
        return home
    }

    /// The same home with these entities without a connection, for screenshots and UI tests (`-hp-unavailable`): the
    /// web's demo has none. Unknown ids do nothing.
    public func unavailable(_ ids: [String]) -> DemoHome {
        states(Dictionary(ids.map { ($0, "unavailable") }, uniquingKeysWith: { a, _ in a }))
    }

    /// The same home with these states, for screenshots and UI tests (`-hp-states`). Unknown ids do nothing.
    public func states(_ states: [String: String]) -> DemoHome {
        var home = self
        for (id, state) in states {
            guard var o = home.entities[id]?.object else { continue }
            o["state"] = .string(state)
            home.entities[id] = .object(o)
        }
        return home
    }

    /// The words of the demo home in one language (`packages/core/locales/demo/<locale>.json`).
    struct Words: Decodable {
        /// by the web demo's own text: names of rooms, devices, scenes and bins, the notifications' texts
        var names: [String: String]
        /// Home Assistant's state words under Home Assistant's keys (`component.media_player.…`)
        var states: [String: String]

        static let none = Words(names: [:], states: [:])

        /// No file or a broken one leaves the demo in the web's words.
        static func load(_ locale: String) -> Words {
            guard let url = Resources.url("locales/demo/\(locale).json"), let data = try? Data(contentsOf: url) else { return .none }
            return (try? JSONDecoder().decode(Words.self, from: data)) ?? .none
        }
    }

    /// The same home as somebody speaking `locale` would have named it, with a name for the home itself
    /// (`zone.home`; the web's demo has none). Ids, states and numbers stay, so every rule sees the same home.
    /// Names without a translation stay as they are (people, what no page of the app shows yet).
    public func localized(_ locale: AppLocale) -> DemoHome {
        let names = Words.load(locale.rawValue).names
        func word(_ v: JSONValue?) -> JSONValue? { v?.string.flatMap { names[$0] }.map(JSONValue.string) }
        func translate(_ o: JSONObject, _ keys: [String]) -> JSONObject {
            var o = o
            for k in keys { if let w = word(o[k]) { o[k] = w } }
            return o
        }
        func each(_ list: JSONValue?, _ keys: [String]) -> JSONValue {
            .array((list?.array ?? []).map { $0.object.map { .object(translate($0, keys)) } ?? $0 })
        }
        var entities = entities.mapValues { e -> JSONValue in
            guard var o = e.object, var a = o["attributes"]?.object else { return e }
            a = translate(a, ["friendly_name"])
            // an automation's group is a word of the home too
            if e["entity_id"]?.string?.hasPrefix("automation.") == true { a = translate(a, ["category"]) }
            // the bins are named after the collection's type
            if let types = a["types"]?.array { a["types"] = .array(types.map { word($0) ?? $0 }) }
            if a["upcoming"]?.array != nil { a["upcoming"] = each(a["upcoming"], ["type"]) }
            o["attributes"] = .object(a)
            return .object(o)
        }
        let name = Localizer(locale: locale).t("settings.connection.demoHome")
        entities[HomeName.zone] = .object(["entity_id": .string(HomeName.zone), "state": "1",
                                           "attributes": .object(["friendly_name": .string(name), "icon": "mdi:home"]),
                                           "last_changed": .string(ISO8601.string(now)), "last_updated": .string(ISO8601.string(now))])
        var registries = registries.object ?? [:]
        registries["areas"] = each(registries["areas"], ["name"])
        // a copy: what is not translated (energy, music, the front door) stays
        var home = self
        home.registries = .object(registries)
        home.entities = entities
        home.notifications = notifications.map { $0.object.map { .object(translate($0, ["title", "message"])) } ?? $0 }
        return home
    }
}

enum CocoaErrorShim: Error { case missing(String) }

/// ISO 8601 with and without fractional seconds (Home Assistant sends both).
public enum ISO8601 {
    // ISO8601DateFormatter is thread safe; made once (a formatter per call cost ~0.1 ms)
    nonisolated(unsafe) private static let withFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    nonisolated(unsafe) private static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    public static func parse(_ s: String) -> Date? {
        withFraction.date(from: s) ?? plain.date(from: s)
    }

    /// `2026-06-15T09:41:00Z` (UTC, whole seconds).
    public static func string(_ d: Date) -> String { plain.string(from: d) }
}
