import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import HAPulseKit

// MARK: models (docs/API.md of the plugin; optional fields are absent on older plugins)

public struct SentinelCamera: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var recording: Bool
    public var online: Bool
    public var stalled: Bool?
    public var stalledSince: Double?
    public var lastSegmentAt: Double?
    public var eventsToday: Int
    public var lastEventTs: Double?
    public var latestThumbId: String?
    public var latestTs: Double?
    public var codecs: String?
    /// Kept as JSON: no view shows it so far (nor does the web).
    public var detection: JSONValue?
    /// The camera has a speaker and the server can use it (`SentinelPlayer.talk`); absent = no.
    public var intercom: Bool?

    public enum RecordingState: String, Sendable { case off, stalled, offline, ok }

    /// `off` = recording switched off, `stalled` outranks `offline`, else `ok`/`offline`.
    public var recordingState: RecordingState {
        if !recording { return .off }
        if stalled == true { return .stalled }
        return online ? .ok : .offline
    }
}

public struct SentinelStats: Codable, Equatable, Sendable {
    public var cameras: Int
    public var recording: Int
    public var eventsToday: Int
    public var segments: Int
    public var bytes: Double
    public var earliest: Double?
    public var retentionDays: Double
    public var diskFree: Double
    public var diskTotal: Double
    public var minFreeBytes: Double
    public var storageOk: Bool?
    public var storageProblem: String?
    public var features: [String]?

    public func has(_ feature: String) -> Bool { features?.contains(feature) ?? false }
}

public struct SentinelRecentEvent: Codable, Equatable, Sendable {
    public var camera: String
    public var cameraName: String
    public var ts: Double
    public var startTs: Double?
    public var endTs: Double?
    public var open: Bool?
    public var classes: [String]
    public var score: Double
}

public struct SentinelHTTPError: Error, Equatable, Sendable {
    /// 0 = unreachable / timeout
    public let status: Int
    public let path: String
    /// the server's `error` from a JSON error body
    public let code: String?
    /// the whole JSON error body (extra fields like `maxMs`)
    public var body: JSONValue?
}

/// `api/events-histogram`: today's events per hour of the viewer's day.
public struct SentinelHistogram: Decodable, Equatable, Sendable {
    public var buckets: [Int]
}

/// GET/POST for the client, so tests can answer without a plugin.
public protocol SentinelHTTP: Sendable {
    func send(_ request: URLRequest) async throws -> (status: Int, contentType: String?, body: Data)
    /// The answer into a file (a clip may have hundreds of MB); the HTTP status.
    func download(_ request: URLRequest, to file: URL) async throws -> Int
}

extension SentinelHTTP {
    public func download(_ request: URLRequest, to file: URL) async throws -> Int {
        let r = try await send(request)
        try r.body.write(to: file)
        return r.status
    }
}

public struct URLSessionSentinelHTTP: SentinelHTTP {
    private let session: URLSession
    public init(session: URLSession = URLSessionSentinelHTTP.sharedSession) { self.session = session }

    /// One session for all clients: connections are reused, nothing has to be invalidated.
    public static let sharedSession = makeSession()

    /// The token rides in every URL: no disk cache, no cookies, nothing of it kept beyond the app run.
    public static func makeSession() -> URLSession {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        return URLSession(configuration: c, delegate: SameServerForBodies(), delegateQueue: nil)
    }

    /// A request with a body (the Scrypted password) is not sent on to another server by a redirect.
    private final class SameServerForBodies: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            func origin(_ u: URL?) -> String? { u.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: true) }.flatMap(SentinelURL.origin) }
            let from = task.originalRequest
            let mayGo = (from?.httpMethod ?? "GET") == "GET" || origin(from?.url) == origin(request.url)
            completionHandler(mayGo ? request : nil)
        }
    }

    public func send(_ request: URLRequest) async throws -> (status: Int, contentType: String?, body: Data) {
        let (data, resp) = try await session.data(for: request)
        let h = resp as? HTTPURLResponse
        return (h?.statusCode ?? 0, h?.value(forHTTPHeaderField: "Content-Type"), data)
    }

    public func download(_ request: URLRequest, to file: URL) async throws -> Int {
        let (loaded, resp) = try await session.download(for: request)
        try FileManager.default.moveItem(at: loaded, to: file)
        return (resp as? HTTPURLResponse)?.statusCode ?? 0
    }
}

/// Client for the plugin's token-guarded `/public/` endpoint (port of `SentinelClient` in `@sentinel-nvr/web/api`,
/// without the player parts; those come with the camera stages).
public struct SentinelClient: Sendable {
    public let origin: String
    public let token: String
    public let base: String
    public let entryURL: String
    private let http: any SentinelHTTP

