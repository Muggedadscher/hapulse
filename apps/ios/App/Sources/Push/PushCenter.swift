import HAPulseKit
import HAPulsePush
import Observation
import UIKit
@preconcurrency import UserNotifications

/// The app's side of the notifications: may it notify at all, what is this device called at Apple, does the service in the
/// house know it, and what a tap on a notification or on one of its buttons does. One for the whole app, because iOS
/// answers to one delegate; the decisions are in HAPulseKit (`Push/*`).
@MainActor
@Observable
final class PushCenter: NSObject {
    static let shared = PushCenter()

    /// What this person wants to be told.
    let store = PushStore()
    private(set) var permission: Push.Permission
    /// The way a tapped notification leads, until a window in front takes it.
    private(set) var way: Way?

    struct Way: Equatable {
        let id = UUID()
        let route: PushRoute
    }

    /// Apple's address of this app on this device; "" until iOS has given one.
    private var token = ""
    /// iOS gave none, so there is nothing to wait for
    private var tokenRefused = false
    private var critical = false
    @ObservationIgnored private weak var app: AppController?
    @ObservationIgnored private var localizer = Localizer(locale: .en)
    @ObservationIgnored private let known = PushRegistration()
    /// What stands on the Lock Screen while something goes on in the house.
    let cards = HouseCards.shared
    /// The demo home's own service.
    @ObservationIgnored private var demo: DemoPush?
    /// The demo's last ring, so that its notification says who has opened the door.
    @ObservationIgnored private var demoRing: PushSample?
    @ObservationIgnored private var asking = false
    @ObservationIgnored private let scene = LaunchOptions.current.scene != nil

    /// This build may receive notifications from Apple, and has Apple's permission for those that ring in silent mode
    /// (`HP_PUSH`, `HP_CRITICAL` in project.yml).
    private static let signed = flag("HPPush")
    private static let mayBeCritical = flag("HPCritical")
    private static func flag(_ key: String) -> Bool { Bundle.main.object(forInfoDictionaryKey: key) as? String == "YES" }

    override private init() {
        // screenshots do not depend on what a simulator was asked before
        permission = LaunchOptions.current.scene == nil ? .unasked : LaunchOptions.current.push ?? .allowed
        super.init()
    }

    // MARK: start

    /// Before the first window: a notification can start the app.
    func start(_ app: AppController, _ localizer: Localizer) {
        self.app = app
        self.localizer = localizer
    }

