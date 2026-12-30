import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A home the sign-in page offers instead of asking for an address (core `signInHomes.ts`).
public struct SignInHome: Equatable, Sendable, Identifiable {
    public let name: String
    public let url: String
    public var id: String { url }

    public init(name: String, url: String) {
        self.name = name
        self.url = url
    }
}

/// The list of homes on the HAPulse server (`/homes.json`): the household's addresses stand there, never in this repository.
public enum SignInHomes {
    static let file = "homes.json"
    static let max = 8

    /// A server without the file answers with HAPulse's web page: anything that is not such a list is an empty one.
    public static func read(_ data: Data) -> [SignInHome] {
        guard let raw = try? JSONDecoder().decode(JSONValue.self, from: data), let list = raw["homes"]?.array else { return [] }
        var homes: [SignInHome] = []
        for entry in list {
            guard let name = entry["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                  var url = entry["url"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) else { continue }
            while url.hasSuffix("/") { url.removeLast() }
            guard !name.isEmpty,
                  url.range(of: #"^https?://[^\s/?#@\\]+(/[^\s?#\\]*)?$"#, options: [.regularExpression, .caseInsensitive]) != nil,
                  !homes.contains(where: { $0.url == url }) else { continue }
            homes.append(SignInHome(name: name, url: url))
            if homes.count == max { break }
        }
        return homes
    }

    /// Asks the HAPulse server; nothing there, no network or no answer in time is an empty list.
    public static func load(from server: String = HAAuth.defaultClientID, timeout: TimeInterval = 4) async -> [SignInHome] {
        guard let url = URL(string: server)?.appendingPathComponent(file) else { return [] }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return [] }
        return read(data)
    }
}
