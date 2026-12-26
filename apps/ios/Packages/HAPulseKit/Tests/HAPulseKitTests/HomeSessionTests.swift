import Foundation
import Observation
import Testing
@testable import HAPulseKit

@MainActor
@Suite(.serialized)
struct HomeSessionTests {
    func connectedDemo(_ ha: DemoHA) throws -> HomeSession {
        var o = HAClient.Options()
        o.pingInterval = .seconds(3600)
        let client = try HAClient(baseURL: URL(string: "https://demo.invalid")!, transport: ha, token: { DemoHA.token }, options: o)
        return HomeSession(client: client)
    }

    @Test func demoLoadsEntitiesUserAndDefaults() async throws {
        let home = try DemoHome.load()
        let ha = DemoHA(home: home)
        let s = try connectedDemo(ha)
        await s.start()
        try await eventuallyMain("loaded") { s.loaded && s.user != nil }
        #expect(s.entities.entities.count == home.entities.count)
        #expect(s.entities["alarm_control_panel.home"]?.state == "disarmed")
        #expect(s.entities["alarm_control_panel.home"]?.json == home.entities["alarm_control_panel.home"])
        #expect(s.isAdmin)
        #expect(!s.managed)
        #expect(s.settings.glassStrength == .clear)
        await s.stop()
    }

    @Test func roomsOfTheDemoAfterConnect() async throws {
        let home = try DemoHome.load()
        let s = try connectedDemo(DemoHA(home: home))
        #expect(s.rooms.isEmpty)
        await s.start()
        try await eventuallyMain("registries") { s.loaded && s.registries != nil }
        let golden = try Golden.load("rooms", as: JSONValue.self)
        let want = (golden["demo"]?["rooms"]?.array ?? []).compactMap { $0["id"]?.string }
        #expect(!want.isEmpty)
        #expect(s.rooms.map(\.id) == want)
        await s.stop()
    }

    func fakeSession(_ ha: FakeHA) throws -> HomeSession {
        var o = HAClient.Options()
        o.pingInterval = .seconds(3600)
        o.retryDelays = [.milliseconds(50)]
        let client = try HAClient(baseURL: URL(string: "https://ha.example")!, transport: ha, token: { "good" }, options: o)
        return HomeSession(client: client)
    }

    func registryCalls(_ ha: FakeHA) async -> Int {
        await ha.received.filter { $0["type"]?.string == "config/area_registry/list" }.count
    }

    /// A Home Assistant that refuses the registry lists is asked once per connect, not again every few seconds;
    /// a new connect asks again.
    @Test func refusedRegistriesAreNotRetried() async throws {
        let ha = FakeHA() // answers every unknown command with unknown_command
        let s = try fakeSession(ha)
        await s.start()
        try await eventuallyMainAsync("asked") { await self.registryCalls(ha) == 1 }
        try await Task.sleep(for: .milliseconds(1500)) // the old code asked again after 1 s
        #expect(await registryCalls(ha) == 1)
        #expect(s.registries == nil)
        await ha.dropCurrent()
        try await eventuallyMainAsync("asked after reconnect") { await self.registryCalls(ha) == 2 }
        await s.close()
    }

    /// Closing while a `.connected` may still sit in the status stream starts no new request afterwards.
    @Test func closeStartsNothingAfterwards() async throws {
        let ha = FakeHA()
        let s = try fakeSession(ha)
        await s.start()
        try await eventuallyMainAsync("asked") { await self.registryCalls(ha) == 1 }
        await s.close()
        #expect(s.status == .idle)
        let before = await ha.received.count
        try await Task.sleep(for: .milliseconds(300))
        #expect(await ha.received.count == before)
    }

    /// Pull to refresh on a live line: the registries are asked again, nothing reconnects.
    @Test func refreshAsksTheRegistriesAgain() async throws {
        let ha = FakeHA()
        let s = try fakeSession(ha)
        await s.start()
        try await eventuallyMainAsync("asked") { await self.registryCalls(ha) == 1 }
        // the first fetch must be over: a refresh during the first load ends with that load, before it asks again
        try await eventuallyMain("first fetch over") { s.registryFetches == 1 }
        await s.refresh()
        #expect(await registryCalls(ha) == 2)
        #expect(await ha.connections == 1)
        await s.close()
    }

    /// Pull to refresh while the connection is lost: the next try comes at once, not after the pause.
    @Test func refreshEndsThePauseBeforeTheNextTry() async throws {
        let ha = FakeHA()
        var o = HAClient.Options()
        o.pingInterval = .seconds(3600)
        o.retryDelays = [.seconds(60)]
        let client = try HAClient(baseURL: URL(string: "https://ha.example")!, transport: ha, token: { "good" }, options: o)
        let s = HomeSession(client: client)
        await s.start()
        try await eventuallyMainAsync("asked") { await self.registryCalls(ha) == 1 }
        await ha.dropCurrent()
        try await eventuallyMain("lost") { if case .disconnected = s.status { true } else { false } }
        await s.refresh()
        #expect(await ha.connections == 2)
        #expect(await registryCalls(ha) == 2)
        if case .connected = s.status {} else { Issue.record("not connected: \(s.status)") }
        await s.close()
    }