    func launched() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        registerButtons()
        Task { await refresh() }
        cards.deviceID = known.deviceID
        cards.service = { [weak self] in await self?.quietService()?.service }
        LiveButtons.close = { [weak self] in await self?.closeGarage($0) }
        cards.listen(pushes: Self.signed)
    }

    private func registerButtons() {
        UNUserNotificationCenter.current().setNotificationCategories(NoteButtons.categories(localizer, ring: known.ring))
    }

    /// This home's doorbell and the replies this person wants (`PushRegistration.ring`).
    func rings(_ note: PushNote?) { if known.noteRing(note) { registerButtons() } }

    // MARK: the service

    /// Where the service answers for this session; nil: this home has none that is known.
    func service(_ session: HomeSession) -> (any PushService)? {
        guard let app else { return nil }
        if app.isDemo {
            if demo == nil { demo = DemoPush(locale: localizer.locale) }
            return demo
        }
        guard let origin = origin(session), let base = PushHTTP.base(origin: origin) else { return nil }
        let client = session.client
        return PushHTTP(base: base, token: { try await client.accessToken() })
    }

    /// Whose choices and messages the service has for this session.
    private func owner(_ session: HomeSession) -> String {
        guard let app else { return "" }
        return app.isDemo ? "demo" : "\(app.address?.absoluteString ?? "")|\(session.user?.id ?? "")"
    }

    func load(_ session: HomeSession) async { await store.load(service(session), owner: owner(session)) }

    // MARK: the messages

    /// What the house assistant has passed on to this person, newest first.
    func messages(_ session: HomeSession) -> [Push.Message] { store.owner == owner(session) ? store.messages : [] }

    func markRead(_ shown: Set<String>, _ session: HomeSession) {
        guard store.owner == owner(session) else { return }
        store.markRead(service(session), shown)
    }

    func delete(_ message: Push.Message, _ session: HomeSession) {
        Task { if await !store.delete(service(session), message.id) { session.notify("glas.messages.deleteFailed") } }
    }

    /// HAPulse's address, found as the assistant's is.
    func origin(_ session: HomeSession) -> String? {
        HAPulseOrigin.find(override: UserDefaults.standard.string(forKey: AssistantAddress.key), fromSettings: session.settings.hapulseURL,
                           httpAllowed: app?.address?.scheme?.lowercased() == "http")
    }

    var isDemo: Bool { app?.isDemo == true }

    var deviceID: String { known.deviceID }
    static var pad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    /// An admin has taken a device off the list. This one comes back the next time HAPulse is opened here.
    func removed(_ id: String) { if id == known.deviceID { known.forget() } }

    /// What the settings depend on, and what this device says about itself; after the sign-in, whenever something of it has
    /// changed, and when the app comes back.
    func follow(_ session: HomeSession) async {
        guard session.loaded, let app else { return }
        let service = service(session)
        await load(session)
        await refresh()
        guard let service, store.phase == .ready else { return }
        app.beforeSignOut = { [weak self] in
            guard let self else { return }
            await cards.clear()
            try? await service.forget(device: known.deviceID)
            known.forget()
            store.reset()
        }
        // asked where it is of use: this home has something that can notify
        if !app.isDemo, permission == .unasked { await ask() }
        if Self.signed, !app.isDemo { UIApplication.shared.registerForRemoteNotifications() }
        await tell(service, session, app)
    }

    /// Something the registration carries has changed; the hosts ask again then.
    var told: String { "\(permission.rawValue)|\(token)|\(tokenRefused)|\(critical)" }

    private func tell(_ service: any PushService, _ session: HomeSession, _ app: AppController) async {
        // Apple's address comes a moment after the start; without it the service would call this device lost
        if Self.signed, !app.isDemo, token.isEmpty, !tokenRefused { return }
        let pad = Self.pad
        let region = Locale.current.region?.identifier
        let mine = Push.Registration(id: known.deviceID, token: token, sandbox: Self.sandbox, name: PushText.deviceName(pad: pad, person: name(session), localizer),
                                     pad: pad, permission: permission, critical: critical,
                                     locale: [localizer.locale.rawValue, region].compactMap { $0 }.joined(separator: "-"), origin: origin(session) ?? "")
        let user = session.user?.id ?? ""
        if app.isDemo {
            try? await service.register(mine)
        } else if known.isDue(mine, user: user) {
            guard (try? await service.register(mine)) != nil else { return } // the next time the app comes to the front
            known.noteTold(mine, user: user)
            await cards.again()
        } else {
            await cards.tell()
        }
    }

    private func name(_ session: HomeSession) -> String? {
        session.user.map { UserAvatar.make(user: $0, entities: session.entities.domain("person"), base: nil).name }
    }

    private static let sandbox: Bool = {
        #if targetEnvironment(simulator)
        true
        #else
        PushRegistration.isSandbox(profile: Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision").flatMap { try? Data(contentsOf: $0) })
        #endif
    }()

    // MARK: iOS's permission

    func refresh() async {
        let now = await Self.settings()
        if critical != now.critical { critical = now.critical }
        if !scene, permission != now.permission { permission = now.permission }
    }

    /// iOS's own question; it comes once, later only its settings help.
    func ask() async {
        guard !asking else { return }
        asking = true
        defer { asking = false }
        await Self.request(Self.mayBeCritical ? [.alert, .sound, .criticalAlert] : [.alert, .sound])
        await refresh()
    }

    private nonisolated static func request(_ options: UNAuthorizationOptions) async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: options)
    }

    private nonisolated static func settings() async -> (permission: Push.Permission, critical: Bool) {
        let s = await UNUserNotificationCenter.current().notificationSettings()
        let permission: Push.Permission = switch s.authorizationStatus {
        case .notDetermined: .unasked
        case .denied: .denied
        case .provisional: .quiet
        default: s.alertSetting == .disabled && s.lockScreenSetting == .disabled && s.notificationCenterSetting == .disabled ? .denied : .allowed
        }
        return (permission, s.criticalAlertSetting == .enabled)
    }

    // MARK: Apple's address

    func received(_ token: Data) { self.token = token.map { String(format: "%02x", $0) }.joined() }
    func refusedToken() { tokenRefused = true }

    // MARK: taps

    /// The window in front takes the way; a second window finds none.
    func takeWay() -> PushRoute? {
        defer { way = nil }
        return way?.route
    }

    private func answered(_ note: PushNote, title: String, _ id: String) async {
        guard id != UNNotificationDismissActionIdentifier else { return }
        var note = note
        let action = PushAction.pressed(id, &note)
        guard let action, !action.opensApp else {
            if note.kind == .ring, PushSample.isSample(note) { demoRing = PushSample(title: title, body: "", note: note, level: .passive) }
            way = PushRoute.of(note, action).map { Way(route: $0) }
            return
        }
        if PushSample.isSample(note) { return await answeredSample(note, title: title, action) }
        guard await !perform(action, note) else { return }
        let title = if case .reply = action { localizer.t("notify.action.failed.reply") } else { localizer.t("notify.action.failed.any") }
        await tellFailed(title, id: note.id, userInfo: note.userInfo)
    }

    /// Without a connection: the app may just have been started for this.
    private func perform(_ action: PushAction, _ note: PushNote) async -> Bool {
        guard let a = await quietService() else { return false }
        return await PushButtons().perform(action, note, home: a.home, token: a.token, service: a.service)
    }

    private func quietService() async -> (home: URL, token: String, service: (any PushService)?)? {
        guard let app, let access = try? await app.savedAccess() else { return nil }
        return (access.home, access.token, known.origin.flatMap(PushHTTP.base).map { PushHTTP(base: $0, token: { access.token }) })
    }

    /// Something from outside the app did not work: nobody is looking at it, so a notification says so.
    private func tellFailed(_ title: String, id: String, userInfo: [AnyHashable: Any] = [:]) async {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = localizer.t("notify.action.failed.note")
        c.userInfo = userInfo // a tap leads to the same place
        c.sound = .default
        await Self.add(c, id: id + "-failed", after: 0)
    }

    // MARK: the cards on the Lock Screen

    /// A tap on a card: the door, or the oven, if this home has it as a device.
    func opened(_ url: URL) {
        guard let entity = HouseActivity.entity(of: url) else { return }
        way = Way(route: entity.isEmpty ? .overview : .detail(entity))
    }

    private func closeGarage(_ card: String) async {
        let done = await cards.close(card) { door in
            if self.app?.isDemo == true || card.hasPrefix(HouseDemo.prefix) {
                _ = try? await self.app?.session?.call("cover", "close_cover", data: [:], target: ["entity_id": .string(door)])
                return true
            }
            guard let a = await self.quietService() else { return false }
            return await PushButtons().close(door, home: a.home, token: a.token)
        }
        if !done { await tellFailed(localizer.t("notify.action.failed.any"), id: card) }
    }

    /// The demo home's cards. false: iOS does not allow them, or there is no garage.
    func show(_ kind: HouseActivity.Kind, _ session: HomeSession, still: HouseActivity.Phase? = nil) async -> Bool {
        let l = localizer
        switch kind {
        case .oven:
            let state = HouseDemo.oven(step: still == .ready ? HouseDemo.steps : 0)
            let card = HouseDemo.oven(now: .now, l)
            let title = l.t("push.live.oven.ready", ["name": .text(card.name)])
            return await cards.show(card, state, still: still != nil, ready: title)
        case .garage:
            guard let door = session.inventorySorted.first(where: { Garage.isGarageDoor($0) }) else { return false }
            let card = HouseDemo.garage(door, name: session.name(of: door), now: .now, l)
            if still == nil { _ = try? await session.call("cover", "open_cover", data: [:], target: ["entity_id": .string(door.entityId)]) }
            return await cards.show(card, still == .closed ? .init(phase: .closed) : HouseDemo.open, still: still != nil)
        }
    }

    // MARK: the demo home's own notifications

    /// Shows a sample, some seconds later so that the device can be locked. false: iOS does not let the app notify.
    func show(_ kind: PushNote.Kind, _ home: PushSample.Home, after seconds: TimeInterval) async -> Bool {
        if permission == .unasked || scene { await ask() }
        let allowed = await Self.settings().permission
        guard allowed == .allowed || allowed == .quiet,
              let sample = kind == .message ? oldestMessage : PushSample.make(kind, home, prefs: store.prefs, now: Date().addingTimeInterval(seconds), localizer)
        else { return false }
        await post(sample, after: seconds)
        return true
    }

    /// The demo's message that a tap has to look for: it is behind "Alle N anzeigen".
    private var oldestMessage: PushSample? {
        store.messages.last.map { .init(title: $0.from, body: $0.text, note: PushNote(kind: .message, id: $0.id, at: $0.at), level: .active) }
    }

    private func answeredSample(_ note: PushNote, title: String, _ action: PushAction) async {
        guard let session = app?.session, app?.isDemo == true else { return }
        switch action {
        case .reply(let i):
            if let entity = note.replyEntity, let replies = note.replies, replies.indices.contains(i) {
                _ = try? await session.call("select", "select_option", data: ["option": .string(replies[i])], target: ["entity_id": .string(entity)])
            }
        case .take: await settle(PushSample(title: title, body: "", note: note, level: .passive), session)
        case .notToday, .open, .live, .show: break
        }
    }

    /// The door was opened from the ring window: the demo's notification then says who did it, as the service's does.
    func openedInDemo(_ session: HomeSession) {
        guard app?.isDemo == true, let ring = demoRing else { return }
        demoRing = nil
        Task { await settle(ring, session) }
    }

    private func settle(_ s: PushSample, _ session: HomeSession) async {
        await post(.settled(s.note, title: s.title, by: name(session) ?? "HAPulse", now: Date(), localizer), after: 0)
    }

    private func post(_ s: PushSample, after seconds: TimeInterval) async {
        let c = UNMutableNotificationContent()
        c.title = s.title
        c.body = s.body
        var note = s.note
        note.locale = localizer.locale.rawValue
        c.userInfo = note.userInfo
        c.categoryIdentifier = s.note.category
        c.threadIdentifier = s.note.kind.isDanger ? "danger" : s.note.kind.rawValue
        c.interruptionLevel = switch s.level {
        // `.critical` needs Apple's permission
        case .critical, .timeSensitive: .timeSensitive
        case .active: .active
        case .passive: .passive
        }
        // the simulator plays through the Mac's speakers
        if !scene, s.level != .passive {
            if s.note.kind.isDanger {
                c.sound = UNNotificationSound(named: UNNotificationSoundName("alarm.caf"))
            } else if s.note.kind == .ring {
                c.sound = switch store.prefs.ringSound {
                case .gong: UNNotificationSound(named: UNNotificationSoundName("gong.caf"))
                case .standard: .default
                case .off: nil
                }
            } else {
                c.sound = .default
            }
        }
        // a file of the app is copied, not moved
        if s.note.kind == .ring, store.prefs.ringPicture, let url = Bundle.main.url(forResource: "demo-door", withExtension: "jpg"),
           let picture = try? UNNotificationAttachment(identifier: "picture", url: url) { c.attachments = [picture] }
        await Self.add(c, id: s.note.id, after: seconds)
    }

    private nonisolated static func add(_ content: sending UNMutableNotificationContent, id: String, after seconds: TimeInterval) async {
        let trigger = seconds > 0 ? UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false) : nil
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}

// MARK: - iOS's delegate

/// iOS's callbacks may be called once from anywhere; they are not marked as sendable.
private struct Callback<Value>: @unchecked Sendable {
    let call: (Value) -> Void
}

extension PushCenter: UNUserNotificationCenterDelegate {
    /// The app is open: a ring that Home Assistant tells it about has its own window, everything else comes as a banner.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let note = PushNote.read(notification.request.content.userInfo)
        let done = Callback(call: completionHandler)
        Task { @MainActor in done.call(self.presentation(note)) }
    }

    private func presentation(_ note: PushNote?) -> UNNotificationPresentationOptions {
        // the dot at the avatar, and the list if it is open
        if note?.kind == .message, let session = app?.session { Task { await load(session) } }
        if let note, note.kind == .ring, note.done != true, !PushSample.isSample(note), case .connected? = app?.session?.status { return [.list] }
        return [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let content = response.notification.request.content, id = response.actionIdentifier, title = content.title
        let note = PushNote.read(content.userInfo)
        let done = Callback<Void>(call: completionHandler)
        Task { @MainActor in
            if let note { await self.answered(note, title: title, id) }
            // iOS lets the app sleep again after this
            done.call(())
        }
    }
}
