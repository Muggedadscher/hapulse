import Foundation
import Testing
@testable import HAPulseKit

/// The frame of the app against the web: sidebar groups (`navGroups`), the notifications sheet (`newestFirst`,
/// `createdMs`, `relativeTime`) and the overview's greeting (components/home/greeting.ts), golden cases in
/// `Fixtures/frame.json`; plus the notifications of the session and the demo, and the app's mark.
@Suite struct FrameTests {
    struct Fixture: Decodable {
        struct Group: Decodable { let order: [String]; let hidden: [String]; let out: [Out]; struct Out: Decodable { let id: String; let ids: [String] } }
        struct Item: Decodable { let id: String; let createdAt: String? }
        struct Order: Decodable { let list: [Item]; let out: [String] }
        struct Created: Decodable { let input: String?; let ms: Double? }
        struct Relative: Decodable { let seconds: Double; let out: Out; struct Out: Decodable { let key: String; let count: Int? } }
        struct Hour: Decodable { let hour: Int; let key: String }
        struct User: Decodable { let id: String; let name: String }
        struct Person: Decodable { let entity_id: String; let attributes: [String: JSONValue] }
        struct Display: Decodable { let userName: String?; let user: User?; let entities: [Person]; let out: String? }
        let groups: [Group]
        let order: [Order]
        let created: [Created]
        let relative: [Relative]
        let hours: [Hour]
        let display: [Display]
    }

    static let fixture: Fixture = try! Golden.load("frame")

    @Test func sidebarGroupsLikeTheWeb() {
        #expect(!Self.fixture.groups.isEmpty)
        for c in Self.fixture.groups {
            let got = Navigation.groups(c.order, hidden: c.hidden)
            #expect(got.map(\.id) == c.out.map(\.id), "order \(c.order) hidden \(c.hidden)")
            #expect(got.map(\.ids) == c.out.map(\.ids), "order \(c.order) hidden \(c.hidden)")
        }
        #expect(NavGroup.Kind.home.titleKey == "glas.nav.group.home")
    }

    /// The web's new page "Assistent" (and any other id the app does not know yet) is passed over: no tab, no
    /// "More" row, the split still counts the app's own pages only.
    @Test func unknownPagesArePassedOver() {
        let order = ["assistant", "overview", "rooms", "future-page", "energy"]
        let n = Navigation.layout(navOrder: order, hiddenNav: ["assistant"])
        #expect(!n.visible.contains("assistant") && !n.visible.contains("future-page"))
        #expect(n.visible.prefix(3) == ["overview", "rooms", "energy"])
        #expect(n.visible.count == Navigation.ids.count)
        #expect(n.tabs == ["overview", "rooms", "energy", "nvr"])
        let shown = Navigation.layout(navOrder: order, hiddenNav: [])
        #expect(shown == n)
        #expect(Set(shown.tabs + shown.more) == Set(Navigation.ids))
    }

    @Test func notificationTimesLikeTheWeb() {
        for c in Self.fixture.created {
            #expect(NotificationOrder.createdMs(c.input) == c.ms, "\(c.input ?? "nil")")
        }
        // Home Assistant's own form: six fraction digits and an offset
        #expect(NotificationOrder.createdMs("2026-12-03T06:16:26.123456+01:00") == 1_796_274_986_123)
        #expect(NotificationOrder.createdMs("2026-02-30T00:00:00Z") == 1_772_409_600_000) // rolls over, like Date.parse
        #expect(NotificationOrder.createdMs("2026-06-15") == 1_781_481_600_000)
    }

    @Test func newestFirstLikeTheWeb() {
        for c in Self.fixture.order {
            let list = c.list.map { HANotification(id: $0.id, title: $0.id, message: "", createdAt: $0.createdAt) }
            #expect(NotificationOrder.newestFirst(list).map(\.id) == c.out)
        }
    }

