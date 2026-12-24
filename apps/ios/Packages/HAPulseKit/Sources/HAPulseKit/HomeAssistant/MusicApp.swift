import Foundation

/// Music Assistant as an app (add-on) of Home Assistant. Home Assistant lets its own users in there, as when they open
/// it from the sidebar ("ingress"): with a short-lived session it passes the socket on and tells the server who asks. So
/// nobody types an address or a token, and it works wherever Home Assistant can be reached. Music Assistant makes an
/// account of its own for every user it sees for the first time.
enum MusicApp {
    /// Home Assistant's own constant (`APP_SLUG`).
    static let official = "d5369777_music_assistant"
    private static let wait: Duration = .seconds(8)

    /// A new session and the socket's address. Both open the server to whoever has them: they are never logged.
    static func door(_ client: HAClient) async throws -> MusicServer.Door {
        guard let app = try await running(client) else { throw MusicServer.Failure.unreachable }
        let answer = try await client.command(["type": "supervisor/ingress/session", "slug": .string(app.slug)], timeout: wait)
        guard let session = answer["session"]?.string, session.range(of: "^[A-Za-z0-9._~-]+$", options: .regularExpression) != nil,
              let url = HAURL.websocket(client.baseURL, path: app.path + "ws") else { throw MusicServer.Failure.unreachable }
        return MusicServer.Door(url: url, headers: ["Cookie": "ingress_session=" + session])
    }

    /// The one that runs: the official one, else a beta or nightly one from the sidebar. nil: none, or not for this user.
    private static func running(_ client: HAClient) async throws -> (slug: String, path: String)? {
        if let app = try await look(client, official) { return app }
        let panels = try await client.command(["type": "get_panels"], timeout: wait).object ?? [:]
        let others = Set(panels.values.compactMap { $0["config"]?["addon"]?.string }).filter { $0 != official && $0.contains("music_assistant") }
        for slug in others.sorted() {
            if let app = try await look(client, slug) { return app }
        }
        return nil
    }

    private static func look(_ client: HAClient, _ slug: String) async throws -> (slug: String, path: String)? {
        let info: JSONValue
        do {
            info = try await client.command(["type": "supervisor/ingress/info", "slug": .string(slug)], timeout: wait)
        } catch where HAError.refused(error) { return nil }
        // only ever a path of Home Assistant itself: the session goes nowhere else
        guard info["state"]?.string == "started", let path = info["ingress_url"]?.string,
              path.range(of: "^/api/hassio_ingress/[A-Za-z0-9_-]+/$", options: .regularExpression) != nil else { return nil }
        return (slug, path)
    }
}
