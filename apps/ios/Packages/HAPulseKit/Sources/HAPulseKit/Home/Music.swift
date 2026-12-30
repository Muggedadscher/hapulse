import Foundation

/// Music Assistant's answers (port of `musicAssistant.ts` in `@hapulse/core`; `Fixtures/music.json` comes from it).
public enum MusicAssistant {
    /// The kinds of the library, in the web's order.
    public enum Kind: String, CaseIterable, Sendable {
        case playlist, album, artist, track, radio

        /// its list in the answer of a search
        var bucket: String { self == .radio ? "radio" : rawValue + "s" }
    }

    public enum Enqueue: String, CaseIterable, Sendable {
        case play, next, add, replace
    }

    /// Found in the entity registry: the entry the library services ask for, and its players sorted by id.
    public struct Info: Equatable, Sendable {
        public var configEntryId: String
        public var playerIds: [String]
    }

    public static func find(_ registries: Registries?) -> Info? {
        let own = (registries?.entities ?? []).filter { $0.platform == platform && $0.entityId.hasPrefix("media_player.") }
        guard let entry = own.lazy.compactMap(\.configEntryId).first else { return nil }
        return Info(configEntryId: entry, playerIds: own.map(\.entityId).sorted())
    }

    static let platform = "music_assistant"

    /// An entry of the library, of a search or of the queue's medium.
    public struct Item: Equatable, Hashable, Sendable, Identifiable {
        /// as Home Assistant names it; may be a kind the app does not list (podcast)
        public var type: String
        public var uri: String
        public var name: String
        public var image: String?
        public var favorite = false
        public var version: String?
        /// the artists of an album or a track (the web shows them only in the search)
        public var subtitle: String?
        /// the album of a track (not in the web)
        public var album: String?
        public var id: String { uri }
    }

    public struct Page: Equatable, Sendable {
        public var items: [Item]
        public var limit: Int
        public var offset: Int
        public var type: String
    }

    static func item(_ v: JSONValue, _ fallback: Kind) -> Item? {
        guard let uri = v["uri"]?.string, let name = v["name"]?.string else { return nil }
        return Item(type: v["media_type"]?.string ?? fallback.rawValue, uri: uri, name: name, image: filled(v["image"]),
                    favorite: v["favorite"]?.bool == true, version: filled(v["version"]), subtitle: artists(v), album: filled(v["album"]?["name"]))
    }

    private static func filled(_ v: JSONValue?) -> String? { v?.string.flatMap { $0.isEmpty ? nil : $0 } }

    private static func artists(_ v: JSONValue) -> String? {
        let names = (v["artists"]?.array ?? []).compactMap { $0["name"]?.string }
        return names.isEmpty ? nil : names.joined(separator: ", ")
    }

    private static func int(_ v: JSONValue?) -> Int? { v?.number.flatMap { Int(exactly: $0.rounded()) } }

    /// The answer of `music_assistant.get_library`.
    public static func page(_ response: JSONValue?, _ kind: Kind) -> Page {
        let items = (response?["items"]?.array ?? []).compactMap { item($0, kind) }
        return Page(items: items, limit: int(response?["limit"]) ?? (response?.object == nil ? 0 : items.count),
                    offset: int(response?["offset"]) ?? 0, type: response?["media_type"]?.string ?? kind.rawValue)
    }

    /// One kind out of the answer of `music_assistant.search`.
    public static func search(_ response: JSONValue?, _ kind: Kind) -> [Item] {
        (response?[kind.bucket]?.array ?? []).compactMap { item($0, kind) }
    }

    /// A title of the queue.
    public struct QueueItem: Equatable, Sendable {
        /// nil in the short answer of an older Home Assistant
        public var queueItemId: String?
        public var name: String
        public var artist: String?
        public var image: String?
        public var seconds: Double?
    }

    public enum Repeat: String, Sendable {
        case off, all, one

        /// what the button sets next
        public var next: Repeat {
            switch self {
            case .off: .all
            case .all: .one
            case .one: .off
            }
        }
    }