    @Test func relativeTimeLikeTheWeb() {
        for c in Self.fixture.relative {
            let r = NotificationOrder.relative(seconds: c.seconds)
            #expect(r.key == c.out.key && r.count == c.out.count, "\(c.seconds) s")
        }
        let l = Localizer(locale: .de)
        let now = Date(timeIntervalSince1970: 1_781_516_460) // 2026-06-15T09:41Z
        let text = NotificationOrder.relativeText(l, createdAt: "2026-06-15T08:00:00+00:00", now: now)
        #expect(text == "Vor 1h", "\(text ?? "nil")")
        #expect(NotificationOrder.relativeText(l, createdAt: "kaputt", now: now) == nil)
    }

    @Test func greetingLikeTheWeb() {
        for c in Self.fixture.hours { #expect(Greeting.key(hour: c.hour) == c.key) }
        for c in Self.fixture.display {
            var entities: [String: HAEntity] = [:]
            for p in c.entities {
                entities[p.entity_id] = HAEntity(entityId: p.entity_id, state: "home", attributes: p.attributes, context: [:],
                                                 lastChangedMs: 0, lastUpdatedMs: 0)
            }
            let user = c.user.map { HAUser(id: $0.id, name: $0.name, isAdmin: false, isOwner: false) }
            #expect(Greeting.displayName(userName: c.userName, user: user, entities: entities) == c.out,
                    "\(c.userName ?? "nil") \(c.user?.id ?? "nil") \(c.entities.map(\.entity_id))")
        }
    }

    @Test func greetingTitle() {
        let l = Localizer(locale: .de)
        #expect(Greeting.title(l, hour: 8, name: "Alice") == "Guten Morgen, Alice 👋")
        #expect(Greeting.title(l, hour: 13, name: "  ") == "Guten Tag 👋")
        #expect(Greeting.title(l, hour: 20, name: nil) == "Guten Abend 👋")
        #expect(Greeting.title(Localizer(locale: .en), hour: 8, name: "Alice") == "Good morning, Alice 👋")
    }

