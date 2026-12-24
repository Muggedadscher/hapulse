import Foundation

/// A service call of the music page. Every change the page makes in Home Assistant is made here and nowhere else.
public struct MusicCall: Equatable, Sendable {
    public var domain: String
    public var service: String
    public var data: [String: JSONValue]
    public var entityId: String

    init(_ service: String, _ entityId: String, _ data: [String: JSONValue] = [:], domain: String = "media_player") {
        self.domain = domain
        self.service = service
        self.data = data
        self.entityId = entityId
    }

    /// volume or mute: a newer one replaces what an older one still had to send
    public var isSound: Bool { service == "volume_set" || service == "volume_mute" }

    // MARK: the player

    public static func playPause(_ s: Music.Speaker) -> MusicCall { MusicCall(s.isPlaying ? "media_pause" : "media_play", s.lead.id) }
    public static func previous(_ s: Music.Speaker) -> MusicCall { MusicCall("media_previous_track", s.lead.id) }
    public static func next(_ s: Music.Speaker) -> MusicCall { MusicCall("media_next_track", s.lead.id) }
    public static func seek(_ s: Music.Speaker, to seconds: Double) -> MusicCall {
        MusicCall("media_seek", s.lead.id, ["seek_position": .number(max(0, seconds))])
    }
    public static func toggleShuffle(_ s: Music.Speaker) -> MusicCall { MusicCall("shuffle_set", s.lead.id, ["shuffle": .bool(!s.shuffle)]) }
    public static func nextRepeat(_ s: Music.Speaker) -> MusicCall { MusicCall("repeat_set", s.lead.id, ["repeat": .string(s.repeats.next.rawValue)]) }
    public static func select(_ source: Music.Source) -> MusicCall { MusicCall("select_source", source.entityId, ["source": .string(source.name)]) }

    // MARK: volume

    /// `volume`: 0…1. Once per speaker, also when Home Assistant knows it twice.
    public static func volume(_ s: Music.Speaker, _ volume: Double) -> MusicCall? {
        guard s.canVolume, volume.isFinite else { return nil }
        return MusicCall("volume_set", s.lead.id, ["volume_level": .number(min(1, max(0, volume)))])
    }
    public static func toggleMute(_ s: Music.Speaker) -> MusicCall { mute(s, !s.muted) }
    private static func mute(_ s: Music.Speaker, _ on: Bool) -> MusicCall { MusicCall("volume_mute", s.lead.id, ["is_volume_muted": .bool(on)]) }

    /// A new volume for the room: every speaker keeps its place among the others, quieter ones stay quieter (as Apple's
    /// AirPlay does). The web sets all to the same, which can make a quiet one suddenly loud.
    public static func volume(_ z: Music.Zone, _ volume: Double) -> [MusicCall] {
        guard volume.isFinite else { return [] }
        let to = min(1, max(0, volume)), from = z.level
        return z.sounding.compactMap { s in
            Self.volume(s, to <= from ? (from > 0 ? s.level * to / from : 0) : s.level + (1 - s.level) * (to - from) / (1 - from))
        }
    }
    public static func toggleMute(_ z: Music.Zone) -> [MusicCall] { z.mutable.map { mute($0, !z.muted) } }

    /// What moving a volume line does: the new volume, and a muted speaker sounds again (as on an iPhone), after the
    /// volume, so that it never comes back at the old loudness. The web leaves it muted.
    public static func turn(_ s: Music.Speaker, to volume: Double) -> [MusicCall] {
        guard let set = Self.volume(s, volume) else { return [] }
        return s.muted && s.canMute && volume > 0 ? [set, mute(s, false)] : [set]
    }
    /// The room sounds again when all of it was muted; a single muted speaker stays muted and is left alone.
    public static func turn(_ z: Music.Zone, to volume: Double) -> [MusicCall] {
        let set = Self.volume(z, volume)
        return z.muted && volume > 0 ? set + z.mutable.map { mute($0, false) } : set
    }

    /// The calls of one tap as one row per player: the players do not wait for each other, and what one refuses ends only
    /// its own row (no unmuting when the volume before it failed).
    public static func rows(_ calls: [MusicCall]) -> [[MusicCall]] {
        var rows: [[MusicCall]] = []
        for call in calls {
            if let i = rows.firstIndex(where: { $0[0].entityId == call.entityId }) { rows[i].append(call) } else { rows.append([call]) }
        }
        return rows
    }

    // MARK: groups and queue

    /// Lets `companion` play along with `leader`, or takes it out again.
    public static func toggle(_ companion: Music.Companion, with leader: Music.Speaker) -> MusicCall {
        companion.joined ? MusicCall("unjoin", companion.entityId)
            : MusicCall("join", Music.leader(leader), ["group_members": .array([.string(companion.entityId)])])
    }

    /// Moves the queue, which goes on there as it was here, playing or paused (the web always plays); nil when one of the two is not Music Assistant's or both are the same.
    public static func move(_ from: Music.Speaker, to: Music.Speaker) -> MusicCall? {
        guard let a = from.assistant, let b = to.assistant, a.id != b.id else { return nil }
        return MusicCall("transfer_queue", b.id, ["source_player": .string(a.id), "auto_play": .bool(from.isPlaying)], domain: MusicAssistant.platform)
    }

    public static func play(_ item: MusicAssistant.Item, on s: Music.Speaker, _ how: MusicAssistant.Enqueue = .play) -> MusicCall? {
        guard let player = s.assistant else { return nil }
        return MusicCall("play_media", player.id, ["media_id": .string(item.uri), "media_type": .string(item.type), "enqueue": .string(how.rawValue)],
                         domain: MusicAssistant.platform)
    }
}