    public struct Queue: Equatable, Sendable {
        public var queueId: String?
        public var count: Int
        public var shuffle: Bool
        public var repeats: Repeat
        /// counted from 1
        public var position: Int?
        public var current: QueueItem?
        public var next: QueueItem?
        /// The titles asked for with `limit` (Home Assistant 2026.12 and later); nil: not asked or not offered.
        public var items: [QueueItem]?
    }

    static func queueItem(_ v: JSONValue?) -> QueueItem? {
        guard let v, v.object != nil else { return nil }
        let media = v["media_item"]
        guard let name = v["name"]?.string ?? media?["name"]?.string else { return nil }
        return QueueItem(queueItemId: filled(v["queue_item_id"]), name: name, artist: media.flatMap(artists),
                         image: filled(media?["image"]) ?? filled(v["image"]), seconds: v["duration"]?.number)
    }

    /// The answer of `music_assistant.get_queue`, which is keyed by the player's entity id.
    public static func queue(_ response: JSONValue?, _ entityId: String) -> Queue? {
        guard let q = response?[entityId], q.object != nil else { return nil }
        return Queue(queueId: q["queue_id"]?.string, count: int(q["items"]) ?? 0, shuffle: q["shuffle_enabled"]?.bool == true,
                     repeats: q["repeat_mode"]?.string.flatMap(Repeat.init) ?? .off, position: int(q["current_index"]).map { $0 + 1 },
                     current: queueItem(q["current_item"]), next: queueItem(q["next_item"]),
                     items: q["queue_items"]?.array.map { $0.compactMap { queueItem($0) } })
    }
}

/// The page's speakers and what the head shows (web `pages/Music.tsx`, `NowPlayingCard`, `ZonesCard`). Unlike the web, a
/// speaker that Home Assistant knows twice, through its own integration and through Music Assistant, is one.
public enum Music {
    /// `count` players in rows of at most `most`, as even as they go, the fuller rows first.
    public static func evenRows(_ count: Int, most: Int) -> [Range<Int>] {
        guard count > 0 else { return [] }
        let rows = (count + max(1, most) - 1) / max(1, most)
        var at = 0
        return (0..<rows).map { r in
            let n = count / rows + (r < count % rows ? 1 : 0)
            defer { at += n }
            return at..<(at + n)
        }
    }

