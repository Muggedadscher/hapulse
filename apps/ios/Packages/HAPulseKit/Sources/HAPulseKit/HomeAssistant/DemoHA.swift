import Foundation

/// A Home Assistant inside the app for the demo mode and the screenshots: the demo home of the web
/// (`DemoHome`), the WebSocket commands the app uses, and simple reactions to service calls (switching, opening,
/// locking, temperatures). It sits behind `HATransport`, so the demo runs through exactly the same client code as a
/// real Home Assistant.
public actor DemoHA: HATransport, HAConfigHTTP {
    public static let token = "demo"

    private var states: [String: JSONValue]
    private var registry: DemoRegistry
    /// The demo doorbell rings this long after the first subscription (`-hp-doorbell ring`); its past rings are made up.
    private let ringAfter: TimeInterval?
    private var rang = false
    /// Whether the demo's user signs in with a code, too; nil: this Home Assistant offers none.
    private var twoFactor: Bool?
    private var twoFactorFlow = 0
    private let energyPrefs: JSONValue
    /// Statistics take this long (`-hp-energy-wait`, tests).
    private var statisticsDelay: Duration?
    func delayStatistics(_ d: Duration) { statisticsDelay = d }
    /// The home itself answers only from this moment on (a cold start over a slow line).
    private let silentUntil: ContinuousClock.Instant?
    private var door: DemoDoor?
    private var music: DemoMusic
    static let musicPath = "/api/hassio_ingress/demo/"
    /// The apps of Home Assistant that are Music Assistant.
    private var musicApps = [(slug: MusicApp.official, state: "started", path: DemoHA.musicPath)]
    func setMusicApps(_ apps: [(slug: String, state: String, path: String)]) { musicApps = apps }
    private let now: Date
    private var box: Mailbox?
    private var entitySubs: [Int] = []
    /// open forecasts (tests)
    private(set) var forecastSubs: [Int] = []
    private var dataSubs: [(id: Int, scope: String, key: String)] = []
    private var notificationSubs: [Int] = []
    /// The demo's notifications by id (web `DEMO_NOTIFICATIONS`).
    private var notifications: JSONObject = [:]
    private var systemData: [String: JSONValue] = [:]
    private var userData: [String: JSONValue] = [:]
    public private(set) var calls: [JSONValue] = []
    /// Service calls the demo refuses, by `domain.service` and how many times more (tests of a failed save).
    private var refusing: [String: Int] = [:]
    /// Commands to the registries and helpers, and a REST API that does not answer (tests).
    private(set) var commands: [JSONValue] = []
    private var restFailure: HAError?
    private var configStatus: Int?
    /// Saving an automation takes this long.
    private var restDelay: Duration?
    private var passing: [String: Int] = [:]
    private var refusalWords: [String: String] = [:]
    /// The configs written over REST, by the automation's id, and the names of the uploaded sounds.
    public private(set) var automationConfigs: [String: JSONValue] = [:]
    public private(set) var uploads: [String] = []
    /// REST calls (method and path), and the status they get instead of the usual one (tests).
    public private(set) var restCalls: [String] = []
    private var restStatus: [String: Int] = [:]
    /// The made-up past of the devices ends when the demo starts; what is switched after that is kept.
    private let started = Date()
    private var switched: [String: (before: String, changes: [HistoryPoint])] = [:]

    /// - Parameter managed: an admin manages the settings for everybody ("Einstellungen für alle"), as in the real home
    public init(home: DemoHome, ringAfter: TimeInterval? = nil, cameraRooms: [String: String] = [:], managed: Bool = false,
                twoFactor: Bool? = nil, silentFor: Duration? = nil) {
        self.ringAfter = ringAfter
        silentUntil = silentFor.map { ContinuousClock.now + $0 }
        self.twoFactor = twoFactor
        if managed {
            let admin: JSONValue = .object(["id": "demo", "name": "Demo"])
            let day = 86_400.0, start = Date()
            systemData["hapulse:global"] = .object([
                "v": 1, "rev": 1, "activatedAt": .string(ISO8601.string(start - 12 * day)), "updatedAt": .string(ISO8601.string(start - 3600)), "activatedBy": admin, "updatedBy": admin,
                "settings": .object(["theme": "aurora", "mode": "auto", "customization": .object([:])]),
                "userDefaults": .object(["favorites": .array([]), "language": "auto"]),
                "shareSecrets": false,
            ])
        }
        states = DemoMusic.started(home.entities)
        registry = DemoRegistry(DemoMusic.assistant(home.registries))
        music = DemoMusic(library: home.music)
        energyPrefs = home.energyPrefs
        now = home.now
        door = home.door
        // the admin's settings, as this user's stored ones (`HomeSession.snapshotKey`)
        var settings = home.customization
        // the demo doorbell opens the front door
        if home.entities[DemoHome.doorbellEntity] != nil {
            settings["doorbells"] = .array([.object([
                "entityId": .string(DemoHome.doorbellEntity), "enabled": true, "lockEntity": .string(DemoHome.doorbellLock)])])
        }
        if !cameraRooms.isEmpty { settings["nvrCameraRooms"] = .object(cameraRooms.mapValues(JSONValue.string)) }
        if let door = home.door, door.scene != .bare { settings["doorContacts"] = .object([DemoDoor.device: .string(DemoDoor.ID.contact)]) }
        if !settings.isEmpty { userData["hapulse:settings"] = .object(["customization": .object(settings)]) }
        // the notifications keep their distance to the demo's clock, counted from the real start: "vor 1h" in the
        // sheet instead of the months since the fixed day of the demo home
        let shift = Date().timeIntervalSince(home.now)
        // the automations too: "heute" on their page, with today's runs in the logbook
        for (id, e) in states where id.hasPrefix("automation.") {
            guard var o = e.object, var a = o["attributes"]?.object,
                  let last = a["last_triggered"]?.string.flatMap(ISO8601.parse) else { continue }
            a["last_triggered"] = .string(ISO8601.string(last.addingTimeInterval(shift)))
            o["attributes"] = .object(a)
            states[id] = .object(o)
        }
        for n in home.notifications {
            guard var o = n.object, let id = o["notification_id"]?.string else { continue }
            if let at = o["created_at"]?.string.flatMap(ISO8601.parse) {
                o["created_at"] = .string(ISO8601.string(at.addingTimeInterval(shift)))
            }
            notifications[id] = .object(o)
        }
        states = Self.shiftScenes(states, by: shift, start: started)
        // the pool's manual run as well: it ends as long after the start as after the demo's clock
        if let e = states[Pool.ID.manualTimer]?.object, let end = e["attributes"]?["finishes_at"]?.string.flatMap(ISO8601.parse) {
            states[Pool.ID.manualTimer] = Self.with(e, ["finishes_at": .string(ISO8601.string(end.addingTimeInterval(shift)))])
        }
        // the forecast comes by subscription, as from Home Assistant since 2024.4, counted from the real clock
        for (id, e) in states where id.hasPrefix("weather.") {
            guard let o = e.object else { continue }
            states[id] = DemoWeather.entity(o)
        }
        if let e = states[Pool.ID.mustRunFrom]?.object { states[Pool.ID.mustRunFrom] = Self.with(e, state: Self.mustRunFrom(states, Date())) }
    }

    /// The scenes' last runs keep their distance to the clock too ("Vor 1h"). Only the last one still holds: the
    /// members of the others count as changed since, when the demo starts.
    private static func shiftScenes(_ home: [String: JSONValue], by shift: TimeInterval, start: Date) -> [String: JSONValue] {
        var states = home
        let runs = states.filter { $0.key.hasPrefix("scene.") }.compactMapValues { $0["state"]?.string.flatMap(ISO8601.parse) }
        func members(_ id: String) -> [String] { home[id]?["attributes"]?["entity_id"]?.array?.compactMap(\.string) ?? [] }
        let last = runs.max { ($0.value, $0.key) < ($1.value, $1.key) }.map { Set(members($0.key)) } ?? []
        let start = JSONValue.string(ISO8601.string(start))
        for (id, at) in runs {
            for m in members(id) where !last.contains(m) {
                guard var e = states[m]?.object else { continue }
                e["last_updated"] = start
                states[m] = .object(e)
            }
            guard var e = states[id]?.object else { continue }
            e["state"] = .string(ISO8601.string(at.addingTimeInterval(shift)))
            states[id] = .object(e)
        }
        return states
    }

    /// Refuses the next `times` calls of `domain.service` as Home Assistant refuses a call it cannot carry out, or the
    /// list of the automations' categories (tests). `saying`: the words of the error.
    public func refuse(_ service: String, times: Int = 1, saying words: String? = nil) {
        refusing[service, default: 0] += times
        refusalWords[service] = words
    }

    /// Every REST call `method` gets `status` (tests); nil = answered as usual.
    public func setRestStatus(_ method: String, _ status: Int?) { restStatus[method] = status }
    /// The next removal of an automation is refused, the one after it goes through (UI tests).
    public func refuseNextRemoval() { refusesRemoval = true }
    private var refusesRemoval = false

    /// The next `times` questions of this type get no answer (tests).
    public func loseAnswers(_ type: String, times: Int = 1) { losing[type, default: 0] += times }
    private var losing: [String: Int] = [:]
    private func lost(_ type: String) -> Bool {
        guard let left = losing[type], left > 0 else { return false }
        losing[type] = left - 1
        return true
    }

    /// Any other six digits switch the demo's two-factor sign-in on.
    static let wrongCode = "000000"
    /// Only this code is right, as with the real one (tests).
    func acceptOnly(_ code: String) { rightCode = code }
    private var rightCode: String?

    /// Home Assistant was restarted: it no longer knows the setup under way (tests).
    func forgetTwoFactorSetup() { twoFactorFlow += 100 }

    /// Adds a notification (tests).
    public func addNotification(_ id: String, _ value: JSONObject) async {
        var o = value
        o["notification_id"] = .string(id)
        notifications[id] = .object(o)
        for sub in notificationSubs { await send(["id": .number(Double(sub)), "type": "event", "event": .object(["type": "added", "notifications": .object([id: .object(o)])])]) }
    }

    /// Settings documents, e.g. `hapulse:global` for a "managed" demo.
    /// `quiet`: the subscribers have not heard of it yet.
    public func setSystemData(_ key: String, _ value: JSONValue, quiet: Bool = false) async {
        systemData[key] = value
        if quiet { return }
        for s in dataSubs where s.scope == "system" && s.key == key { await send(["id": .number(Double(s.id)), "type": "event", "event": .object(["value": value])]) }
    }

    /// What is stored for the user under `key` (tests).
    public func userValue(_ key: String) -> JSONValue? { userData[key] }

    /// false: the demo user is no admin (tests); Home Assistant then refuses system-wide writes.
    private var admin = true
    public func setAdmin(_ value: Bool) { admin = value }

    /// System-wide writes (tests): the subscribers may hear of one before its result (Home Assistant's order is not
    /// documented), another admin's document may land between a write and its result, a write may be refused.
    private var systemEchoFirst = false
    private var afterSystemWrite: JSONValue?
    private var refuseSystemWrites = 0
    private var refuseUserWrites = 0
    func refuseNextUserWrites(_ count: Int) { refuseUserWrites = count }
    public func setSystemEchoFirst(_ value: Bool) { systemEchoFirst = value }
    public func injectAfterSystemWrite(_ doc: JSONValue) { afterSystemWrite = doc }
    public func refuseNextSystemWrites(_ count: Int) { refuseSystemWrites = count }

    /// Reads of the system data wait until `releaseSystemReads` (tests): what holds meanwhile can be looked at.
    func holdSystemReads() { heldSystemReads = [] }

    func releaseSystemReads() {
        let waiting = heldSystemReads ?? []
        heldSystemReads = nil
        waiting.forEach { $0.resume() }
    }

    private var heldSystemReads: [CheckedContinuation<Void, Never>]?

    private func broadcastSystem(_ key: String, _ value: JSONValue) async {
        for sub in dataSubs where sub.scope == "system" && sub.key == key {
            await send(["id": .number(Double(sub.id)), "type": "event", "event": .object(["value": value])])
        }
    }

    /// What is stored system-wide under `key` (tests).
    /// Another admin's write whose echo has not arrived yet (tests).
    func setSystemValueSilently(_ key: String, _ value: JSONValue) { systemData[key] = value }
    public func systemValue(_ key: String) -> JSONValue? { systemData[key] }

    public func setUserData(_ key: String, _ value: JSONValue) async {
        userData[key] = value
        for s in dataSubs where s.scope == "user" && s.key == key { await send(["id": .number(Double(s.id)), "type": "event", "event": .object(["value": value])]) }
    }

    public nonisolated func open(_ url: URL, headers: [String: String]) async throws -> any HASocket {
        if url.path == Self.musicPath + "ws" {
            // as the real one: without the session the socket opens and closes again
            return await DemoMusicSocket(server: self, open: headers["Cookie"] == "ingress_session=" + Self.token)
        }
        guard url.path == "/api/websocket" else { throw HAError("unreachable", "the demo has no other server") }
        let box = await connect()
        return DemoSocket(server: self, box: box)
    }

    private func connect() async -> Mailbox {
        await box?.put(nil)
        let b = Mailbox()
        box = b
        entitySubs = []
        forecastSubs = []
        dataSubs = []
        notificationSubs = []
        await b.put(#"{"type":"auth_required","ha_version":"2026.11.2"}"#)
        return b
    }

    fileprivate func close(_ b: Mailbox) async {
        if box === b { box = nil }
        await b.put(nil)
    }

    private func send(_ m: JSONObject) async {
        guard let box, let text = try? HAClient.encode(m) else { return }
        await box.put(text)
    }

    private var seconds: Double { now.timeIntervalSince1970 }

    private func compressed(_ e: JSONValue) -> JSONValue {
        let lc = e["last_changed"]?.string.flatMap(ISO8601.parse)?.timeIntervalSince1970 ?? seconds
        let lu = e["last_updated"]?.string.flatMap(ISO8601.parse)?.timeIntervalSince1970 ?? lc
        var o: JSONObject = ["s": e["state"] ?? "", "a": e["attributes"] ?? .object([:]), "c": e["context"]?["id"] ?? "demo", "lc": .number(lc)]
        if lu != lc { o["lu"] = .number(lu) }
        return .object(o)
    }

    /// What takes a real home its time: statistics, histories and the music library.
    private static func slow(_ m: JSONValue) -> Bool {
        let type = m["type"]?.string ?? ""
        return ["recorder/statistics_during_period", "history/history_during_period", "logbook/get_events"].contains(type)
            || type == "call_service" && m["domain"] == "music_assistant" && m["return_response"] == true
    }

    fileprivate func receive(_ text: String) async {
        guard let m = try? HAClient.decode(text) else { return }
        let id = m["id"] ?? .null
        func ok(_ result: JSONValue = .null) async { await send(["id": id, "type": "result", "success": true, "result": result]) }
        if let silentUntil, ContinuousClock.now < silentUntil, m["type"] != "auth", m["type"] != "ping" {
            Task {
                try? await Task.sleep(until: silentUntil, clock: .continuous)
                await receive(text)
            }
            return
        }
        if let statisticsDelay, m["waited"] == nil, Self.slow(m) {
            var again = m.object ?? [:]
            again["waited"] = true
            // on its own, the connection goes on meanwhile
            Task { [again] in
                try? await Task.sleep(for: statisticsDelay)
                if let text = try? HAClient.encode(again) { await receive(text) }
            }
            return
        }
        switch m["type"]?.string {
        case "auth":
            if m["access_token"]?.string == Self.token {
                await send(["type": "auth_ok", "ha_version": "2026.11.2"])
            } else {
                await send(["type": "auth_invalid", "message": "Invalid access token or password"])
            }
        case "ping":
            await send(["id": id, "type": "pong"])
        case "auth/current_user":
            // the web's demo user, linked to person.alice
            var user: JSONObject = ["id": "user_alice", "name": "Alice", "is_admin": .bool(admin), "is_owner": .bool(admin)]
            if let twoFactor {
                user["credentials"] = .array([.object(["auth_provider_type": "homeassistant"])])
                user["mfa_modules"] = .array([.object(["id": .string(TwoFactor.module), "enabled": .bool(twoFactor)])])
            }
            await ok(.object(user))
        case "auth/setup_mfa":
            guard !lost("auth/setup_mfa") else { return }
            // like the real one: a setup it no longer knows gets no answer at all
            if let flow = m["flow_id"]?.string, flow != "demo\(twoFactorFlow)" { return }
            let code = m["user_input"]?["code"]?.string
            if let code, code != Self.wrongCode, code == rightCode ?? code {
                twoFactor = true
                twoFactorFlow += 1
                await ok(.object(["type": "create_entry"]))
                return
            }
            if code == nil { twoFactorFlow += 1 }
            // a made-up secret, another one for each setup
            await ok(.object(["type": "form", "flow_id": .string("demo\(twoFactorFlow)"), "errors": code == nil ? .null : .object(["base": "invalid_code"]),
                              "description_placeholders": .object(["code": .string("JBSWY3DPEHPK3PX" + (twoFactorFlow % 2 == 1 ? "P" : "Q"))])]))
        case "auth/depose_mfa":
            twoFactor = false
            await ok(.string("done"))
        case "subscribe_entities":
            entitySubs.append(Int(id.number ?? 0))
            followClock()
            await ok()
            await send(["id": id, "type": "event", "event": .object(["a": .object(states.mapValues(compressed))])])
            if let ringAfter, !rang, states[DemoHome.doorbellEntity] != nil {
                rang = true
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(ringAfter))
                    await self?.ring(DemoHome.doorbellEntity)
                }
            }
        case "persistent_notification/subscribe":
            notificationSubs.append(Int(id.number ?? 0))
            await ok()
            await send(["id": id, "type": "event", "event": .object(["type": "current", "notifications": .object(notifications)])])
        case "frontend/get_translations":
            if lost("frontend/get_translations") { return }
            // Home Assistant's own words for the states, under its own keys
            var words = DemoHome.Words.load(m["language"]?.string ?? "en").states
            // the demo doorbell's press sensor has no device class: Home Assistant's general "An"/"Aus", which the
            // web's demo words do not carry (its demo has no such sensor)
            if states[DemoHome.doorbellEntity] != nil {
                let l = Localizer(locale: AppLocale(rawValue: m["language"]?.string ?? "en") ?? .en)
                words["component.binary_sensor.entity_component._.state.on"] = l.t("cards.sensor.on")
                words["component.binary_sensor.entity_component._.state.off"] = l.t("cards.sensor.off")
            }
            await ok(.object(["resources": .object(words.mapValues(JSONValue.string))]))
        case "frontend/subscribe_system_data", "frontend/subscribe_user_data":
            let scope = m["type"]?.string == "frontend/subscribe_system_data" ? "system" : "user"
            let key = m["key"]?.string ?? ""
            dataSubs.append((Int(id.number ?? 0), scope, key))
            await ok()
            let value = (scope == "system" ? systemData[key] : userData[key]) ?? .null
            await send(["id": id, "type": "event", "event": .object(["value": value])])
        case "frontend/set_user_data":
            let key = m["key"]?.string ?? ""
            if refuseUserWrites > 0 {
                refuseUserWrites -= 1
                await send(["id": id, "type": "result", "success": false, "error": .object(["code": "unknown_error", "message": "Refused in the demo."])])
                return
            }
            userData[key] = m["value"] ?? .null
            await ok()
            for sub in dataSubs where sub.scope == "user" && sub.key == key {
                await send(["id": .number(Double(sub.id)), "type": "event", "event": .object(["value": userData[key] ?? .null])])
            }
        case "frontend/set_system_data":
            // Home Assistant allows it to admins only
            guard admin, refuseSystemWrites == 0 else {
                refuseSystemWrites = max(0, refuseSystemWrites - 1)
                await send(["id": id, "type": "result", "success": false, "error": .object(["code": "unauthorized", "message": "Unauthorized"])])
                return
            }
            let key = m["key"]?.string ?? ""
            let written = m["value"] ?? .null
            systemData[key] = written
            let other = afterSystemWrite
            afterSystemWrite = nil
            if let other { systemData[key] = other }
            if systemEchoFirst {
                await broadcastSystem(key, written)
                if let other { await broadcastSystem(key, other) }
            }
            await ok()
            if !systemEchoFirst {
                await broadcastSystem(key, written)
                if let other { await broadcastSystem(key, other) }
            }
        case "frontend/get_system_data":
            if heldSystemReads != nil { await withCheckedContinuation { heldSystemReads?.append($0) } }
            await ok(.object(["value": systemData[m["key"]?.string ?? ""] ?? .null]))
        case "frontend/get_user_data":
            await ok(.object(["value": userData[m["key"]?.string ?? ""] ?? .null]))
        case "media_source/browse_media":
            let files = uploads.map { JSONValue.object(["title": .string($0), "media_content_id": .string("media-source://media_source/local/\($0)")]) }
            await ok(.object(["title": "My media", "media_content_id": m["media_content_id"] ?? .null, "children": .array(files)]))
        case "validate_config":
            let fine: JSONValue = .object(["valid": true, "error": .null])
            await ok(.object(["triggers": fine, "conditions": fine, "actions": fine]))
        case "weather/subscribe_forecast":
            guard let e = states[m["entity_id"]?.string ?? ""],
                  let forecast = DemoWeather.forecast(m["forecast_type"]?.string ?? "", of: e, at: Date()) else {
                await send(["id": id, "type": "result", "success": false,
                            "error": .object(["code": "forecast_not_supported", "message": "The weather entity does not support this forecast."])])
                return
            }
            forecastSubs.append(Int(id.number ?? 0))
            await ok()
            await send(["id": id, "type": "event", "event": forecast])
        case "unsubscribe_events":
            let sub = Int(m["subscription"]?.number ?? -1)
            forecastSubs.removeAll { $0 == sub }
            entitySubs.removeAll { $0 == sub }
            dataSubs.removeAll { $0.id == sub }
            notificationSubs.removeAll { $0 == sub }
            await ok()
        case "supervisor/ingress/info", "supervisor/ingress/session":
            guard let app = musicApps.first(where: { .string($0.slug) == m["slug"] }) else {
                await send(["id": id, "type": "result", "success": false, "error": .object(["code": "unknown_error", "message": "App is not installed"])])
                return
            }
            await ok(.object(m["type"]?.string == "supervisor/ingress/info"
                ? ["slug": .string(app.slug), "state": .string(app.state), "ingress_url": .string(app.path)] : ["session": .string(Self.token)]))
        case "get_panels":
            await ok(.object(Dictionary(uniqueKeysWithValues: musicApps.map {
                ($0.slug, .object(["component_name": "app", "config": .object(["addon": .string($0.slug)])]))
            }).merging(["lovelace": .object(["component_name": "lovelace", "config": .null])]) { a, _ in a }))
        case "get_services":
            await ok(.object(door == nil ? [:] : ["esphome": .object(Dictionary(uniqueKeysWithValues: DemoDoor.actions.map { ("\(DemoDoor.stem)_\($0)", .object([:])) }))]))
        case "get_config":
            await ok(.object(["unit_system": .object(["temperature": "°C"]), "currency": "EUR"]))
        case "energy/get_prefs":
            if energyPrefs == .null {
                await send(["id": id, "type": "result", "success": false, "error": .object(["code": "not_found", "message": "No prefs"])])
            } else {
                await ok(energyPrefs)
            }
        case "recorder/statistics_during_period":
            guard let start = m["start_time"]?.string.flatMap(ISO8601.parse) else { return await ok(.object([:])) }
            let end = m["end_time"]?.string.flatMap(ISO8601.parse) ?? Date()
            let ids = m["statistic_ids"]?.array?.compactMap(\.string) ?? []
            if m["period"]?.string == "week" {
                return await ok(DemoBatteries.statistics(ids, start: start, end: end) { [states] in
                    states[$0]?["state"]?.string.flatMap(Double.init)
                })
            }
            if m["period"]?.string == "5minute" {
                // the battery's counters, for its window's history
                func ms(_ d: Date) -> Int64 { Int64((d.timeIntervalSince1970 * 1000).rounded()) }
                let soc = states["sensor.demo_battery_soc"]?["state"]?.string.flatMap(Double.init) ?? 71
                return await ok(BatteryHistory.demoStatistics(ids, start: ms(start), end: ms(end), now: ms(Date()), nowSoc: soc, capacity: 5.12))
            }
            await ok(DemoEnergy.statistics(ids, bucket: m["period"]?.string ?? "hour", start: start, end: end))
        case "history/history_during_period":
            var out: JSONObject = [:]
            for id in m["entity_ids"]?.array?.compactMap(\.string) ?? [] {
                if id == "sensor.demo_battery_soc" { out[id] = batteryPast(m); continue }
                if id == DemoHome.doorbellEntity { out[id] = doorbellPast(); continue }
                if door != nil, id == DemoDoor.ID.button { out[id] = doorButtonPast(); continue }
                if id == Pool.ID.runtimeToday { out[id] = runtimePast(m); continue }
                out[id] = .array(past(id, m).map { .object(["s": .string($0.state), "lu": .number($0.start.timeIntervalSince1970)]) })
            }
            await ok(.object(out))
        case "logbook/get_events":
            var out: [JSONValue] = []
            for id in m["entity_ids"]?.array?.compactMap(\.string) ?? [] {
                if let rows = doorLogbook(id) { out += rows; continue }
                if id.hasPrefix("automation."), let start = m["start_time"]?.string.flatMap(ISO8601.parse) {
                    out += DemoAutomations.runs(id, last: states[id]?["attributes"]?["last_triggered"]?.string.flatMap(ISO8601.parse),
                                                start: start, end: m["end_time"]?.string.flatMap(ISO8601.parse) ?? Date())
                    continue
                }
                let points = past(id, m)
                // measured values are not in Home Assistant's logbook; the first stretch only starts with the shown time
                guard !EntityHistory.isNumeric(points) else { continue }
                for (a, b) in zip(points, points.dropFirst()) where a.state != b.state {
                    out.append(.object(["entity_id": .string(id), "state": .string(b.state), "when": .number(b.start.timeIntervalSince1970)]))
                }
            }
            await ok(.array(out))
        case "call_service":
            calls.append(m)
            followClock()
            let key = "\(m["domain"]?.string ?? "").\(m["service"]?.string ?? "")"
            if let left = refusing[key], left > 0 {
                refusing[key] = left - 1
                await send(["id": id, "type": "result", "success": false,
                            "error": .object(["code": "home_assistant_error", "message": .string(refusalWords[key] ?? "Refused in the demo.")])])
                return
            }
            if await doorCall(m, id) { return }
            if m["domain"]?.string == "persistent_notification" {
                await ok(.object(["context": .object(["id": "demo"])]))
                await notificationCall(m["service"]?.string ?? "", m["service_data"]?.object ?? [:])
                return
            }
            if m["domain"]?.string == "scheduler" {
                let (added, changed) = scheduler(m)
                await ok(.object(["context": .object(["id": "demo"])]))
                for sub in entitySubs {
                    if !added.isEmpty { await send(["id": .number(Double(sub)), "type": "event", "event": .object(["a": .object(added)])]) }
                    if !changed.isEmpty { await send(["id": .number(Double(sub)), "type": "event", "event": .object(["c": .object(changed)])]) }
                }
                return
            }
            // the states change before the answer, so what reads back after the answer sees them
            var changes = react(m)
            let played = music.react(m["service"]?.string ?? "", m["domain"]?.string ?? "", targets(m), m["service_data"]?.object ?? [:], states)
            for (id, new) in played { changes[id] = change(id, new.state, new.attributes) }
            // a schedule switched on sets its running slot at once, as the scheduler integration does
            if m["domain"]?.string == "switch", m["service"]?.string == "turn_on" {
                for id in targets(m) where id.hasPrefix("switch.schedule_") { changes.merge(runSlot(id)) { $1 } }
            }
            var result: JSONObject = ["context": .object(["id": "demo"])]
            if m["return_response"]?.bool == true {
                if m["domain"]?.string == MusicAssistant.platform {
                    guard let answer = music.answer(m["service"]?.string ?? "", targets(m), m["service_data"]?.object ?? [:], states) else {
                        await send(["id": id, "type": "result", "success": false,
                                    "error": .object(["code": "home_assistant_error", "message": "No active queue found"])])
                        return
                    }
                    result["response"] = answer
                } else {
                    result["response"] = .object(schedules(targets(m)))
                }
            }
            await ok(.object(result))
            guard !changes.isEmpty else { return }
            for sub in entitySubs { await send(["id": .number(Double(sub)), "type": "event", "event": .object(["c": .object(changes)])]) }
        default:
            await registryCommand(m, id)
        }
    }

    // MARK: registries, helpers and automations

    private func registryCommand(_ m: JSONValue, _ id: JSONValue) async {
        let type = m["type"]?.string ?? ""
        func refuse(_ e: HAError) async {
            await send(["id": id, "type": "result", "success": false, "error": .object(["code": .string(e.code), "message": .string(e.message)])])
        }
        commands.append(m)
        if let left = passing[type], left > 0 {
            passing[type] = left - 1
        } else if let left = refusing[type], left > 0 {
            refusing[type] = left - 1
            return await refuse(HAError("unknown_command", "Refused in the demo."))
        }
        let reads = type.hasSuffix("/list") || type == "search/related"
        // Home Assistant lets admins only write these, and read the blueprints
        guard admin || (reads && type != "blueprint/list") else { return await refuse(HAError("unauthorized", "Unauthorized")) }
        var events = DemoRegistry.Events()
        do throws(HAError) {
            guard let answer = try registry.answer(m.object ?? [:], states: states, &events) else {
                return await refuse(HAError("unknown_command", "Not available in the demo."))
            }
            await send(["id": id, "type": "result", "success": true, "result": answer])
            await report(events)
        } catch { await refuse(error) }
    }

    private func report(_ e: DemoRegistry.Events) async {
        var changed: JSONObject = [:]
        for (id, attributes) in e.changed {
            guard let old = states[id] else { continue }
            changed[id] = change(id, old["state"]?.string ?? "", (old["attributes"]?.object ?? [:]).merging(attributes) { $1 })
        }
        for id in e.removed { states[id] = nil }
        for (id, state) in e.added { states[id] = state }
        var event: JSONObject = [:]
        if !e.added.isEmpty { event["a"] = .object(e.added.mapValues(compressed)) }
        if !e.removed.isEmpty { event["r"] = .array(e.removed.map(JSONValue.string)) }
        if !changed.isEmpty { event["c"] = .object(changed) }
        guard !event.isEmpty else { return }
        for sub in entitySubs { await send(["id": .number(Double(sub)), "type": "event", "event": .object(event)]) }
    }

    /// Home Assistant's REST API for the automations' configs.
    public func automation(_ id: String, at base: URL, token: String, body: JSONValue?) async throws -> Int {
        if let restFailure { throw restFailure }
        if let configStatus { return configStatus }
        if body != nil, let restDelay { try await Task.sleep(for: restDelay) }
        guard admin, token == Self.token else { return 401 }
        if body != nil, let left = refusing["automation/config"], left > 0 {
            refusing["automation/config"] = left - 1
            return 500
        }
        var events = DemoRegistry.Events()
        let status = registry.automation(id, body, states: states, &events)
        await report(events)
        return status
    }

    /// How setting up a heating plan goes in the demo home (`-hp-heating`).
    public enum HeatingScene: String, Sendable {
        /// the blueprint is missing; the schedule is refused once; the automation takes its time; all goes well
        case blocked, fails, slow, open
        /// "Nicht nötig" was chosen for the bedroom: no notice about it on the overview
        case skipped
    }

    func stage(_ scene: HeatingScene) {
        // the demo's bedroom has an air conditioner, which is not chosen in advance and off; here it is a radiator that heats
        if let e = states["climate.bedroom"]?.object {
            states["climate.bedroom"] = Self.with(e, state: "heat", ["hvac_modes": .array(["off", "heat", "auto"].map(JSONValue.string)),
                                                                          "temperature": .number(21), "hvac_action": "heating"])
        }
        switch scene {
        case .blocked: registry.blueprints = []
        case .fails: refusing["schedule/create"] = 1
        case .slow: restDelay = .seconds(20)
        case .open: break
        case .skipped: registry.setLabels("climate.bedroom", [HeatingSetup.skipLabel])
        }
    }

    /// Tests: the registries as they are now, the commands sent to them, and what goes wrong.
    var registryNow: DemoRegistry { registry }
    func editRegistry(_ edit: @Sendable (inout DemoRegistry) -> Void) { edit(&registry) }
    /// Refuses one command of this type after `passed` more of them went through.
    func refuseAfter(_ type: String, _ passed: Int) {
        passing[type] = passed
        refusing[type] = 1
    }
    func setConfigStatus(_ status: Int?) { configStatus = status }
    func setRestFailure(_ e: HAError?) { restFailure = e }

    /// The demo battery's charge as the web's demo gives it (`getHistory`): a day of charging with the sun, the days
    /// before each one cycle.
    private func batteryPast(_ m: JSONValue) -> JSONValue {
        guard let start = m["start_time"]?.string.flatMap(ISO8601.parse) else { return .array([]) }
        let end = m["end_time"]?.string.flatMap(ISO8601.parse) ?? Date()
        let s = Int64((start.timeIntervalSince1970 * 1000).rounded()), e = Int64((end.timeIntervalSince1970 * 1000).rounded())
        let soc = states["sensor.demo_battery_soc"]?["state"]?.string.flatMap(Double.init) ?? 71
        let cal = Calendar.current
        let points = BatteryHistory.localHour(s, 0, cal) < BatteryHistory.localHour(e, 0, cal)
            // on full 5 minutes, as the counters are: beside them the correction would now and then look like charging
            ? BatteryHistory.demoDays(start: s - s % 300_000, now: e, nowSoc: soc, calendar: cal)
            : BatteryHistory.demoDay(start: BatteryHistory.localHour(s, 0, cal), now: e, nowSoc: soc, calendar: cal).filter { $0.t >= s }
        return .array(points.map { .object(["s": .string(HANumber.stateText($0.v)), "lu": .number(Double($0.t) / 1000)]) })
    }

    /// Presses the doorbell: on, and off again 3 s later, as a Reolink reports it.
    public func ring(_ id: String) async {
        guard let e = states[id]?.object else { return }
        let attrs = e["attributes"]?.object ?? [:]
        for state in ["on", "off"] {
            let c = change(id, state, attrs)
            for sub in entitySubs { await send(["id": .number(Double(sub)), "type": "event", "event": .object(["c": .object([id: c])])]) }
            if state == "on" { try? await Task.sleep(for: .seconds(3)) }
        }
    }

    /// The doorbell's past: rings 2 h and 26 h before the demo started, then what rang since.
    private func doorbellPast() -> JSONValue {
        let start = started.timeIntervalSince1970
        var rows: [JSONValue] = [.object(["s": "off", "lu": .number(start - 3 * 86_400)])]
        for ago in [26.0, 2.0] {
            let t = start - ago * 3600
            rows.append(.object(["s": "on", "lu": .number(t), "lc": .number(t)]))
            rows.append(.object(["s": "off", "lu": .number(t + 3), "lc": .number(t + 3)]))
        }
        for p in switched[DemoHome.doorbellEntity]?.changes ?? [] {
            let t = p.start.timeIntervalSince1970
            rows.append(.object(["s": .string(p.state), "lu": .number(t), "lc": .number(t)]))
        }
        return .array(rows)
    }

    /// An entity's past for a history request: the web's made-up one, then what was switched in this demo.
    private func past(_ id: String, _ m: JSONValue) -> [HistoryPoint] {
        guard let state = states[id]?["state"]?.string, let start = m["start_time"]?.string.flatMap(ISO8601.parse) else { return [] }
        let changes = switched[id]?.changes ?? []
        let base = switched[id]?.before ?? state
        let before = start < started ? EntityHistory.demo(id, state: base, start: start, end: started)
            : [HistoryPoint(state: changes.last { $0.start <= start }?.state ?? base, start: start)]
        return before + changes.filter { $0.start > start }
    }

    private func targets(_ m: JSONValue) -> [String] {
        let t = m["target"]?["entity_id"] ?? m["service_data"]?["entity_id"]
        switch t {
        case .string(let s)?: return [s]
        case .array(let a)?: return a.compactMap(\.string)
        default: return []
        }
    }

    /// The few reactions the demo needs to feel alive; everything else is accepted and changes nothing. Returns what
    /// changed, as `subscribe_entities` reports it.
    private func react(_ m: JSONValue) -> JSONObject {
        let service = m["service"]?.string ?? ""
        let data = m["service_data"]?.object ?? [:]
        var changes: JSONObject = [:]
        if m["domain"]?.string == "automation", service == "trigger", targets(m).contains(HeatingPlans.saveAutomation) {
            return saveHeating(data["variables"])
        }
        for id in targets(m) {
            guard let e = states[id]?.object else { continue }
            let domain = id.split(separator: ".").first.map(String.init) ?? ""
            var attrs = e["attributes"]?.object ?? [:]
            let old = e["state"]?.string ?? ""
            var state = old
            switch (domain, service) {
            case ("media_player", "turn_on"): state = "idle"
            case ("media_player", "toggle"): state = old == "off" ? "idle" : "off"
            case ("vacuum", "start"): state = "cleaning"
            case ("vacuum", "pause"): state = "paused"
            case ("vacuum", "return_to_base"): state = "docked"
            case ("climate", "set_temperature"): if let t = data["temperature"] { attrs["temperature"] = t }
            case ("climate", "set_hvac_mode"): if let mode = data["hvac_mode"]?.string { state = mode }
            case ("humidifier", "set_humidity"): if let h = data["humidity"] { attrs["humidity"] = h }
            case ("humidifier", "set_mode"): if let mode = data["mode"] { attrs["mode"] = mode }
            case ("automation", "trigger"): attrs["last_triggered"] = .string(ISO8601.string(Date()))
            // a scene's state is the time it last ran
            case ("scene", "turn_on"): state = ISO8601.string(Date())
            // a script has run by the time it answers, a button only keeps when it was pressed
            case ("script", _): attrs["last_triggered"] = .string(ISO8601.string(Date()))
            case ("button", "press"): state = ISO8601.string(Date())
            case ("input_datetime", "set_datetime"):
                guard let t = data["time"]?.string, let minutes = Pool.clockMinutes(t) else { continue }
                state = t
                attrs["hour"] = .number(Double(minutes / 60))
                attrs["minute"] = .number(Double(minutes % 60))
                attrs["timestamp"] = .number(Double(minutes * 60))
            case (_, "turn_on"): state = "on"
            case (_, "turn_off"): state = "off"
            case (_, "toggle"): state = old == "on" ? "off" : "on"
            case ("cover", "open_cover"): state = "open"; attrs["current_position"] = 100
            case ("cover", "close_cover"): state = "closed"; attrs["current_position"] = 0
            case ("cover", "set_cover_position"):
                let p = data["position"]?.number ?? 0
                attrs["current_position"] = .number(p)
                state = p > 0 ? "open" : "closed"
            case ("lock", "lock"): state = "locked"
            case ("lock", "unlock"): state = "unlocked"
            case ("lock", "open"): state = "open"
            case ("alarm_control_panel", let s) where s.hasPrefix("alarm_"):
                state = s == "alarm_disarm" ? "disarmed" : "armed_" + s.dropFirst("alarm_arm_".count)
            case ("input_number", "set_value"), ("number", "set_value"):
                // Home Assistant refuses values outside the range
                guard let v = data["value"]?.number, v >= attrs["min"]?.number ?? -.infinity, v <= attrs["max"]?.number ?? .infinity else { continue }
                state = HANumber.stateText(v)
            case ("input_select", "select_option"), ("select", "select_option"): state = data["option"]?.string ?? state
            default: continue
            }
            if domain == "light", service != "turn_off" {
                if let b = data["brightness"] { attrs["brightness"] = b }
                if let k = data["color_temp_kelvin"] { attrs["color_temp_kelvin"] = k; attrs["color_mode"] = "color_temp" }
                if let c = data["hs_color"] { attrs["hs_color"] = c; attrs["color_mode"] = "hs" }
            }
            if domain == "light", state == "off" { attrs["brightness"] = .null }
            if domain == "climate" { attrs["hvac_action"] = .string(Self.climateAction(state, attrs)) }
            if domain == "humidifier" { attrs["action"] = .string(Self.humidifierAction(state, attrs)) }
            changes[id] = change(id, state, attrs)
        }
        for id in targets(m) {
            // choosing the mode it already has starts nothing
            guard let plus = changes[id]?["+"], id != Pool.ID.mode || plus["lc"] != nil else { continue }
            changes.merge(pool(after: id)) { $1 }
        }
        return changes
    }

    /// Stores an entity's new state and returns its `+` part. What the user switches changes now, not on the demo's
    /// fixed day ("gerade eben" in the detail).
    private func change(_ id: String, _ state: String, _ attrs: JSONObject) -> JSONValue {
        guard var e = states[id]?.object else { return .object([:]) }
        let at = JSONValue.number(Date().timeIntervalSince1970)
        var plus: JSONObject = ["s": .string(state), "a": .object(attrs), "lu": at]
        if let old = e["state"]?.string, state != old {
            plus["lc"] = at
            switched[id, default: (old, [])].changes.append(HistoryPoint(state: state, start: Date(timeIntervalSince1970: at.number ?? 0)))
        }
        let gone = (e["attributes"]?.object ?? [:]).keys.filter { attrs[$0] == nil }.sorted()
        e["state"] = .string(state)
        e["attributes"] = .object(attrs)
        states[id] = .object(e)
        return .object(gone.isEmpty ? ["+": .object(plus)] : ["+": .object(plus), "-": .object(["a": .array(gone.map(JSONValue.string))])])
    }

    private static func climateAction(_ state: String, _ attrs: JSONObject) -> String {
        guard state != "off" else { return "off" }
        let current = attrs["current_temperature"]?.number ?? 0, target = attrs["temperature"]?.number ?? 0
        if state != "cool", current < target { return "heating" }
        if state != "heat", current > target { return "cooling" }
        return "idle"
    }

    private static func humidifierAction(_ state: String, _ attrs: JSONObject) -> String {
        guard state == "on" else { return "off" }
        return (attrs["current_humidity"]?.number ?? 0) > (attrs["humidity"]?.number ?? 0) ? "drying" : "idle"
    }
}

