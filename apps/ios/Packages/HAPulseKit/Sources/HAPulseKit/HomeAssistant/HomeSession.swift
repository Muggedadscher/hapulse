import Foundation
import Observation

/// The signed-in Home Assistant user (`auth/current_user`).
public struct HAUser: Equatable, Sendable {
    public var id: String
    public var name: String
    public var isAdmin: Bool
    public var isOwner: Bool
    /// Signing in asks for a code besides the password (`TwoFactor`); nil = Home Assistant did not say.
    public var twoFactor: TwoFactor.State?

    public init(id: String, name: String, isAdmin: Bool, isOwner: Bool, twoFactor: TwoFactor.State? = nil) {
        self.id = id; self.name = name; self.isAdmin = isAdmin; self.isOwner = isOwner; self.twoFactor = twoFactor
    }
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
    /// The states as the views see them: `feed` holds the newest and passes them on in bundles.
    public var entities: LiveEntities { LiveEntities(session: self) }
    private(set) var store = EntityStore()
    /// The ids per domain; changes only when an entity comes or goes.
    private(set) var idsByDomain: [String: [String]] = [:]
    /// `store` for `entity(_:)`: reading `store` itself would make the view follow all of them.
    @ObservationIgnored private var shownStore = EntityStore()
    @ObservationIgnored private var boxes: [String: EntityBox] = [:]
    @ObservationIgnored private var feed = EntityFeed()
    @ObservationIgnored private var showTask: (due: ContinuousClock.Instant, task: Task<Void, Never>)?
    /// Counts the changes of `store`, for what is worked out from them once per change (`visible`).
    @ObservationIgnored private var entitiesShown = 0
    /// Grows when an entity comes, goes or gets another name or kind, or the registries change, not with a state.
    /// For what depends on nothing else (the doorbells of the home).
    public private(set) var inventory = 0
    /// Grows when something `summary` holds has changed, so a view that asks for it is left alone by the rest.
    private var summaryChanges = 0
    @ObservationIgnored private var summaryOnce: (changes: Int, hidden: [String], summary: HomeSummary)?
    /// All ids in order, kept with `idsByDomain`.
    @ObservationIgnored private var idsSorted: [String] = []
    @ObservationIgnored private var visibleOnce: (shown: Int, hidden: [String], byId: [String: HAEntity], sorted: [HAEntity]?)?
    public private(set) var user: HAUser?
    func setTwoFactor(_ state: TwoFactor.State) { if user?.twoFactor != state { user?.twoFactor = state } }
    /// Setting up the two-factor sign-in, for as long as the app is open.
    @ObservationIgnored public private(set) lazy var twoFactor = TwoFactorFlow(session: self)
    public private(set) var settings = SettingsState()
    /// true once `hapulse:global` exists: an admin manages the settings for everybody.
    public private(set) var managed = false
    /// false until the first full entity list has arrived (the UI shows its loading state until then).
    public private(set) var loaded = false
    /// true once everything the first picture is made of has arrived (entities, rooms, settings, the user), so the
    /// overview comes in one piece instead of rearranging itself; at the latest `readyLimit` after the entities.
    public private(set) var ready = false
    static let readyLimit: Duration = .seconds(2)
    /// Home Assistant's energy settings as they were at the start: the overview's energy card stands in its place before
    /// the statistics are in. nil: not set up, or no answer yet.
    public var energyAtStart: EnergyPrefs? { energyStart.flatMap { $0.prefs.isConfigured ? $0.prefs : nil } }
    /// The same for the energy page.
    public private(set) var energyStart: EnergyStart?
    /// The energy page's figures, for as long as this home is open.
    @ObservationIgnored public let energyPage = EnergyPageStore()
    /// The pool page's days and the music library's first entries, for the same reason: they stand there when the page
    /// opens again, and are read anew behind it.
    @ObservationIgnored public let poolRuntimes = PoolRuntimeStore()
    @ObservationIgnored public var musicShelves: [MusicAssistant.Kind: [MusicAssistant.Item]] = [:]
    /// How many titles were ahead in a player's queue, for their places until it is read again.
    @ObservationIgnored public var musicAhead: [String: Int] = [:]
    @ObservationIgnored private var energyAsked = false
    @ObservationIgnored private var energyTask: Task<Void, Never>?
    @ObservationIgnored private var began: ContinuousClock.Instant?
    /// Areas, devices and entities of Home Assistant's registries, fetched after every connect (rooms, names).
    public private(set) var registries: Registries? { didSet { entriesOnce = nil; inventory += 1 } }
    @ObservationIgnored private var entriesOnce: [String: EntityEntry]?

    /// Home Assistant's own state words in the UI language (`frontend/get_translations`), empty until loaded.
    public private(set) var stateTranslations: EntityDisplay.StateTranslations = [:]
    /// The first answer about the state words is in, or failed: until then a word Home Assistant has would show in
    /// English for a moment.
    public private(set) var stateWordsAsked = false
    /// the language the UI speaks, and the one the words are in
    private(set) var wantedWords: String?
    private var loadedWords: String?
    private var wordsTask: Task<Void, Never>?

    /// Loads Home Assistant's state words for `language` (an `AppLocale` code). Once per language; a failure leaves
    /// the words as they are (the app's own words and the humanized state stand in, like the web), and they are asked
    /// for again, also after the next connect. Returns when the words are in or asking again would not help.
    public func loadStateTranslations(language: String) async {
        if wantedWords != language {
            wantedWords = language
            loadStateWords()
        }
        // a connect meanwhile asks anew and ends the task that was waited for: then wait for the new one
        while let task = wordsTask {
            await task.value
            if task == wordsTask { return }
        }
    }

    // not private: a test asks as a connect does
    func loadStateWords() {
        wordsTask?.cancel()
        guard let language = wantedWords, loadedWords != language else { return }
        wordsTask = Task { [weak self] in
            var pause = 1
            while !Task.isCancelled {
                guard let client = self?.client else { return }
                do {
                    let r = try await client.command(["type": "frontend/get_translations", "language": .string(language),
                                                      "category": "entity_component"])
                    guard !Task.isCancelled, let self else { return }
                    self.stateTranslations = (r["resources"]?.object ?? [:]).compactMapValues(\.string)
                    self.loadedWords = language
                    self.stateWordsAsked = true
                    return
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.stateWordsAsked = true
                    self?.log.error("state translations failed: \(error)")
                    // refused: asking again would not help; disconnected: the next connect asks again
                    guard (error as? HAError)?.code == HAError.timeout.code else { return }
                }
                try? await Task.sleep(for: .seconds(pause))
                pause = min(pause * 2, 30)
            }
        }
    }

    /// The rooms (Home Assistant areas) sorted by name; empty until the registries have arrived. Built once per
    /// change of the registries or of the set of entities (a room lists only entities with a state), not on every
    /// state change: views read it on every update.
    public private(set) var rooms: [Room] = []

    /// The rooms' heating plans by area id, found anew with the registries.
    public private(set) var heatingPlans: [String: HeatingPlanEntities] = [:]

    /// Thermostats no heating plan controls (admins only), asked anew with the registries (`heatingSetupRooms`).
    var heatingCandidates: [HeatingSetup.Candidate] = []
    @ObservationIgnored var coverageTask: Task<Void, Never>?
    /// A heating plan is being set up (`setUpHeating`).
    public internal(set) var settingUpHeating = false
    /// Rooms whose automation this device has placed while the end of the setup is still missing: area id to automation.
    @ObservationIgnored var heatingUnfinished: [String: String] = [:]
    /// How long Home Assistant may take to add a new entry to its registry.
    @ObservationIgnored var heatingRegistryWait: Duration = .seconds(15)
    /// Home Assistant's REST API for the automations' configs.
    @ObservationIgnored public var configHTTP: any HAConfigHTTP = URLSessionConfigHTTP()