    /// Bits of `supported_features` of a media player.
    public struct Features: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let seek = Features(rawValue: 2)
        public static let volume = Features(rawValue: 4)
        public static let mute = Features(rawValue: 8)
        public static let previous = Features(rawValue: 16)
        public static let next = Features(rawValue: 32)
        public static let source = Features(rawValue: 2048)
        public static let shuffle = Features(rawValue: 32768)
        public static let repeats = Features(rawValue: 262_144)
        public static let grouping = Features(rawValue: 524_288)
    }

    /// One entity of a speaker.
    public struct Member: Equatable, Sendable {
        public var entity: HAEntity
        public var platform: String?
        /// hidden in the settings
        public var hidden: Bool

        public var id: String { entity.entityId }
        public var isAssistant: Bool { platform == MusicAssistant.platform }
        public var features: Features { Features(rawValue: entity.attributes["supported_features"]?.number.flatMap { Int(exactly: $0) } ?? 0) }
        public var available: Bool { entity.state != "unavailable" }

        /// The television's sound through the speaker (Sonos and Music Assistant name it "TV"), not music.
        public var isTV: Bool {
            entity.attributes["source"]?.string == "TV" || entity.attributes["app_id"]?.string == "tv"
        }

        fileprivate var rank: Int {
            switch entity.state {
            case "playing": 5
            case "buffering": 4
            case "paused": 3
            case "unavailable": 0
            case "off", "standby", "unknown": 1
            default: 2 // idle, on
            }
        }
    }

    public struct Speaker: Equatable, Sendable, Identifiable {
        /// Music Assistant's first, then by id.
        public var members: [Member]
        public var roomId: String?
        /// the user's own name for it (settings)
        public var ownName: String?

        /// stays the same whatever plays
        public var id: String { members[0].id }
        public var name: String { ownName ?? (shown.first ?? members[0]).entity.friendlyName ?? id }
        /// hidden in the settings altogether
        public var hidden: Bool { shown.isEmpty }
        private var shown: [Member] { members.filter { !$0.hidden } }

        /// The entity whose state counts and which gets the commands: the one that plays (a Sonos with its own
        /// favourite plays without Music Assistant), Music Assistant's when both say the same.
        public var lead: Member {
            let from = shown.isEmpty ? members : shown
            return from.dropFirst().reduce(from[0]) { $1.rank > $0.rank ? $1 : $0 }
        }

        /// Where the library plays, also when hidden: people hide the second entity to tidy up (web `useMAPlayerTarget`).
        public var assistant: Member? { members.first(where: \.isAssistant) }

        public var available: Bool { lead.available }
        public var isPlaying: Bool { lead.entity.state == "playing" }
        public var isPaused: Bool { lead.entity.state == "paused" }
        /// between two titles, or before the first sound
        public var isLoading: Bool { lead.entity.state == "buffering" }
        public var isTV: Bool { lead.isTV }

        /// For its symbol: a television, or a speaker that plays its sound. Music Assistant calls every player a
        /// speaker, so the name counts too ("Fernseher Schlafzimmer", "Wohnzimmer TV").
        public var isTelevision: Bool {
            if isTV || members.contains(where: { $0.entity.attributes["device_class"]?.string == "tv" }) { return true }
            let words = name.lowercased().split { !$0.isLetter }
            return words.contains { $0 == "tv" || $0.hasPrefix("fernseh") || $0.hasPrefix("televis") || $0.hasPrefix("télévis") }
        }

        public var title: String? { text("media_title") }
        public var artist: String? { text("media_artist") }
        public var album: String? { text("media_album_name") }
        private func text(_ key: String) -> String? { lead.entity.attributes[key]?.string.flatMap { $0.isEmpty ? nil : $0 } }

        public var canVolume: Bool { lead.features.contains(.volume) }
        public var canMute: Bool { lead.features.contains(.mute) }
        /// 0…1 as reported, also while muted
        public var level: Double { lead.entity.attributes["volume_level"]?.number ?? 0 }
        public var muted: Bool { lead.entity.attributes["is_volume_muted"]?.bool ?? false }
        /// what the slider shows
        public var volume: Double { muted ? 0 : level }
        public var shuffle: Bool { lead.entity.attributes["shuffle"]?.bool ?? false }
        public var repeats: MusicAssistant.Repeat { lead.entity.attributes["repeat"]?.string.flatMap(MusicAssistant.Repeat.init) ?? .off }

        /// The sources of all its entities, each name once and at the entity that offers it itself: a Sonos keeps its
        /// favourites beside Music Assistant's queue.
        public var sources: [Source] {
            var out: [Source] = []
            for m in members.filter({ !$0.isAssistant }) + members.filter(\.isAssistant) where m.available && m.features.contains(.source) {
                for name in m.entity.attributes["source_list"]?.array?.compactMap(\.string) ?? [] where !out.contains(where: { $0.name == name }) {
                    out.append(Source(name: name, entityId: m.id))
                }
            }
            return out
        }

        public var source: String? { text("source") }
        /// something to choose: another source than the one that plays
        public var offersSource: Bool { sources.contains { $0.name != source } }
    }

    public struct Source: Equatable, Sendable {
        public var name: String
        public var entityId: String
    }

    /// All media players as speakers, hidden ones included. Two entities are one speaker when Music Assistant's carries
    /// the same `unique_id` as the other's: it takes over the id of the integration it plays through.
    public static func speakers(_ entities: [String: HAEntity], _ registries: Registries?, rooms: [Room], hidden: Set<String>,
                                ownName: @escaping (String) -> String? = { _ in nil }) -> [Speaker] {
        var entries: [String: EntityEntry] = [:]
        for e in registries?.entities ?? [] where e.entityId.hasPrefix("media_player.") { entries[e.entityId] = e }
        let ids = entities.keys.filter { $0.hasPrefix("media_player.") }.sorted()
        func member(_ id: String) -> Member {
            Member(entity: entities[id]!, platform: entries[id]?.platform, hidden: hidden.contains(id))
        }
        var twin: [String: String] = [:] // unique id → Music Assistant's entity
        for id in ids where entries[id]?.platform == MusicAssistant.platform {
            if let u = entries[id]?.uniqueId, !u.isEmpty, twin[u] == nil { twin[u] = id }
        }
        var groups: [String: [Member]] = [:]
        for id in ids {
            let e = entries[id]
            let first = e?.platform == MusicAssistant.platform ? id : e?.uniqueId.flatMap { twin[$0] } ?? id
            groups[first, default: []].append(member(id))
        }
        var roomOf: [String: Int] = [:]
        for (i, r) in rooms.enumerated() { for id in r.domains["media_player"] ?? [] where roomOf[id] == nil { roomOf[id] = i } }
        return groups.map { first, members in
            let sorted = members.filter { $0.id == first } + members.filter { $0.id != first }
            return Speaker(members: sorted, roomId: sorted.lazy.compactMap { roomOf[$0.id] }.first.map { rooms[$0].id },
                           ownName: (sorted.filter { !$0.hidden } + sorted).lazy.compactMap { ownName($0.id) }.first)
        }.sorted { ($0.name.lowercased(), $0.id) < ($1.name.lowercased(), $1.id) }
    }

    /// The order of the list: what plays, what is paused, the rest.
    public static func ordered(_ speakers: [Speaker]) -> [Speaker] {
        func place(_ s: Speaker) -> Int { s.isPlaying ? 0 : s.isPaused ? 1 : 2 }
        return speakers.enumerated().sorted { (place($0.element), $0.offset) < (place($1.element), $1.offset) }.map(\.element)
    }

    /// Whom the head shows: the chosen one, else music that plays, then the television's sound, then what is paused, then
    /// the one used last, then the first that answers. The web takes the first that plays, whatever it is.
    public static func head(_ speakers: [Speaker], chosen: String?, remembered: String? = nil) -> Speaker? {
        func known(_ id: String?) -> Speaker? { id.flatMap { id in speakers.first { s in s.members.contains { $0.id == id } } } }
        if let s = known(chosen) { return s }
        return speakers.first { ($0.isPlaying || $0.isLoading) && !$0.isTV } ?? speakers.first(where: \.isPlaying)
            ?? speakers.first(where: \.isPaused) ?? known(remembered).flatMap { $0.available ? $0 : nil }
            ?? speakers.first(where: \.available) ?? speakers.first
    }

    /// Where the library plays: the remembered player while it answers, else one that plays, else the first.
    public static func target(_ speakers: [Speaker], remembered: String?) -> Speaker? {
        let able = speakers.filter { $0.assistant != nil }.sorted { $0.assistant!.id < $1.assistant!.id }
        let up = able.filter { $0.assistant!.available }
        let from = up.isEmpty ? able : up
        return from.first { $0.assistant!.id == remembered } ?? from.first { $0.assistant!.entity.state == "playing" } ?? from.first
    }

    // MARK: rooms

    /// A room with its speakers and one volume for all that play there (web `getZoneState`).
    public struct Zone: Equatable, Sendable, Identifiable {
        public var roomId: String
        /// those that answer, in the order of `ordered`
        public var speakers: [Speaker]
        public var id: String { roomId }
        public var playing: [Speaker] { speakers.filter(\.isPlaying) }
        /// the playing ones whose volume can be set
        public var audible: [Speaker] { playing.filter(\.canVolume) }
        /// the audible ones that can be muted
        public var mutable: [Speaker] { audible.filter(\.canMute) }
        public var muted: Bool { !mutable.isEmpty && mutable.allSatisfy(\.muted) }
        /// the audible ones that sound; all of them while the whole room is muted
        public var sounding: [Speaker] { muted ? audible : audible.filter { !$0.muted } }
        /// their average as reported, also while muted
        var level: Double { sounding.isEmpty ? 0 : sounding.reduce(0) { $0 + $1.level } / Double(sounding.count) }
        public var volume: Double { muted ? 0 : level }
        /// the title when all that play and name one play the same; nil: say how many play
        public var title: String? {
            let titles = Set(playing.compactMap(\.title))
            return titles.count == 1 ? titles.first : nil
        }
    }

    /// The rooms with a speaker that answers, in the rooms' order.
    public static func zones(_ speakers: [Speaker], rooms: [Room]) -> [Zone] {
        let up = ordered(speakers.filter(\.available))
        return rooms.compactMap { r in
            let own = up.filter { $0.roomId == r.id }
            return own.isEmpty ? nil : Zone(roomId: r.id, speakers: own)
        }
    }

    // MARK: groups

    /// A speaker that can play along with another one, through the entity of the same integration.
    public struct Companion: Equatable, Sendable, Identifiable {
        public var speaker: Speaker
        public var entityId: String
        public var joined: Bool
        public var id: String { entityId }
    }

    /// Who can play together with `speaker` (web `SpeakerGroupMenu`): what answers, groups and belongs to the integration
    /// of the entity that plays. Hidden ones too: hiding tidies the page, the speaker still exists.
    public static func companions(_ speaker: Speaker, _ all: [Speaker]) -> [Companion] {
        let lead = speaker.lead
        guard lead.features.contains(.grouping) else { return [] }
        let joined = Set(groupMembers(lead))
        return all.filter { $0.id != speaker.id }.compactMap { other in
            let m = other.members.first {
                $0.available && $0.features.contains(.grouping) && (lead.platform == nil || $0.platform == nil || $0.platform == lead.platform)
            }
            return m.map { Companion(speaker: other, entityId: $0.id, joined: joined.contains($0.id)) }
        }
    }

    /// The entity that leads the group `speaker` plays in, its own without a group. Both integrations name the leader
    /// first; a player that only follows cannot take others in.
    public static func leader(_ speaker: Speaker) -> String {
        let lead = speaker.lead
        let group = groupMembers(lead)
        return group.count > 1 && group.contains(lead.id) ? group[0] : lead.id
    }

    static func groupMembers(_ m: Member) -> [String] { strings(m.entity.attributes["group_members"]) }
    static func strings(_ v: JSONValue?) -> [String] { v?.array?.compactMap(\.string) ?? [] }

    // MARK: time

    /// Seconds played: the last report plus the time since, while it plays; never past the end.
    public static func position(_ e: HAEntity, now: Date) -> Double {
        guard let at = e.attributes["media_position"]?.number else { return 0 }
        var p = at
        if e.state == "playing", let since = e.attributes["media_position_updated_at"]?.string.flatMap(date) {
            p += now.timeIntervalSince(since)
        }
        let length = e.attributes["media_duration"]?.number ?? 0
        return min(p, length)
    }

    /// Home Assistant writes microseconds; more than three digits are not certain to be read.
    static func date(_ s: String) -> Date? {
        guard let dot = s.firstIndex(of: ".") else { return ISO8601.parse(s) }
        let digits = s[s.index(after: dot)...].prefix { $0.isNumber }
        let rest = s[digits.endIndex...]
        return ISO8601.parse(s[..<dot] + "." + (digits + "000").prefix(3) + rest)
    }

    /// `3:07`, `1:02:09`
    public static func time(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let s = Int(seconds)
        func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
        return s >= 3600 ? "\(s / 3600):\(two(s % 3600 / 60)):\(two(s % 60))" : "\(s / 60):\(two(s % 60))"
    }

    /// `−1:08`
    public static func remaining(_ position: Double, of length: Double) -> String { "−" + time(max(0, length - position)) }
}