// MARK: scheduler (the battery's plan)

extension DemoHA {
    /// `scheduler.add`, `scheduler.edit` and `scheduler.run_action` as the scheduler integration answers them: a new
    /// schedule is a `switch.schedule_…` that runs at once, with its slots as `HH:MM:SS - HH:MM:SS` and the actions
    /// with `data`; running sets the slot of now. Returns the added entities (compressed) and the changes.
    fileprivate func scheduler(_ m: JSONValue) -> (added: JSONObject, changed: JSONObject) {
        let data = m["service_data"]?.object ?? [:]
        switch m["service"]?.string ?? "" {
        case "add":
            var n = 1
            while states["switch.schedule_demo_\(n)"] != nil { n += 1 }
            let id = "switch.schedule_demo_\(n)"
            var attrs = Self.slotAttributes(data["timeslots"])
            attrs["tags"] = data["tags"] ?? .array([])
            attrs["weekdays"] = data["weekdays"] ?? .array(["daily"])
            attrs["friendly_name"] = data["name"] ?? .string(id)
            let at = ISO8601.string(Date())
            states[id] = .object(["entity_id": .string(id), "state": "on", "attributes": .object(attrs),
                                  "last_changed": .string(at), "last_updated": .string(at), "context": .object(["id": "demo"])])
            var changed: JSONObject = [:]
            changed.merge(runSlot(id)) { $1 }
            return ([id: compressed(states[id] ?? .null)], changed)
        case "edit":
            guard let id = data["entity_id"]?.string, let e = states[id]?.object else { return ([:], [:]) }
            var attrs = e["attributes"]?.object ?? [:]
            attrs.merge(Self.slotAttributes(data["timeslots"])) { $1 }
            if let w = data["weekdays"] { attrs["weekdays"] = w }
            var changed: JSONObject = [id: change(id, e["state"]?.string ?? "off", attrs)]
            if e["state"]?.string == "on" { changed.merge(runSlot(id)) { $1 } }
            return ([:], changed)
        case "run_action":
            guard let id = data["entity_id"]?.string else { return ([:], [:]) }
            return ([:], runSlot(id))
        default:
            return ([:], [:])
        }
    }

