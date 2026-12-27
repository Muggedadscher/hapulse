import Foundation

extension Assistant {
    /// Where the assistant service answers: the address entered on this device, else the one an admin's browser noted
    /// in the admin settings (`customization.hapulseUrl`). Only http(s) origins; nil without one. An `http://` address
    /// from the admin settings counts only when Home Assistant is reached over http as well (`httpAllowed`): the token
    /// then travels unencrypted anyway, while an https sign-in must not send it in the clear to a LAN address that, on
    /// another network, may be someone else. An address typed on the device is the person's own choice.
    public static func base(override: String?, fromSettings: String?, httpAllowed: Bool = true) -> URL? {
        HAPulseOrigin.find(override: override, fromSettings: fromSettings, httpAllowed: httpAllowed).flatMap { URL(string: $0 + "/assistant/api/") }
    }
}

/// HAPulse's own address, behind which its services answer (the assistant, the notifications).
public enum HAPulseOrigin {
    /// The rules of `Assistant.base`, without a path: "https://haus.example.org".
    public static func find(override: String?, fromSettings: String?, httpAllowed: Bool = true) -> String? {
        for (candidate, typed) in [(override, true), (fromSettings, false)] {
            let raw = (candidate ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !typed, !httpAllowed, raw.range(of: "^http://", options: [.regularExpression, .caseInsensitive]) != nil { continue }
            // another scheme is not a HAPulse address (`originOf` would read "ftp://x" as the host "ftp")
            if raw.contains("://"), raw.range(of: "^https?://", options: [.regularExpression, .caseInsensitive]) == nil { continue }
            if let origin = SettingsSecrets.originOf(raw) { return origin }
        }
        return nil
    }
}

#if canImport(Darwin)
/// The assistant service over HTTP (web `assistant/client.ts`). Every call carries a fresh Home Assistant access token;
/// the token goes to this origin only: a redirect is not followed.
public final class AssistantHTTP: AssistantService, Sendable {
    public let base: URL
    private let token: @Sendable () async throws -> String
    private let session: URLSession

    /// Refuses every redirect: the token goes to `base` only.
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }

    public init(base: URL, token: @escaping @Sendable () async throws -> String) {
        self.base = base
        self.token = token
        let c = URLSessionConfiguration.ephemeral
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.httpShouldSetCookies = false
        c.timeoutIntervalForRequest = 300 // an answer may think a while between two events
        session = URLSession(configuration: c, delegate: NoRedirects(), delegateQueue: nil)
    }

    /// Ends the session once its calls are done (a session lives until it is invalidated).
    public func close() { session.finishTasksAndInvalidate() }

    private func request(_ path: String, method: String = "GET", body: JSONValue? = nil) async throws -> URLRequest {
        let auth: String
        do {
            auth = try await token()
        } catch {
            throw Assistant.Problem.signedOut
        }
        var r = URLRequest(url: base.appendingPathComponent(path))
        r.httpMethod = method
        r.setValue("Bearer \(auth)", forHTTPHeaderField: "Authorization")
        if let body {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try JSONEncoder().encode(body)
        }
        return r
    }

    private static func isJSON(_ r: HTTPURLResponse) -> Bool { Assistant.isJSON(r.value(forHTTPHeaderField: "Content-Type")) }

    private func load(_ r: URLRequest) async throws -> (JSONValue?, HTTPURLResponse) {
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: r)
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw Assistant.Problem.offline
        }
        guard let http = response as? HTTPURLResponse else { throw Assistant.Problem.server }
        let json = Self.isJSON(http) ? try? JSONDecoder().decode(JSONValue.self, from: data) : nil
        return (json, http)
    }

    public func status() async throws -> Assistant.Status {
        var r = try await request("status")
        r.timeoutInterval = 10 // not the long wait of an answer
        let (json, http) = try await load(r)
        guard (200..<300).contains(http.statusCode), let json, let status = Assistant.Status.read(json) else {
            throw Assistant.problem(status: http.statusCode, isJSON: Self.isJSON(http))
        }
        return status
    }

    public func decide(_ id: String, approve: Bool) async throws -> Assistant.Proposal {
        let (json, http) = try await load(try await request("change", method: "POST",
                                                               body: .object(["id": .string(id), "decision": .string(approve ? "approve" : "reject")])))
        guard (200..<300).contains(http.statusCode), Self.isJSON(http) else {
            throw Assistant.decideProblem(status: http.statusCode, isJSON: Self.isJSON(http))
        }
        guard let p = Assistant.Proposal.read(json?["proposal"]) else { throw Assistant.Problem.server }
        return p
    }

    public func ask(_ question: String, sessionId: String?,
                    onEvent: @escaping @Sendable (Assistant.Event) async -> Void) async throws -> Assistant.Done {
        var body: JSONObject = ["question": .string(question)]
        if let sessionId, !sessionId.isEmpty { body["sessionId"] = .string(sessionId) }
        let r = try await request("ask", method: "POST", body: .object(body))
        let bytes: URLSession.AsyncBytes, response: URLResponse
        do {
            (bytes, response) = try await session.bytes(for: r)
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { throw CancellationError() }
            throw Assistant.Problem.offline
        }
        guard let http = response as? HTTPURLResponse else { throw Assistant.Problem.server }
        guard (200..<300).contains(http.statusCode), Assistant.isEventStream(http.value(forHTTPHeaderField: "Content-Type")) else {
            throw Assistant.problem(status: http.statusCode, isJSON: Self.isJSON(http))
        }
        var parser = AssistantSSE()
        var done: Assistant.Done?
        func handle(_ events: [AssistantSSE.Event]) async {
            for e in events {
                guard let ev = Assistant.Event.read(e) else { continue }
                if case .done(let d) = ev { done = d }
                await onEvent(ev)
            }
        }
        do {
            // to the parser at every line end (CR or LF: never inside a UTF-8 character), as the web hands on each chunk
            var chunk = Data()
            for try await byte in bytes {
                chunk.append(byte)
                if byte == 0x0A || byte == 0x0D {
                    await handle(parser.push(String(decoding: chunk, as: UTF8.self)))
                    chunk.removeAll(keepingCapacity: true)
                }
            }
            if !chunk.isEmpty { await handle(parser.push(String(decoding: chunk, as: UTF8.self))) }
            await handle(parser.end())
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled || Task.isCancelled { throw CancellationError() }
            throw Assistant.Problem.interrupted
        }
        guard let done else { throw Assistant.Problem.interrupted }
        return done
    }
}
#endif
