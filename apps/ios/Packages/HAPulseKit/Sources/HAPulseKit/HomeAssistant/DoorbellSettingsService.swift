import Foundation

/// What an admin sets for the doorbells (web Settings → Klingel): the stored choice per doorbell
/// (`customization.doorbells`, for everybody), the doorbell's own chime (entities of Home Assistant), and the speakers
/// (an automation in Home Assistant, port of `doorbell/speakers.ts`). Nothing here plays a sound but `listenToChime`.
extension HomeSession {
    /// The stored choice for a doorbell, with what is being saved right now; the defaults without an entry.
    public func doorbellSetting(_ id: String) -> Doorbell.Setting {
        doorbellDrafts[id]?.setting ?? Doorbell.settings(settings.customization["doorbells"]).first { $0.entityId == id } ?? Doorbell.Setting(entityId: id)
    }

    /// Changes one doorbell's choice for everybody (admins). Shown at once, taken back when it could not be saved.
    @discardableResult
    public func saveDoorbell(_ id: String, _ change: @escaping @Sendable (inout Doorbell.Setting) -> Void) async -> Bool {
        await startSaving(id, change).value
    }

    /// The change is shown when this returns; the task tells whether Home Assistant has it.
    private func startSaving(_ id: String, _ change: @escaping @Sendable (inout Doorbell.Setting) -> Void) -> Task<Bool, Never> {
        guard !closed, canSaveSettings, isAdmin else {
            log.error("doorbell not saved: not allowed")
            return Task { false }
        }
        var shown = doorbellSetting(id)
        change(&shown)
        doorbellDrafts[id] = (shown, (doorbellDrafts[id]?.writes ?? 0) + 1)
        return Task {
            let saved = await working {
                await writeCustomization { c in c["doorbells"] = Doorbell.setting(c["doorbells"], id, change) }
            }
            // the shared document is shown again only after all writes to it: until then the draft stands in (`settleGlobal`)
            if let d = doorbellDrafts[id] { doorbellDrafts[id] = d.writes > 1 || (saved && globalWritePending) ? (d.setting, d.writes - 1) : nil }
            return saved
        }
    }

    // MARK: the chime

    /// The chime rings with the doorbell, or not. Off keeps its tone, on gives it back.
    public func setChime(_ on: Bool, _ chime: Doorbell.Chime, of id: String) async {
        let tone = Doorbell.chimeTone(entities[chime.toneEntity])
        guard on != (tone != nil) else { return }
        // the tone is kept first: switched off without it, only Reolink's default could come back
        if !on, let tone, tone != doorbellSetting(id).chimeTone, !(await saveDoorbell(id, { $0.chimeTone = tone })) { return }
        let option = on ? doorbellSetting(id).chimeTone ?? Doorbell.Chime.defaultTone : "off"
        _ = try? await call("select", "select_option", data: ["option": .string(option)], target: ["entity_id": .string(chime.toneEntity)])
    }

    public func setChimeVolume(_ value: Double, _ chime: Doorbell.Chime) async {
        guard let volume = chime.volumeEntity else { return }
        _ = try? await call("number", "set_value", data: ["value": .number(value)], target: ["entity_id": .string(volume)])
    }

    /// Plays the chime once, as it would ring: only on a press of its button.
    public func listenToChime(_ chime: Doorbell.Chime, of id: String) async {
        let tone = Doorbell.chimeTone(entities[chime.toneEntity]) ?? doorbellSetting(id).chimeTone ?? Doorbell.Chime.defaultTone
        _ = try? await call("reolink", "play_chime", data: ["device_id": .string(chime.deviceId), "ringtone": .string(tone)])
    }

    // MARK: the speakers