    /// The attributes of the slots the app sends (`BatteryControl.Timeslot`).
    private static func slotAttributes(_ v: JSONValue?) -> JSONObject {
        var slots: [JSONValue] = [], actions: [JSONValue] = [], targets: [String] = []
        for t in v?.array ?? [] {
            let start = t["start"]?.string ?? "00:00", stop = t["stop"]?.string ?? "00:00"
            slots.append(.string("\(start):00 - \(stop):00"))
            let a = t["actions"]?.array?.first
            let target = a?["entity_id"]?.string ?? ""
            if !targets.contains(target) { targets.append(target) }
            actions.append(.object(["service": a?["service"] ?? "number.set_value", "entity_id": .string(target),
                                    "data": a?["service_data"] ?? .object([:])]))
        }
        return ["timeslots": .array(slots), "actions": .array(actions), "entities": .array(targets.map(JSONValue.string))]
    }

    /// The schedule's slot of now: `current_slot` and its action carried out.
    fileprivate func runSlot(_ id: String) -> JSONObject {
        guard let e = states[id]?.object, e["state"]?.string == "on" else { return [:] }
        var attrs = e["attributes"]?.object ?? [:]
        let slots = attrs["timeslots"]?.array ?? [], actions = attrs["actions"]?.array ?? []
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let minute = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        guard let i = slots.indices.first(where: { k in
            guard let r = BatteryControl.slot(slots[k]) else { return false }
            return r.start <= minute && minute < r.stop
        }) else { return [:] }
        attrs["current_slot"] = .number(Double(i))
        var out: JSONObject = [id: change(id, "on", attrs)]
        // the pool's schedule switches a helper
        if i < actions.count, let target = actions[i]["entity_id"]?.string, let on = Pool.turnsOn(actions[i]),
           let e = states[target]?.object, target.hasPrefix("input_boolean.") {
            out[target] = change(target, on ? "on" : "off", e["attributes"]?.object ?? [:])
        }
        if i < actions.count, let target = actions[i]["entity_id"]?.string, let value = BatteryControl.slotValue(actions[i]),
           let sp = states[target]?.object {
            out[target] = change(target, HANumber.stateText(value), sp["attributes"]?.object ?? [:])
        }
        return out
    }
}

