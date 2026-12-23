import Foundation
import Observation

/// The signed-in Home Assistant user (`auth/current_user`).
public struct HAUser: Equatable, Sendable {
    public var id: String
    public var name: String
    public var isAdmin: Bool
    public var isOwner: Bool
}

/// One connection to Home Assistant as the app uses it: status, entities, user and settings, kept current by
/// subscriptions. SwiftUI observes it. Live and demo use the same code; demo only swaps the transport
/// (`DemoHA`).
@MainActor
@Observable
public final class HomeSession {
    public static let globalKey = "hapulse:global"
    public static let userKey = "hapulse:user-settings"
    public static let snapshotKey = "hapulse:settings"

    public private(set) var status: HAConnectionStatus = .idle
    public private(set) var entities = EntityStore()
    public private(set) var user: HAUser?
    public private(set) var settings = SettingsState()
    /// true once `hapulse:global` exists: an admin manages the settings for everybody.
    public private(set) var managed = false
    /// false until the first full entity list has arrived (the UI shows its loading state until then).
    public private(set) var loaded = false
    /// Areas, devices and entities of Home Assistant's registries, fetched after every connect (rooms, names).
    public private(set) var registries: Registries?

    /// Home Assistant's own state words in the UI language (`frontend/get_translations`), empty until loaded.
    public private(set) var stateTranslations: EntityDisplay.StateTranslations = [:]
    private var translationsLanguage: String?

    /// Loads Home Assistant's state words for `language` (an `AppLocale` code). Once per language; a failure leaves
    /// the words empty (the app's own words and the humanized state stand in, like the web).
    public func loadStateTranslations(language: String) async {
        guard translationsLanguage != language else { return }
        translationsLanguage = language
        do {
            let r = try await client.command(["type": "frontend/get_translations", "language": .string(language),
                                              "category": "entity_component"])
            guard translationsLanguage == language else { return }
            stateTranslations = (r["resources"]?.object ?? [:]).compactMapValues(\.string)
        } catch {
            if translationsLanguage == language { translationsLanguage = nil }
            log.error("state translations failed: \(error)")
        }
    }

    /// The rooms (Home Assistant areas) sorted by name; empty until the registries have arrived. Built once per
    /// change of the registries or of the set of entities (a room lists only entities with a state), not on every
    /// state change: views read it on every update.
    public private(set) var rooms: [Room] = []

    /// The rooms' heating plans by area id, found anew with the registries.
    public private(set) var heatingPlans: [String: HeatingPlanEntities] = [:]

    /// Home Assistant's temperature unit (`get_config`, after every connect); nil while unknown.
    public private(set) var temperatureUnit: TemperatureUnit?
    /// Home Assistant's currency (`get_config`, as the web asks for the energy page's cost); nil while unknown.
    public private(set) var currency: String?

    /// Home Assistant's categories of automations by id (`config/category_registry/list`), after every connect. nil
    /// until the first answer; empty where Home Assistant refuses: the page then groups by name, like the web.
    public private(set) var automationCategories: [String: String]?

    private func loadAutomationCategories() {
        categoryTask?.cancel()
        categoryTask = Task { [weak self] in
            guard let client = self?.client else { return }
            do {
                let r = try await client.command(["type": "config/category_registry/list", "scope": "automation"])
                guard !Task.isCancelled else { return }
                self?.automationCategories = Dictionary((r.array ?? []).compactMap { c in
                    guard let id = c["category_id"]?.string, let name = c["name"]?.string else { return nil }
                    return (id, name)
                }, uniquingKeysWith: { _, last in last })
            } catch {
                guard !Task.isCancelled else { return }
                // what an earlier connection answered stays
                if self?.automationCategories == nil { self?.automationCategories = [:] }
                guard Self.retryWorthy(error) else { return }
                self?.log.error("automation categories failed: \(error)")
            }
        }
    }

    private func loadConfig() {
        configTask?.cancel()
        configTask = Task { [weak self] in
            guard let client = self?.client, let r = try? await client.command(["type": "get_config"]), !Task.isCancelled else { return }
            self?.temperatureUnit = r["unit_system"]?["temperature"]?.string.flatMap(TemperatureUnit.init(rawValue:))
            self?.currency = r["currency"]?.string
        }
    }