    /// Whether Home Assistant has the automation that is stored here: asked when the page opens. Without a speaker,
    /// and for a doorbell that is off, it must have none: one left behind (its removal failed) would go on ringing.
    public func checkDoorbellSpeakers(_ id: String) async {
        let want = doorbellSetting(id)
        guard isAdmin, speakerWrites[id] == nil else { return }
        let none = want.speakers.isEmpty || !want.enabled
        doorbellSpeakers[id] = none ? .idle : .checking
        let result: DoorbellSpeakers.Status
        do throws(DoorbellSpeakers.Failure) {
            let there = try await hasSpeakerAutomation(id) { now in
                Set(now.speakers) == Set(want.speakers) && now.volume == want.speakerVolume
            }
            result = none ? (there == nil ? .idle : .missing) : there == true ? .saved : .missing
        } catch { result = none ? .idle : .failed(error) }
        // a change meanwhile tells its own state
        let now = doorbellSetting(id)
        if speakerWrites[id] == nil, now.speakers == want.speakers, now.speakerVolume == want.speakerVolume, now.enabled == want.enabled { doorbellSpeakers[id] = result }
    }

    /// Switches a doorbell on or off for everybody. Off, its speakers fall silent too: their automation goes and comes
    /// back with the doorbell.
    public func setDoorbell(_ on: Bool, _ plan: DoorbellSpeakers.Plan) {
        guard !plan.speakers.isEmpty else {
            _ = startSaving(plan.doorbell) { $0.enabled = on }
            return
        }
        var p = plan
        p.enabled = on
        setDoorbellSpeakers(p)
    }

    /// Removes the automation left behind for a doorbell that is off, also when no speaker is chosen any more.
    public func silenceDoorbell(_ plan: DoorbellSpeakers.Plan) {
        var p = plan
        p.enabled = false
        setDoorbellSpeakers(p)
    }

    /// The speakers that play the gong and their volume: saved for everybody, then written to Home Assistant. Changes in
    /// a row go one after the other, only the last one is carried out. No speakers = the automation goes.
    public func setDoorbellSpeakers(_ plan: DoorbellSpeakers.Plan) {
        let id = plan.doorbell
        guard isAdmin else { return doorbellSpeakers[id] = .failed(.init(.denied)) }
        doorbellSpeakers[id] = .saving
        let first = speakerWrites[id] == nil
        speakerWrites[id] = plan
        doorbellSaves[id] = startSaving(id) {
            $0.speakers = plan.speakers
            $0.speakerVolume = plan.volume
            if let on = plan.enabled { $0.enabled = on }
        }
        guard first else { return }
        Task {
            await working {
                var result = DoorbellSpeakers.Status.idle
                while !closed {
                    guard let next = speakerWrites[id], let save = doorbellSaves[id] else { break }
                    // what is not stored is not set up either: Home Assistant would ring where HAPulse shows nothing
                    if await save.value {
                        guard doorbellSaves[id] == save else { continue }
                        do throws(DoorbellSpeakers.Failure) {
                            try await writeSpeakerAutomation(next)
                            result = next.silent ? .idle : .saved
                        } catch {
                            result = .failed(error)
                            // the page may be closed by then, and nobody expects a doorbell that is off to ring
                            if next.enabled == false { notify("energy.battery.notSaved") }
                        }
                    } else { result = .failed(.init(.offline)) }
                    // the newest choice, stored and carried out; the same one chosen again is stored anew
                    if doorbellSaves[id] == save { break }
                }
                speakerWrites[id] = nil
                doorbellSaves[id] = nil
                doorbellSpeakers[id] = result
            }
        }
    }

    /// nil: Home Assistant has no automation of this doorbell; else whether it is as wanted.
    private func hasSpeakerAutomation(_ id: String, _ wanted: ((speakers: [String], volume: Int)) -> Bool) async throws(DoorbellSpeakers.Failure) -> Bool? {
        let r = try await rest("GET", Self.automationPath(id))
        if r.status == 404 { return nil }
        guard (200..<300).contains(r.status) else { throw .init(.offline, "HTTP \(r.status)") }
        return DoorbellSpeakers.read(try? JSONDecoder().decode(JSONValue.self, from: r.body)).map(wanted) ?? false
    }