    /// A line without an answer is given up and opened anew.
    @Test func checkConnectionReplacesADeadLine() async throws {
        let ha = FakeHA()
        let s = try fakeSession(ha)
        await s.start()
        try await eventuallyMainAsync("asked") { await self.registryCalls(ha) == 1 }
        await ha.setAnswerPings(false)
        #expect(await s.client.checkConnection(within: .milliseconds(100)) == false)
        try await eventuallyMainAsync("connected anew") { await ha.connections == 2 }
        await s.close()
    }

    /// Without Home Assistant the pull ends by itself; a closed session does nothing.
    @Test func refreshGivesUp() async throws {
        let ha = FakeHA()
        await ha.setUnreachable(true)
        let s = try fakeSession(ha)
        await s.start()
        let began = ContinuousClock.now
        await s.refresh(limit: .milliseconds(300))
        #expect(ContinuousClock.now - began < .seconds(3))
        await s.close()
        await s.refresh()
        #expect(await ha.connections == 0)
    }

    @Test func feedbackFollowsTheUsersActions() async throws {
        let ha = FakeHA()
        let s = try fakeSession(ha)
        await s.start()
        try await eventuallyMainAsync("asked") { await self.registryCalls(ha) == 1 }
        #expect(s.feedback == nil)
        s.send("light", "toggle", feel: .tap)
        #expect(s.feedback?.kind == .tap)
        let tap = s.feedback?.id
        s.send("scene", "turn_on", feel: .success)
        #expect(s.feedback?.id == tap) // only once Home Assistant has answered
        try await eventuallyMain("confirmed") { s.feedback?.kind == .success }
        let confirmed = s.feedback?.id
        _ = try await s.call("persistent_notification", "dismiss_all") // nothing to feel
        #expect(s.feedback?.id == confirmed)
        // refused: the notice warns once, not again while the same one is visible, and nothing is confirmed
        await ha.setRefuseService(true)
        _ = try? await s.call("lock", "unlock")
        #expect(s.feedback?.kind == .failure)
        #expect(s.feedback?.id == confirmed.map { $0 + 1 })
        let warned = s.feedback
        _ = try? await s.call("lock", "unlock")
        #expect(s.feedback == warned)
        await s.close()
    }

    @Test func stateTranslationsLoadOncePerLanguage() async throws {
        let s = try connectedDemo(DemoHA(home: try DemoHome.load()))
        await s.start()
        try await eventuallyMain("loaded") { s.loaded }
        await s.loadStateTranslations(language: "de")
        #expect(EntityDisplay.lookup(s.stateTranslations, domain: "media_player", state: "playing") == "Wiedergabe")
        await s.loadStateTranslations(language: "xx") // a language without words: none, and no failure
        #expect(s.stateTranslations.isEmpty)
        await s.stop()
    }

    /// A connect asks anew while a page waits for the words: it waits on, not only for the request that was ended.
    @Test func stateTranslationsWaitForTheNewRequest() async throws {
        let s = try connectedDemo(DemoHA(home: try DemoHome.load()))
        await s.start()
        try await eventuallyMain("loaded") { s.loaded }
        let page = Task { await s.loadStateTranslations(language: "de") }
        while s.wantedWords != "de" { await Task.yield() }
        s.loadStateWords()
        await page.value
        #expect(EntityDisplay.lookup(s.stateTranslations, domain: "media_player", state: "playing") == "Wiedergabe")
        await s.stop()
    }

