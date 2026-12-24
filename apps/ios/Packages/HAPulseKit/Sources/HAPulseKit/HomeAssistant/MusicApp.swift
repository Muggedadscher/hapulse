import Foundation

/// Music Assistant as an app (add-on) of Home Assistant. Home Assistant lets its own users in there, as when they open
/// it from the sidebar ("ingress"): with a short-lived session it passes the socket on and tells the server who asks. So
/// nobody types an address or a token, and it works wherever Home Assistant can be reached. Music Assistant makes an
/// account of its own for every user it sees for the first time. Needs Home Assistant 2026.11.
actor MusicApp {
    /// Home Assistant's own constant (`APP_SLUG`).
    static let official = "d5369777_music_assistant"
    private static let wait: Duration = .seconds(8)

    private let client: HAClient
    /// There was none: Home Assistant notes every question about an unknown app as an error, so it is not asked each time.
    private var noneUntil: ContinuousClock.Instant?

    init(_ client: HAClient) { self.client = client }

    /// A new session and the socket's address. Both open the server to whoever has them: they are never logged.
    func door() async throws -> MusicServer.Door {
        if let noneUntil, noneUntil > .now { throw MusicServer.Failure.unreachable }
        guard let app = try await running() else {
            noneUntil = .now + .seconds(600)
            throw MusicServer.Failure.unreachable
        }
        let answer = try await client.command(["type": "supervisor/ingress/session", "slug": .string(app.slug)], timeout: Self.wait)
        guard let session = answer["session"]?.string, session.range(of: "^[A-Za-z0-9._~-]+$", options: .regularExpression) != nil,
              let url = HAURL.websocket(client.baseURL, path: app.path + "ws") else { throw MusicServer.Failure.unreachable }
        return MusicServer.Door(url: url, headers: ["Cookie": "ingress_session=" + session])
    }

    /// The one that runs: the official one, else a beta or nightly one from the sidebar. nil: none, or not for this user.
    private func running() async throws -> (slug: String, path: String)? {
        if let app = try await look(Self.official) { return app }
        let panels = try await client.command(["type": "get_panels"], timeout: Self.wait).object ?? [:]
        let others = Set(panels.values.compactMap { $0["config"]?["addon"]?.string }).filter { $0 != Self.official && $0.contains("music_assistant") }
        for slug in others.sorted() {
            if let app = try await look(slug) { return app }
        }
        return nil
    }

    private func look(_ slug: String) async throws -> (slug: String, path: String)? {
        let info: JSONValue
        do {
            info = try await client.command(["type": "supervisor/ingress/info", "slug": .string(slug)], timeout: Self.wait)
        } catch where HAError.refused(error) { return nil }
        // only ever a path of Home Assistant itself: the session goes nowhere else
        guard info["state"]?.string == "started", let path = info["ingress_url"]?.string,
              path.range(of: "^/api/hassio_ingress/[A-Za-z0-9_-]+/$", options: .regularExpression) != nil else { return nil }
        return (slug, path)
    }
}
