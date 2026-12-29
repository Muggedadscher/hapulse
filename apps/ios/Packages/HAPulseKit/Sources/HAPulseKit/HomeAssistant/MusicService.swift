import Foundation

/// Music Assistant through Home Assistant's own services, as the web does it. The answers are only read; what changes
/// something is a `MusicCall`.
extension HomeSession {
    public var musicAssistant: MusicAssistant.Info? { MusicAssistant.find(registries) }

    public func musicSpeakers() -> [Music.Speaker] {
        Music.speakers(entities.domain("media_player"), registries, rooms: rooms, hidden: Set(settings.hiddenEntities),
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

/// Changing the queue: only over the direct line to Music Assistant (`MusicServer`). It needs no setting up where Music
/// Assistant runs as an app of Home Assistant (`MusicApp`); a saved address and token go first.
extension HomeSession {
    /// Address and token of a server of one's own are saved.
    public var hasOwnMusicServer: Bool { musicAccess != nil }

    private var musicAccess: (address: String, token: String)? {
        guard let address = settings.customization["maServerUrl"]?.string, MusicServer.base(address) != nil,
              let token = settings.customization["maToken"]?.string, !token.isEmpty else { return nil }
        return (address, token)
    }

    private func musicServer() throws -> MusicServer {
        let access = musicAccess
        if let line = musicLine {
            if line.address == access?.address, line.token == access?.token, !closed { return line.server }
            Task { await line.server.close() }
            musicLine = nil
        }
        guard !closed else { throw MusicServer.Failure.unreachable }
        let server: MusicServer
        if let access {
            guard let own = musicServer(access.address, access.token) else { throw MusicServer.Failure.unreachable }
            server = own
        } else {
            server = MusicServer(transport: client.transport) { [app = MusicApp(client)] in try await app.door() }
        }
        musicLine = (access?.address, access?.token, server)
        return server
    }

    /// How the app reaches Music Assistant.
    public enum MusicLink: Equatable, Sendable {
        /// `own`: with a saved address, else through Home Assistant
        case on(version: String?, own: Bool)
        /// Home Assistant does not run it, and there is no server of one's own
        case none
        case failed
    }

    /// Asks Music Assistant itself. "None" from a moment ago does not count: somebody may just have added it.
    public func musicLink() async -> MusicLink {
        if musicAccess == nil, let line = musicLine, line.address == nil, musicAbsent {
            musicLine = nil
            await line.server.close()
        }
        do {
            let server = try musicServer()
            let own = musicAccess != nil
            let version = try await server.version()
            musicAbsent = false
            return .on(version: version, own: own)
        } catch {
            musicAbsent = error as? MusicServer.Failure == .absent
            if musicAbsent { return .none }
            log.error("Music Assistant cannot be reached: \(error)")
            return .failed
        }
    }

    /// For the test of a connection that is not saved yet.
    public func musicServer(_ address: String, _ token: String) -> MusicServer? {
        MusicServer(address: address, token: token, transport: client.transport)
    }

    /// The first place, counted from 0, whose title can be moved or removed; nil: none, there is no line.
    public func musicFirstEditable(_ queueId: String) async -> Int? {
        do { return try await musicServer().firstEditable(queueId) } catch {
            musicAbsent = error as? MusicServer.Failure == .absent
            log.error("Music Assistant does not say what can be changed: \(error)")
            return nil
        }
    }

    /// Titles from the server itself, for a Home Assistant that does not list them.
    public func musicTitles(_ queueId: String, limit: Int, offset: Int) async throws -> [MusicAssistant.QueueItem] {
        do { return try await musicServer().titles(queueId, limit: limit, offset: offset) } catch {
            musicAbsent = error as? MusicServer.Failure == .absent
            throw error
        }
    }

    /// Moves a title of the queue; a failure shows its notice. Either way the queue is to be read again after it.
    public func musicMove(_ queueId: String, _ itemId: String, by: Int) async { await musicChange { try await $0.move(queueId, itemId, by: by) } }

    public func musicRemove(_ queueId: String, _ itemId: String) async { await musicChange { try await $0.remove(queueId, itemId) } }

    private func musicChange(_ change: (MusicServer) async throws -> Void) async {
        do { try await working { try await change(musicServer()) } } catch {
            musicAbsent = error as? MusicServer.Failure == .absent
            log.error("the queue was not changed: \(error)")
            notify(error as? MusicServer.Failure == .refused(MusicServer.notEditable) ? "glas.music.queue.locked" : "glas.music.queue.notChanged")
        }
    }
}
