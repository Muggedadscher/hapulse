import Foundation
import Testing
@testable import HAPulseKit

/// The doorbell's settings against the web's core (`Fixtures/doorbellSettings.json`), and saving them in the demo home.
@Suite struct DoorbellSettingsTests {
    let g: JSONValue

    init() throws { g = try Golden.load("doorbellSettings", as: JSONValue.self) }

    /// A stored entry with the fixture's fields only: the web keeps the same ones.
    private static func plain(_ list: [Doorbell.Setting]) -> JSONValue { .array(list.map(\.json)) }

    @Test func chimesSpeakersAndLocks() throws {
        let en = Locale(identifier: "en-US")
        let homes = try #require(g["homes"]?.array)
        #expect(homes.count == 120)
        var chimes = 0, speakers = 0
        for (i, h) in homes.enumerated() {
            let entities = (h["entities"]?.array ?? []).map { SecurityTests.entity($0) }
            let r = h["registries"] ?? .null
            let registries = r == .null ? nil : Registries(areas: r["areas"] ?? .null, devices: r["devices"] ?? .null, entities: r["entities"] ?? .null)
            for f in Doorbell.find(entities, registries, cameras: [], locale: en) {
                let want = h["chimes"]?[f.entityId]
                #expect(f.chime?.deviceId == want?["deviceId"]?.string && f.chime?.name == want?["name"]?.string, "home \(i): \(f)")
                #expect(f.chime?.volumeEntity == want?["volumeEntity"]?.string && f.chime?.toneEntity == want?["toneEntity"]?.string, "home \(i): \(f)")
                chimes += f.chime == nil ? 0 : 1
            }
            let got = DoorbellSpeakers.find(entities, registries, locale: en)
            let want = (h["speakers"]?.array ?? []).map { s in
                DoorbellSpeakers.Speaker(id: s["entityId"]?.string ?? "", name: s["name"]?.string ?? "", area: s["area"]?.string,
                                         exactVolume: s["exactVolume"] == true, available: s["available"] == true)
            }
            #expect(got == want, "home \(i)")
            speakers += got.count
            let locks = Doorbell.lockCandidates(entities, locale: en)
            #expect(locks.map(\.entityId) == (h["locks"]?.array ?? []).map { $0["entityId"]?.string }, "home \(i)")
            #expect(locks.map(\.likely) == (h["locks"]?.array ?? []).map { $0["likely"]?.bool }, "home \(i)")
        }
        #expect(chimes > 40 && speakers > 60)
    }

    @Test func goneSpeakersStayListed() {
        let s = DoorbellSpeakers.find([], nil, chosen: ["media_player.old"])
        #expect(s == [.init(id: "media_player.old", name: "media_player.old", area: nil, exactVolume: false, available: false)])
    }