    private func rebuildRooms() {
        rooms = registries.map { Rooms.build($0, entities: entities) } ?? []
    }

    // MARK: Home Assistant's notifications

    /// Home Assistant's persistent notifications, newest first (`persistent_notification/subscribe`). The last list
    /// stays while the connection is lost; the snapshot after the reconnect replaces it.
    public private(set) var notifications: [HANotification] = []
    private var notificationList = NotificationList()

    /// Dismisses one notification. The list changes once Home Assistant reports it removed (like the web); a
    /// failure shows its notice.
    public func dismissNotification(_ id: String) {
        send("persistent_notification", "dismiss", data: ["notification_id": .string(id)])
    }

    /// Dismisses all notifications (service `persistent_notification.dismiss_all`).
    public func dismissAllNotifications() {
        send("persistent_notification", "dismiss_all")
    }

    private func applyNotifications(_ ev: JSONValue) {
        guard notificationList.apply(ev) else { return }
        notifications = NotificationOrder.newestFirst(notificationList.all)
    }

    // MARK: notices and service calls

    /// The notices to show (failed service calls), oldest first.
    public private(set) var notices: [Notice] = []
    private var noticeSeq = 0
    /// true while a lost connection is being restored (the banner "Verbindung wird wiederhergestellt").
    public private(set) var reconnecting = false

    /// Shows a notice for six seconds, unless the same one is already visible.
    public func notify(_ key: String, _ vars: [String: String] = [:]) {
        noticeSeq += 1
        let notice = Notice(id: noticeSeq, key: key, vars: vars)
        guard let next = Notices.push(notices, notice) else { return }
        notices = next
        feel(.failure)
        Task { [weak self] in
            try? await Task.sleep(for: Notices.visible)
            self?.dismissNotice(notice.id)
        }
    }

    public func dismissNotice(_ id: Int) {
        notices.removeAll { $0.id == id }
    }

    /// What the hand should feel (iPhone): a light tap when the user switches something, a confirmation when Home
    /// Assistant carried out something that shows no switch (scene, lock, garage, all lights off), a warning with
    /// every new notice. It follows what the user does here, never an entity's state: what others or automations
    /// switch stays silent.
    public struct Feedback: Equatable, Sendable {
        /// `tick`: a value moves on under the finger; `stop`: it can go no further.
        public enum Kind: Sendable { case tap, tick, stop, success, failure }
        public let id: Int
        public let kind: Kind
    }

    public private(set) var feedback: Feedback?

    public func feel(_ kind: Feedback.Kind) {
        feedback = Feedback(id: (feedback?.id ?? 0) + 1, kind: kind)
    }

    /// What still waits for Home Assistant. The app keeps the connection for it when it goes to the background
    /// (`AppController.pause`): a save in several steps or a lock must not be cut off half way.
    public private(set) var running = 0

    /// Counts the battery window's saves and own calls: a look once more belongs to the save before it only.
    var batteryGeneration = 0
    /// A save of the battery's window is under way (`runBattery`): the app keeps the connection longer when it goes
    /// into the background, so the undo of a broken save still reaches Home Assistant.
    public internal(set) var batterySaving = 0
    /// Counts what decides whether the pool pump runs: the second step of a manual start belongs to the newest only.
    var poolGeneration = 0
    /// The battery limits just sent, until Home Assistant reports them (`setPoolSurplus`).
    var poolSurplusSent: [Pool.SurplusEdge: PendingSetpoint] = [:]

    /// Counts `body` as one piece of work until it ends, also between its calls.
    func working<T>(_ body: () async throws -> T) async rethrows -> T {
        running += 1
        defer { running -= 1 }
        return try await body()
    }

