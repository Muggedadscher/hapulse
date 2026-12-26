import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Home Assistant's REST API for the automations' configs; there is no WebSocket command for them.
public protocol HAConfigHTTP: Sendable {
    /// The answer's HTTP status; `body` nil = GET, else POST.
    func automation(_ id: String, at base: URL, token: String, body: JSONValue?) async throws -> Int
}

public struct URLSessionConfigHTTP: HAConfigHTTP {
    public init() {}

    /// The token goes to Home Assistant's own address only: a redirect is not followed.
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) { completionHandler(nil) }
    }

    public func automation(_ id: String, at base: URL, token: String, body: JSONValue?) async throws -> Int {
        var r = URLRequest(url: base.appendingPathComponent("api/config/automation/config/\(id)"))
        r.timeoutInterval = 20
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            r.httpMethod = "POST"
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try JSONEncoder().encode(body)
        }
        let session = URLSession(configuration: .ephemeral, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (_, response) = try await session.data(for: r)
        return (response as? HTTPURLResponse)?.statusCode ?? 0
    }
}
