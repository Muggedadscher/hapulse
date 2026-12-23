import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import HAPulseKit

/// The commands of a recorded session (`api/relay-*`, docs/API.md §6).
public enum SentinelRelayCommand: Equatable, Sendable {
    /// `avoid` = a jump by the user: the server answers with the width the new position arrives with, other than this one
    case seek(session: String, ts: Double, rate: Double, srate: Double, avoid: Int?)
    case speed(session: String, rate: Double)
    case target(session: String, ts: Double)
    case scrub(session: String, on: Bool)
    case position(session: String)

    public var path: String {
        func s(_ x: String) -> String { SentinelURL.encodeComponent(x) }
        switch self {
        case .seek(let id, let ts, let rate, let srate, let avoid):
            return "api/relay-seek?session=\(s(id))&start=\(SentinelURL.jsRound(ts))&rate=\(SentinelClient.js(rate))&srate=\(SentinelClient.js(srate))"
                + (avoid.map { "&mark=1&avoid=\($0)" } ?? "")
        case .speed(let id, let rate): return "api/relay-speed?session=\(s(id))&rate=\(SentinelClient.js(rate))"
        case .target(let id, let ts): return "api/relay-target?session=\(s(id))&ts=\(SentinelURL.jsRound(ts))"
        case .scrub(let id, let on): return "api/relay-scrub?session=\(s(id))&on=\(on ? 1 : 0)"
        case .position(let id): return "api/relay-pos?session=\(s(id))"
        }
    }

    var timeout: TimeInterval {
        switch self {
        case .seek: 10
        case .position: 3
        default: 8
        }
    }
}

public struct SentinelRelayAnswer: Equatable, Sendable {
    public var ok: Bool
    public var json: JSONValue?
    public init(ok: Bool, json: JSONValue? = nil) { self.ok = ok; self.json = json }
}

extension SentinelClient {
    public func relay(_ c: SentinelRelayCommand) async -> SentinelRelayAnswer {
        guard let d = try? await data(c.path, timeout: c.timeout) else { return SentinelRelayAnswer(ok: false) }
        return SentinelRelayAnswer(ok: true, json: try? JSONDecoder().decode(JSONValue.self, from: d))
    }

    /// One line for the plugin's log (`[client]`): phones have no console.
    public func log(_ line: SentinelLogLine) async {
        guard let body = try? JSONEncoder().encode(line.json) else { return }
        _ = try? await data("api/clientlog", method: "POST", timeout: 8, body: body, contentType: "text/plain")
    }
}

public struct SentinelLogLine: Equatable, Sendable {
    public var tag: String
    public var data: [String: JSONValue]
    public var device: String

    var json: JSONValue {
        .object(["tag": .string(tag), "b": .string("hapulse-ios"), "d": data.isEmpty ? .null : .object(data), "ua": .string(String(device.prefix(80)))])
    }
}

/// 20 lines a minute, the same tag at most every 5 s (`rlog.ts`): the server takes 120 a minute from all clients.
public struct SentinelLogLimit: Sendable {
    private var sent: [Double] = []
    private var byTag: [String: Double] = [:]
    private var dropped = 0
    public init() {}

    /// The data to send, nil = dropped (counted, named with the next line).
    public mutating func take(_ tag: String, _ data: [String: JSONValue], now: Double) -> [String: JSONValue]? {
        sent.removeAll { now - $0 >= 60_000 }
        guard sent.count < 20, now - (byTag[tag] ?? -.infinity) >= 5000 else {
            dropped += 1
            return nil
        }
        sent.append(now)
        byTag[tag] = now
        defer { dropped = 0 }
        return dropped == 0 ? data : data.merging(["dropped": .number(Double(dropped))]) { a, _ in a }
    }
}