    /// Calls a service. A failure is shown as a notice and thrown, so a caller that waits for the result (lock code,
    /// garage question) can keep its UI open (`callService` of the web's ha/service.ts).
    /// - Parameter mayTakeLong: no answer in time is no failure (an automation answers only once its run has ended)
    /// - Parameter timeout: how long to wait for the answer (nil = the client's own); a battery's integration retries
    @discardableResult
    public func call(_ domain: String, _ service: String, data: [String: JSONValue]? = nil,
                     target: [String: JSONValue]? = nil, mayTakeLong: Bool = false, timeout: Duration? = nil) async throws -> JSONValue {
        do {
            return try await working { try await client.callService(domain, service, data: data, target: target, timeout: timeout) }
        } catch let e as HAError where mayTakeLong && e == .timeout {
            return .null
        } catch {
            log.error("\(domain).\(service) failed: \(error)")
            let n = Notices.failure(domain, service, error)
            notify(n.key, n.vars)
            throw error
        }
    }

    /// Calls a service without waiting; a failure only shows its notice.
    /// - Parameter feel: `.tap` at once, `.success` once Home Assistant has carried it out; nil = nothing
    public func send(_ domain: String, _ service: String, data: [String: JSONValue]? = nil,
                     target: [String: JSONValue]? = nil, feel kind: Feedback.Kind? = nil) {
        if kind == .tap { feel(.tap) }
        Task {
            guard (try? await call(domain, service, data: data, target: target)) != nil else { return }
            if kind == .success { feel(.success) }
        }
    }

    // MARK: pull to refresh

    /// Counts the finished registry fetches (loaded or refused), so `refresh` knows when its own is through (and a
    /// page with data of its own that it was pulled down).
    public private(set) var registryFetches = 0