    /// The gong into Home Assistant's media, the automation checked, then saved. Each step looks first whether its part
    /// is there, so another press finishes what stopped halfway.
    private func writeSpeakerAutomation(_ p: DoorbellSpeakers.Plan) async throws(DoorbellSpeakers.Failure) {
        let path = Self.automationPath(p.doorbell)
        if p.silent {
            let r = try await rest("DELETE", path)
            // Home Assistant answers 400 "Resource not found" to an id it does not have
            guard (200..<300).contains(r.status) || r.status == 404 || (r.status == 400 && Self.words(r.body).contains("not found")) else {
                throw .init(.offline, "HTTP \(r.status)")
            }
            return
        }
        let probe = try await rest("GET", path)
        guard (200..<300).contains(probe.status) || probe.status == 404 else { throw .init(.offline, "HTTP \(probe.status)") }
        try await uploadGong()
        let config = DoorbellSpeakers.automation(p)
        try await validate(config)
        guard let body = try? JSONEncoder().encode(JSONValue.object(config)) else { throw .init(.invalid) }
        let r = try await rest("POST", path, type: "application/json", body: body)
        guard (200..<300).contains(r.status) else { throw .init(.invalid, "HTTP \(r.status) \(Self.words(r.body))".trimmingCharacters(in: .whitespaces)) }
    }

    private func uploadGong() async throws(DoorbellSpeakers.Failure) {
        do {
            let root = try await client.command(["type": "media_source/browse_media", "media_content_id": .string(DoorbellSpeakers.mediaRoot)])
            if root["children"]?.array?.contains(where: { $0["media_content_id"]?.string == DoorbellSpeakers.gongMediaId }) == true { return }
        } catch { throw Self.failure(error, .upload) }
        guard let gong = DoorbellSpeakers.gong else { throw .init(.upload) }
        let form = Multipart.body(field: ("media_content_id", DoorbellSpeakers.mediaRoot),
                                  file: ("file", DoorbellSpeakers.gongFile, "audio/mpeg", gong))
        let r = try await rest("POST", "api/media_source/local_source/upload", type: form.type, body: form.data)
        guard (200..<300).contains(r.status) else { throw .init(.upload, "HTTP \(r.status) \(Self.words(r.body))".trimmingCharacters(in: .whitespaces)) }
    }

    /// Home Assistant's own check of the automation's parts, so a refused one is never saved.
    private func validate(_ config: JSONObject) async throws(DoorbellSpeakers.Failure) {
        let answer: JSONValue
        do {
            answer = try await client.command(["type": "validate_config", "triggers": config["triggers"] ?? .null,
                                               "conditions": config["conditions"] ?? .null, "actions": config["actions"] ?? .null])
        } catch { throw Self.failure(error, .invalid) }
        if let bad = answer.object?.values.first(where: { $0["valid"]?.bool == false }) { throw .init(.invalid, bad["error"]?.string ?? "") }
    }

    private static func automationPath(_ doorbell: String) -> String { "api/config/automation/config/\(DoorbellSpeakers.automationId(doorbell))" }

    /// What an answer says, short enough for a line.
    private static func words(_ body: Data) -> String {
        let message = (try? JSONDecoder().decode(JSONValue.self, from: body))?["message"]?.string ?? String(decoding: body, as: UTF8.self)
        return String(message.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160))
    }

    private static func failure(_ error: any Error, _ problem: DoorbellSpeakers.Problem) -> DoorbellSpeakers.Failure {
        guard HAError.refused(error), let e = error as? HAError else { return .init(.offline) }
        return e.code == "unauthorized" ? .init(.denied) : .init(problem, e.message)
    }

    private func rest(_ method: String, _ path: String, type: String? = nil, body: Data? = nil) async throws(DoorbellSpeakers.Failure) -> (status: Int, body: Data) {
        let answer: (status: Int, body: Data)
        do {
            // signed out meanwhile: the token would be the next sign-in's, maybe of another home
            guard !closed else { throw HAError.notConnected }
            let token = try await client.accessToken()
            guard !closed else { throw HAError.notConnected }
            answer = try await rest.send(method, path, at: client.baseURL, token: token, type: type, body: body)
        } catch {
            log.error("doorbell speakers: \(method) got no answer: \(error)")
            throw .init(.offline)
        }
        if answer.status == 401 || answer.status == 403 { throw .init(.denied) }
        return answer
    }
}
