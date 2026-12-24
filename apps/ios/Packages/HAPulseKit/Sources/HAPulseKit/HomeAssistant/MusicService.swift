import Foundation

/// Music Assistant through Home Assistant's own services, as the web does it. The answers are only read; what changes
/// something is a `MusicCall`.
extension HomeSession {
    public var musicAssistant: MusicAssistant.Info? { MusicAssistant.find(registries) }

    public func musicSpeakers() -> [Music.Speaker] {
        Music.speakers(entities.entities, registries, rooms: rooms, hidden: Set(settings.hiddenEntities),
                       ownName: settings.ownName)
    }

    /// Carries out a call; a failure shows its notice and is thrown.
    public func music(_ call: MusicCall) async throws {
        try await self.call(call.domain, call.service, data: call.data, target: ["entity_id": .string(call.entityId)])
    }

    /// One page of the library.
    public func musicLibrary(_ info: MusicAssistant.Info, _ kind: MusicAssistant.Kind, favorite: Bool = false, search: String = "",
                             limit: Int = 36, offset: Int = 0) async throws -> MusicAssistant.Page {
        var data: [String: JSONValue] = ["config_entry_id": .string(info.configEntryId), "media_type": .string(kind.rawValue),
                                         "limit": .number(Double(limit)), "offset": .number(Double(offset))]
        if favorite { data["favorite"] = true }
        if !search.isEmpty { data["search"] = .string(search) }
        return MusicAssistant.page(try await musicAnswer("get_library", data), kind)
    }

    /// Searches everywhere Music Assistant can, all kinds at once (`limit` counts per kind).
    public func musicSearch(_ info: MusicAssistant.Info, _ name: String, limit: Int = 40) async throws -> [MusicAssistant.Kind: [MusicAssistant.Item]] {
        let answer = try await musicAnswer("search", [
            "config_entry_id": .string(info.configEntryId), "name": .string(name),
            "media_type": .array(MusicAssistant.Kind.allCases.map { .string($0.rawValue) }), "limit": .number(Double(limit)),
        ])
        return Dictionary(uniqueKeysWithValues: MusicAssistant.Kind.allCases.map { ($0, MusicAssistant.search(answer, $0)) })
    }

    /// The queue of a Music Assistant player, nil when it has none. With `titles` also that many titles from `offset`
    /// (counted from 0); Home Assistant before 2026.12 refuses that field and is asked again without it.
    public func musicQueue(_ playerId: String, titles: Int = 0, offset: Int = 0) async throws -> MusicAssistant.Queue? {
        let target: [String: JSONValue] = ["entity_id": .string(playerId)]
        do {
            let data: [String: JSONValue] = titles > 0 ? ["limit": .number(Double(titles)), "offset": .number(Double(offset))] : [:]
            return MusicAssistant.queue(try await musicAnswer("get_queue", data, target), playerId)
        } catch let e as HAError where HAError.refused(e) {
            if titles > 0, e.code == "invalid_format" { return try await musicQueue(playerId) }
            if e.code == "home_assistant_error" { return nil } // "no active queue"
            throw e
        }
    }

    /// The queue with up to `count` titles after the one that plays. Where that one stands is known only from the first
    /// answer, so this asks twice. An older Home Assistant gives at least the next title.
    public func musicUpNext(_ playerId: String, count: Int) async throws -> (queue: MusicAssistant.Queue, titles: [MusicAssistant.QueueItem])? {
        guard let queue = try await musicQueue(playerId) else { return nil }
        let at = queue.position ?? 0
        guard count > 0, queue.count > at else { return (queue, []) }
        let more = try await musicQueue(playerId, titles: count, offset: at)
        return (queue, more?.items ?? [queue.next].compactMap(\.self))
    }

    private func musicAnswer(_ service: String, _ data: [String: JSONValue], _ target: [String: JSONValue]? = nil) async throws -> JSONValue? {
        try await client.callService(MusicAssistant.platform, service, data: data, target: target, returnResponse: true)["response"]
    }
}