// MARK: pool

extension DemoHA {
    /// An entity with another state or some other attributes, not reported as a change.
    private static func with(_ e: JSONObject, state: String? = nil, _ attributes: JSONObject = [:]) -> JSONValue {
        var e = e
        if let state { e["state"] = .string(state) }
        e["attributes"] = .object((e["attributes"]?.object ?? [:]).merging(attributes) { $1 })
        return .object(e)
    }

    private static func number(_ states: [String: JSONValue], _ id: String) -> Double {
        states[id]?["state"]?.string.flatMap(Double.init) ?? 0
    }

    /// Home Assistant's template: "finished by" less the missing hours; `unknown` an hour after it.
    private static func mustRunFrom(_ states: [String: JSONValue], _ now: Date, calendar: Calendar = .current) -> String {
        guard let minutes = Pool.clockMinutes(states[Pool.ID.finishBy]?["state"]?.string),
              let end = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: now) else { return "unavailable" }
        if now > end.addingTimeInterval(3600) { return "unknown" }
        return ISO8601.string(end.addingTimeInterval(-3600 * max(0, number(states, Pool.ID.dailyTarget) - number(states, Pool.ID.runtimeToday))))
    }

    /// What the pool's automations do once `id` has changed, much shortened: the manual mode starts the timer and the
    /// pump, automatic runs it while the sun gives enough, off stops it.
    private func pool(after id: String) -> JSONObject {
        var out: JSONObject = [:]
        func set(_ id: String, _ state: String, _ attributes: JSONObject = [:]) {
            guard let e = states[id]?.object else { return }
            out[id] = change(id, state, (e["attributes"]?.object ?? [:]).merging(attributes) { $1 })
        }
        func run(_ on: Bool, _ reason: String = "Keiner") {
            // a pump that cannot be reached stays so
            if let s = states[Pool.ID.pump]?["state"]?.string, Pool.Power(s) != .unreachable { set(Pool.ID.pump, on ? "on" : "off") }
            set(Pool.ID.reason, on ? reason : "Keiner")
        }
        func manual() {
            let minutes = Pool.clampManual(Self.number(states, Pool.ID.manualDuration))
            let length = String(format: "%d:%02d:00", minutes / 60, minutes % 60)
            set(Pool.ID.manualTimer, "active", ["duration": .string(length), "remaining": .string(length),
                                                "finishes_at": .string(ISO8601.string(Date().addingTimeInterval(Double(minutes) * 60)))])
            run(true)
        }
        func automatic() {
            let sun = Self.number(states, Pool.ID.solarPower) >= Self.number(states, Pool.ID.solarThreshold)
            run(sun, "Sonne")
        }
        let tone = Pool.ModeTone(states[Pool.ID.mode]?["state"]?.string ?? "")
        switch id {
        case Pool.ID.manualRestart: manual()
        case Pool.ID.mode where tone == .manual: manual()
        case Pool.ID.mode:
            set(Pool.ID.manualTimer, "idle", ["finishes_at": .null])
            if tone == .auto { automatic() } else { run(false) }
        case Pool.ID.solarThreshold where tone == .auto: automatic()
        case Pool.ID.dailyTarget, Pool.ID.finishBy: set(Pool.ID.mustRunFrom, Self.mustRunFrom(states, Date()))
        default: break
        }
        return out
    }

    /// Today's runtime counter over the past days: each day it starts at 0, rises from ten o'clock on to that day's
    /// hours, and today ends at the counter's state.
    private func runtimePast(_ m: JSONValue) -> JSONValue {
        guard let start = m["start_time"]?.string.flatMap(ISO8601.parse) else { return .array([]) }
        let end = m["end_time"]?.string.flatMap(ISO8601.parse) ?? Date()
        let cal = Calendar.current
        let today = Self.number(states, Pool.ID.runtimeToday)
        var rows: [(t: Date, v: Double)] = []
        var day = cal.startOfDay(for: start)
        while day <= end {
            guard let next = cal.date(byAdding: .day, value: 1, to: day) else { break }
            let last = next > end
            // the same hours for the same date, whenever it is asked for
            var rand = EntityHistory.SeededRandom(Self.dayName(day, cal))
            let hours = last ? today : (3 + rand.next() * 6)
            rows.append((day, 0))
            let from = last ? day : cal.date(bySettingHour: 10, minute: 0, second: 0, of: day) ?? day
            let span = last ? end.timeIntervalSince(day) : hours * 3600
            for k in 1...24 {
                rows.append((from.addingTimeInterval(span * Double(k) / 24), Pool.round(hours * Double(k) / 24 * 100) / 100))
            }
            day = next
        }
        // the first row is the state at the start, as Home Assistant answers
        let before = rows.last { $0.t <= start }.map { [(t: start, v: $0.v)] } ?? []
        return .array((before + rows.filter { $0.t > start && $0.t <= end }).map {
            .object(["s": .string(HANumber.stateText($0.v)), "lu": .number($0.t.timeIntervalSince1970)])
        })
    }

    private static func dayName(_ d: Date, _ cal: Calendar) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return "pool \(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }
}

