import Foundation
import Testing
@testable import HAPulseKit

/// The Automations page against the web's own code (`automationCategories.ts`, `AutomationCategoryCard`,
/// `AutomationActivityFeed`, `AutomationsTafel`).
@Suite struct AutomationsTests {
    struct Cases: Decodable {
        struct Group: Decodable { let id: String, category: String, names: [String], count: String }
        struct Room: Decodable, Equatable { let id: String, name: String }
        struct Filter: Decodable { let text: String, room: String, category: String, ids: [String] }
        struct Page: Decodable { let groups: [String: [Group]], tafel: [String], recent: [String], sections: [String], rooms: [Room], filters: [Filter] }
        struct Home: Decodable {
            struct Lists: Decodable { let areas: JSONValue, devices: JSONValue, entities: JSONValue }
            let entities: [JSONValue], registries: Lists, categoryNames: [String: String], order: [String], hidden: [String]
        }
        let homes: [JSONValue], demo: Page
    }

    private static func decode<T: Decodable>(_ v: JSONValue, as: T.Type = T.self) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONEncoder().encode(v))
    }

    private static func entity(_ v: JSONValue) throws -> HAEntity {
        HAEntity(entityId: try #require(v["entity_id"]?.string), state: try #require(v["state"]?.string), attributes: v["attributes"]?.object ?? [:], context: [:], lastChangedMs: 0, lastUpdatedMs: 0)
    }

    private static func check(_ items: [AutomationItem], _ page: Cases.Page, unavailable: Int) {
        for (lang, want) in page.groups {
            let got = Automations.groups(items, locale: Locale(identifier: lang))
            #expect(got.map(\.id) == want.map(\.id) && got.map(\.category) == want.map(\.category), "\(lang)")
            #expect(got.map { $0.items.map(\.name) } == want.map(\.names))
            #expect(got.map { "\($0.active)/\($0.items.count)" } == want.map(\.count))
        }
        let s = Automations.summary(items), t = page.tafel
        // … "Automations", total, "active", n, "disabled", n, "categories", n
        #expect(t.suffix(8) == ["Automations", "\(s.total)", "active", "\(s.active)", "disabled", "\(s.disabled + unavailable)", s.categories == 1 ? "category" : "categories", "\(s.categories)"])
        if let last = s.last { #expect(t.first == "Last ran" && t.dropFirst().first == last.name) }
        #expect(Automations.recent(items, limit: 8).map(\.name) == page.recent)
    }

    @Test func pageLikeTheWeb() throws {
        let homes = try Golden.load("automations", as: Cases.self).homes
        #expect(homes.count == 60)
        for h in homes {
            let home: Cases.Home = try Self.decode(h), page: Cases.Page = try Self.decode(h)
            let registries = Registries(areas: home.registries.areas, devices: home.registries.devices, entities: home.registries.entities)
            let entities = Dictionary(uniqueKeysWithValues: try home.entities.map { try Self.entity($0) }.map { ($0.entityId, $0) })
            let items = Automations.items(entities, registries, categoryNames: home.categoryNames)
            Self.check(items, page, unavailable: items.count { $0.state == .unavailable })
            let en = Locale(identifier: "en")
            let sections = Automations.sections(Automations.groups(items, locale: en), order: home.order, hidden: home.hidden, mobileHidden: [], compact: false)
            #expect(sections == page.sections)
            #expect(Automations.rooms(items, registries, locale: en).map { Cases.Room(id: $0.id, name: $0.name) } == page.rooms)
            for f in page.filters {
                let filter = Automations.Filter(text: f.text, room: f.room.isEmpty ? nil : f.room, category: f.category.isEmpty ? nil : f.category)
                #expect(Automations.matches(items, filter).map(\.id).sorted() == f.ids, "\(f)")
            }
        }
    }

    @Test func demoHomeLikeTheWeb() throws {
        let demo = try DemoHome.load()
        let items = Automations.items(DemoHomeTests.entities(demo), Registries(
            areas: demo.registries["areas"] ?? .null, devices: demo.registries["devices"] ?? .null, entities: demo.registries["entities"] ?? .null), categoryNames: [:])
        #expect(items.count == 15)
        Self.check(items, try Golden.load("automations", as: Cases.self).demo, unavailable: 0)
    }

    private func item(_ id: String, _ category: String = "Pool", on: AutomationItem.State = .on) -> AutomationItem {
        AutomationItem(id: "automation.\(id)", name: id, category: category, areaId: nil, state: on, lastRun: nil, running: false)
    }

    @Test func hiddenOnPhonesOnlyThere() {
        let groups = Automations.groups([item("a", "Pool"), item("b", "Licht")], locale: Locale(identifier: "de"))
        #expect(Automations.sections(groups, order: nil, hidden: ["activity"], mobileHidden: ["cat_pool"], compact: true) == ["hero", "cat_licht"])
        #expect(Automations.sections(groups, order: nil, hidden: ["activity"], mobileHidden: ["cat_pool"], compact: false) == ["hero", "cat_licht", "cat_pool"])
    }

    @Test func whileEditingHiddenCardsStay() {
        let groups = Automations.groups([item("a", "Pool"), item("b", "Licht")], locale: Locale(identifier: "de"))
        #expect(Automations.sections(groups, order: ["cat_pool", "cat_gone", "hero"], hidden: ["hero", "cat_gone"], mobileHidden: ["cat_pool"],
                                     compact: true, editing: true) == ["cat_pool", "hero", "activity", "cat_licht"])
    }

    /// Without a stored width the page looks as before editing came: the head across, everything else one column.
    @Test func widths() {
        #expect(["hero", "activity", "cat_pool"].map { Automations.span($0, stored: nil) } == [4, 1, 1])
        let stored: JSONValue = ["hero": 2, "cat_pool": 3, "activity": "x"]
        #expect(["hero", "activity", "cat_pool"].map { Automations.span($0, stored: stored) } == [2, 1, 3])
    }

    @Test func runningAndUnavailable() {
        let e = ["automation.a": HAEntity(entityId: "automation.a", state: "on", attributes: ["current": 1], context: [:], lastChangedMs: 0, lastUpdatedMs: 0),
                 "automation.b": HAEntity(entityId: "automation.b", state: "unavailable", attributes: [:], context: [:], lastChangedMs: 0, lastUpdatedMs: 0),
                 "light.x": HAEntity(entityId: "light.x", state: "on", attributes: [:], context: [:], lastChangedMs: 0, lastUpdatedMs: 0)]
        let items = Automations.items(e, nil, categoryNames: [:])
        #expect(items.map(\.running) == [true, false] && items.map(\.state) == [.on, .unavailable])
        #expect(items.map(\.category) == [Automations.general, Automations.general])
        let s = Automations.summary(items)
        #expect(s.total == 2 && s.active == 1 && s.disabled == 0 && s.last == nil)
    }

    @Test(arguments: [
        ("Pool – Automatik nachführen", "Pool", "Automatik nachführen"), ("Pool - an", "Pool", "An"), ("pool: Timer", "Pool", "Timer"),
        ("Pool | x", "Pool", "X"), ("Pool-Licht", "Pool", "Pool-Licht"), ("Pool -5 Grad", "Pool", "Pool -5 Grad"),
        ("Poolpumpe – an", "Pool", "Poolpumpe – an"), ("Pool Pumpe", "Pool", "Pool Pumpe"), ("Pool", "Pool", "Pool"),
        ("Pool – ", "Pool", "Pool – "), ("Licht an", "Pool", "Licht an"), ("Licht", "", "Licht"),
    ]) func shortNames(name: String, category: String, out: String) {
        #expect(Automations.shortName(name, in: category) == out)
    }
}

