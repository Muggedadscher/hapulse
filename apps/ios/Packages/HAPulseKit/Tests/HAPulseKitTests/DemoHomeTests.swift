import Foundation
import Testing
@testable import HAPulseKit

/// The demo home in the app's language (`locales/demo`): every name the app's pages show is translated, and the
/// translated home behaves like the web's.
@Suite struct DemoHomeTests {
    static let home = try! DemoHome.load()

    /// What the pages built so far show: what has a room (without the helpers of the heating plan),
    /// the automations with their groups, the cameras, the alarm system, the weather, the rooms, the notifications.
    static func shownNames(_ home: DemoHome) -> Set<String> {
        var names = Set<String>()
        var roomOfDevice: [String: String] = [:]
        for d in home.registries["devices"]?.array ?? [] {
            if let id = d["id"]?.string, let area = d["area_id"]?.string { roomOfDevice[id] = area }
        }
        for e in home.registries["entities"]?.array ?? [] {
            guard let id = e["entity_id"]?.string else { continue }
            let domain = Rooms.domainOf(id)
            let inRoom = e["area_id"]?.string != nil || e["device_id"]?.string.flatMap { roomOfDevice[$0] } != nil
            guard inRoom || ["camera", "alarm_control_panel", "weather", "automation"].contains(domain),
                  // a schedule's name is shown where it started an automation
                  domain != "input_number",
                  let name = home.entities[id]?["attributes"]?["friendly_name"]?.string else { continue }
            names.insert(name)
            if domain == "automation", let group = home.entities[id]?["attributes"]?["category"]?.string { names.insert(group) }
        }
        for a in home.registries["areas"]?.array ?? [] { if let n = a["name"]?.string { names.insert(n) } }
        for n in home.notifications { for k in ["title", "message"] { if let t = n[k]?.string { names.insert(t) } } }
        return names
    }

    static func entities(_ home: DemoHome) -> [String: HAEntity] {
        home.entities.reduce(into: [:]) { out, e in
            out[e.key] = HAEntity(entityId: e.key, state: e.value["state"]?.string ?? "", attributes: e.value["attributes"]?.object ?? [:],
                                  context: [:], lastChangedMs: 0, lastUpdatedMs: 0)
        }
    }

    @Test(arguments: AppLocale.allCases.filter { $0 != .en }) func everyShownNameIsTranslated(_ locale: AppLocale) {
        let words = DemoHome.Words.load(locale.rawValue)
        for name in Self.shownNames(Self.home).sorted() { #expect(words.names[name] != nil, "\(locale): \(name)") }
        // and nothing is left over from a name the web's demo no longer has
        let known = Self.shownNames(Self.home).union(["Gelber Sack", "Graue Tonne", "Papiertonne", "Schadstoffsammlung"])
        #expect(Set(words.names.keys).subtracting(known).isEmpty, "\(locale)")
    }

    @Test(arguments: AppLocale.allCases) func onlyTheNamesChange(_ locale: AppLocale) throws {
        let home = Self.home.localized(locale)
        #expect(Set(home.entities.keys) == Set(Self.home.entities.keys).union(["zone.home"]))
        for (id, e) in Self.home.entities { #expect(home.entities[id]?["state"] == e["state"], "\(id)") }
        #expect(home.registries["entities"] == Self.home.registries["entities"])
        #expect(home.notifications.count == Self.home.notifications.count)
        // the rooms keep their symbols (they come from the area's icon, not from its name)
        let before = Self.home.registries["areas"]?.array ?? [], after = home.registries["areas"]?.array ?? []
        #expect(before.count == after.count)
        for (b, a) in zip(before, after) {
            #expect(a["area_id"] == b["area_id"])
            #expect(RoomLook.iconName(name: a["name"]?.string ?? "", icon: a["icon"]?.string)
                    == RoomLook.iconName(name: b["name"]?.string ?? "", icon: b["icon"]?.string), "\(a["name"]?.string ?? "")")
        }
        #expect(HomeName.title(entities: Self.entities(home), appName: nil) == Localizer(locale: locale).t("settings.connection.demoHome"))
    }

    /// "Schlafzimmer Deckenlicht" under the heading "Schlafzimmer" is "Deckenlicht": a name with the room's name in it
    /// starts with it, so what is left is a name ("Lampe de bureau" in the room "Bureau" left "Lampe de").
    @Test(arguments: AppLocale.allCases.filter { $0 != .en }) func namesLoseTheRoomLikeTheWebs(_ locale: AppLocale) {
        let words = DemoHome.Words.load(locale.rawValue).names
        let areas = (Self.home.registries["areas"]?.array ?? []).compactMap { $0["name"]?.string }
        for area in areas {
            guard let room = words[area] else { continue }
            for name in Self.shownNames(Self.home) where name != area && !name.contains(".") {
                guard let said = words[name] else { continue }
                let short = RoomSections.stripRoomName(said, room)
                if short != said { #expect(said == "\(room) \(short)", "\(locale): \(said)") }
                // one word where the web has two ("Garagentor") is fine
                if RoomSections.stripRoomName(name, area) != name, name != "Garage Door" { #expect(short != said, "\(locale): \(said)") }
            }
        }
    }

    @Test func devicesLoseTheirConnection() {
        let gone = Self.home.unavailable(["lock.front_door", "lock.not_there"])
        #expect(Self.entities(gone)["lock.front_door"]?.state == "unavailable")
        #expect(gone.entities.count == Self.home.entities.count)
        #expect(Self.entities(gone)["binary_sensor.front_door"]?.state == Self.entities(Self.home)["binary_sensor.front_door"]?.state)
    }

    @Test func aStateOfAScene() {
        let home = Self.home.states(["sensor.demo_battery_soc": "31", "sensor.not_there": "1"])
        #expect(Self.entities(home)["sensor.demo_battery_soc"]?.state == "31")
        #expect(home.entities.count == Self.home.entities.count)
    }

    @Test @MainActor func theSessionSpeaksTheLanguage() async throws {
        let session = try HomeSession.demo(.de)
        await session.start()
        for _ in 0..<200 where !session.loaded || session.rooms.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(session.entities["light.bedroom_nightstand"]?.friendlyName == "Nachttischlampe")
        #expect(session.rooms.contains { $0.name == "Schlafzimmer" })
        await session.loadStateTranslations(language: "de")
        let speaker = try #require(session.entities["media_player.bedroom_speaker"])
        let l = Localizer(locale: .de), res = session.stateTranslations
        // the way of a real Home Assistant: its words under its keys
        #expect(EntityDisplay.formatState(speaker, locale: "de", label: { EntityDisplay.label(l, res, domain: $0, state: $1, deviceClass: $2) }) == "Pausiert")
        await session.close()
    }
}