    public init(origin: String, token: String, prefix: String = "", base: String? = nil, http: any SentinelHTTP = URLSessionSentinelHTTP()) {
        self.origin = origin
        self.token = token
        if let base {
            var b = base
            while b.hasSuffix("/") { b.removeLast() }
            self.base = b + "/"
        } else {
            self.base = SentinelURL.publicBase(origin: origin, prefix: prefix)
        }
        entryURL = SentinelURL.entryURL(origin: origin, prefix: prefix)
        self.http = http
    }

    public func url(_ path: String) -> String { SentinelURL.url(base: base, token: token, path: path) }

    public func snapshotURL(camera: String, bust: Double? = nil, width: Double? = nil) -> String {
        url("api/snapshot?camera=\(SentinelURL.encodeComponent(camera))")
            + (width.map { $0 == 0 ? "" : "&w=\(SentinelURL.jsRound($0))" } ?? "")
            + (bust.map { "&_=\(Self.js($0))" } ?? "")
    }

    public func eventThumbURL(camera: String, ts: Double) -> String {
        url("api/evthumb?camera=\(SentinelURL.encodeComponent(camera))&ts=\(SentinelURL.jsRound(ts))")
    }

    public func eventFrameURL(camera: String, ts: Double) -> String {
        url("api/evframe?camera=\(SentinelURL.encodeComponent(camera))&ts=\(SentinelURL.jsRound(ts))")
    }

    /// The picture a playback from `ts` starts with (server feature `frame`).
    public func frameURL(camera: String, ts: Double, width: Int = 1280) -> String {
        url("api/frame?camera=\(SentinelURL.encodeComponent(camera))&ts=\(SentinelURL.jsRound(ts))&w=\(width)")
    }

    /// Live as a stream of JPEG pictures (the last fallback).
    public func liveMJPEGURL(camera: String) -> String { url("api/live?camera=\(SentinelURL.encodeComponent(camera))") }

    /// A recording segment (fMP4, byte ranges); `id` = `SentinelClip.segmentId`.
    public func segmentURL(_ id: String) -> String { url("api/segment?id=\(SentinelURL.encodeComponent(id))") }

    public func segmentThumbURL(_ id: String) -> String { url("api/thumb?id=\(SentinelURL.encodeComponent(id))") }

    /// WebSocket signaling URL (plain WebSocket with JSON).
    public func signalingURL(camera: String, params: [(String, String)] = []) -> String? {
        guard var c = URLComponents(string: url("")) else { return nil }
        c.scheme = c.scheme == "https" ? "wss" : "ws"
        c.fragment = nil
        var items = c.queryItems ?? []
        func set(_ k: String, _ v: String) {
            if let i = items.firstIndex(where: { $0.name == k }) { items[i].value = v } else { items.append(URLQueryItem(name: k, value: v)) }
        }
        set("camera", camera)
        set("signaling", "1")
        for (k, v) in params { set(k, v) }
        c.percentEncodedQuery = items.map { "\(Self.form($0.name))=\(Self.form($0.value ?? ""))" }.joined(separator: "&")
        return c.string
    }

    // MARK: requests

    public func getJSON<T: Decodable>(_ path: String, as: T.Type = T.self, timeout: TimeInterval = 10) async throws -> T {
        let data = try await request(path, method: "GET", timeout: timeout)
        return try JSONDecoder().decode(T.self, from: data)
    }

    public func cameras(tz: String? = TimeZone.current.identifier) async throws -> [SentinelCamera] {
        try await getJSON("api/cameras" + (tz.map { "?tz=\(SentinelURL.encodeComponent($0))" } ?? ""))
    }

    public func stats(tz: String? = TimeZone.current.identifier) async throws -> SentinelStats {
        try await getJSON("api/stats" + (tz.map { "?tz=\(SentinelURL.encodeComponent($0))" } ?? ""))
    }

    public func recentEvents(limit: Int = 2000) async throws -> [SentinelRecentEvent] {
        try await getJSON("api/recent-events?limit=\(limit)")
    }

    /// The bytes behind one of the picture addresses above; nil when there is none (yet).
    public func picture(_ url: String, timeout: TimeInterval = 10) async -> Data? {
        guard let d = try? await request("", method: "GET", timeout: timeout, absolute: url), !d.isEmpty else { return nil }
        return d
    }

    /// The bytes behind an address into a file. `timeout` = the longest wait without a byte.
    func download(_ address: String, to file: URL, timeout: TimeInterval = 30) async throws {
        guard let u = URL(string: address) else { throw SentinelHTTPError(status: 0, path: "", code: nil) }
        let req = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        let status: Int
        do { status = try await http.download(req, to: file) } catch { throw SentinelHTTPError(status: 0, path: "", code: nil) }
        guard (200..<300).contains(status) else { throw SentinelHTTPError(status: status, path: "", code: nil) }
    }