    /// The front-door controllers by name, found anew with the registries. The first one has the row on "Sicherheit"
    /// and the page (a house has one front door).
    public private(set) var doorControllers: [Door.Controller] = []

    /// Home Assistant's temperature unit (`get_config`, after every connect); nil while unknown.
    public private(set) var temperatureUnit: TemperatureUnit?
    /// Home Assistant's currency (`get_config`, as the web asks for the energy page's cost); nil while unknown.
    public private(set) var currency: String?
    /// The home's name as Home Assistant has it (`get_config` → `location_name`, web `useHomeName`); nil while unknown.
    public private(set) var homeName: String?

    /// Home Assistant's categories of automations by id (`config/category_registry/list`), after every connect. nil
    /// until the first answer; empty where Home Assistant refuses: the page then groups by name, like the web.
    public private(set) var automationCategories: [String: String]?
    /// Home Assistant gave the categories. Without them the page groups by name, and an order saved then would replace the
    /// one of the categories, so the page is not edited meanwhile.
    public private(set) var automationCategoriesRead = false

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
                self?.automationCategoriesRead = true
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
            self?.homeName = r["location_name"]?.string.flatMap { $0.isEmpty ? nil : $0 }
        }
    }

    private func rebuildRooms() {
        rooms = registries.map { Rooms.build($0, entities: store) } ?? []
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
    public private(set) var registryFetches = 0 { didSet { checkReady() } }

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
    /// What the front-door controller told: its actions, fingers, activity, and an enrolment under way.
    public let door = DoorStore()
    let log = Log("session")
    private var tasks: [Task<Void, Never>] = []
    private var userTask: Task<Void, Never>?
    private var registryTask: Task<Void, Never>?
    private var configTask: Task<Void, Never>?
    private var categoryTask: Task<Void, Never>?
    private var wired = false
    /// set by `close()`: a `.connected` still buffered in the status stream starts nothing any more
    private(set) var closed = false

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
    public struct DeviceSecrets: Equatable, Sendable, Codable {
        public var sentinelOrigin: String?
        public var sentinelToken: String
        /// A connection whose saving is under way or whose outcome is unknown (the line broke before Home Assistant
        /// answered): used once the documents name its address. So this device has the right token either way.
        public var sentinelSpare: Spare?
        public var musicOrigin: String?
        public var musicToken: String?
        /// `sentinelSpare` for Music Assistant.
        public var musicSpare: Spare?
        public init(sentinelOrigin: String? = nil, sentinelToken: String = "", spare: Spare? = nil, musicOrigin: String? = nil, musicToken: String? = nil) {
            self.sentinelOrigin = sentinelOrigin
            self.sentinelToken = sentinelToken
            sentinelSpare = spare
            self.musicOrigin = musicOrigin
            self.musicToken = musicToken
        }

        public struct Spare: Equatable, Sendable, Codable {
            public var origin: String
            public var token: String
            public init(origin: String, token: String) { self.origin = origin; self.token = token }
        }
    }

    public var deviceSecrets = DeviceSecrets() { didSet { if deviceSecrets != oldValue { recompute() } } }
    /// Where they are kept (the Keychain); nil in the demo.
    @ObservationIgnored public var secretStore: (any DeviceSecretStore)?
    /// The open line to Music Assistant and the address and token it is for (`musicServer`); nil: through Home Assistant.
    @ObservationIgnored var musicLine: (address: String?, token: String?, server: MusicServer)?
    /// The last look found no Music Assistant in Home Assistant (`musicLink`).
    @ObservationIgnored var musicAbsent = false

    /// Home Assistant's REST API (the demo answers itself).
    @ObservationIgnored var rest: any HARest = URLSessionRest()

    /// Doorbell choices being saved, shown until Home Assistant has them, and how many writes are under way.
    var doorbellDrafts: [String: (setting: Doorbell.Setting, writes: Int)] = [:]
    /// Per doorbell: whether Home Assistant plays the gong on the chosen speakers.
    public internal(set) var doorbellSpeakers: [String: DoorbellSpeakers.Status] = [:]
    /// The newest choice of speakers on its way, and its save.
    @ObservationIgnored var speakerWrites: [String: DoorbellSpeakers.Plan] = [:]
    @ObservationIgnored var doorbellSaves: [String: Task<Bool, Never>] = [:]

    public init(client: HAClient) {
        self.client = client
        (inbox, inboxIn) = AsyncStream<Incoming>.makeStream()
    }

    /// A session against the built-in demo home, its names in the app's language.
    /// `doorbell`: with the demo doorbell; `ringAfter`: it rings that long after the start; `keepsRinging`: its speakers' automation
    /// is not removed at the first try; `airFilter`: with the demo air
    /// filter; `alarm`: the alarm's state, see `withAlarm`; `system`: `on`, `busy`, `few` or `quiet`, the home for the System page; `unavailable`: these devices have no connection;
    /// `states`: these entities have this state;
    /// `cameraRooms`: Sentinel cameras (id) and their rooms; `door`: with the front-door controller;
    /// `managed`: with an admin's settings for everybody; `heating`: how setting up a heating plan goes;
    /// `energyWait`: seconds until the energy card has its statistics. `startWait`: seconds until the home answers at all.
    public static func demo(_ locale: AppLocale, doorbell: Bool = false, ringAfter: TimeInterval? = nil, keepsRinging: Bool = false, airFilter: Bool = false,
                            overview: Bool = false, alarm: String? = nil, system: String? = nil, unavailable: [String] = [], states: [String: String] = [:],
                            cameraRooms: [String: String] = [:], door: DemoDoor.Scene? = nil, managed: Bool = false, heating: DemoHA.HeatingScene? = nil, sensors: Bool = false,
                            twoFactor: Bool? = nil, energyWait: Double? = nil, startWait: Double? = nil) throws -> HomeSession {
        var home = try DemoHome.load().localized(locale)
        if airFilter { home = home.withAirFilter() }
        if overview { home = home.withOverview() }
        if let alarm { home = home.withAlarm(alarm) }
        if let system { home = home.withSystem(busy: system == "busy") }
        if system == "quiet" || system == "few" { home = home.withChanges(system == "few" ? 2 : 0) }
        if sensors { home = home.withSensors(locale: locale) }
        if let door { home = home.withDoor(door, locale: locale) }
        home = home.unavailable(unavailable).states(states)
        let ha = DemoHA(home: doorbell ? home.withDoorbell() : home, ringAfter: ringAfter, cameraRooms: cameraRooms, managed: managed, twoFactor: twoFactor,
                        silentFor: startWait.map { .seconds($0) })
        let client = try HAClient(baseURL: URL(string: "https://demo.invalid")!, transport: ha, token: { DemoHA.token })
        let session = HomeSession(client: client)
        session.rest = ha
        session.configHTTP = ha
        if let heating { Task { await ha.stage(heating) } }
        if keepsRinging { Task { await ha.refuseNextRemoval() } }
        if let energyWait { Task { await ha.delayStatistics(.seconds(energyWait)) } }
        return session
    }

    public var isAdmin: Bool { user?.isAdmin == true }

    /// Starts the connection. The subscriptions and the readers are set up on the first call only; after `stop()`
    /// (app in the background) the next `start()` reconnects and the client renews the same subscriptions.
    public func start() async {
        if !wired {
            wired = true
            began = .now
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
                        self.loadEnergyAtStart()
                        self.loadAutomationCategories()
                        self.loadStateWords()
                    } else {
                        self.userTask?.cancel()
                        self.configTask?.cancel()
                        self.registryTask?.cancel()
                        self.energyTask?.cancel()
                        self.coverageTask?.cancel()
                        self.door.connectionLost()
                        self.categoryTask?.cancel()
                        self.wordsTask?.cancel()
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
        energyTask?.cancel()
        energyTask = nil
        categoryTask?.cancel()
        categoryTask = nil
        coverageTask?.cancel()
        coverageTask = nil
        wordsTask?.cancel()
        wordsTask = nil
        await client.stop()
        await musicLine?.server.close()
    }

    /// Ends the session for good (sign-out): the readers stop too.
    public func close() async {
        closed = true
        // signed out or another server: a running answer stops (it carries this sign-in's token)
        assistantChat.reset()
        await stop()
        await secretSave?.value // it ends now that the connection is gone; after it nothing writes to the Keychain
        for t in tasks { t.cancel() }
        tasks = []
        reconnecting = false
        status = .idle // the status reader is gone before it could see the end of the connection
        inboxIn.finish()
        showTask?.task.cancel()
        showTask = nil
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
        case .user(let v): receiveOwn(Self.userKey, v)
        case .snapshot(let v): receiveOwn(Self.snapshotKey, v)
        }
        checkReady()
    }

    private func checkReady(late: Bool = false) {
        guard loaded, !ready, late || (registryFetches > 0 && known.count == 3 && user != nil && energyAsked) else { return }
        ready = true
        if let began { log.info("first picture after \(HAClient.ms(ContinuousClock.now - began)) ms\(late ? ", not everything there" : "")") }
    }

    /// One of the user's own documents. While own writes are on their way their echoes arrive one by one; an older one
    /// must not replace what the app already shows: it is kept for `settleOwn`.
    private func receiveOwn(_ key: String, _ value: JSONValue?) {
        known.insert(key)
        ownEvents[key, default: 0] += 1
        guard case .object(let o)? = value, key != Self.userKey || SettingsRules.isValidUserPayload(value) else { return }
        remoteOwn[key] = o
        settleOwn(key)
    }

    // MARK: writing the user's own settings

    /// The documents Home Assistant has answered for (a value or "nothing stored"). Nothing is written before all
    /// three are known: a write on top of an unread document would replace it with defaults.
    private var known: Set<String> = []
    private var writeChain: Task<Void, Never>?
    /// Own writes per document that Home Assistant has not answered yet.
    private var pending: [String: Int] = [:]
    /// The user's own documents as Home Assistant last sent or took them, and how often it sent one.
    private var remoteOwn: [String: JSONObject] = [:]
    private var ownEvents: [String: Int] = [:]

    /// true when Home Assistant holds settings for this user (an own document, a snapshot or the admin's document).
    /// Without any, the device's own language and accent stay.
    public var hasStoredSettings: Bool { globalDoc != nil || userDoc != nil || snapshot != nil }

    /// true once favourites, language and accent can be saved; not while the settings for everybody are being switched
    /// on (`activateManagement`): what is changed then would go into the document that no longer counts afterwards.
    public var canSaveSettings: Bool { known.count == 3 && !activating }
    private var activating = false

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
        /// The Music Assistant player the library plays on.
        public var libraryPlayerId: String?

        public init(language: String? = nil, favorites: [String]? = nil, accentHue: Double?? = nil,
                    glassStrength: GlasStrength? = nil, reduceTransparency: Bool? = nil, historyRange: HistoryRange? = nil,
                    libraryPlayerId: String? = nil) {
            self.language = language
            self.favorites = favorites
            self.accentHue = accentHue
            self.glassStrength = glassStrength
            self.reduceTransparency = reduceTransparency
            self.historyRange = historyRange
            self.libraryPlayerId = libraryPlayerId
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
        if let globalDoc {
            let seed = SettingsWrite.seedUser(defaults: globalDoc["userDefaults"]?.object, legacy: snapshot,
                                              own: SettingsRules.extractUser(settings.raw))
            writeOwn(Self.userKey, seed: seed) { SettingsWrite.apply(change, toUser: &$0) }
        } else {
            writeOwn(Self.snapshotKey, seed: SettingsWrite.exportable(settings.raw)) { SettingsWrite.apply(change, toSnapshot: &$0) }
        }
        return true
    }

    /// What became of a write: `unknown` = sent, but the line broke or no answer came.
    private enum WriteOutcome: Sendable { case saved, refused, unknown }

    /// Changes one of the user's own documents, one write after the other: read fresh, only `change` laid over it (so
    /// neither another device's change nor an earlier one of ours gets lost), then written; `seed` = the document when
    /// there is none yet. `show`: the change is on screen at once and goes again when the write fails; else it shows
    /// once Home Assistant has it.
    @discardableResult
    private func writeOwn(_ key: String, seed: JSONObject, show: Bool = true,
                          _ change: @escaping @Sendable (inout JSONObject) -> Void) -> Task<WriteOutcome, Never> {
        if show { showOwn(key, seed, change) }
        let previous = writeChain
        let client = self.client
        pending[key, default: 0] += 1
        running += 1 // the app waits for it before it goes into the background
        let write = Task { [weak self] () -> WriteOutcome in
            await previous?.value
            var outcome = WriteOutcome.refused
            var sent = false
            do {
                let fresh = try await client.command(["type": "frontend/get_user_data", "key": .string(key)])["value"]
                var next = seed
                var stored = false
                if let fresh, fresh != .null {
                    guard case .object(let o) = fresh, key != Self.userKey || SettingsRules.isValidUserPayload(fresh) else {
                        throw HAError("user_document", "\(key) malformed")
                    }
                    (next, stored) = (o, true)
                }
                let old = next
                change(&next)
                let events = self?.ownEvents[key]
                if !stored || next != old { // else it is stored like that already
                    sent = true
                    _ = try await client.command(["type": "frontend/set_user_data", "key": .string(key), "value": .object(next)])
                }
                // something Home Assistant sent meanwhile is newer than this answer, or its echo
                if let self, self.ownEvents[key] == events { self.remoteOwn[key] = next }
                if !show { self?.showOwn(key, seed, change) }
                outcome = .saved
            } catch {
                self?.log.error("saving \(key) failed: \(error)")
                self?.notify(HAError.refused(error) ? "energy.battery.notSaved" : "toast.notConnected")
                if sent, !HAError.refused(error) { outcome = .unknown }
            }
            self?.pending[key, default: 1] -= 1
            self?.running -= 1
            self?.settleOwn(key)
            return outcome
        }
        writeChain = Task { _ = await write.value }
        return write
    }

    private func showOwn(_ key: String, _ seed: JSONObject, _ change: (inout JSONObject) -> Void) {
        var d = (key == Self.userKey ? userDoc : snapshot) ?? seed
        change(&d)
        if key == Self.userKey { userDoc = d } else { snapshot = d }
        recompute()
    }

    /// Once no own write is on its way: the document as Home Assistant has it.
    private func settleOwn(_ key: String) {
        guard pending[key, default: 0] == 0 else { return }
        let doc = remoteOwn[key]
        if key == Self.userKey {
            guard userDoc != doc else { return }
            userDoc = doc
        } else {
            guard snapshot != doc else { return }
            snapshot = doc
        }
        recompute()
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

    /// Whether this user may edit the pages here (web `EditToggle`, `useCanEdit`): an admin, once the documents are
    /// read. The former switch "Bearbeiten" (`editingEnabled`) counts no more, as on the web since F99.
    public var canEditLayout: Bool {
        canSaveSettings && isAdmin
    }

    /// The last admin document Home Assistant sent or took (once no own write is on its way, the app shows it).
    private var remoteGlobal: JSONObject?

    /// Saves a change of the page layout, the admin's settings: with global management in `hapulse:global` (read
    /// fresh, only the patched fields laid over it, `rev` + 1; web `pushNow`/`writeDoc`), otherwise in the user's
    /// full snapshot. Only the fields of one page (`PageLayout.isValid`); the change shows at once. false = not allowed or
    /// nothing to save.
    @discardableResult
    public func updateLayout(_ patch: JSONObject) -> Bool {
        guard canEditLayout else {
            log.error("layout not saved: only an admin, once the documents are read")
            return false
        }
        guard PageLayout.isValid(patch) else {
            log.error("layout not saved: not a layout patch \(patch.keys.sorted())")
            return false
        }
        return saveAdmin { _ in patch }
    }

    /// The same for a change worked out from the stored fields (a card's size, whether it is hidden): it is worked out again
    /// on what Home Assistant holds when it is written, so a card another admin changed meanwhile stays as they left it (the
    /// web writes its whole map). false = not allowed or nothing to change.
    @discardableResult
    public func updateLayout(_ change: @escaping @Sendable (JSONObject) -> JSONObject) -> Bool {
        guard canEditLayout else {
            log.error("layout not saved: only an admin, once the documents are read")
            return false
        }
        let patch = change(globalDoc?["settings"]?["customization"]?.object ?? settings.customization)
        guard !patch.isEmpty else { return false }
        guard PageLayout.isValid(patch) else {
            log.error("layout not saved: not a layout patch \(patch.keys.sorted())")
            return false
        }
        return saveAdmin { c in
            let patch = change(c)
            return PageLayout.isValid(patch) ? patch : [:]
        }
    }

    /// Saves one step of editing a room, the overview's chips or the pages (`LayoutEdit`), like the layout; the step is
    /// done again on what Home Assistant holds when it is written, so another room's entries and what another admin changed
    /// meanwhile stay (the web writes its whole map). false = not allowed or nothing to change.
    @discardableResult
    public func updateLayout(_ edit: LayoutEdit) -> Bool {
        guard canEditLayout else {
            log.error("layout not saved: only an admin, once the documents are read")
            return false
        }
        let shown = globalDoc?["settings"]?["customization"]?.object ?? settings.customization
        guard !edit.patch(shown).isEmpty else { return false }
        return saveAdmin { edit.patch($0) }
    }

    /// Hides entities everywhere in HAPulse, for everybody, or shows them again (web `DeviceDetailsModal`), saved like the
    /// layout. With global management the list is changed as Home Assistant holds it when it is written, so what another
    /// admin hid meanwhile stays hidden (the web writes its whole list).
    @discardableResult
    public func setHidden(_ ids: [String], _ hide: Bool) -> Bool {
        guard canEditLayout, !ids.isEmpty else {
            log.error("hidden entities not saved: only an admin, once the documents are read")
            return false
        }
        return saveAdmin { c in
            let stored = c["hiddenEntities"]?.array?.compactMap(\.string) ?? []
            return ["hiddenEntities": .array(Devices.hiding(ids, hide, in: stored).map(JSONValue.string))]
        }
    }

    /// Chooses where the weather comes from, for everybody (web `WeatherModal`), saved like the layout.
    @discardableResult
    public func setWeatherSource(_ id: String) -> Bool {
        guard canEditLayout, entities[id]?.domain == "weather" else {
            log.error("weather source not saved: only an admin, once the documents are read, and only a weather entity")
            return false
        }
        return saveAdmin { _ in ["weatherEntity": .string(id)] }
    }

    /// Writes a change of the admin's settings. `change` gives the fields to lay over the `customization` it is handed:
    /// the one shown, and with global management again the one just read from Home Assistant.
    private func saveAdmin(_ change: @escaping @Sendable (JSONObject) -> JSONObject) -> Bool {
        editShared { s in
            var patch = change(s["customization"]?.object ?? [:])
            // a new order of the overview is not migrated again when it is read
            if patch["homeSectionOrder"] != nil { patch.merge(SettingsRules.homeMarks) { $1 } }
            s = SettingsRules.mergeGlobal(s, ["customization": .object(patch)])
        }
        return true
    }

    /// Changes the settings an admin keeps for everybody (`theme` … `customization`): with global management the
    /// document's `settings`, else the user's snapshot, which has the same fields.
    @discardableResult
    private func editShared(_ change: @escaping @Sendable (inout JSONObject) -> Void) -> Task<WriteOutcome, Never> {
        guard globalDoc != nil else {
            return writeOwn(Self.snapshotKey, seed: SettingsWrite.exportable(settings.raw), change)
        }
        return editGlobal { doc in
            var s = doc["settings"]?.object ?? [:]
            change(&s)
            doc["settings"] = .object(s)
        }
    }

    /// Who writes, as the documents name an admin.
    private var author: JSONValue { .object(["id": .string(user?.id ?? ""), "name": .string(user?.name ?? "")]) }

    /// Changes `hapulse:global`, one write after the other. The change shows at once; the write itself lays it over a
    /// fresh read.
    private func editGlobal(_ change: @escaping @Sendable (inout JSONObject) -> Void) -> Task<WriteOutcome, Never> {
        let client = self.client
        let previous = writeChain
        if var doc = globalDoc {
            change(&doc)
            globalDoc = doc
            recompute()
        }
        let by = author
        pending[Self.globalKey, default: 0] += 1
        running += 1 // the app waits for it before it goes into the background
        let write = Task { [weak self] () -> WriteOutcome in
            await previous?.value
            var outcome = WriteOutcome.refused
            var sent = false
            do {
                let fresh = try await client.command(["type": "frontend/get_system_data", "key": .string(Self.globalKey)])
                guard let next = SettingsWrite.nextGlobal(fresh["value"], by: by, at: Date(), change) else {
                    throw HAError("global_document", "hapulse:global missing or malformed")
                }
                sent = true
                _ = try await client.command(["type": "frontend/set_system_data", "key": .string(Self.globalKey), "value": .object(next)])
                // the echo, or another admin's newer document, may have come first: never step back behind it
                if let self, (self.remoteGlobal?["rev"]?.number ?? -1) < (next["rev"]?.number ?? 0) { self.remoteGlobal = next }
                outcome = .saved
            } catch {
                // nothing is taken back while later writes are on their way: their patches build on what is shown;
                // once the last one is done the app shows Home Assistant's document (settleGlobal)
                self?.log.error("saving the settings for everybody failed: \(error)")
                self?.notify(HAError.refused(error) ? "energy.battery.notSaved" : "toast.notConnected")
                if sent, !HAError.refused(error) { outcome = .unknown }
            }
            self?.pending[Self.globalKey, default: 1] -= 1
            self?.running -= 1
            self?.settleGlobal()
            return outcome
        }
        writeChain = Task { _ = await write.value }
        return write
    }

    // MARK: rooms, names and look (settings pages for admins)

    /// Whether this user may change what holds for everybody: an admin, once the documents are read.
    private func mayManage(_ what: String) -> Bool {
        guard canEditLayout, !closed else {
            log.error("\(what) not saved: only an admin, once the documents are read")
            return false
        }
        return true
    }

    /// Saves the order of the rooms after the shown ones were sorted (web `RoomsPage`); hidden rooms keep their places.
    @discardableResult
    public func setRoomOrder(shown: [String]) -> Bool {
        guard mayManage("room order"), !shown.isEmpty else { return false }
        let ids = rooms.map(\.id)
        return saveAdmin { c in
            let all = RoomSections.applyStoredOrder(ids, c["roomOrder"]?.array?.compactMap(\.string))
            return ["roomOrder": .array(HomeManagement.order(all, shown: shown).map(JSONValue.string))]
        }
    }

    /// Hides a room everywhere in HAPulse, for everybody, or shows it again.
    @discardableResult
    public func setRoomHidden(_ id: String, _ hide: Bool) -> Bool {
        guard mayManage("hidden rooms") else { return false }
        return saveAdmin { c in
            let stored = c["hiddenRooms"]?.array?.compactMap(\.string) ?? []
            return ["hiddenRooms": .array(Devices.hiding([id], hide, in: stored).map(JSONValue.string))]
        }
    }

    /// Gives an entity a name of its own in HAPulse, for everybody; an empty one brings Home Assistant's back.
    @discardableResult
    public func rename(_ id: String, _ name: String) -> Bool {
        guard mayManage("name") else { return false }
        if HomeManagement.renaming(id, name, in: settings.customization["entityOverrides"]?.object ?? [:])[id]
            == settings.customization["entityOverrides"]?[id] { return true }
        return saveAdmin { c in
            ["entityOverrides": .object(HomeManagement.renaming(id, name, in: c["entityOverrides"]?.object ?? [:]))]
        }
    }

    /// The home's name in HAPulse; empty = the standard one.
    @discardableResult
    public func setAppName(_ typed: String) -> Bool {
        guard mayManage("app name") else { return false }
        let name = HomeManagement.homeName(typed)
        guard name != settings.appName else { return true }
        editShared { s in s["appName"] = name.map { .string($0) } }
        return true
    }

    /// The symbol of HAPulse (`HomeManagement.symbols`); nil = none is shown.
    @discardableResult
    public func setAppSymbol(_ symbol: String?) -> Bool {
        guard symbol.map(HomeManagement.symbols.contains) ?? true, mayManage("app symbol") else { return false }
        editShared { s in
            s["appIconHidden"] = .bool(symbol == nil)
            // hidden keeps the one chosen before, as on the web
            if let symbol { s["appIcon"] = .string(symbol) }
        }
        return true
    }

    /// The accent colour for everybody; nil = the standard one.
    @discardableResult
    public func setAccent(_ hue: Double?) -> Bool {
        guard hue.map({ $0.isFinite && (0...360).contains($0) }) ?? true, mayManage("accent") else { return false }
        editShared { s in s["accentHue"] = hue.map { .number($0) } }
        return true
    }

    // MARK: settings for everybody

    /// Who set the settings up for everybody, and the last change; nil = everybody has settings of their own.
    public var management: HomeManagement.Info? { HomeManagement.Info(globalDoc) }

    public enum Activation: Equatable, Sendable {
        case activated
        /// Another admin was faster: their settings hold now.
        case exists
        case failed
    }

    /// Takes this admin's settings for everybody (web `activateGlobalSettings`). It cannot be switched off again, so the
    /// caller asks first. Never replaces a document that is there, not even one this app cannot read.
    public func activateManagement() async -> Activation {
        guard mayManage("settings for everybody") else { return .failed }
        if managed { return .exists }
        activating = true
        defer { activating = false }
        let previous = writeChain
        let client = self.client
        let work = Task { [weak self] () -> Activation in
            // what this admin changed just before belongs to it
            await previous?.value
            guard let self, !self.closed else { return .failed }
            do {
                let key = JSONValue.string(Self.globalKey)
                let there = try await client.command(["type": "frontend/get_system_data", "key": key])["value"]
                if let there, there != .null {
                    self.applyGlobal(there)
                    return self.managed ? .exists : .failed
                }
                guard let doc = SettingsWrite.firstGlobal(self.settings, by: self.author, at: Date()) else { return .failed }
                _ = try await client.command(["type": "frontend/set_system_data", "key": key, "value": .object(doc)])
                // the echo, or another admin's change right after, may have come first
                if (self.remoteGlobal?["rev"]?.number ?? 0) < 1 { self.applyGlobal(.object(doc)) }
                return .activated
            } catch {
                self.log.error("settings for everybody not set up: \(error)")
                return .failed
            }
        }
        writeChain = Task { _ = await work.value }
        return await working { await work.value }
    }

    /// Users who open HAPulse for the first time start with this admin's favourites and language.
    public func shareUserDefaults() async -> Bool {
        guard mayManage("defaults for new users"), managed else { return false }
        let mine = SettingsWrite.userDefaults(settings)
        return await editGlobal { doc in
            doc["userDefaults"] = .object((doc["userDefaults"]?.object ?? [:]).merging(mine) { _, new in new })
        }.value == .saved
    }

    // MARK: backup

    /// What was loaded and the way back.
    public struct LoadedBackup: Sendable {
        /// false: a part was refused, or the line broke before the answer. What did arrive can still be taken back.
        public let complete: Bool
        let loaded: SettingsBackup.Change
        let back: SettingsBackup.Change
    }

    /// Loads a backup: the shared settings for everybody, favourites and language for this user. nil = nothing was
    /// saved; the notice says why. What it returns takes it back (`undo`).
    public func load(_ change: SettingsBackup.Change) async -> LoadedBackup? {
        guard mayManage("backup") else { return nil }
        let back = SettingsBackup.undo(change, current: settings)
        var shared: SharedEdit?
        if !change.sharedIsEmpty { shared = { s in change.apply(toShared: &s) } }
        var own: OwnEdit?
        if !change.own.isEmpty {
            own = { d, isSnapshot in
                if isSnapshot { change.apply(toSnapshot: &d) } else { change.apply(toUser: &d) }
            }
        }
        let outcomes: [WriteOutcome] = await write(shared: shared, own: own)
        // an answer that never came may still have been saved
        guard outcomes.isEmpty || outcomes.contains(where: { $0 != WriteOutcome.refused }) else { return nil }
        let complete = outcomes.allSatisfy { $0 == WriteOutcome.saved }
        return LoadedBackup(complete: complete, loaded: change, back: back)
    }

    /// Takes a loaded backup back; what somebody changed after it stays.
    public func undo(_ backup: LoadedBackup) async -> Bool {
        guard mayManage("backup") else { return false }
        let (back, loaded) = (backup.back, backup.loaded)
        var shared: SharedEdit?
        if !back.sharedIsEmpty { shared = { s in SettingsBackup.undoing(back, of: loaded, in: s).apply(toShared: &s) } }
        var own: OwnEdit?
        if !back.own.isEmpty {
            own = { d, isSnapshot in
                let still = SettingsBackup.undoing(back, of: loaded, inOwn: d, isSnapshot: isSnapshot)
                if isSnapshot { still.apply(toSnapshot: &d) } else { still.apply(toUser: &d) }
            }
        }
        let outcomes: [WriteOutcome] = await write(shared: shared, own: own)
        return outcomes.allSatisfy { $0 == WriteOutcome.saved }
    }

    private typealias SharedEdit = @Sendable (inout JSONObject) -> Void

    /// The user's own part, in `hapulse:user-settings` or (true) in the full snapshot.
    private typealias OwnEdit = @Sendable (inout JSONObject, Bool) -> Void

    private func write(shared: SharedEdit?, own: OwnEdit?) async -> [WriteOutcome] {
        // both are queued before the first answer, so nothing gets between them
        var writes: [Task<WriteOutcome, Never>] = []
        if let globalDoc {
            if let shared { writes.append(editShared(shared)) }
            if let own {
                let seed = SettingsWrite.seedUser(defaults: globalDoc["userDefaults"]?.object, legacy: snapshot,
                                                  own: SettingsRules.extractUser(settings.raw))
                writes.append(writeOwn(Self.userKey, seed: seed) { own(&$0, false) })
            }
        } else if shared != nil || own != nil {
            writes.append(editShared { d in
                shared?(&d)
                own?(&d, true)
            })
        }
        var outcomes: [WriteOutcome] = []
        for w in writes { outcomes.append(await w.value) }
        return outcomes
    }

    // MARK: writing the connections to Sentinel and Music Assistant

    /// Whether this user may set Sentinel up here (web `useSettingsLocked`): under global management an admin, else
    /// everybody for themselves. Not before the documents are read.
    public var canSetUpSentinel: Bool { canSaveSettings && (!managed || isAdmin) }
    /// The web has the same rule for Music Assistant.
    public var canSetUpMusic: Bool { canSetUpSentinel }

    /// The admin shares the tokens with everybody (`shareSecrets`): the token then belongs to the house, not to the device.
    public var sharesTokens: Bool { globalDoc?["shareSecrets"]?.bool == true }

    /// A server with a token of its own: where the documents and this device keep the two.
    private struct SecretServer {
        let name: String
        let origin: (String?) -> String?
        let url: String
        let token: String
        /// the pair in use; nil = none
        let set: (inout DeviceSecrets, DeviceSecrets.Spare?) -> Void
        let spare: WritableKeyPath<DeviceSecrets, DeviceSecrets.Spare?>

        @MainActor static let sentinel = SecretServer(name: "Sentinel", origin: SettingsSecrets.originOf, url: "scryptedUrl", token: "scryptedToken", set: { s, pair in
            s.sentinelOrigin = pair?.origin
            s.sentinelToken = pair?.token ?? ""
        }, spare: \.sentinelSpare)
        @MainActor static let music = SecretServer(name: "Music Assistant", origin: MusicServer.origin, url: "maServerUrl", token: "maToken", set: { s, pair in
            s.musicOrigin = pair?.origin
            s.musicToken = pair?.token
        }, spare: \.musicSpare)
    }

    /// Saves the connection to Sentinel (web `NvrSetup` `save`): the address in the shared settings (without global
    /// management in the user's own), the token on this device; when the admin shares the tokens, also in the shared
    /// document as the web does. `address` must not hold a token. It shows once it is saved. false = not saved, then
    /// everything stays as it was; when the line broke before the answer it may have been saved all the same, and this
    /// device then has the token for it (`DeviceSecrets.Spare`).
    public func saveSentinel(address: String, token: String) async -> Bool {
        await inTurn { await $0.storeServer(.sentinel, address: address, token: token) }
    }

    /// Saves the direct connection to Music Assistant (web `MAConnectPrompt`), like Sentinel's.
    public func saveMusic(address: String, token: String) async -> Bool {
        guard let base = MusicServer.base(address) else { return false }
        return await inTurn { await $0.storeServer(.music, address: base, token: token) }
    }

    /// Takes it away again: the address for everybody it was saved for, the token here and where the admin shares it.
    public func removeMusic() async -> Bool { await inTurn { await $0.dropServer(.music) } }

    /// Whether this user may choose that everybody in the house uses the connections set up here.
    public var canShareTokens: Bool { canSaveSettings && managed && isAdmin }

    public enum ShareOutcome: Equatable, Sendable {
        case saved, failed
        /// The settings name a server whose token this device does not have. Sharing without it would take it from the
        /// admins who have it: their browsers let go of their own once the document rules.
        case missing(Connections.Part)
    }

    /// Everybody uses the tokens set up here (web `setShareSecrets`), or no longer. This device keeps them when the
    /// sharing ends, also those that came from another admin.
    public func setSharesTokens(_ share: Bool) async -> ShareOutcome {
        var out = ShareOutcome.failed
        _ = await inTurn {
            out = await $0.storeShare(share)
            return out == .saved
        }
        return out
    }

    /// What the sharing starts or ends with: the tokens in use here, each with the server it is for.
    private struct Share {
        let on: Bool
        let pairs: [(part: Connections.Part, server: SecretServer, pair: DeviceSecrets.Spare?)]

        /// The tokens for the document that is stored right now, which may be newer than the one on screen. Starting:
        /// each of its servers with its own token. Ending: checks that exactly its tokens are kept on this device.
        func secrets(_ next: JSONObject) throws -> JSONObject? {
            let c = next["settings"]?["customization"]
            var out: JSONObject = [:]
            for (part, server, pair) in pairs {
                guard let origin = server.origin(c?[server.url]?.string) else { continue }
                let here = pair?.origin == origin ? pair?.token : nil
                if on {
                    guard let here else { throw ShareProblem(part: part) }
                    out[server.token] = .string(here)
                } else if let stored = next["secrets"]?[server.token]?.string, !stored.isEmpty, stored != here {
                    throw ShareProblem(part: nil)
                }
            }
            return on ? out : nil
        }
    }

    private struct ShareProblem: Error {
        /// nil: another admin has changed a token meanwhile
        let part: Connections.Part?
    }

    private func storeShare(_ on: Bool) async -> ShareOutcome {
        guard !closed, canShareTokens else {
            log.error("sharing the tokens not changed: not allowed")
            return .failed
        }
        guard on != sharesTokens else { return .saved }
        let c = settings.customization
        let share = Share(on: on, pairs: [(Connections.Part.cameras, SecretServer.sentinel), (.music, .music)].map { part, server in
            guard let origin = server.origin(c[server.url]?.string), let token = c[server.token]?.string, !token.isEmpty else { return (part, server, nil) }
            return (part, server, .init(origin: origin, token: token))
        })
        var before: DeviceSecrets?
        if !on {
            // first into the Keychain: once they are out of the document nobody has them any more
            guard let stored = await storedSecrets(.sentinel) else { return .failed }
            var next = stored
            for (_, server, pair) in share.pairs { if let pair { server.set(&next, pair) } }
            guard await keep(next), !closed else { return .failed }
            deviceSecrets = next
            before = stored
        }
        var missing: Connections.Part?
        let outcome = await writeShared(secret: nil, share: share, missing: { missing = $0 }) { _ in }
        if outcome == .refused, let before, !closed {
            _ = await keep(before)
            deviceSecrets = before
        }
        return outcome == .saved ? .saved : missing.map { .missing($0) } ?? .failed
    }

    /// One after the other from the Keychain to the document: two windows must not mix their halves.
    private func inTurn(_ work: @escaping @MainActor (HomeSession) async -> Bool) async -> Bool {
        let previous = secretSave
        let save = Task { [weak self] () -> Bool in
            await previous?.value
            guard let self else { return false }
            return await work(self)
        }
        secretSave = Task { _ = await save.value }
        return await working { await save.value }
    }

    @ObservationIgnored private var secretSave: Task<Void, Never>?

    /// What is stored now, not what was read at the start: another secret must not get lost.
    private func storedSecrets(_ server: SecretServer) async -> DeviceSecrets? {
        do {
            let stored = try await secretStore?.load() ?? deviceSecrets
            return closed ? nil : stored
        } catch {
            log.error("\(server.name) unchanged: the Keychain cannot be read: \(error)")
            return nil
        }
    }

    private func storeServer(_ server: SecretServer, address: String, token: String) async -> Bool {
        guard !closed, canSetUpSentinel, let origin = server.origin(address), !token.isEmpty,
              SettingsSecrets.splitUrlToken(address).token == nil else {
            log.error("\(server.name) not saved: not allowed or not usable")
            return false
        }
        guard let stored = await storedSecrets(server) else { return false }
        let pair = DeviceSecrets.Spare(origin: origin, token: token)
        var next = stored
        next[keyPath: server.spare] = pair
        guard await keep(next) else { return false }
        deviceSecrets = next
        let (url, key) = (server.url, server.token)
        let outcome = await writeShared(secret: (key, token)) { c in
            c[url] = .string(address)
            c[key] = nil // an old web version left one in the user's own settings: it belongs elsewhere
        }
        // signed out meanwhile: the tokens go, nothing is put back (`close` waits for this)
        guard !closed else { return false }
        switch outcome {
        case .saved:
            server.set(&next, pair)
            next[keyPath: server.spare] = nil
            _ = await keep(next) // refused: the Keychain still has it as the spare one
            deviceSecrets = next
            return true
        case .refused:
            _ = await keep(stored) // refused: a spare one for an address nobody uses
            deviceSecrets = stored
            return false
        case .unknown:
            return false
        }
    }

    /// The address goes first: when that fails, everything stays as it was. When the line broke before the answer the
    /// token stays, too, as when the Keychain refuses to let go of it; without an address it is sent nowhere.
    private func dropServer(_ server: SecretServer) async -> Bool {
        guard !closed, canSetUpSentinel else {
            log.error("\(server.name) not removed: not allowed")
            return false
        }
        guard var next = await storedSecrets(server) else { return false }
        let (url, key) = (server.url, server.token)
        let outcome = await writeShared(secret: (key, nil)) { c in
            c[url] = .null
            c[key] = nil
        }
        guard outcome == .saved, !closed else { return false }
        server.set(&next, nil)
        next[keyPath: server.spare] = nil
        _ = await keep(next)
        deviceSecrets = next
        return true
    }

    private func keep(_ secrets: DeviceSecrets) async -> Bool {
        do { try await secretStore?.save(secrets); return true } catch {
            log.error("the Keychain refused the device's tokens: \(error)")
            return false
        }
    }

    /// Saves which room a camera belongs to (`nvrCameraRooms`, web `NvrCameraRoomsModal`): only the cameras in
    /// `changes`, laid over what is stored at that moment; nil = no room. false = not saved.
    public func saveCameraRooms(_ changes: [String: String?]) async -> Bool {
        guard !closed, canSetUpSentinel else {
            log.error("camera rooms not saved: not allowed")
            return false
        }
        if changes.isEmpty { return true }
        return await working {
            await writeShared(secret: nil) { c in
                var rooms = c["nvrCameraRooms"]?.object ?? [:]
                for (camera, room) in changes { rooms[camera] = room.map(JSONValue.string) ?? .null }
                c["nvrCameraRooms"] = .object(rooms)
            }
        } == .saved
    }

    /// One write of customization fields for everybody (admins; the callers check that). false = not saved, or unknown.
    func writeCustomization(_ change: @escaping @Sendable (inout JSONObject) -> Void) async -> Bool {
        await writeShared(secret: nil, change) == .saved
    }

    /// Saves which sensor tells whether the controller's door is open (`doorContacts`, admins only); nil = none.
    public func saveDoorContact(_ deviceId: String, _ entityId: String?) async -> Bool {
        guard !closed, canSaveSettings, isAdmin else {
            log.error("door contact not saved: not allowed")
            return false
        }
        return await working {
            await writeShared(secret: nil) { c in
                var contacts = c["doorContacts"]?.object ?? [:]
                contacts[deviceId] = entityId.map(JSONValue.string) ?? .null
                c["doorContacts"] = .object(contacts)
            }
        } == .saved
    }

    /// One write of customization fields, in line with the others (`writeChain`), laid over a fresh read; the app shows
    /// it once Home Assistant has it. `secret`: a server's token (nil = none any more) for the shared document while the
    /// admin shares the tokens. `share`: starts sharing the tokens, or ends it; `missing` hears which one is not there.
    private func writeShared(secret: (key: String, token: String?)?, share: Share? = nil,
                             missing: (@MainActor (Connections.Part) -> Void)? = nil,
                             _ change: @escaping @Sendable (inout JSONObject) -> Void) async -> WriteOutcome {
        guard globalDoc != nil else {
            // ended by another admin a moment ago: there is nobody to share with
            if share != nil { return .refused }
            return await writeOwn(Self.snapshotKey, seed: SettingsWrite.exportable(settings.raw), show: false) { d in
                var c = d["customization"]?.object ?? [:]
                change(&c)
                d["customization"] = .object(c)
            }.value
        }
        let previous = writeChain
        let client = self.client
        let key = Self.globalKey
        let by = author
        pending[key, default: 0] += 1
        let write = Task { [weak self] () -> WriteOutcome in
            await previous?.value
            var outcome = WriteOutcome.refused
            var sent = false
            do {
                let fresh = try await client.command(["type": "frontend/get_system_data", "key": .string(key)])
                let old = fresh["value"]?["settings"]?["customization"]?.object ?? [:]
                var c = old
                change(&c)
                let patch = c.filter { old[$0.key] != $0.value }
                guard var next = SettingsWrite.globalDoc(fresh["value"], patch: patch, by: by, at: Date()) else {
                    throw HAError("global_document", "hapulse:global missing or malformed")
                }
                var secrets = next["secrets"]?.object ?? [:]
                let sharesNew = secret.map { next["shareSecrets"]?.bool == true && secrets[$0.key]?.string != $0.token } ?? false
                if sharesNew, let secret {
                    secrets[secret.key] = secret.token.map(JSONValue.string) ?? .null
                    next["secrets"] = .object(secrets)
                }
                let switched = share.map { $0.on != (next["shareSecrets"]?.bool == true) } ?? false
                if switched, let share {
                    next["secrets"] = try share.secrets(next).map(JSONValue.object)
                    next["shareSecrets"] = .bool(share.on)
                }
                if !patch.isEmpty || sharesNew || switched { // else it is stored like that already
                    sent = true
                    _ = try await client.command(["type": "frontend/set_system_data", "key": .string(key), "value": .object(next)])
                    // the echo, or another admin's newer document, may have come first (as in `updateLayout`)
                    if let self, (self.remoteGlobal?["rev"]?.number ?? -1) < (next["rev"]?.number ?? 0) { self.remoteGlobal = next }
                }
                outcome = .saved
            } catch {
                self?.log.error("saving \(key) failed: \(error)")
                if let part = (error as? ShareProblem)?.part {
                    missing?(part) // the page says what to do
                } else {
                    self?.notify(error is ShareProblem || HAError.refused(error) ? "energy.battery.notSaved" : "toast.notConnected")
                }
                if sent, !HAError.refused(error) { outcome = .unknown }
            }
            self?.pending[key, default: 1] -= 1
            self?.settleGlobal()
            return outcome
        }
        writeChain = Task { _ = await write.value }
        return await write.value
    }

    /// Once no own write is on its way: the document as Home Assistant last sent it (another admin's newer fields
    /// included).
    private func settleGlobal() {
        guard !globalWritePending else { return }
        doorbellDrafts = doorbellDrafts.filter { $0.value.writes > 0 }
        guard let remoteGlobal, globalDoc != nil else { return }
        if globalDoc != remoteGlobal {
            globalDoc = remoteGlobal
            recompute()
        }
    }

    /// Own writes to the document for everybody are on their way: what is shown can be older than what is stored.
    var globalWritePending: Bool { pending[Self.globalKey, default: 0] > 0 }

    /// How many own writes to this document are on their way (tests: a save waits behind another one).
    func pendingWrites(_ key: String) -> Int { pending[key, default: 0] }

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
                                       isAdmin: u["is_admin"]?.bool ?? false, isOwner: u["is_owner"]?.bool ?? false,
                                       twoFactor: TwoFactor.state(u))
                    self.log.info("signed in as \(self.user?.isAdmin == true ? "admin" : "user")")
                    self.recompute() // admin rights decide which tokens stay
                    self.checkReady()
                    self.loadHeatingCandidates() // and who is offered a heating plan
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
                    let r = try await Self.fetchRegistries(client)
                    guard !Task.isCancelled, let self else { return }
                    self.adopt(r)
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

    /// Once per session; the energy card asks for itself later and keeps what it shows up to date. A failure keeps nothing
    /// waiting: the card then comes with its statistics.
    private func loadEnergyAtStart() {
        guard !energyAsked else { return }
        energyTask?.cancel()
        energyTask = Task { [weak self] in
            guard let session = self else { return }
            var start: EnergyStart?
            do { start = try await session.energySetup() } catch {
                guard Self.retryWorthy(error) else { return } // disconnected: the next connect asks again
                session.log.error("energy/get_prefs failed: \(error)")
            }
            guard !Task.isCancelled else { return }
            session.energyStart = start
            session.energyAsked = true
            session.checkReady()
        }
    }

    private static func fetchRegistries(_ client: HAClient) async throws -> Registries {
        async let areas = client.command(["type": "config/area_registry/list"])
        async let devices = client.command(["type": "config/device_registry/list"])
        async let list = client.command(["type": "config/entity_registry/list"])
        return Registries(areas: try await areas, devices: try await devices, entities: try await list)
    }

    private func adopt(_ r: Registries) {
        if registries != r {
            registries = r
            heatingPlans = HeatingPlans.find(r)
            doorControllers = Door.find(r)
            feed.single = Set(doorControllers.flatMap { [$0.enroll] + [$0.enrollProgress].compactMap { $0 } })
            rebuildRooms()
        }
        loadHeatingCandidates()
    }

    /// Reads the registries again after an own change to them; returns once the rooms and plans are the new ones.
    func readRegistries() async throws {
        let r = try await Self.fetchRegistries(client)
        registryTask?.cancel() // an older fetch still under way must not put the old lists back
        adopt(r)
        registryFetches += 1 // a pull to refresh that waits for the fetch just cancelled
        loadAutomationCategories()
    }

    /// A failed command is asked again unless the connection is gone (the next `.connected` starts over anyway).
    nonisolated static func retryWorthy(_ error: any Error) -> Bool {
        (error as? HAError)?.code != HAError.notConnected.code && !(error is CancellationError)
    }

    private func applyEntities(_ ev: JSONValue) {
        let now = ContinuousClock.now
        guard let due = feed.take(ev, now: now) else { return }
        if due <= now { showEntities() } else { showEntities(at: due) }
        if ev["a"] != nil || ev["r"] != nil {
            idsSorted = store.entities.keys.sorted()
            idsByDomain = Dictionary(grouping: idsSorted, by: Rooms.domainOf)
        }
        // added or removed entities can change the rooms; a plain state change cannot
        if registries != nil, ev["a"] != nil || ev["r"] != nil { rebuildRooms() }
        if !loaded, ev["a"] != nil {
            loaded = true
            log.info("entities loaded: \(store.entities.count)")
            Task { [weak self] in
                try? await Task.sleep(for: Self.readyLimit)
                self?.checkReady(late: true)
            }
        }
    }

    private func showEntities() {
        showTask?.task.cancel()
        showTask = nil
        entitiesShown += 1
        let before = shownStore
        shownStore = feed.store
        store = shownStore
        if feed.waiting.contains(where: { Self.isAnother(before[$0], shownStore[$0]) }) { inventory += 1 }
        if feed.waiting.contains(where: { HomeSummary.holds(before[$0]) || HomeSummary.holds(shownStore[$0]) }) { summaryChanges += 1 }
        for id in feed.waiting {
            guard let box = boxes[id], box.entity != shownStore[id] else { continue }
            box.entity = shownStore[id]
        }
        feed.shown(at: .now)
    }

    /// Came, went, or has another name or kind.
    static func isAnother(_ a: HAEntity?, _ b: HAEntity?) -> Bool {
        guard let a, let b else { return (a == nil) != (b == nil) }
        return ["friendly_name", "device_class"].contains { a.attributes[$0] != b.attributes[$0] }
    }

    /// One entity; the view that asks follows this one only.
    func entity(_ id: String) -> HAEntity? {
        if let box = boxes[id] { return box.entity }
        // `feed.waiting` brings it up to date when it is shown the next time; until then as the others see it
        let box = EntityBox(shownStore[id])
        boxes[id] = box
        return box.entity
    }

    /// Later, unless they are shown before that anyway.
    private func showEntities(at due: ContinuousClock.Instant) {
        if let showTask, showTask.due <= due { return }
        showTask?.task.cancel()
        showTask = (due, Task { [weak self] in
            try? await Task.sleep(until: due, clock: .continuous)
            guard !Task.isCancelled else { return }
            self?.showEntities()
        })
    }

    // MARK: worked out once per change (a page asks for each several times while it is drawn)

    /// Everything but what the admin hid in HAPulse, by entity id.
    public var visibleEntities: [String: HAEntity] { visible().byId }

    /// `visibleEntities` in the order of their ids.
    public var visibleSorted: [HAEntity] {
        let v = visible()
        if let sorted = v.sorted { return sorted }
        let sorted = idsSorted.compactMap { v.byId[$0] }
        visibleOnce?.sorted = sorted
        return sorted
    }

    /// What the overview's chips, notices, cards and tiles are worked out from. In a real home most reports are none of
    /// it (trackers, readings); a view that asks is then not drawn anew.
    public var summary: HomeSummary {
        // read first, as in `visible`
        let changes = summaryChanges, hidden = settings.hiddenEntities
        if let s = summaryOnce, s.changes == changes, s.hidden == hidden { return s.summary }
        let summary = HomeSummary(idsByDomain: idsByDomain, hidden: Set(hidden)) { shownStore[$0] }
        summaryOnce = (changes, hidden, summary)
        return summary
    }

    private func visible() -> (shown: Int, hidden: [String], byId: [String: HAEntity], sorted: [HAEntity]?) {
        // read first, also when the answer is ready: a view that asks must learn of the next change
        let all = store.entities, hidden = settings.hiddenEntities
        if let v = visibleOnce, v.shown == entitiesShown, v.hidden == hidden { return v }
        let gone = Set(hidden)
        let v = (shown: entitiesShown, hidden: hidden, byId: gone.isEmpty ? all : all.filter { !gone.contains($0.key) }, sorted: [HAEntity]?.none)
        visibleOnce = v
        return v
    }

    /// All entities, the hidden ones too, in the order of their ids, for what looks at names and kinds only: a view that
    /// asks follows `inventory` and is not drawn anew when just a state changes.
    public var inventorySorted: [HAEntity] {
        _ = inventory
        return idsSorted.compactMap { shownStore[$0] }
    }

    /// The registry's entries by entity id; empty until the registries have arrived.
    public var registryEntries: [String: EntityEntry] {
        guard let registries else { return [:] }
        if let entriesOnce { return entriesOnce }
        let entries = Dictionary(registries.entities.map { ($0.entityId, $0) }, uniquingKeysWith: { $1 })
        entriesOnce = entries
        return entries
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

    static func bindDeviceToken(_ c: inout JSONObject, url: String, token: String, own: String, origin: String?, empty: JSONValue,
                                originOf: (String?) -> String? = SettingsSecrets.originOf) {
        guard !own.isEmpty, c[token]?.string == own else { return } // not this device's token (shared or none)
        let target = originOf(c[url]?.string)
        if target == nil || target != originOf(origin) { c[token] = empty }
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
        // A token the admin shares belongs to the shared address, also when it is the same as this device's.
        func shared(_ key: String) -> Bool { sharesTokens && globalDoc?["secrets"]?[key]?.string?.isEmpty == false }
        if !shared("scryptedToken") {
            Self.bindDeviceToken(&cc, url: "scryptedUrl", token: "scryptedToken", own: deviceSecrets.sentinelToken,
                                 origin: deviceSecrets.sentinelOrigin, empty: .string(""))
            if let spare = deviceSecrets.sentinelSpare, let target = SettingsSecrets.originOf(cc["scryptedUrl"]?.string),
               target == spare.origin, target != SettingsSecrets.originOf(deviceSecrets.sentinelOrigin) {
                cc["scryptedToken"] = .string(spare.token)
            }
        }
        if !shared("maToken") {
            Self.bindDeviceToken(&cc, url: "maServerUrl", token: "maToken", own: deviceSecrets.musicToken ?? "",
                                 origin: deviceSecrets.musicOrigin, empty: .null, originOf: MusicServer.origin)
            if let spare = deviceSecrets.musicSpare, let target = MusicServer.origin(cc["maServerUrl"]?.string),
               target == spare.origin, target != MusicServer.origin(deviceSecrets.musicOrigin) {
                cc["maToken"] = .string(spare.token)
            }
        }
        s.raw["customization"] = .object(cc)
        if s != settings { settings = s }
    }
}