    @Test func stateTranslationsAreAskedAgain() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        var o = HAClient.Options()
        o.pingInterval = .seconds(3600)
        o.commandTimeout = .milliseconds(500)
        let s = HomeSession(client: try HAClient(baseURL: URL(string: "https://demo.invalid")!, transport: ha, token: { DemoHA.token }, options: o))
        // asked before the connection is up: the connect asks again
        await s.loadStateTranslations(language: "de")
        #expect(s.stateTranslations.isEmpty && s.stateWordsAsked)
        // and the first answer gets lost
        await ha.loseAnswers("frontend/get_translations")
        await s.start()
        try await eventuallyMain("words") { EntityDisplay.lookup(s.stateTranslations, domain: "weather", state: "sunny") == "Sonnig" }
        await s.stop()
    }

    @Test func serviceCallsChangeTheDemo() async throws {
        let home = try DemoHome.load()
        let light = try #require(home.entities.keys.sorted().first { $0.hasPrefix("light.") })
        let ha = DemoHA(home: home)
        let s = try connectedDemo(ha)
        await s.start()
        try await eventuallyMain("loaded") { s.loaded }
        let before = s.entities[light]?.state
        _ = try await s.client.callService("light", "toggle", target: ["entity_id": .string(light)])
        try await eventuallyMain("toggled") { s.entities[light]?.state != before }
        await s.stop()
    }

    /// Many reports in a row: the views get the last state, but far fewer changes than reports.
    @Test func reportsReachTheViewsInBundles() async throws {
        let home = try DemoHome.load()
        let light = try #require(home.entities.keys.sorted().first { $0.hasPrefix("light.") })
        let s = try connectedDemo(DemoHA(home: home))
        await s.start()
        try await eventuallyMain("loaded") { s.loaded }
        let counter = ViewStandIn(s) { _ = $0.visibleEntities }
        counter.watch()
        let before = s.entities[light]?.state
        for _ in 0..<21 { _ = try await s.client.callService("light", "toggle", target: ["entity_id": .string(light)]) }
        try await eventuallyMain("the last state") { s.entities[light]?.state != before }
        try await Task.sleep(for: .milliseconds(300)) // nothing may follow that turns it back
        #expect(s.entities[light]?.state != before)
        #expect(counter.seen >= 1)
        #expect(counter.seen < 21)
        await s.stop()
    }

    /// A view that shows one lamp is drawn anew for that lamp, not for the others; one that asks for all for each.
    @Test func aViewFollowsWhatItAsksFor() async throws {
        let home = try DemoHome.load()
        let lights = home.entities.keys.sorted().filter { $0.hasPrefix("light.") }
        let mine = try #require(lights.first), other = try #require(lights.last)
        try #require(mine != other)
        let s = try connectedDemo(DemoHA(home: home))
        let early = ViewStandIn(s) { _ = $0.entities[mine] }
        early.watch() // asked before anything is there
        await s.start()
        try await eventuallyMain("loaded") { s.loaded }
        try await eventuallyMain("the first state") { early.seen == 1 }
        #expect(s.entities.domain("light").keys.sorted() == lights)
        let one = ViewStandIn(s) { _ = $0.entities[mine] }, kind = ViewStandIn(s) { _ = $0.entities.domain("light") }
        let foreign = ViewStandIn(s) { _ = $0.entities.domain("person") }, all = ViewStandIn(s) { _ = $0.entities.entities }
        for v in [one, kind, foreign, all] { v.watch() }
        let before = s.entities[other]?.state
        _ = try await s.client.callService("light", "toggle", target: ["entity_id": .string(other)])
        try await eventuallyMain("toggled") { s.entities[other]?.state != before && all.seen > 0 && kind.seen > 0 }
        #expect(one.seen == 0 && foreign.seen == 0)
        let mineBefore = s.entities[mine]?.state
        _ = try await s.client.callService("light", "toggle", target: ["entity_id": .string(mine)])
        try await eventuallyMain("toggled") { s.entities[mine]?.state != mineBefore && one.seen > 0 }
        #expect(s.entities[mine] == s.entities.entities[mine])
        #expect(foreign.seen == 0)
        await s.stop()
    }

    /// The doorbells are looked for anew when an entity or the registries change, not with every state.
    @Test func theInventoryLeavesStatesAlone() async throws {
        let home = try DemoHome.load()
        let light = try #require(home.entities.keys.sorted().first { $0.hasPrefix("light.") })
        let s = try connectedDemo(DemoHA(home: home))
        let early = ViewStandIn(s) { _ = $0.inventorySorted }
        early.watch()
        await s.start()
        try await eventuallyMain("loaded") { s.loaded && s.registries != nil && early.seen > 0 }
        #expect(s.inventorySorted.map(\.entityId) == s.entities.entities.keys.sorted())
        let later = ViewStandIn(s) { _ = $0.inventorySorted }
        later.watch()
        let count = s.inventory, before = s.entities[light]?.state
        _ = try await s.client.callService("light", "toggle", target: ["entity_id": .string(light)])
        try await eventuallyMain("toggled") { s.entities[light]?.state != before }
        #expect(s.inventory == count && later.seen == 0)
        try await s.readRegistries() // the same as before
        #expect(s.inventory == count && later.seen == 0)
        await s.stop()

        let e = try #require(s.entities[light])
        var on = e, named = e, kind = e
        on.state = "other"
        on.attributes["brightness"] = 7
        named.attributes["friendly_name"] = "Klingel"
        kind.attributes["device_class"] = "doorbell"
        #expect(!HomeSession.isAnother(e, on) && !HomeSession.isAnother(nil, nil))
        #expect(HomeSession.isAnother(e, named) && HomeSession.isAnother(e, kind))
        #expect(HomeSession.isAnother(nil, e) && HomeSession.isAnother(e, nil))
    }

    /// What a page asks for several times while it is drawn follows the states, the hidden list and the registries.
    @Test func derivedListsFollowTheirSources() async throws {
        let home = try DemoHome.load()
        let light = try #require(home.entities.keys.sorted().first { $0.hasPrefix("light.") })
        let s = try connectedDemo(DemoHA(home: home))
        #expect(s.visibleEntities.isEmpty)
        #expect(s.registryEntries.isEmpty)
        await s.start()
        try await eventuallyMain("loaded") { s.loaded && s.registries != nil && s.canSaveSettings && s.user != nil }
        #expect(s.visibleSorted.map(\.entityId) == home.entities.keys.sorted())
        #expect(s.registryEntries.count == Set(s.registries?.entities.map(\.entityId) ?? []).count)
        let before = s.visibleEntities[light]?.state
        _ = try await s.client.callService("light", "toggle", target: ["entity_id": .string(light)])
        try await eventuallyMain("toggled") { s.visibleEntities[light]?.state != before }
        #expect(s.visibleSorted.first { $0.entityId == light }?.state != before)
        #expect(s.setHidden([light], true))
        #expect(s.visibleEntities[light] == nil)
        #expect(!s.visibleSorted.contains { $0.entityId == light })
        await s.stop()
    }

    @Test func managedSettingsFromTheGlobalDocument() async throws {
        let ha = DemoHA(home: try DemoHome.load())
        let s = try connectedDemo(ha)
        s.deviceSecrets = .init(sentinelOrigin: "https://nvr.example", sentinelToken: "own")
        await s.start()
        try await eventuallyMain("loaded") { s.loaded && s.user != nil }
        let ref: JSONValue = .object(["id": "a", "name": "Admin"])
        let doc: JSONValue = .object([
            "v": 1, "rev": 3, "activatedAt": "x", "updatedAt": "y", "activatedBy": ref, "updatedBy": ref,
            "settings": .object(["theme": "ocean", "mode": "dark", "accentHue": 210, "appName": "Haus", "appIcon": .null, "appIconHidden": false,
                                 "customization": .object(["uiStyle": "glas", "glassStrength": "tinted", "favorites": ["light.admin"],
                                                           "scryptedUrl": "https://nvr.example", "hiddenRooms": ["x"]])]),
            "userDefaults": .object(["favorites": ["light.default"], "language": "de"]),
            "shareSecrets": false,
        ])
        await ha.setSystemData(HomeSession.globalKey, doc)
        try await eventuallyMain("managed") { s.managed }
        #expect(s.settings.mode == "dark")
        #expect(s.settings.accentHue == 210)
        #expect(s.settings.glassStrength == .tinted)
        #expect(s.settings.favorites == ["light.default"]) // admin's favorites are USER scope: defaults apply
        #expect(s.settings.language == "de")
        #expect(s.settings.sentinelToken == "own") // admin keeps the own token when nothing is shared
        // the admin points Sentinel elsewhere: this device's token stays home instead of going to the other server
        var moved = doc.object!
        var ms = moved["settings"]!.object!
        var mc = ms["customization"]!.object!
        mc["scryptedUrl"] = "https://other.example/endpoint/@local/sentinel-nvr/public/"
        ms["customization"] = .object(mc)
        moved["settings"] = .object(ms)
        moved["rev"] = 4
        await ha.setSystemData(HomeSession.globalKey, .object(moved))
        try await eventuallyMain("moved") { s.settings.sentinelURL.hasPrefix("https://other.example") }
        #expect(s.settings.sentinelToken == "")
        await ha.setSystemData(HomeSession.globalKey, doc)
        try await eventuallyMain("back") { s.settings.sentinelToken == "own" }
        await ha.setUserData(HomeSession.userKey, .object(["v": 1, "favorites": ["light.mine"], "language": "en", "userName": "Jan"]))
        try await eventuallyMain("user doc") { s.settings.favorites == ["light.mine"] }
        #expect(s.settings.language == "en")
        #expect(s.settings.userName == "Jan")
        await s.stop()
    }
}

/// Counts how often a view reading the entities would be drawn anew.
@MainActor
private final class ViewStandIn {
    let session: HomeSession
    private(set) var seen = 0
    private let read: (HomeSession) -> Void
    init(_ session: HomeSession, _ read: @escaping (HomeSession) -> Void) {
        self.session = session
        self.read = read
    }

    func watch() {
        withObservationTracking { read(session) } onChange: { [weak self] in
            Task { @MainActor in
                self?.seen += 1
                self?.watch()
            }
        }
    }
}