    /// Today's events per hour of the day in `tz`.
    public func histogram(tz: String? = TimeZone.current.identifier) async throws -> SentinelHistogram {
        try await getJSON("api/events-histogram" + (tz.map { "?tz=\(SentinelURL.encodeComponent($0))" } ?? ""))
    }

    /// Recordings, events and motion of a camera in `range`, clips by time (web `CameraPage` `fetchDay`).
    public func day(camera: String, _ range: SentinelRange) async throws -> SentinelDay {
        var d: SentinelDay = try await getJSON("api/clips?camera=\(SentinelURL.encodeComponent(camera))&start=\(SentinelURL.jsRound(range.from))&end=\(SentinelURL.jsRound(range.to))")
        d.clips.sort { ($0.startTime, $0.id) < ($1.startTime, $1.id) }
        return d
    }

    /// POST with the parameters in the query, JSON answer.
    func postJSON<T: Decodable>(_ path: String, as: T.Type = T.self, timeout: TimeInterval = 10) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await request(path, method: "POST", timeout: timeout))
    }

    /// POST without an answer: true = 2xx (never throws).
    func post(_ path: String, timeout: TimeInterval) async -> Bool {
        (try? await request(path, method: "POST", timeout: timeout)) != nil
    }

    /// Fire a control GET: true = 2xx, false = any failure (never throws).
    public func control(_ path: String, timeout: TimeInterval = 8) async -> Bool {
        (try? await request(path, method: "GET", timeout: timeout)) != nil
    }

    func data(_ path: String, method: String = "GET", timeout: TimeInterval, body: Data? = nil, contentType: String? = nil) async throws -> Data {
        try await request(path, method: method, timeout: timeout, body: body, contentType: contentType)
    }

    private func request(_ path: String, method: String, timeout: TimeInterval, body: Data? = nil, contentType: String? = nil, absolute: String? = nil) async throws -> Data {
        guard let u = URL(string: absolute ?? url(path)) else { throw SentinelHTTPError(status: 0, path: path, code: nil) }
        var req = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        req.httpMethod = method
        req.httpBody = body
        if let contentType { req.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        let r: (status: Int, contentType: String?, body: Data)
        do { r = try await http.send(req) } catch { throw SentinelHTTPError(status: 0, path: path, code: nil) }
        guard (200..<300).contains(r.status) else {
            var body: JSONValue?
            if r.contentType?.contains("json") == true, let j = try? JSONDecoder().decode(JSONValue.self, from: r.body), j.object != nil { body = j }
            throw SentinelHTTPError(status: r.status, path: path, code: body?["error"]?.string, body: body)
        }
        return r.body
    }

    /// Trades Scrypted admin credentials for the plugin's access token (`POST …/public/api/token-exchange`).
    /// 401 wrong credentials, 403 token access off or not an admin, 404 plugin too old, 429 too many attempts.
    public static func exchangeToken(origin: String, username: String, password: String, prefix: String = "",
                                     http: any SentinelHTTP = URLSessionSentinelHTTP()) async throws -> String {
        let client = SentinelClient(origin: origin, token: "", prefix: prefix, http: http)
        let body = try JSONEncoder().encode(["username": username, "password": password])
        let data = try await client.request("api/token-exchange", method: "POST", timeout: 10, body: body, contentType: "application/json")
        guard let t = (try? JSONDecoder().decode(JSONValue.self, from: data))?["token"]?.string, !t.isEmpty else {
            throw SentinelHTTPError(status: 502, path: "api/token-exchange", code: nil)
        }
        return t
    }

    /// Number like JavaScript prints it in a template string (integers without `.0`).
    static func js(_ d: Double) -> String {
        if !d.isFinite || (d == d.rounded() && abs(d) < 1e21) { return SentinelURL.jsInteger(d) }
        return String(d)
    }

    /// `application/x-www-form-urlencoded` like URLSearchParams.toString.
    static func form(_ s: String) -> String {
        var allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        allowed.insert(charactersIn: "*-._ ")
        return (s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s).replacingOccurrences(of: " ", with: "+")
    }
}

extension SentinelClient {
    /// The Sentinel connection from the settings (web `resolveNvrConfig`): `scryptedUrl` and `scryptedToken`, a token
    /// in the pasted URL when none is set; nil without a token (web `nvrUsable`: a URL alone would only bring 401s).
    public static func from(settings customization: JSONObject, http: any SentinelHTTP = URLSessionSentinelHTTP()) -> SentinelClient? {
        guard let setup = SentinelSetup.parse(customization["scryptedUrl"]?.string) else { return nil }
        let own = (customization["scryptedToken"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let token = own.isEmpty ? (setup.token ?? "") : own
        guard !token.isEmpty else { return nil }
        return SentinelClient(origin: setup.origin, token: token, prefix: setup.prefix, http: http)
    }
}