@Suite struct AutomationRunsTests {
    private var berlin: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }

    private func run(_ id: String, _ iso: String, _ t: AutomationTrigger? = .time) -> AutomationRun {
        AutomationRun(id: "automation.\(id)", when: ISO8601.parse(iso)!, trigger: t)
    }

    /// Home Assistant's words (`homeassistant/components/homeassistant/triggers/*`, `logbook`), always English.
    @Test(arguments: [
        ("state of binary_sensor.hall_motion", AutomationTrigger.entity("binary_sensor.hall_motion")),
        ("numeric state of sensor.t_1", .entity("sensor.t_1")), ("schedule.heat via template", .entity("schedule.heat")),
        ("time change or time set in input_datetime.wake", .entity("input_datetime.wake")),
        ("time", .time), ("time pattern", .time), ("sunset", .sun), ("sunrise with offset", .sun), ("state of sun.sun", .sun),
        ("Home Assistant starting", .system), ("event 'zha_event'", .other), ("mqtt topic a/b.c", .other), ("", .other),
    ]) func triggerFromTheLogbook(source: String, out: AutomationTrigger) {
        #expect(AutomationTrigger(source: source) == out)
    }

    @Test func noSourceIsOther() { #expect(AutomationTrigger(source: nil) == .other) }

    @Test func onlyRunsNewestFirst() {
        let rows: JSONValue = [
            ["entity_id": "automation.a", "when": 100, "source": "time"], ["entity_id": "automation.a", "when": 200, "state": "off"],
            ["entity_id": "light.a", "when": 300], ["entity_id": "automation.b", "when": 400.5], ["entity_id": "automation.b"],
        ]
        let got = AutomationRuns.parse(rows)
        #expect(got.map(\.id) == ["automation.b", "automation.a"] && got.map(\.trigger) == [.other, .time])
        #expect(AutomationRuns.parse(nil).isEmpty)
    }

    @Test func hoursOfTheDay() {
        // summer time: 2 h ahead of UTC
        let runs = [run("a", "2026-06-15T19:59:59Z"), run("b", "2026-06-15T19:10:00Z"), run("a", "2026-06-15T19:00:00Z"),
                    run("b", "2026-06-15T18:59:00Z"), run("a", "2026-06-14T22:00:00Z", nil)]
        let hours = AutomationRuns.hours(runs, calendar: berlin)
        #expect(hours.count == 24 && hours[21] == 3 && hours[20] == 1 && hours[0] == 1 && hours.reduce(0, +) == 5)
        let by = AutomationRuns.byHour(runs, calendar: berlin)
        #expect(by.map(\.hour) == [21, 20, 0] && by.map(\.count) == [3, 1, 1])
        #expect(by[0].rows.map(\.id) == ["automation.a", "automation.b"] && by[0].rows.map(\.count) == [2, 1])
        #expect(by[0].most?.id == "automation.a" && by[0].rows[0].last == runs[0].when && by[2].rows[0].trigger == nil)
    }

    @Test func hourTwoTwiceAndNever() {
        // 25.10.2026: 02:30 comes twice; 29.03.2026: there is no hour 2
        let twice = [run("a", "2026-10-25T01:30:00Z"), run("a", "2026-10-25T00:30:00Z")]
        #expect(AutomationRuns.hours(twice, calendar: berlin)[2] == 2)
        #expect(AutomationRuns.byHour(twice, calendar: berlin).map(\.count) == [2])
        let gap = [run("a", "2026-03-29T01:00:00Z"), run("a", "2026-03-29T00:59:00Z")]
        #expect(AutomationRuns.byHour(gap, calendar: berlin).map(\.hour) == [3, 1])
    }

    @Test func triggersByCount() {
        let m = AutomationTrigger.entity("binary_sensor.m")
        let runs = [run("a", "2026-06-15T10:00:00Z", nil), run("a", "2026-06-15T09:00:00Z", .sun), run("a", "2026-06-15T08:00:00Z", m),
                    run("a", "2026-06-15T07:00:00Z", m), run("a", "2026-06-15T06:00:00Z", .time)]
        let got = AutomationRuns.triggers(runs)
        #expect(got.map(\.trigger) == [m, .sun, .time] && got.map(\.count) == [2, 1, 1])
    }

    @Test func icons() {
        let motion = HAEntity(entityId: "binary_sensor.m", state: "on", attributes: ["device_class": "motion"], context: [:], lastChangedMs: 0, lastUpdatedMs: 0)
        #expect(AutomationTrigger.entity("binary_sensor.m").icon(motion) == "footprints")
        #expect(AutomationTrigger.entity("sensor.gone").icon(nil) == "activity")
        #expect(AutomationTrigger.time.icon(nil) == "clock" && AutomationTrigger.sun.icon(nil) == "sun")
    }
}