    /// The user pulls a page down. Entities, settings and notifications come by subscription and are always current;
    /// what can be stale is the connection itself and the registries (rooms, names), which are fetched only after a
    /// connect. So: is the line alive (else connect anew at once, which renews everything), then user and registries
    /// again. Returns when the registries are through, at the latest after `limit`; running calls are not cut off.
    public func refresh(limit: Duration = .seconds(8)) async {
        guard wired, !closed else { return }
        let deadline = ContinuousClock.now + limit
        let before = registryFetches
        if await client.checkConnection() {
            loadUser()
            loadConfig()
            loadRegistries()
            loadAutomationCategories()
        }
        while registryFetches == before, !closed, ContinuousClock.now < deadline, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    public let client: HAClient
    /// The conversation with the house assistant: lives as long as this sign-in, so an answer keeps streaming while the
    /// person looks at another page (the web keeps it per tab).
    public let assistantChat = AssistantChat()
    private let log = Log("session")
    private var tasks: [Task<Void, Never>] = []
    private var userTask: Task<Void, Never>?
    private var registryTask: Task<Void, Never>?
    private var configTask: Task<Void, Never>?
    private var categoryTask: Task<Void, Never>?
    private var wired = false
    /// set by `close()`: a `.connected` still buffered in the status stream starts nothing any more
    private var closed = false

    /// Everything the subscriptions deliver goes through ONE stream, drained by one task on the main actor: events
    /// arrive in the order Home Assistant sent them (separate tasks per event could swap two entity updates).
    private enum Incoming: Sendable {
        case entities(JSONValue)
        case global(JSONValue?)
        case user(JSONValue?)
        case snapshot(JSONValue?)
        case notifications(JSONValue)
    }
    private let inbox: AsyncStream<Incoming>
    private let inboxIn: AsyncStream<Incoming>.Continuation
    private var userDoc: JSONObject?
    private var globalDoc: JSONObject?

    /// Tokens kept on this device (Keychain), with the origin of the server they belong to.
    public struct DeviceSecrets: Equatable, Sendable {
        public var sentinelOrigin: String?
        public var sentinelToken: String
        public var musicOrigin: String?
        public var musicToken: String?
        public init(sentinelOrigin: String? = nil, sentinelToken: String = "", musicOrigin: String? = nil, musicToken: String? = nil) {
            self.sentinelOrigin = sentinelOrigin
            self.sentinelToken = sentinelToken
            self.musicOrigin = musicOrigin
            self.musicToken = musicToken
        }
    }

    public var deviceSecrets = DeviceSecrets() { didSet { recompute() } }

    public init(client: HAClient) {
        self.client = client
        (inbox, inboxIn) = AsyncStream<Incoming>.makeStream()
    }

    /// A session against the built-in demo home, its names in the app's language.
    /// `doorbell`: with the demo doorbell; `ringAfter`: it rings that long after the start; `airFilter`: with the demo air
    /// filter.
    public static func demo(_ locale: AppLocale, doorbell: Bool = false, ringAfter: TimeInterval? = nil, airFilter: Bool = false,
                            unavailable: [String] = []) throws -> HomeSession {
        var home = try DemoHome.load().localized(locale)
        if airFilter { home = home.withAirFilter() }
        home = home.unavailable(unavailable)
        let ha = DemoHA(home: doorbell ? home.withDoorbell() : home, ringAfter: ringAfter)
        let client = try HAClient(baseURL: URL(string: "https://demo.invalid")!, transport: ha, token: { DemoHA.token })
        return HomeSession(client: client)
    }

    public var isAdmin: Bool { user?.isAdmin == true }

    /// Starts the connection. The subscriptions and the readers are set up on the first call only; after `stop()`
    /// (app in the background) the next `start()` reconnects and the client renews the same subscriptions.
    public func start() async {
        if !wired {
            wired = true
            let stream = inbox
            tasks.append(Task { [weak self] in
                for await item in stream {
                    guard let self else { return }
                    self.receive(item)
                }
            })
            tasks.append(Task { [weak self] in
                guard let stream = await self?.client.statusUpdates() else { return }
                for await s in stream {
                    guard let self else { return }
                    self.status = s
                    self.reconnecting = ConnectionBanner.next(lost: self.reconnecting, s)
                    if case .connected = s, !self.closed {
                        self.loadUser()
                        self.loadConfig()
                        self.loadRegistries()
                        self.loadAutomationCategories()
                    } else {
                        self.userTask?.cancel()
                        self.configTask?.cancel()
                        self.registryTask?.cancel()
                        self.categoryTask?.cancel()
                    }
                }
            })
            await subscribeAll()
        }
        await client.start()
    }

    public func stop() async {
        userTask?.cancel()
        userTask = nil
        configTask?.cancel()
        configTask = nil
        registryTask?.cancel()
        registryTask = nil
        categoryTask?.cancel()
        categoryTask = nil
        await client.stop()
    }

    /// Ends the session for good (sign-out): the readers stop too.
    public func close() async {
        closed = true
        // signed out or another server: a running answer stops (it carries this sign-in's token)
        assistantChat.reset()
        await stop()
        for t in tasks { t.cancel() }
        tasks = []
        reconnecting = false
        status = .idle // the status reader is gone before it could see the end of the connection
        inboxIn.finish()
    }

    // MARK: internals

    private func subscribeAll() async {
        let inbox = inboxIn
        let subscriptions: [([String: JSONValue], @Sendable (JSONValue) -> Void)] = [
            (["type": "subscribe_entities"], { ev in inbox.yield(.entities(ev)) }),
            (["type": "frontend/subscribe_system_data", "key": .string(Self.globalKey)], { ev in inbox.yield(.global(ev["value"])) }),
            (["type": "frontend/subscribe_user_data", "key": .string(Self.userKey)], { ev in inbox.yield(.user(ev["value"])) }),
            (["type": "frontend/subscribe_user_data", "key": .string(Self.snapshotKey)], { ev in inbox.yield(.snapshot(ev["value"])) }),
            (["type": "persistent_notification/subscribe"], { ev in inbox.yield(.notifications(ev)) }),
        ]
        // each on its own: one refused subscription must not keep the others from being registered
        for (message, handler) in subscriptions {
            do { _ = try await client.subscribe(message, handler) } catch {
                log.error("\(message["type"]?.string ?? "?") refused: \(error)")
            }
        }
    }

    private func receive(_ item: Incoming) {
        switch item {
        case .entities(let ev): applyEntities(ev)
        case .notifications(let ev): applyNotifications(ev)
        case .global(let v):
            // an unreadable document (a newer format) is not "no management": nothing is written then
            if v == nil || v == .null || SettingsRules.isValidGlobalDoc(v) { known.insert(Self.globalKey) } else { known.remove(Self.globalKey) }
            applyGlobal(v)
        case .user(let v):
            known.insert(Self.userKey)
            // while own writes are on their way their echoes arrive one by one; an older one must not replace the
            // newer document the app already shows (the web compares with its last written JSON)
            if pending[Self.userKey, default: 0] == 0 { applyUser(v) }
        case .snapshot(let v):
            known.insert(Self.snapshotKey)
            if pending[Self.snapshotKey, default: 0] == 0 { applySnapshot(v) }
        }
    }

    // MARK: writing the user's own settings

    /// The documents Home Assistant has answered for (a value or "nothing stored"). Nothing is written before all
    /// three are known: a write on top of an unread document would replace it with defaults.
    private var known: Set<String> = []
    private var writeChain: Task<Void, Never>?
    /// Own writes per document that Home Assistant has not answered yet.
    private var pending: [String: Int] = [:]

    /// true when Home Assistant holds settings for this user (an own document, a snapshot or the admin's document).
    /// Without any, the device's own language and accent stay.
    public var hasStoredSettings: Bool { globalDoc != nil || userDoc != nil || snapshot != nil }

    /// true once favourites, language and accent can be saved.
    public var canSaveSettings: Bool { known.count == 3 }

    /// Whether the accent may be changed here: not while an admin manages the settings (the app reads
    /// `hapulse:global` only, writing it follows with the edit stage).
    public var canChangeAccent: Bool { canSaveSettings && !managed }

    /// Whether the glass (strength, "reduce transparency") may be changed here: only an admin, and not while the
    /// settings are managed for everybody (then they are in `hapulse:global`, which the app only reads so far).
    public var canChangeGlass: Bool { canSaveSettings && !managed && isAdmin }

    /// What the user changes in the app. A field left nil stays as it is.
    public struct UserChange: Sendable {
        public var language: String?
        public var favorites: [String]?
        /// Only without global management; `.some(nil)` = back to the default accent.
        public var accentHue: Double??
        /// Only an admin without global management (`canChangeGlass`).
        public var glassStrength: GlasStrength?
        public var reduceTransparency: Bool?
        /// The time shown in the detail, for every device.
        public var historyRange: HistoryRange?

        public init(language: String? = nil, favorites: [String]? = nil, accentHue: Double?? = nil,
                    glassStrength: GlasStrength? = nil, reduceTransparency: Bool? = nil, historyRange: HistoryRange? = nil) {
            self.language = language
            self.favorites = favorites
            self.accentHue = accentHue
            self.glassStrength = glassStrength
            self.reduceTransparency = reduceTransparency
            self.historyRange = historyRange
        }
    }

    /// Saves a change of the user's own settings where the web keeps them: with global management in
    /// `hapulse:user-settings` (fields the app does not know stay), otherwise in the full snapshot
    /// `hapulse:settings`. The change shows at once; false = not saved (documents not read yet).
    @discardableResult
    public func updateUser(_ change: UserChange) -> Bool {
        guard canSaveSettings else {
            log.error("settings not saved: Home Assistant's documents are not read yet")
            return false
        }
        if change.glassStrength != nil || change.reduceTransparency != nil, !canChangeGlass {
            log.error("glass not saved: only an admin without global management changes it here")
            return false
        }
        let key: String
        let doc: JSONObject
        if let globalDoc {
            var d = userDoc ?? SettingsWrite.seedUser(defaults: globalDoc["userDefaults"]?.object, legacy: snapshot,
                                                      own: SettingsRules.extractUser(settings.raw))
            SettingsWrite.apply(change, toUser: &d)
            userDoc = d
            (key, doc) = (Self.userKey, d)
        } else {
            var d = snapshot ?? SettingsWrite.exportable(settings.raw)
            SettingsWrite.apply(change, toSnapshot: &d)
            snapshot = d
            (key, doc) = (Self.snapshotKey, d)
        }
        recompute()
        // one after the other, so a later change is never overtaken by an earlier one
        let previous = writeChain
        let client = self.client
        pending[key, default: 0] += 1
        running += 1 // the app waits for it before it goes into the background
        writeChain = Task { [weak self] in
            await previous?.value
            do {
                _ = try await client.command(["type": "frontend/set_user_data", "key": .string(key), "value": .object(doc)])
            } catch {
                self?.log.error("saving \(key) failed: \(error)")
                self?.notify("toast.notConnected")
            }
            self?.pending[key, default: 1] -= 1
            self?.running -= 1
        }
        return true
    }

    /// Adds or removes a favourite.
    public func toggleFavorite(_ id: String) {
        var f = settings.favorites
        if let i = f.firstIndex(of: id) { f.remove(at: i) } else { f.append(id) }
        updateUser(UserChange(favorites: f))
    }

    /// Waits until every pending settings write has reached Home Assistant (tests).
    public func flushSettings() async { await writeChain?.value }

    // MARK: writing the layout (edit mode)

    /// Whether this user may edit the pages here (web `EditToggle`: `useCanEdit` and `editingEnabled`): an admin
    /// whose own "editing" switch is on, once the documents are read.
    public var canEditLayout: Bool {
        canSaveSettings && isAdmin && (settings.customization["editingEnabled"]?.bool ?? true)
    }

    /// The last admin document Home Assistant sent or took (once no own write is on its way, the app shows it).
    private var remoteGlobal: JSONObject?

    /// Saves a change of the page layout, the admin's settings: with global management in `hapulse:global` (read
    /// fresh, only the patched fields laid over it, `rev` + 1; web `pushNow`/`writeDoc`), otherwise in the user's
    /// full snapshot. Only the fields of `EnergyLayout.fields`; the change shows at once. false = not allowed or
    /// nothing to save.
    @discardableResult
    public func updateLayout(_ patch: JSONObject) -> Bool {
        guard canEditLayout else {
            log.error("layout not saved: only an admin with editing switched on, once the documents are read")
            return false
        }
        guard EnergyLayout.isValid(patch) else {
            log.error("layout not saved: not a layout patch \(patch.keys.sorted())")
            return false
        }
        return saveAdmin { _ in patch }
    }

    /// Hides entities everywhere in HAPulse, for everybody, or shows them again (web `DeviceDetailsModal`), saved like the
    /// layout. With global management the list is changed as Home Assistant holds it when it is written, so what another
    /// admin hid meanwhile stays hidden (the web writes its whole list).
    @discardableResult
    public func setHidden(_ ids: [String], _ hide: Bool) -> Bool {
        guard canEditLayout, !ids.isEmpty else {
            log.error("hidden entities not saved: only an admin with editing switched on, once the documents are read")
            return false
        }
        return saveAdmin { c in
            let stored = c["hiddenEntities"]?.array?.compactMap(\.string) ?? []
            return ["hiddenEntities": .array(Devices.hiding(ids, hide, in: stored).map(JSONValue.string))]
        }
    }

    /// Writes a change of the admin's settings. `change` gives the fields to lay over the `customization` it is handed:
    /// the one shown, and with global management again the one just read from Home Assistant.
    private func saveAdmin(_ change: @escaping @Sendable (JSONObject) -> JSONObject) -> Bool {
        let client = self.client
        let previous = writeChain
        if var doc = globalDoc {
            // shown at once; the write itself lays the patch over a fresh read
            let shown = doc["settings"]?["customization"]?.object ?? [:]
            doc["settings"] = .object(SettingsRules.mergeGlobal(doc["settings"]?.object ?? [:], ["customization": .object(change(shown))]))
            globalDoc = doc
            recompute()
            let by: JSONValue = .object(["id": .string(user?.id ?? ""), "name": .string(user?.name ?? "")])
            pending[Self.globalKey, default: 0] += 1
            running += 1 // the app waits for it before it goes into the background
            writeChain = Task { [weak self] in
                await previous?.value
                do {
                    let fresh = try await client.command(["type": "frontend/get_system_data", "key": .string(Self.globalKey)])
                    let patch = change(fresh["value"]?["settings"]?["customization"]?.object ?? [:])
                    guard let next = SettingsWrite.globalDoc(fresh["value"], patch: patch, by: by, at: Date()) else {
                        throw HAError("global_document", "hapulse:global missing or malformed")
                    }
                    _ = try await client.command(["type": "frontend/set_system_data", "key": .string(Self.globalKey), "value": .object(next)])
                    // the echo, or another admin's newer document, may have come first: never step back behind it
                    if let self, (self.remoteGlobal?["rev"]?.number ?? -1) < (next["rev"]?.number ?? 0) { self.remoteGlobal = next }
                } catch {
                    // nothing is taken back while later writes are on their way: their patches build on what is shown;
                    // once the last one is done the app shows Home Assistant's document (settleGlobal)
                    self?.log.error("saving the layout failed: \(error)")
                    self?.notify(HAError.refused(error) ? "energy.battery.notSaved" : "toast.notConnected")
                }
                self?.pending[Self.globalKey, default: 1] -= 1
                self?.running -= 1
                self?.settleGlobal()
            }
        } else {
            var d = snapshot ?? SettingsWrite.exportable(settings.raw)
            var c = d["customization"]?.object ?? [:]
            for (k, v) in change(c) { c[k] = v }
            d["customization"] = .object(c)
            snapshot = d
            recompute()
            pending[Self.snapshotKey, default: 0] += 1
            running += 1 // the app waits for it before it goes into the background
            writeChain = Task { [weak self] in
                await previous?.value
                do {
                    _ = try await client.command(["type": "frontend/set_user_data", "key": .string(Self.snapshotKey), "value": .object(d)])
                } catch {
                    self?.log.error("saving \(Self.snapshotKey) failed: \(error)")
                    self?.notify("toast.notConnected")
                }
                self?.pending[Self.snapshotKey, default: 1] -= 1
                self?.running -= 1
            }
        }
        return true
    }

    /// Once no own write is on its way: the document as Home Assistant last sent it (another admin's newer fields
    /// included).
    private func settleGlobal() {
        guard pending[Self.globalKey, default: 0] == 0, let remoteGlobal, globalDoc != nil else { return }
        if globalDoc != remoteGlobal {
            globalDoc = remoteGlobal
            recompute()
        }
    }

    /// `auth/current_user` after every connect, retried while connected: without it an admin would lose the tokens
    /// that only admins keep. Runs on its own so the status reader is never blocked.
    private func loadUser() {
        userTask?.cancel()
        userTask = Task { [weak self] in
            var pause = 1
            while !Task.isCancelled {
                guard let client = self?.client else { return }
                do {
                    let u = try await client.command(["type": "auth/current_user"])
                    guard !Task.isCancelled, let self else { return }
                    self.user = HAUser(id: u["id"]?.string ?? "", name: u["name"]?.string ?? "",
                                       isAdmin: u["is_admin"]?.bool ?? false, isOwner: u["is_owner"]?.bool ?? false)
                    self.log.info("signed in as \(self.user?.isAdmin == true ? "admin" : "user")")
                    self.recompute() // admin rights decide which tokens stay
                    return
                } catch {
                    guard Self.retryWorthy(error) else { return } // disconnected: the next connect asks again
                    self?.log.error("auth/current_user failed: \(error)")
                }
                try? await Task.sleep(for: .seconds(pause))
                pause = min(pause * 2, 30)
            }
        }
    }

    /// The three registry lists after every connect, retried while connected (like `fetchRegistries` of the web).
    /// The last good lists stay while a new fetch fails.
    private func loadRegistries() {
        registryTask?.cancel()
        registryTask = Task { [weak self] in
            var pause = 1
            while !Task.isCancelled {
                guard let client = self?.client else { return }
                do {
                    async let areas = client.command(["type": "config/area_registry/list"])
                    async let devices = client.command(["type": "config/device_registry/list"])
                    async let list = client.command(["type": "config/entity_registry/list"])
                    let r = Registries(areas: try await areas, devices: try await devices, entities: try await list)
                    guard !Task.isCancelled, let self else { return }
                    if self.registries != r {
                        self.registries = r
                        self.heatingPlans = HeatingPlans.find(r)
                        self.rebuildRooms()
                    }
                    self.registryFetches += 1
                    self.log.info("registries loaded: \(r.areas.count) areas, \(r.entities.count) entities")
                    return
                } catch let e as HAError where e.code != HAError.timeout.code && e.code != HAError.notConnected.code {
                    // refused (unknown command, no rights): asking again would not help; the rooms stay as they were
                    self?.registryFetches += 1
                    self?.log.error("registries refused: \(e)")
                    return
                } catch {
                    guard Self.retryWorthy(error) else { return } // disconnected: the next connect loads them again
                    self?.log.error("registries failed: \(error)")
                }
                try? await Task.sleep(for: .seconds(pause))
                pause = min(pause * 2, 30)
            }
        }
    }

    /// A failed command is asked again unless the connection is gone (the next `.connected` starts over anyway).
    nonisolated static func retryWorthy(_ error: any Error) -> Bool {
        (error as? HAError)?.code != HAError.notConnected.code && !(error is CancellationError)
    }

    private func applyEntities(_ ev: JSONValue) {
        entities.apply(ev)
        // added or removed entities can change the rooms; a plain state change cannot
        if registries != nil, ev["a"] != nil || ev["r"] != nil { rebuildRooms() }
        if !loaded, ev["a"] != nil {
            loaded = true
            log.info("entities loaded: \(entities.entities.count)")
        }
    }

    private var snapshot: JSONObject?

    private func applyGlobal(_ value: JSONValue?) {
        if case .object(let o)? = value, SettingsRules.isValidGlobalDoc(value) {
            remoteGlobal = o
            // while own layout writes are on their way, an echo of an older document must not undo them
            guard pending[Self.globalKey, default: 0] == 0 else { return }
            globalDoc = o
        } else if value == nil || value == .null {
            remoteGlobal = nil
            globalDoc = nil
        } else {
            log.error("ignoring malformed hapulse:global document")
            return
        }
        recompute()
    }

    private func applyUser(_ value: JSONValue?) {
        guard case .object(let o)? = value, SettingsRules.isValidUserPayload(value) else { return }
        userDoc = o
        recompute()
    }

    private func applySnapshot(_ value: JSONValue?) {
        guard case .object(let o)? = value else { return }
        snapshot = o
        recompute()
    }

    static func bindDeviceToken(_ c: inout JSONObject, url: String, token: String, own: String, origin: String?, empty: JSONValue) {
        guard !own.isEmpty, c[token]?.string == own else { return } // not this device's token (shared or none)
        let target = SettingsSecrets.originOf(c[url]?.string)
        if target == nil || target != SettingsSecrets.originOf(origin) { c[token] = empty }
    }

    /// Settings from scratch out of the documents we have: the same result whatever order they arrive in.
    private func recompute() {
        var s = SettingsState()
        // start from what this device holds: its own tokens and the servers they belong to
        var c = s.customization
        c["scryptedUrl"] = .string(deviceSecrets.sentinelOrigin ?? "")
        c["scryptedToken"] = .string(deviceSecrets.sentinelToken)
        c["maServerUrl"] = deviceSecrets.musicOrigin.map(JSONValue.string) ?? .null
        c["maToken"] = deviceSecrets.musicToken.map(JSONValue.string) ?? .null
        s.raw["customization"] = .object(c)
        managed = globalDoc != nil
        if let globalDoc {
            s.applyGlobalDoc(globalDoc, isAdmin: isAdmin)
            if let userDoc {
                s.applyUserDoc(userDoc)
            } else if let d = globalDoc["userDefaults"]?.object {
                // no own document yet: the admin's defaults (the web seeds the document on its first start)
                s.applyUserDoc(["v": 1, "favorites": d["favorites"] ?? .array([]), "language": d["language"] ?? "auto"])
            }
        } else if let snapshot {
            s.applySnapshot(snapshot)
        }
        // A token this device keeps belongs to the server it was entered for. When the address from the documents
        // points elsewhere, the token is not sent there (the web keeps no origin and would send it anyway).
        var cc = s.customization
        Self.bindDeviceToken(&cc, url: "scryptedUrl", token: "scryptedToken", own: deviceSecrets.sentinelToken,
                             origin: deviceSecrets.sentinelOrigin, empty: .string(""))
        Self.bindDeviceToken(&cc, url: "maServerUrl", token: "maToken", own: deviceSecrets.musicToken ?? "",
                             origin: deviceSecrets.musicOrigin, empty: .null)
        s.raw["customization"] = .object(cc)
        if s != settings { settings = s }
    }
}
