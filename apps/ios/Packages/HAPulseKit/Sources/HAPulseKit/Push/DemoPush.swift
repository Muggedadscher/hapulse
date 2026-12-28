import Foundation

/// The demo home's notification service: keeps the choices while the app runs and has two devices. It sends nothing; the
/// app shows its samples itself (`PushSamples`).
public actor DemoPush: PushService {
    private var prefs: Push.Prefs
    private var devices: [Push.Device]
    private let lastAt: Double

    /// `now`: the last notification came a little earlier.
    public init(prefs: Push.Prefs = .init(), now: Date = Date()) {
        self.prefs = prefs
        let ms = now.timeIntervalSince1970 * 1000
        lastAt = ms - 48 * 60_000
        devices = [Push.Device(id: "demo-other", name: "iPhone", pad: false, user: "Bob", state: .denied, seenAt: ms - 26 * 3_600_000)]
    }

    public func mine() async throws -> Push.Mine { Push.Mine(prefs: prefs, devices: devices.filter { $0.id != "demo-other" }) }

    public func save(_ changes: JSONObject) async throws -> Push.Prefs {
        prefs = Push.Prefs(.object(prefs.json.merging(changes) { $1 }))
        return prefs
    }

    public func register(_ d: Push.Registration) async throws {
        let state: Push.Device.State = switch d.permission {
        case .allowed, .quiet: .active
        case .denied: .denied
        case .unasked: .unasked
        }
        devices.removeAll { $0.id == d.id }
        devices.insert(.init(id: d.id, name: d.name, pad: d.pad, user: "Alice", state: state, seenAt: Date().timeIntervalSince1970 * 1000), at: 0)
    }

    public func forget(device id: String) async throws { devices.removeAll { $0.id == id } }

    public func test(device id: String) async throws -> Push.TestResult { devices.contains { $0.id == id } ? .ok : .lost }

    // the demo's cards never leave the app
    public func live(device id: String, start token: String) async throws {}
    public func live(device id: String, card: String, token: String) async throws {}
    public func take(note id: String) async throws {}
    public func quietRainToday() async throws {}

    public func overview() async throws -> Push.Overview {
        .init(homeConnected: true, keyProduction: true, keySandbox: true, lastAt: lastAt, problem: false, devices: devices)
    }
}
