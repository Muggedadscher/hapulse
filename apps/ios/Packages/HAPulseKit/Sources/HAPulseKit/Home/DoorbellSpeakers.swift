import Foundation

/// The doorbell's gong on speakers, port of core `doorbellSpeakers.ts`: a Home Assistant automation per doorbell plays it
/// the moment the doorbell rings, also when no HAPulse is open. Which `media_player`s can play it, and the automation
/// itself; writing it is `HomeSession.setDoorbellSpeakers`.
public enum DoorbellSpeakers {
    /// `MediaPlayerEntityFeature.PLAY_MEDIA` and `.MEDIA_ANNOUNCE`.
    static let playMedia: Int64 = 512
    static let announce: Int64 = 1_048_576

    /// The gong in Home Assistant's local media: its folder, its file and the id to play it.
    public static let mediaRoot = "media-source://media_source/local/."
    public static let gongFile = "hapulse-klingel.mp3"
    public static let gongMediaId = "media-source://media_source/local/\(gongFile)"

    /// HAPulse's gong as a file, the same as the web's `sounds/klingel.mp3`.
    static var gong: Data? { Bundle.module.url(forResource: "klingel", withExtension: "mp3", subdirectory: "Data").flatMap { try? Data(contentsOf: $0) } }

    /// What keeps Home Assistant from playing the gong (texts `doorbell.settings.speakersProblem.*`).
    public enum Problem: String, Sendable { case denied, offline, invalid, upload }

    public struct Failure: Error, Equatable, Sendable {
        public var problem: Problem
        /// Home Assistant's own words, if any
        public var detail: String
        init(_ problem: Problem, _ detail: String = "") { self.problem = problem; self.detail = detail }
    }

    /// Whether Home Assistant has the automation of what is chosen.
    public enum Status: Equatable, Sendable { case idle, checking, saving, saved, missing, failed(Failure) }

    public struct Speaker: Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var area: String?
        /// The volume is known to be honoured (Sonos, Music Assistant); elsewhere the speaker plays at its own.
        public var exactVolume: Bool
        public var available: Bool
    }

    /// The speakers that can announce, by room, then name. Music Assistant's second entity of a speaker that its own
    /// integration has too (same unique id) is left out: the integration's own plays sooner. `chosen` ones that are gone
    /// follow, so they can be taken out.
    public static func find(_ entities: [HAEntity], _ registries: Registries?, chosen: [String] = [], locale: Locale = .current) -> [Speaker] {
        let reg = Dictionary(registries?.entities.map { ($0.entityId, $0) } ?? [], uniquingKeysWith: { _, b in b })
        let devices = Dictionary(registries?.devices.map { ($0.id, $0) } ?? [], uniquingKeysWith: { _, b in b })
        let areas = Dictionary(registries?.areas.map { ($0.areaId, $0.name) } ?? [], uniquingKeysWith: { _, b in b })
        let candidates = entities.filter { e in
            guard e.entityId.hasPrefix("media_player."), Doorbell.hasFeature(e, playMedia), Doorbell.hasFeature(e, announce) else { return false }
            let r = reg[e.entityId]
            return r?.disabledBy == nil && r?.hiddenBy == nil
        }
        let assistant = MusicAssistant.platform
        let own = Set(candidates.compactMap { e -> String? in
            guard let r = reg[e.entityId], let platform = r.platform, platform != assistant else { return nil }
            return r.uniqueId
        })
        let found = candidates.compactMap { e -> Speaker? in
            let r = reg[e.entityId]
            if r?.platform == assistant, let id = r?.uniqueId, own.contains(id) { return nil }
            let areaId = r?.areaId ?? r?.deviceId.flatMap { devices[$0] }?.areaId
            let name = (e.attributes["friendly_name"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return Speaker(id: e.entityId, name: name.isEmpty ? e.entityId : name, area: areaId.flatMap { areas[$0] },
                           exactVolume: r?.platform == "sonos" || r?.platform == assistant,
                           available: e.state != "unavailable" && e.state != "unknown")
        }.enumerated().sorted { a, b in
            var c = JSCompare.locale(a.element.area ?? "\u{ffff}", b.element.area ?? "\u{ffff}", locale)
            if c == .orderedSame { c = JSCompare.locale(a.element.name, b.element.name, locale) }
            return c == .orderedSame ? a.offset < b.offset : c == .orderedAscending
        }.map(\.element)
        let gone = chosen.filter { id in !found.contains { $0.id == id } }
        return found + gone.map { Speaker(id: $0, name: $0, area: nil, exactVolume: false, available: false) }
    }

    /// The automation's id in Home Assistant, fixed per doorbell.
    public static func automationId(_ doorbell: String) -> String {
        let words = doorbell.lowercased().unicodeScalars.split { !("a"..."z" ~= $0 || "0"..."9" ~= $0) }.map { String($0) }
        return "hapulse_klingel_" + words.joined(separator: "_")
    }

    /// What the automation is made of: `alias` and `description` in the app's language.
    public struct Plan: Equatable, Sendable {
        public var doorbell: String
        public var alias: String
        public var description: String
        public var speakers: [String]
        /// 0–100
        public var volume: Int
        /// also switches the doorbell on or off; nil leaves that as it is
        var enabled: Bool?
        /// nothing is to ring: no automation
        var silent: Bool { speakers.isEmpty || enabled == false }
        public init(doorbell: String, alias: String, description: String, speakers: [String], volume: Int) {
            self.doorbell = doorbell; self.alias = alias; self.description = description; self.speakers = speakers; self.volume = volume
        }
    }

    /// The automation: a ring plays the gong on every chosen speaker at once, one that fails does not stop the others.
    static func automation(_ p: Plan) -> JSONObject {
        let gone: JSONValue = ["unavailable", "unknown"]
        let trigger: JSONObject = Doorbell.domain(p.doorbell) == .binarySensor
            ? ["trigger": "state", "entity_id": .string(p.doorbell), "from": "off", "to": "on"]
            : ["trigger": "state", "entity_id": .string(p.doorbell), "not_from": gone, "not_to": gone]
        // Sonos reads extra.volume, Music Assistant extra.announce_volume, both 0–100; 0 would mean "as set"
        let volume = JSONValue.number(Double(min(100, max(1, p.volume))))
        let play = p.speakers.map { id -> JSONValue in
            .object([
                "action": "media_player.play_media", "target": .object(["entity_id": .string(id)]),
                "data": .object(["media_content_id": .string(gongMediaId), "media_content_type": "music", "announce": true,
                                 "extra": .object(["volume": volume, "announce_volume": volume])]),
                "continue_on_error": true,
            ])
        }
        return ["alias": .string(p.alias), "description": .string(p.description), "mode": "single", "max_exceeded": "silent",
                "triggers": .array([.object(trigger)]), "conditions": .array([]), "actions": .array([.object(["parallel": .array(play)])])]
    }

    /// The speakers and the volume of an automation in Home Assistant, nil when it is not HAPulse's.
    static func read(_ config: JSONValue?) -> (speakers: [String], volume: Int)? {
        guard let steps = config?["actions"]?.array?.first?["parallel"]?.array else { return nil }
        var volume = 0
        for s in steps {
            guard let v = s["data"]?["extra"]?["volume"] else { continue }
            let n = Doorbell.jsNumber(v)
            if n.isFinite, abs(n) < 1e6 { volume = Int((n + 0.5).rounded(.down)) } // Math.round
        }
        return (steps.compactMap { $0["target"]?["entity_id"]?.string }, volume)
    }
}