// MARK: heating plan (web `heatingPlanDemo.ts`)

extension DemoHA {
    /// The schedule entity's attribute that holds the demo's periods.
    static let weekAttribute = "demo_week"

    private func demoWeek(_ id: String) -> HeatingWeek? {
        states[id]?["attributes"]?[Self.weekAttribute].flatMap { HeatingPlans.parseWeek(.object([id: $0]), id) }
    }

    /// The answer of `schedule.get_schedule`.
    private func schedules(_ ids: [String]) -> JSONObject {
        var out: JSONObject = [:]
        for id in ids { if let w = states[id]?["attributes"]?[Self.weekAttribute] { out[id] = w } }
        return out
    }

    /// The demo schedules follow the real clock, not the demo's fixed day: state and `next_event` as Home Assistant
    /// reports them. Sunrise and sunset too.
    private func followClock() {
        if let sun = states["sun.sun"]?.object { states["sun.sun"] = Self.with(sun, DemoWeather.sunTimes(Date())) }
        for id in states.keys where id.hasPrefix("schedule.") {
            guard let week = demoWeek(id), var e = states[id]?.object, var a = e["attributes"]?.object else { continue }
            let (state, next) = Self.scheduleState(week, Date())
            e["state"] = .string(state)
            a["next_event"] = next
            e["attributes"] = .object(a)
            states[id] = .object(e)
        }
    }

