import Foundation

/// The notification service over HTTP. Every call carries a fresh Home Assistant access token, which goes to HAPulse's own
/// address only (`HARest` follows no redirect).
public struct PushHTTP: PushService {
    /// Where the service answers below HAPulse's address.
    public static func base(origin: String) -> URL? { URL(string: origin + "/push/api/") }

    public let base: URL
    private let rest: any HARest
    private let token: @Sendable () async throws -> String

    public init(base: URL, rest: any HARest = URLSessionRest(), token: @escaping @Sendable () async throws -> String) {
        self.base = base
        self.rest = rest
        self.token = token
    }

    /// The answer's object, `.null` for an empty one (204).
    @discardableResult
    private func call(_ method: String, _ path: String, _ body: JSONObject? = nil) async throws -> JSONValue {
        let auth: String
        do { auth = try await token() } catch { throw Push.Problem.signedOut }
        let data = try body.map { try JSONEncoder().encode(JSONValue.object($0)) }
        let answer: (status: Int, body: Data)
        do {
            answer = try await rest.send(method, path, at: base, token: auth, type: data == nil ? nil : "application/json", body: data)
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw Push.Problem.failed
        }
        let json = try? JSONDecoder().decode(JSONValue.self, from: answer.body)
        switch answer.status {
        case 204: return .null
        case 200..<300:
            // a server without the service answers with HAPulse's own page
            guard let json, json.object != nil else { throw Push.Problem.absent }
            return json
        case 401: throw Push.Problem.signedOut
        case 404, 405:
            // the service says what it misses, the web server only that there is nothing
            guard let code = json?["error"]?.string else { throw Push.Problem.absent }
            throw code == "over" ? Push.Problem.over : Push.Problem.failed
        default: throw Push.Problem.failed
        }
    }

    public func mine() async throws -> Push.Mine {
        guard let mine = Push.Mine(try await call("GET", "me")) else { throw Push.Problem.failed }
        return mine
    }

    public func save(_ changes: JSONObject) async throws -> Push.Prefs {
        Push.Prefs(try await call("PUT", "prefs", changes)["prefs"])
    }

    public func register(_ device: Push.Registration) async throws { try await call("PUT", "device", device.json) }

    public func forget(device id: String) async throws { try await call("DELETE", "device", ["id": .string(id)]) }

    public func test(device id: String) async throws -> Push.TestResult {
        let r = try await call("POST", "test", ["id": .string(id)])
        if r["ok"]?.bool == true { return .ok }
        return r["reason"]?.string.flatMap(Push.TestResult.init(rawValue:)) ?? .failed
    }

    public func live(device id: String, start token: String) async throws {
        try await call("PUT", "live", ["id": .string(id), "start": .string(token)])
    }

    public func live(device id: String, card: String, token: String) async throws {
        try await call("PUT", "live", ["id": .string(id), "card": .string(card), "token": .string(token)])
    }

    public func take(note id: String) async throws { try await call("POST", "action", ["action": "take", "note": .string(id)]) }

    public func read(messages ids: [String]) async throws { try await call("PUT", "message", ["read": .array(ids.map(JSONValue.string))]) }

    public func delete(message id: String) async throws { try await call("DELETE", "message", ["id": .string(id)]) }

    public func quietRainToday() async throws { try await call("POST", "action", ["action": "rain-off-today"]) }

    public func overview() async throws -> Push.Overview {
        guard let o = Push.Overview(try await call("GET", "admin")) else { throw Push.Problem.failed }
        return o
    }
}
