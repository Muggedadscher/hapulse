import Foundation

/// Where this device keeps its own tokens (`HomeSession.DeviceSecrets`): the Keychain in the app, memory in tests.
/// They never go into the shared settings or a log.
public protocol DeviceSecretStore: Sendable {
    /// nil = nothing stored; throws when it cannot be read now.
    func load() async throws -> HomeSession.DeviceSecrets?
    func save(_ secrets: HomeSession.DeviceSecrets?) async throws
}

public actor MemorySecretStore: DeviceSecretStore {
    private var secrets: HomeSession.DeviceSecrets?
    public init(_ secrets: HomeSession.DeviceSecrets? = nil) { self.secrets = secrets }
    public func load() throws -> HomeSession.DeviceSecrets? { secrets }
    public func save(_ s: HomeSession.DeviceSecrets?) { secrets = s }
}

#if canImport(Security)
/// `DeviceSecretStore` on the Keychain (account `device-secrets`).
public struct KeychainSecretStore: DeviceSecretStore {
    private let keychain: KeychainStore
    private let account: String

    public init(keychain: KeychainStore = KeychainStore(), account: String = "device-secrets") {
        self.keychain = keychain
        self.account = account
    }

    public func load() async throws -> HomeSession.DeviceSecrets? {
        guard let d = try await keychain.read(account) else { return nil }
        return try? JSONDecoder().decode(HomeSession.DeviceSecrets.self, from: d) // unreadable content = nothing usable stored
    }

    public func save(_ secrets: HomeSession.DeviceSecrets?) async throws {
        try await keychain.write(account, try secrets.map { try JSONEncoder().encode($0) })
    }
}
#endif