    static func scheduleState(_ week: HeatingWeek, _ now: Date, calendar: Calendar = .current) -> (String, JSONValue) {
        let s = HeatingPlans.status(automationOn: true, scheduleOn: nil, week: week, now: now, calendar: calendar)
        let at = s.until.flatMap { u in
            calendar.date(byAdding: .day, value: u.dayOffset, to: calendar.startOfDay(for: now))
                .flatMap { calendar.date(byAdding: .minute, value: TimePeriods.minutes(u.time), to: $0) }
        }
        return (s.phase == .comfort ? "on" : "off", at.map { .string(ISO8601.string($0)) } ?? .null)
    }

    /// The save automation: the same check as in Home Assistant, an invalid request changes nothing.
    private func saveHeating(_ variables: JSONValue?) -> JSONObject {
        guard let id = variables?["zeitplan"]?.string, var week = demoWeek(id),
              let days = variables?["tage"]?.array, (1...7).contains(days.count) else { return [:] }
        for d in days {
            guard let day = d["tag"]?.string.flatMap(HeatingWeekday.init(rawValue:)), let list = d["bloecke"]?.array else { return [:] }
            let blocks = list.compactMap { b in
                b["from"]?.string.flatMap { from in b["to"]?.string.map { TimePeriod(from: from, to: $0) } }
            }
            guard blocks.count == list.count, HeatingPlans.valid(blocks) else { return [:] }
            week[day] = TimePeriods.sorted(blocks)
        }
        var attrs = states[id]?["attributes"]?.object ?? [:]
        attrs[Self.weekAttribute] = .object(Dictionary(uniqueKeysWithValues: HeatingWeekday.allCases.map { day in
            (day.rawValue, .array(week[day].map { .object(["from": .string($0.from), "to": .string($0.to)]) }))
        }))
        let (state, next) = Self.scheduleState(week, Date())
        attrs["next_event"] = next
        return [id: change(id, state, attrs)]
    }
}