@MainActor
@Suite(.serialized)
struct AutomationRunsStoreTests {
    private func demo() async throws -> HomeSession {
        var o = HAClient.Options()
        o.pingInterval = .seconds(3600)
        let s = HomeSession(client: try HAClient(baseURL: URL(string: "https://demo.invalid")!, transport: DemoHA(home: try DemoHome.load()),
                                                 token: { DemoHA.token }, options: o))
        await s.start()
        try await eventuallyMain("loaded") { s.loaded }
        return s
    }

    /// A day whose midnight lies 20 hours back, so the result does not depend on the time the test runs at.
    private func calendar(_ now: Date) -> Calendar {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let hour = utc.component(.hour, from: now)
        var shift = 20 - hour
        if shift > 14 { shift -= 24 }
        if shift < -11 { shift += 24 }
        utc.timeZone = TimeZone(secondsFromGMT: shift * 3600)!
        return utc
    }

    @Test func todayAndLive() async throws {
        let s = try await demo(), store = AutomationRunsStore(), now = Date(), cal = calendar(now)
        let first = try #require(s.entities["automation.security_motion"])
        #expect(store.runs == nil && !store.follow(first))
        await store.load(s, now: now, calendar: cal)
        let runs = try #require(store.runs)
        #expect(runs.count > 30 && !store.failed && store.day == cal.startOfDay(for: now))
        #expect(runs.allSatisfy { $0.when >= cal.startOfDay(for: now) && $0.trigger != nil } && runs == runs.sorted(by: AutomationRuns.newestFirst))
        #expect(AutomationRuns.hours(runs, calendar: cal).reduce(0, +) == runs.count)

        // its last run is known already
        var e = try #require(s.entities["automation.security_motion"])
        #expect(!store.follow(e))
        // it runs again: counted at once, and once only
        e.attributes["last_triggered"] = .string(ISO8601.string(now))
        #expect(store.follow(e) && !store.follow(e))
        #expect(store.runs?.count == runs.count + 1 && store.runs?.first?.trigger == nil)
        // the logbook does not have it yet: it stays
        await store.load(s, now: now, calendar: cal)
        #expect(store.runs?.count == runs.count + 1 && store.runs?.first?.id == e.entityId)

        // the next day starts empty, yesterday's live run is gone
        await store.load(s, now: now.addingTimeInterval(86400), calendar: cal)
        #expect(store.runs?.isEmpty == true)
        await s.stop()
    }

    @Test func noAnswerKeepsWhatWasRead() async throws {
        let s = try await demo(), store = AutomationRunsStore(), now = Date(), cal = calendar(now)
        await store.load(s, now: now, calendar: cal)
        let count = store.runs?.count
        await s.stop()
        await store.load(s, now: now, calendar: cal)
        #expect(store.failed && store.runs?.count == count && count != nil)
    }
}