    @Test func appMark() {
        #expect(AppBrand.iconId(nil, hidden: false) == "pulse")
        #expect(AppBrand.iconId("", hidden: false) == "pulse")
        #expect(AppBrand.iconId("leaf", hidden: false) == "leaf")
        #expect(AppBrand.iconId("leaf", hidden: true) == "pulse")
        #expect(AppBrand.iconId("rocket", hidden: false) == "pulse")
        #expect(AppBrand.lucide("home") == "lucide.house")
        #expect(AppBrand.lucide("pulse") == nil)
        for id in AppBrand.iconIds where id != "pulse" { #expect(IconLibrary.icon(AppBrand.lucide(id)!) != nil, "\(id)") }
        #expect(AppBrand.name(nil) == "HAPulse")
        #expect(AppBrand.name("") == "HAPulse")
        #expect(AppBrand.name("Villa") == "Villa")
    }

    @Test func notificationListFollowsTheSubscription() {
        var list = NotificationList()
        do { let changed = list.apply(["type": "current", "notifications": ["b": ["title": "B"], "a_b": ["message": "m"]]]); #expect(changed) }
        #expect(list.all.map(\.id) == ["a_b", "b"])
        #expect(list.all.first?.title == "a b")
        do { let changed = list.apply(["type": "added", "notifications": ["c": ["title": "C"]]]); #expect(changed) }
        do { let changed = list.apply(["type": "updated", "notifications": ["a_b": ["title": "AB"]]]); #expect(changed) }
        #expect(list.all.map(\.title) == ["AB", "B", "C"])
        do { let changed = list.apply(["type": "removed", "notifications": ["b": [:]]]); #expect(changed) }
        do { let changed = list.apply(["type": "removed", "notifications": ["zzz": [:]]]); #expect(!changed) }
        do { let changed = list.apply(["type": "other"]); #expect(!changed) }
        // a new snapshot (after a reconnect) replaces the list
        do { let changed = list.apply(["type": "current", "notifications": ["c": ["title": "C"]]]); #expect(changed) }
        #expect(list.all.map(\.id) == ["c"])
    }
}

@MainActor
@Suite(.serialized)
struct NotificationSessionTests {
    func demoSession(_ ha: DemoHA) throws -> HomeSession {
        var o = HAClient.Options()
        o.pingInterval = .seconds(3600)
        let client = try HAClient(baseURL: URL(string: "https://demo.invalid")!, transport: ha, token: { DemoHA.token }, options: o)
        return HomeSession(client: client)
    }

    /// The demo's three notifications, newest first, with times near now; dismissing one and then all goes through
    /// the service and back through the subscription.
    @Test func demoNotificationsAndDismiss() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        let s = try demoSession(ha)
        await s.start()
        try await eventuallyMain("notifications") { s.notifications.count == 3 }
        #expect(s.notifications.map(\.id) == ["hapulse_welcome", "update_available", "backup_complete"])
        let welcome = try #require(NotificationOrder.createdMs(s.notifications.first?.createdAt))
        let ago = Date().timeIntervalSince1970 - welcome / 1000
        #expect(ago > 5000 && ago < 7000) // 1 h 41 min before the demo's clock
        try await eventuallyMain("user") { s.user != nil }
        #expect(s.user?.name == "Alice" && s.user?.id == "user_alice")

        s.dismissNotification("update_available")
        try await eventuallyMain("one dismissed") { s.notifications.count == 2 }
        #expect(s.notifications.map(\.id) == ["hapulse_welcome", "backup_complete"])
        let call = await ha.calls.last
        #expect(call?["domain"]?.string == "persistent_notification" && call?["service"]?.string == "dismiss")
        #expect(call?["service_data"]?["notification_id"]?.string == "update_available")

        await ha.addNotification("new_one", ["title": "Neu", "message": "x", "created_at": .string(ISO8601.string(Date()))])
        try await eventuallyMain("added") { s.notifications.first?.id == "new_one" }

        s.dismissAllNotifications()
        try await eventuallyMain("all dismissed") { s.notifications.isEmpty }
        #expect(await ha.calls.last?["service"]?.string == "dismiss_all")
        await s.stop()
    }

    /// After a lost connection the snapshot replaces the list: a notification dismissed meanwhile (elsewhere) goes.
    @Test func snapshotAfterReconnectReplaces() async throws {
        let ha = FakeHA()
        var o = HAClient.Options()
        o.pingInterval = .seconds(3600)
        o.retryDelays = [.milliseconds(50)]
        let client = try HAClient(baseURL: URL(string: "https://ha.example")!, transport: ha, token: { "good" }, options: o)
        let s = HomeSession(client: client)
        await s.start()
        try await eventuallyMainAsync("subscribed") { await ha.subscriptions["persistent_notification/subscribe"] != nil }
        await ha.push("persistent_notification/subscribe", ["type": "current", "notifications": [
            "a": ["title": "A", "created_at": "2026-06-15T08:00:00+00:00"], "b": ["title": "B", "created_at": "2026-06-15T09:00:00+00:00"]]])
        try await eventuallyMain("two") { s.notifications.map(\.id) == ["b", "a"] }
        let first = await ha.subscriptions["persistent_notification/subscribe"]
        await ha.dropCurrent()
        try await eventuallyMainAsync("resubscribed") {
            let now = await ha.subscriptions["persistent_notification/subscribe"]
            return now != nil && now != first
        }
        #expect(s.notifications.count == 2) // kept while away
        await ha.push("persistent_notification/subscribe", ["type": "current", "notifications": ["a": ["title": "A"]]])
        try await eventuallyMain("replaced") { s.notifications.map(\.id) == ["a"] }
        await s.close()
    }

    /// A refused dismiss shows the failure notice (the row stays until Home Assistant removes it).
    @Test func refusedDismissShowsANotice() async throws {
        let ha = FakeHA()
        var o = HAClient.Options()
        o.pingInterval = .seconds(3600)
        let client = try HAClient(baseURL: URL(string: "https://ha.example")!, transport: ha, token: { "good" }, options: o)
        let s = HomeSession(client: client)
        await s.start()
        try await eventuallyMainAsync("subscribed") { await ha.subscriptions["persistent_notification/subscribe"] != nil }
        await ha.push("persistent_notification/subscribe", ["type": "current", "notifications": ["a": ["title": "A"]]])
        try await eventuallyMain("one") { s.notifications.count == 1 }
        await ha.setRefuseService(true)
        s.dismissNotification("a")
        try await eventuallyMain("notice") { !s.notices.isEmpty }
        #expect(s.notifications.count == 1)
        await s.close()
    }
}
