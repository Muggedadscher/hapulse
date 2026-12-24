import Foundation

/// The direct line to Music Assistant (port of `maClient.ts`): Home Assistant shows the queue but cannot change its
/// order. It connects with the first question and again after a drop. The protocol: the server greets, `auth` with the
/// token (not through Home Assistant, which says itself who asks: `MusicApp`), then `{message_id, command, args}` and
/// an answer with the same id.
public actor MusicServer {
    public enum Failure: Error, Equatable, Sendable {
        /// no line, or it broke
        case unreachable
        /// Home Assistant runs none, or not for this user (`MusicApp`)
        case absent
        case tokenRefused
        /// the server said no: its error code (`notEditable` among them)
        case refused(Int)
        /// it may have been done all the same
        case noAnswer
    }

    /// Where a line opens.
    struct Door: Sendable {
        let url: URL
        var headers: [String: String] = [:]
        /// nil: the server knows already who asks
        var token: String?
    }

    /// The server's code for a title that plays, is lined up next or was played (`InvalidCommand`).
    static let notEditable = 12

    /// Which server a token belongs to (web `maOriginOf`); the same one with and without a written `http://`.
    static func origin(_ typed: String?) -> String? {
        let raw = (typed ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "^ws(s?)://", with: "http$1://", options: [.regularExpression, .caseInsensitive])
        let hasScheme = raw.range(of: "^https?://", options: [.regularExpression, .caseInsensitive]) != nil
        return SettingsSecrets.originOf(raw.isEmpty || hasScheme ? raw : "http://" + raw)
    }

    /// The address as typed → the server's base address; like the web, without a scheme it is `http://`. nil: unusable.
    public static func base(_ typed: String) -> String? {
        var raw = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        while raw.hasSuffix("/"), !raw.hasSuffix("://") { raw.removeLast() }
        if raw.range(of: "^[a-zA-Z][a-zA-Z0-9+.-]*://", options: .regularExpression) == nil { raw = "http://" + raw }
        guard var c = URLComponents(string: raw), let host = c.host, !host.isEmpty, c.user == nil, c.query == nil, c.fragment == nil else { return nil }
        switch c.scheme?.lowercased() {
        case "http", "ws": c.scheme = "http"
        case "https", "wss": c.scheme = "https"
        default: return nil
        }
        return c.string
    }

    /// asked anew for every line
    private let door: @Sendable () async throws -> Door
    private let transport: any HATransport
    private let timeout: Duration
    /// The server reports everything that happens in the house: without questions the line is closed after this long.
    private let idle: Duration
    private var resting: Task<Void, Never>?

    private var line: Task<any HASocket, any Error>?
    /// the socket of `line`, from the moment it is open; `ready`: signed in
    private var socket: (any HASocket)?
    private var ready = false
    /// the version the server greeted with
    private var greeting: String?
    /// Counts the lines: the end of an old one leaves the new one alone.
    private var round = 0
    /// Counts the calls of `close`.
    private var closed = 0
    private var pending: [String: CheckedContinuation<JSONValue, any Error>] = [:]
    /// what came of an answer that is sent in several parts
    private var parts: [String: [JSONValue]] = [:]
    private var asked = 0

    /// nil: the address is unusable.
    public init?(address: String, token: String, transport: any HATransport, timeout: Duration = .seconds(8)) {
        guard let base = Self.base(address), let url = URL(string: base.replacingOccurrences(of: "^http", with: "ws", options: .regularExpression) + "/ws")
        else { return nil }
        self.init(transport: transport, timeout: timeout) { Door(url: url, token: token) }
    }

    init(transport: any HATransport, timeout: Duration = .seconds(8), idle: Duration = .seconds(60), door: @escaping @Sendable () async throws -> Door) {
        self.door = door
        self.transport = transport
        self.timeout = timeout
        self.idle = idle
    }

    // MARK: questions

    /// The token is right and may read the queues.
    public func check() async throws { _ = try await read("player_queues/all", [:]) }

    /// The server's version, after the same check; nil: it does not say.
    public func version() async throws -> String? {
        try await check()
        return greeting
    }

    /// The first place of the queue, counted from 0, whose title can still be moved or removed: the player holds the
    /// one that plays and mostly the next one, too. nil: the server does not know the queue.
    public func firstEditable(_ queueId: String) async throws -> Int? {
        let q = try await read("player_queues/get", ["queue_id": .string(queueId)])
        guard q.object != nil else { return nil }
        func place(_ key: String) -> Int? { q[key]?.number.flatMap { Int(exactly: $0) } }
        // servers before 2.10 do not name the locked place
        let locked = q["last_locked_index"] != nil ? place("last_locked_index") : [place("current_index"), place("index_in_buffer")].compactMap(\.self).max()
        return (locked ?? -1) + 1
    }

    public func titles(_ queueId: String, limit: Int, offset: Int) async throws -> [MusicAssistant.QueueItem] {
        let rows = try await read("player_queues/items", ["queue_id": .string(queueId), "limit": .number(Double(limit)), "offset": .number(Double(offset))])
        return (rows.array ?? []).compactMap(Self.title)
    }

    /// Moves a title down (`by` > 0) or up. 0 does nothing: the server would take it for "to the front".
    public func move(_ queueId: String, _ itemId: String, by: Int) async throws {
        guard by != 0 else { return }
        _ = try await ask("player_queues/move_item", ["queue_id": .string(queueId), "queue_item_id": .string(itemId), "pos_shift": .number(Double(by))])
    }

    public func remove(_ queueId: String, _ itemId: String) async throws {
        _ = try await ask("player_queues/delete_item", ["queue_id": .string(queueId), "item_id_or_index": .string(itemId)])
    }

    /// Here a picture is an object; only one that the internet has can be loaded without the server's help.
    static func title(_ v: JSONValue) -> MusicAssistant.QueueItem? {
        func picture(_ p: JSONValue?) -> String? { p?["remotely_accessible"]?.bool == true ? p?["path"]?.string : nil }
        guard var item = MusicAssistant.queueItem(v), item.queueItemId != nil else { return nil }
        item.image = picture(v["image"]) ?? picture(v["media_item"]?["image"])
        return item
    }

    // MARK: the line

    /// Ends the line, also one that is still opening; the next question opens a new one.
    public func close() async {
        closed += 1
        await hangUp()
    }

    private func hangUp() async {
        let old = socket
        line = nil
        socket = nil
        ready = false
        round += 1
        failAll()
        await old?.close()
    }

    /// A question that changes nothing is asked again when the line it went over turns out to be dead.
    private func read(_ command: String, _ args: JSONObject) async throws -> JSONValue {
        let (hadLine, before, which) = (ready, closed, round)
        do { return try await ask(command, args) } catch Failure.unreachable where hadLine && before == closed {
            // sending can fail before the end of the line is noticed
            if which == round, ready { await hangUp() }
            return try await ask(command, args)
        }
    }

    private func ask(_ command: String, _ args: JSONObject) async throws -> JSONValue {
        asked += 1
        let id = "q\(asked)"
        resting?.cancel()
        defer { rest() }
        let socket = try await connected()
        let mine = round
        let text = try HAClient.encode(["message_id": .string(id), "command": .string(command), "args": .object(args)])
        let late = Task { [weak self, timeout] in
            try await Task.sleep(for: timeout)
            await self?.silent(id, mine)
        }
        defer { late.cancel() }
        return try await withCheckedThrowingContinuation { waiting in
            pending[id] = waiting
            Task { do { try await socket.send(text) } catch { await broken(id, mine) } }
        }
    }

    private func rest() {
        guard pending.isEmpty else { return }
        let last = asked
        resting = Task { [weak self, idle] in
            try? await Task.sleep(for: idle)
            if !Task.isCancelled { await self?.leave(last) }
        }
    }

    private func leave(_ last: Int) async { if last == asked { await hangUp() } }

    /// The line took no question: it is dead even if its end has not arrived yet, so a question asked again gets a new one.
    private func broken(_ id: String, _ which: Int) async {
        finish(id, .failure(Failure.unreachable))
        if which == round { await hangUp() }
    }

    /// No answer in time: the line is dead without anybody having said so, the next question gets a new one.
    private func silent(_ id: String, _ which: Int) async {
        finish(id, .failure(Failure.noAnswer))
        if which == round { await hangUp() }
    }

    private func connected() async throws -> any HASocket {
        if let line { return try await line.value }
        round += 1
        let mine = round
        let opening = Task { try await open(mine) }
        line = opening
        do { return try await opening.value } catch {
            if mine == round {
                line = nil
                socket = nil
            }
            throw error
        }
    }

    private func open(_ mine: Int) async throws -> any HASocket {
        let door: Door, socket: any HASocket
        do {
            door = try await self.door()
            guard mine == round else { throw Failure.unreachable }
            socket = try await transport.open(door.url, headers: door.headers)
        } catch { throw error as? Failure == .absent ? Failure.absent : .unreachable }
        guard mine == round else { // given up meanwhile: the token goes nowhere
            await socket.close()
            throw Failure.unreachable
        }
        self.socket = socket
        let late = Task { [timeout] in
            try await Task.sleep(for: timeout)
            await socket.close()
        }
        defer { late.cancel() }
        do { try await signIn(socket, door.token) } catch {
            await socket.close()
            throw error as? Failure ?? .unreachable
        }
        guard mine == round else {
            await socket.close()
            throw Failure.unreachable
        }
        ready = true
        Task { [weak self] in
            while let text = try? await socket.receive() {
                guard let self else { break }
                await self.handle(text)
            }
            await socket.close()
            await self?.ended(mine)
        }
        return socket
    }

    private func signIn(_ socket: any HASocket, _ token: String?) async throws {
        var greeted = false
        while true {
            let text = try await socket.receive()
            guard let m = try? HAClient.decode(text) else { continue }
            if let code = m["error_code"]?.number {
                // anything but the answer to `auth` has another reason (the server is not set up yet)
                throw m["message_id"]?.string == "auth" ? Failure.tokenRefused : .refused(Int(exactly: code) ?? 0)
            }
            if !greeted, m["server_version"] != nil || m["server_id"] != nil {
                greeting = m["server_version"]?.string
                guard let token else { return }
                greeted = true
                try await socket.send(HAClient.encode(["message_id": "auth", "command": "auth", "args": .object(["token": .string(token)])]))
            } else if greeted, m["message_id"]?.string == "auth" {
                return
            }
        }
    }

    private func handle(_ text: String) {
        guard let m = try? HAClient.decode(text), let id = m["message_id"]?.string, pending[id] != nil else { return }
        if let code = m["error_code"]?.number { return finish(id, .failure(Failure.refused(Int(exactly: code) ?? 0))) }
        if m["partial"]?.bool == true {
            parts[id, default: []] += m["result"]?.array ?? []
        } else if let before = parts[id] {
            finish(id, .success(.array(before + (m["result"]?.array ?? []))))
        } else {
            finish(id, .success(m["result"] ?? .null))
        }
    }

    private func finish(_ id: String, _ result: Result<JSONValue, any Error>) {
        parts[id] = nil
        pending.removeValue(forKey: id)?.resume(with: result)
    }

    private func ended(_ which: Int) {
        guard which == round else { return }
        line = nil
        socket = nil
        ready = false
        failAll()
    }

    private func failAll() { for id in Array(pending.keys) { finish(id, .failure(Failure.unreachable)) } }
}
