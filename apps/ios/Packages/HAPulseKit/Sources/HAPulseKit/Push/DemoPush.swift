import Foundation

/// The demo home's notification service: keeps the choices while the app runs and has two devices. It sends nothing; the
/// app shows its samples itself (`PushSamples`).
public actor DemoPush: PushService {
    private var prefs: Push.Prefs
    private var devices: [Push.Device]
    private let lastAt: Double
    private var messages: [Push.Message]

    /// `now`: the last notification came a little earlier.
    public init(prefs: Push.Prefs = .init(), locale: AppLocale = .en, now: Date = Date()) {
        self.prefs = prefs
        let ms = now.timeIntervalSince1970 * 1000
        lastAt = ms - 48 * 60_000
        devices = [Push.Device(id: "demo-other", name: "iPhone", pad: false, user: "Bob", state: .denied, seenAt: ms - 26 * 3_600_000)]
        // the same as the web's (`apps/dashboard/src/push/client.ts`)
        let words = locale == .de ? [
            "Hallo Alice,\nder Hausakku meldet seit 11:41 Uhr nichts mehr. Im Protokoll steht „Keine Antwort vom Akku“. Ich habe nichts verstellt. Kannst du bitte nachsehen, wenn du Zeit hast?",
            "Im Bad wird es nicht warm.",
            "Die Rollläden im Büro sind heute früh nicht hochgefahren.",
            "Kannst du mir zeigen, wie ich das Licht im Flur länger anlasse?",
        ] : [
            "Hi Alice,\nthe house battery has reported nothing since 11:41. The log says “No answer from the battery”. I have not changed anything. Could you have a look when you have time, please?",
            "The bathroom does not get warm.",
            "The blinds in the office did not go up this morning.",
            "Could you show me how to keep the hallway light on for longer?",
        ]
        let minutesAgo: [Double] = [12, 26 * 60, 3 * 1440, 9 * 1440]
        messages = words.indices.map { i in
            Push.Message(id: "message-demo-\(i)", from: "Bob", text: words[i], at: ms - minutesAgo[i] * 60_000, read: i > 0)
        }
    }

    public func mine() async throws -> Push.Mine { Push.Mine(prefs: prefs, devices: devices.filter { $0.id != "demo-other" }, messages: messages) }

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

    public func read(messages ids: [String]) async throws {
        for i in messages.indices where ids.contains(messages[i].id) { messages[i].read = true }
    }

    public func delete(message id: String) async throws { messages.removeAll { $0.id == id } }

    public func overview() async throws -> Push.Overview {
        .init(homeConnected: true, keyProduction: true, keySandbox: true, lastAt: lastAt, problem: false, devices: devices)
    }
}
