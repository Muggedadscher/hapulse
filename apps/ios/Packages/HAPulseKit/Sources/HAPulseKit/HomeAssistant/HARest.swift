import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Home Assistant's REST API, for the few things without a WebSocket command (an automation's config, an upload to its
/// media). A protocol so the demo and the tests answer without a server.
public protocol HARest: Sendable {
    /// `path` below Home Assistant's address, without a slash in front. Throws only when no answer came.
    func send(_ method: String, _ path: String, at base: URL, token: String, type: String?, body: Data?) async throws -> (status: Int, body: Data)
}

public struct URLSessionRest: HARest {
    public init() {}

    /// The token goes to Home Assistant's own address only: a redirect is not followed.
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) { completionHandler(nil) }
    }

    public func send(_ method: String, _ path: String, at base: URL, token: String, type: String?, body: Data?) async throws -> (status: Int, body: Data) {
        var r = URLRequest(url: base.appendingPathComponent(path))
        r.httpMethod = method
        r.timeoutInterval = 20
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let type { r.setValue(type, forHTTPHeaderField: "Content-Type") }
        r.httpBody = body
        let session = URLSession(configuration: .ephemeral, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: r)
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    }
}

/// A `multipart/form-data` body with one text field and one file.
enum Multipart {
    static func body(field: (name: String, value: String), file: (name: String, filename: String, type: String, data: Data),
                     boundary: String = "hapulse-\(UUID().uuidString)") -> (type: String, data: Data) {
        var d = Data()
        func add(_ s: String) { d.append(Data(s.utf8)) }
        add("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(field.name)\"\r\n\r\n\(field.value)\r\n")
        add("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(file.name)\"; filename=\"\(file.filename)\"\r\nContent-Type: \(file.type)\r\n\r\n")
        d.append(file.data)
        add("\r\n--\(boundary)--\r\n")
        return ("multipart/form-data; boundary=\(boundary)", d)
    }
}
