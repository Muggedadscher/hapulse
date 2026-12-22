import Foundation
import HAPulseKit

/// One `AssistantHTTP` per address and sign-in, so a page that is drawn again reuses its connection; the one it
/// replaces is closed once its calls are done.
@MainActor
final class AssistantServices {
    static let shared = AssistantServices()
    private var current: (base: URL, client: ObjectIdentifier, http: AssistantHTTP)?

    func http(base: URL, client: HAClient) -> AssistantHTTP {
        if let c = current, c.base == base, c.client == ObjectIdentifier(client) { return c.http }
        current?.http.close()
        let http = AssistantHTTP(base: base, token: { try await client.accessToken() })
        current = (base, ObjectIdentifier(client), http)
        return http
    }
}