// MARK: front-door controller

extension DemoHA {
    private typealias DoorID = DemoDoor.ID

    /// Sets a state as if the device had sent it.
    private func report(_ id: String, _ state: String) async {
        guard let e = states[id]?.object else { return }
        let c = change(id, state, e["attributes"]?.object ?? [:])
        for sub in entitySubs { await send(["id": .number(Double(sub)), "type": "event", "event": .object(["c": .object([id: c])])]) }
    }

    /// The controller's actions, and its lock like the real one's: every opening goes the same way. false = not one of
    /// them.
    fileprivate func doorCall(_ m: JSONValue, _ id: JSONValue) async -> Bool {
        guard door != nil else { return false }
        let domain = m["domain"]?.string ?? "", service = m["service"]?.string ?? "", data = m["service_data"]?.object ?? [:]
        func ok(_ response: JSONValue? = nil) async {
            var result: JSONObject = ["context": .object(["id": "demo"])]
            if let response { result["response"] = response }
            await send(["id": id, "type": "result", "success": true, "result": .object(result)])
        }
        func refuse(_ message: String) async {
            await send(["id": id, "type": "result", "success": false, "error": .object(["code": "home_assistant_error", "message": .string(message)])])
        }
        if domain == "lock", service != "lock", targets(m) == [DoorID.lock] {
            await openDoor("Home Assistant")
            await ok()
            return true
        }
        guard domain == "esphome", service.hasPrefix(DemoDoor.stem + "_") else { return false }
        if states[DoorID.lock]?["state"]?.string == "unavailable" {
            await refuse("The device is not connected.")
            return true
        }
        let action = String(service.dropFirst(DemoDoor.stem.count + 1))
        switch action {
        case "tuer_oeffnen":
            await openDoor(data["quelle"]?.string ?? "Home Assistant")
            await ok()
        case "sperre_aufheben":
            await report(DoorID.lockout, "off")
            await report(DoorID.lockoutUntil, "unknown")
            await ok()
        case "finger_liste": await ok(door?.list)
        case "finger_anlernen":
            if door?.enrolling != nil { await refuse("Es wird gerade ein Finger angelernt"); return true }
            await ok()
            enroll(data)
        case "anlernen_abbrechen":
            await ok()
            guard door?.enrolling != nil else { return true }
            door?.enrolling = nil
            await report(DoorID.enroll, "abgebrochen")
            await report(DoorID.enroll, "bereit")
        default:
            if let reason = door?.change(action, data) { await refuse(reason); return true }
            await report(DoorID.count, String(door?.fingerCount ?? 0))
            await ok()
        }
        return true
    }