    @Test func storedChoices() throws {
        for (i, c) in try #require(g["settings"]?.array).enumerated() {
            #expect(Self.plain(Doorbell.settings(c["raw"])) == c["list"], "case \(i)")
            guard let id = c["id"]?.string, let patch = c["patch"] else { continue }
            let next = Doorbell.setting(c["raw"], id) { s in
                if let v = patch["wallVolume"]?.number { s.wallVolume = Int(v) }
                if let v = patch["speakerVolume"]?.number { s.speakerVolume = Int(v) }
                s.speakers = (patch["speakers"]?.array ?? []).compactMap(\.string)
                s.enabled = patch["enabled"] == true
                s.chimeTone = patch["chimeTone"]?.string
            }
            #expect(next == c["next"], "case \(i)")
        }
        // out of range from the inside is put right as well
        let odd = Doorbell.settings(Doorbell.setting(nil, "event.a") { $0.wallVolume = 400; $0.lockEntity = "switch.x"; $0.chimeTone = "off" }).first
        #expect(odd?.wallVolume == 100 && odd?.lockEntity == nil && odd?.chimeTone == nil)
    }

    @Test func automationAndChime() throws {
        for c in try #require(g["automations"]?.array) {
            let i = c["input"]
            let plan = DoorbellSpeakers.Plan(doorbell: i?["doorbellEntityId"]?.string ?? "", alias: "Klingel", description: "Text",
                                             speakers: (i?["speakers"]?.array ?? []).compactMap(\.string), volume: Int(i?["volume"]?.number ?? 0))
            #expect(DoorbellSpeakers.automationId(plan.doorbell) == c["id"]?.string)
            #expect(JSONValue.object(DoorbellSpeakers.automation(plan)) == c["config"])
        }
        for c in (g["automations"]?.array ?? []) + (g["read"]?.array ?? []) {
            let got = DoorbellSpeakers.read(c["config"])
            #expect(got?.speakers == c["read"]?["speakers"]?.array?.compactMap(\.string) && got?.volume == c["read"]?["volume"]?.number.map { Int($0) }, "\(c)")
        }
        for c in try #require(g["tones"]?.array) {
            let e = SecurityTests.entity(.object(["entity_id": "select.t", "state": c["state"] ?? "", "attributes": .object([:])]))
            #expect(Doorbell.chimeTone(e) == c["tone"]?.string)
        }
        for c in try #require(g["volumes"]?.array) {
            let e = SecurityTests.entity(.object(["entity_id": "number.v", "state": c["state"] ?? "", "attributes": c["attributes"] ?? .null]))
            let got = Doorbell.chimeVolume(e), want = c["volume"]
            #expect(got?.value == want?["value"]?.number && got?.min == want?["min"]?.number && got?.max == want?["max"]?.number, "\(c)")
        }
    }

    // MARK: saving, in the demo home

    @MainActor private static func start(managed: Bool = false) async throws -> (HomeSession, DemoHA, Doorbell.Found) {
        var o = HAClient.Options()
        o.pingInterval = .seconds(3600)
        let ha = DemoHA(home: try DemoHome.load().withDoorbell(), managed: managed)
        let s = HomeSession(client: try HAClient(baseURL: URL(string: "https://demo.invalid")!, transport: ha, token: { DemoHA.token }, options: o))
        s.rest = ha
        await s.start()
        try await eventuallyMain("loaded") { s.loaded && s.registries != nil && s.isAdmin && s.canSaveSettings }
        let found = try #require(Doorbell.find(Array(s.entities.entities.values), s.registries, cameras: []).first)
        return (s, ha, found)
    }

    private static func plan(_ id: String, _ speakers: [String], _ volume: Int = 30) -> DoorbellSpeakers.Plan {
        .init(doorbell: id, alias: "Klingel", description: "Von HAPulse", speakers: speakers, volume: volume)
    }

    @MainActor @Test(arguments: [false, true]) func savesForEverybody(managed: Bool) async throws {
        let (s, ha, bell) = try await Self.start(managed: managed)
        let id = bell.entityId
        let key = managed ? "hapulse:global" : "hapulse:settings"
        #expect(await s.saveDoorbell(id) { $0.wallVolume = 60 })
        #expect(await s.saveDoorbell(id) { $0.otherSound = false })
        #expect(s.doorbellDrafts.isEmpty)
        let stored = managed ? await ha.systemValue(key)?["settings"]?["customization"] : await ha.userValue(key)?["customization"]
        let one = try #require(Doorbell.settings(stored?["doorbells"]).first { $0.entityId == id })
        #expect(one.wallVolume == 60 && !one.otherSound && one.enabled)
        #expect(s.doorbellSetting(id) == one)
        await s.stop()
    }

    @MainActor @Test func aRefusedSaveIsTakenBack() async throws {
        let (s, ha, bell) = try await Self.start(managed: true)
        await ha.refuseNextSystemWrites(1)
        #expect(await s.saveDoorbell(bell.entityId) { $0.wallSound = false } == false)
        #expect(s.doorbellSetting(bell.entityId).wallSound)
        // the speakers: not stored, so nothing is set up in Home Assistant
        await ha.refuseNextSystemWrites(1)
        s.setDoorbellSpeakers(Self.plan(bell.entityId, ["media_player.kitchen_speaker"]))
        try await eventuallyMain("failed") { s.doorbellSpeakers[bell.entityId] == .failed(.init(.offline)) }
        #expect(await ha.restCalls.isEmpty)
        await s.stop()
    }

    @MainActor @Test func theChime() async throws {
        let (s, ha, bell) = try await Self.start()
        let chime = try #require(bell.chime)
        #expect(chime.name == "Gong Flur" && chime.volumeEntity == DemoHome.chimeVolume)
        _ = try await s.call("select", "select_option", data: ["option": "pianokey"], target: ["entity_id": .string(chime.toneEntity)])
        try await eventuallyMain("tone") { s.entities[chime.toneEntity]?.state == "pianokey" }
        await s.setChime(false, chime, of: bell.entityId)
        try await eventuallyMain("off") { s.entities[chime.toneEntity]?.state == "off" }
        #expect(s.doorbellSetting(bell.entityId).chimeTone == "pianokey")
        await s.setChime(true, chime, of: bell.entityId)
        try await eventuallyMain("its tone again") { s.entities[chime.toneEntity]?.state == "pianokey" }
        await s.setChimeVolume(1, chime)
        try await eventuallyMain("volume") { Doorbell.chimeVolume(s.entities[chime.volumeEntity!])?.value == 1 }
        #expect(await ha.calls.allSatisfy { $0["service"]?.string != "play_chime" })
        await s.listenToChime(chime, of: bell.entityId)
        let call = await ha.calls.last
        #expect(call?["service"] == "play_chime" && call?["service_data"]?["ringtone"] == "pianokey" && call?["service_data"]?["device_id"] == .string(chime.deviceId))
        await s.stop()
    }

    @MainActor @Test func speakersBecomeAnAutomation() async throws {
        let (s, ha, bell) = try await Self.start()
        let id = bell.entityId, automation = DoorbellSpeakers.automationId(id)
        let list = DoorbellSpeakers.find(Array(s.entities.entities.values), s.registries)
        #expect(list.map(\.id).sorted() == ["media_player.bedroom_speaker", "media_player.kitchen_speaker"])
        // three presses in a row: only the last one counts in the end
        s.setDoorbellSpeakers(Self.plan(id, ["media_player.kitchen_speaker"]))
        s.setDoorbellSpeakers(Self.plan(id, ["media_player.kitchen_speaker", "media_player.bedroom_speaker"]))
        s.setDoorbellSpeakers(Self.plan(id, ["media_player.kitchen_speaker", "media_player.bedroom_speaker"], 45))
        #expect(s.doorbellSpeakers[id] == .saving && s.doorbellSetting(id).speakerVolume == 45)
        try await eventuallyMain("saved") { s.doorbellSpeakers[id] == .saved }
        let config = await ha.automationConfigs[automation]
        #expect(DoorbellSpeakers.read(config)?.speakers.count == 2 && DoorbellSpeakers.read(config)?.volume == 45)
        #expect(s.doorbellSetting(id).speakers.count == 2 && s.doorbellDrafts.isEmpty)
        #expect(await ha.uploads == [DoorbellSpeakers.gongFile])
        // the gong is there already
        s.setDoorbellSpeakers(Self.plan(id, ["media_player.kitchen_speaker"], 45))
        try await eventuallyMain("saved again") { s.doorbellSpeakers[id] == .saved }
        #expect(await ha.uploads.count == 1)
        // nothing was played
        #expect(await ha.calls.allSatisfy { $0["domain"]?.string != "media_player" })

        await s.checkDoorbellSpeakers(id)
        #expect(s.doorbellSpeakers[id] == .saved)
        #expect(await s.saveDoorbell(id) { $0.speakerVolume = 50 })
        await s.checkDoorbellSpeakers(id)
        #expect(s.doorbellSpeakers[id] == .missing)

        s.setDoorbellSpeakers(Self.plan(id, []))
        try await eventuallyMain("gone") { s.doorbellSpeakers[id] == .idle }
        #expect(await ha.automationConfigs[automation] == nil)
        // once more: Home Assistant says 400 to an automation it does not have
        s.setDoorbellSpeakers(Self.plan(id, []))
        try await eventuallyMain("still gone") { s.doorbellSpeakers[id] == .idle }
        await s.stop()
    }

    /// Another doorbell's save behind this one's: the choice stays shown, and the next one builds on it.
    @MainActor @Test func aSaveBehindItDoesNotHideAChoice() async throws {
        let (s, ha, bell) = try await Self.start(managed: true)
        let id = bell.entityId
        s.setDoorbellSpeakers(Self.plan(id, ["media_player.kitchen_speaker"]))
        let others = Task { @MainActor in
            for v in 1...6 { _ = await s.saveDoorbell("event.other") { $0.wallVolume = v } }
        }
        for _ in 0..<400 where s.doorbellSpeakers[id] != .saved {
            #expect(s.doorbellSetting(id).speakers == ["media_player.kitchen_speaker"])
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(s.doorbellSetting(id).speakers == ["media_player.kitchen_speaker"])
        await others.value
        #expect(s.doorbellDrafts.isEmpty && s.doorbellSetting(id).speakers.count == 1 && s.doorbellSetting("event.other").wallVolume == 6)
        let stored = Doorbell.settings(await ha.systemValue("hapulse:global")?["settings"]?["customization"]?["doorbells"])
        #expect(stored.first { $0.entityId == id }?.speakers == ["media_player.kitchen_speaker"])
        await s.stop()
    }

    /// Switched off, the doorbell is silent on the speakers as well; on again, they ring as before.
    @MainActor @Test func offSilencesTheSpeakers() async throws {
        let (s, ha, bell) = try await Self.start(managed: true)
        let id = bell.entityId, automation = DoorbellSpeakers.automationId(id), plan = Self.plan(id, ["media_player.kitchen_speaker"])
        s.setDoorbellSpeakers(plan)
        try await eventuallyMain("saved") { s.doorbellSpeakers[id] == .saved }
        s.setDoorbell(false, plan)
        #expect(!s.doorbellSetting(id).enabled)
        try await eventuallyMain("silent") { s.doorbellSpeakers[id] == .idle }
        #expect(await ha.automationConfigs[automation] == nil)
        #expect(!s.doorbellSetting(id).enabled && s.doorbellSetting(id).speakers == plan.speakers)
        s.setDoorbell(true, plan)
        try await eventuallyMain("rings again") { s.doorbellSpeakers[id] == .saved }
        #expect(await ha.automationConfigs[automation] != nil)
        #expect(s.doorbellSetting(id).enabled)
        await s.stop()
    }

    /// Off, but the automation is still there (an older version left it, or removing it failed): found and removed.
    @MainActor @Test func offWithALeftoverAutomation() async throws {
        let (s, ha, bell) = try await Self.start(managed: true)
        let id = bell.entityId, automation = DoorbellSpeakers.automationId(id), plan = Self.plan(id, ["media_player.kitchen_speaker"])
        s.setDoorbellSpeakers(plan)
        try await eventuallyMain("saved") { s.doorbellSpeakers[id] == .saved }
        #expect(await s.saveDoorbell(id) { $0.enabled = false })
        await s.checkDoorbellSpeakers(id)
        #expect(s.doorbellSpeakers[id] == .missing)
        await ha.setRestStatus("DELETE", 500)
        s.silenceDoorbell(plan)
        try await eventuallyMain("failed") { s.doorbellSpeakers[id] == .failed(.init(.offline, "HTTP 500")) }
        await ha.setRestStatus("DELETE", nil)
        s.silenceDoorbell(Self.plan(id, []))
        try await eventuallyMain("silent") { s.doorbellSpeakers[id] == .idle }
        #expect(await ha.automationConfigs[automation] == nil)
        #expect(!s.doorbellSetting(id).enabled)
        await s.checkDoorbellSpeakers(id)
        #expect(s.doorbellSpeakers[id] == .idle)
        await s.stop()
    }

    /// The same by the switch, as the UI test does it: the removal is refused once, the doorbell is off all the same.
    @MainActor @Test func offButTheRemovalIsRefused() async throws {
        let (s, ha, bell) = try await Self.start(managed: true)
        let id = bell.entityId, plan = Self.plan(id, ["media_player.kitchen_speaker"])
        s.setDoorbellSpeakers(plan)
        try await eventuallyMain("saved") { s.doorbellSpeakers[id] == .saved }
        await ha.refuseNextRemoval()
        s.setDoorbell(false, plan)
        try await eventuallyMain("failed") { s.doorbellSpeakers[id] == .failed(.init(.offline, "HTTP 500")) }
        #expect(!s.doorbellSetting(id).enabled)
        await s.checkDoorbellSpeakers(id)
        #expect(s.doorbellSpeakers[id] == .missing)
        s.silenceDoorbell(plan)
        try await eventuallyMain("silent") { s.doorbellSpeakers[id] == .idle }
        await s.stop()
    }

    /// An automation left behind is found although no speaker is chosen, and can be removed; no "saved" without one.
    @MainActor @Test func aLeftoverAutomationIsFound() async throws {
        let (s, ha, bell) = try await Self.start()
        let id = bell.entityId
        s.setDoorbellSpeakers(Self.plan(id, ["media_player.kitchen_speaker"]))
        try await eventuallyMain("saved") { s.doorbellSpeakers[id] == .saved }
        await ha.setRestStatus("DELETE", 500)
        s.setDoorbellSpeakers(Self.plan(id, []))
        try await eventuallyMain("failed") { s.doorbellSpeakers[id] == .failed(.init(.offline, "HTTP 500")) }
        await ha.setRestStatus("DELETE", nil)
        await s.checkDoorbellSpeakers(id)
        #expect(s.doorbellSpeakers[id] == .missing)
        s.setDoorbellSpeakers(Self.plan(id, []))
        try await eventuallyMain("gone") { s.doorbellSpeakers[id] == .idle }
        await s.checkDoorbellSpeakers(id)
        #expect(s.doorbellSpeakers[id] == .idle)
        await s.stop()
    }

    /// After signing out nothing goes to the home any more, whatever was still to do.
    @MainActor @Test func nothingIsSentAfterSigningOut() async throws {
        let (s, ha, bell) = try await Self.start()
        await s.close()
        let before = await ha.restCalls.count
        await s.checkDoorbellSpeakers(bell.entityId)
        s.setDoorbellSpeakers(Self.plan(bell.entityId, ["media_player.kitchen_speaker"]))
        try await Task.sleep(for: .milliseconds(200))
        #expect(await ha.restCalls.count == before)
    }

    /// Fields a newer HAPulse stores per doorbell survive a change made here.
    @Test func newerFieldsStay() {
        let raw: JSONValue = .array([.object(["entityId": "event.a", "later": "x"]), .object(["entityId": "event.b", "later": "y"])])
        let next = Doorbell.setting(raw, "event.a") { $0.enabled = false }
        #expect(next.array?.map { $0["later"]?.string } == ["x", "y"] && next.array?.first?["enabled"] == false)
    }

    @MainActor @Test func speakerProblems() async throws {
        let (s, ha, bell) = try await Self.start()
        let id = bell.entityId
        await ha.setRestStatus("GET", 403)
        s.setDoorbellSpeakers(Self.plan(id, ["media_player.kitchen_speaker"]))
        try await eventuallyMain("denied") { s.doorbellSpeakers[id] == .failed(.init(.denied)) }
        await ha.setRestStatus("GET", nil)
        await ha.setRestStatus("POST", 500)
        await s.checkDoorbellSpeakers(id)
        #expect(s.doorbellSpeakers[id] == .missing)
        s.setDoorbellSpeakers(Self.plan(id, ["media_player.kitchen_speaker"]))
        try await eventuallyMain("upload") { s.doorbellSpeakers[id] == .failed(.init(.upload, "HTTP 500 Refused in the demo.")) }
        #expect(await ha.automationConfigs.isEmpty)
        // "Einrichten" again, now it works
        await ha.setRestStatus("POST", nil)
        s.setDoorbellSpeakers(Self.plan(id, ["media_player.kitchen_speaker"]))
        try await eventuallyMain("saved") { s.doorbellSpeakers[id] == .saved }
        await s.stop()
    }

    @Test func theUpload() throws {
        let gong = try #require(DoorbellSpeakers.gong)
        #expect(gong.count > 10_000)
        let form = Multipart.body(field: ("media_content_id", "root"), file: ("file", "a.mp3", "audio/mpeg", Data([1, 2])), boundary: "b")
        #expect(form.type == "multipart/form-data; boundary=b")
        var want = Data("--b\r\nContent-Disposition: form-data; name=\"media_content_id\"\r\n\r\nroot\r\n--b\r\nContent-Disposition: form-data; name=\"file\"; filename=\"a.mp3\"\r\nContent-Type: audio/mpeg\r\n\r\n".utf8)
        want.append(contentsOf: [1, 2])
        want.append(Data("\r\n--b--\r\n".utf8))
        #expect(form.data == want)
    }

    @MainActor @Test func theDeviceKeepsItsMode() {
        let name = "test.device.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        defer { d.removePersistentDomain(forName: name) }
        #expect(!DeviceMode(defaults: d).wallDisplay)
        DeviceMode(defaults: d).wallDisplay = true
        #expect(DeviceMode(defaults: d).wallDisplay)
    }
}