    /// The buzzer runs until the door opens (3 s here); it stands open for a while and is closed again.
    private func openDoor(_ who: String) async {
        guard states[DoorID.lock]?["state"]?.string == "locked" else { return }
        await report(DoorID.lock, "unlocked")
        await report(DoorID.lastOpened, who)
        if door?.scene != .bare { door?.lines.append((Date(), DemoDoor.line(.geoeffnet, who))) }
        guard states[DoorID.contact]?["state"]?.string == "off" else {
            later(4) { await $0.report(DoorID.lock, "locked") }
            return
        }
        later(3) {
            await $0.report(DoorID.contact, "on")
            await $0.report(DoorID.lock, "locked")
        }
        later(11) { await $0.report(DoorID.contact, "off") }
    }

    private func later(_ seconds: Double, _ then: @escaping @Sendable (isolated DemoHA) async -> Void) {
        let pace = door?.pace ?? 1
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds * pace))
            if let self { await then(self) }
        }
    }

    private func enroll(_ data: JSONObject) {
        guard var d = door else { return }
        d.runs += 1
        d.enrolling = d.runs
        door = d
        let run = d.runs, steps = d.steps(), pace = d.pace
        Task { [weak self] in
            for s in steps {
                try? await Task.sleep(for: .seconds(s.wait * pace))
                guard await self?.enrollStep(run, s.state, s.percent, data) == true else { return }
            }
        }
    }

    private func enrollStep(_ run: Int, _ state: String, _ percent: Double, _ data: JSONObject) async -> Bool {
        guard door?.runs == run, door?.enrolling == run || state == "bereit" else { return false }
        if state == "fertig" {
            door?.add(data, now: Date())
            let person = data["person"]?.string ?? ""
            door?.lines.append((Date(), DemoDoor.line(.angelernt, states[person]?["attributes"]?["friendly_name"]?.string ?? person, data["finger"]?.string ?? "")))
        }
        if !["auflegen", "abheben", "nochmal_auflegen"].contains(state) { door?.enrolling = nil }
        // the percentage first, so the step finds it
        await report(DoorID.progress, HANumber.stateText(percent))
        await report(DoorID.enroll, state)
        if state == "fertig" { await report(DoorID.count, String(door?.fingerCount ?? 0)) }
        return true
    }

    /// The logbook of the controller's entities, nil for every other one.
    private func doorLogbook(_ id: String) -> [JSONValue]? {
        guard let door else { return nil }
        func row(_ at: Date, _ key: String, _ text: String) -> JSONValue {
            .object(["entity_id": .string(id), "when": .number(at.timeIntervalSince1970), key: .string(text)])
        }
        let since = (switched[id]?.changes ?? []).map { row($0.start, "state", $0.state) }
        switch id {
        case DoorID.lock: return door.lines.map { row($0.at, "message", $0.text) } + since
        case DoorID.contact: return door.contactRows.map { row($0.at, "state", $0.state) } + since
        case DoorID.lastOpened: return since
        default: return nil
        }
    }

    /// The button's past: presses 54 min, 140 min and two days before the start.
    private func doorButtonPast() -> JSONValue {
        let start = started.timeIntervalSince1970
        return .array([3001, 140, 54].map { ago in
            let t = start - Double(ago) * 60
            return .object(["s": .string(ISO8601.string(Date(timeIntervalSince1970: t))), "lu": .number(t), "lc": .number(t)])
        })
    }
}

extension DemoHA {
    /// `persistent_notification.dismiss` / `dismiss_all`: removed, and the subscribers told so (like Home Assistant).
    private func notificationCall(_ service: String, _ data: JSONObject) async {
        var gone: JSONObject = [:]
        switch service {
        case "dismiss":
            guard let id = data["notification_id"]?.string, let n = notifications.removeValue(forKey: id) else { return }
            gone[id] = n
        case "dismiss_all":
            gone = notifications
            notifications = [:]
        default:
            return
        }
        guard !gone.isEmpty else { return }
        for sub in notificationSubs { await send(["id": .number(Double(sub)), "type": "event", "event": .object(["type": "removed", "notifications": .object(gone)])]) }
    }
}

enum HANumber {
    /// Number as Home Assistant states show it (integers without `.0`).
    static func stateText(_ d: Double) -> String { d == d.rounded() && abs(d) < 1e15 ? String(Int64(d)) : String(d) }
}

extension DemoHA {
    /// The demo's Music Assistant: what it answers to a question over its own line.
    fileprivate func musicAnswer(_ command: String, _ args: JSONObject) -> JSONObject {
        do { return ["result": try music.server(command, args, states)] } catch {
            return ["error_code": .number(Double(error.code)), "details": "Not in the demo."]
        }
    }
}

/// The line to the demo's Music Assistant through Home Assistant, which says who asks.
actor DemoMusicSocket: HASocket {
    private let server: DemoHA
    private let box = Mailbox()

    init(server: DemoHA, open: Bool) async {
        self.server = server
        await box.put(open ? #"{"server_id":"demo","server_version":"2.11.1"}"# : nil)
    }

    func send(_ text: String) async throws {
        let m = try HAClient.decode(text)
        var answer = await server.musicAnswer(m["command"]?.string ?? "", m["args"]?.object ?? [:])
        answer["message_id"] = m["message_id"]
        await box.put(try HAClient.encode(answer))
    }

    func receive() async throws -> String {
        guard let s = await box.take() else { throw HAError("closed", "demo connection closed") }
        return s
    }

    func close() async { await box.put(nil) }
}

struct DemoSocket: HASocket {
    let server: DemoHA
    let box: Mailbox

    func send(_ text: String) async throws { await server.receive(text) }

    func receive() async throws -> String {
        guard let s = await box.take() else { throw HAError("closed", "demo connection closed") }
        return s
    }

    func close() async { await server.close(box) }
}

// MARK: REST

extension DemoHA: HARest {
    /// The automations' configs and the upload to the media, as Home Assistant answers them. Nothing is played.
    public func send(_ method: String, _ path: String, at base: URL, token: String, type: String?, body: Data?) async throws -> (status: Int, body: Data) {
        restCalls.append("\(method) \(path)")
        func say(_ status: Int, _ message: String) -> (status: Int, body: Data) { (status, Data(#"{"message":"\#(message)"}"#.utf8)) }
        if let status = restStatus[method] { return say(status, "Refused in the demo.") }
        guard token == Self.token else { return say(401, "Unauthorized") }
        let configs = "api/config/automation/config/"
        if path == "api/media_source/local_source/upload", method == "POST" {
            uploads.append(DoorbellSpeakers.gongFile)
            return say(200, "ok")
        }
        guard path.hasPrefix(configs) else { return say(404, "Not found") }
        let id = String(path.dropFirst(configs.count))
        switch method {
        case "POST":
            guard let body, let config = try? JSONDecoder().decode(JSONValue.self, from: body) else { return say(400, "Malformed") }
            automationConfigs[id] = config
            return say(200, "ok")
        case "DELETE":
            if refusesRemoval {
                refusesRemoval = false
                return say(500, "Refused in the demo.")
            }
            return automationConfigs.removeValue(forKey: id) == nil ? say(400, "Resource not found") : say(200, "ok")
        default:
            guard let config = automationConfigs[id] else { return say(404, "Resource not found") }
            return (200, try JSONEncoder().encode(config))
        }
    }
}
