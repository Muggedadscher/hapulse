import Foundation

/// Notifications with the app closed: the small service in the house (`apps/push`) that tells Apple what happened.
/// What the app asks it and what it answers; `docs`: `apps/push/README.md`.
public enum Push {
    /// The sound of a ring: the house's gong, the iPhone's own, or none.
    public enum Sound: String, CaseIterable, Sendable {
        case gong, standard, off
    }

    /// What this person wants to be told, on all their devices. Smoke, gas, water and alarm have no switch.
    public struct Prefs: Equatable, Sendable {
        public var ring = true
        public var ringPicture = true
        public var ringSound = Sound.gong
        /// quick replies of the doorbell that do not stand in the notification
        public var ringRepliesOff: [String] = []
        public var rain = true
        public var waste = true
        public var person = false
        public var faults = true
        /// cards on the Lock Screen while the oven heats up or the garage stands open
        public var live = true

        public init() {}

        /// An answer of the service; what is missing keeps its default.
        public init(_ v: JSONValue?) {
            ring = v?["ring"]?.bool ?? ring
            ringPicture = v?["ringPicture"]?.bool ?? ringPicture
            ringSound = v?["ringSound"]?.string.flatMap(Sound.init(rawValue:)) ?? ringSound
            ringRepliesOff = v?["ringRepliesOff"]?.array?.compactMap(\.string) ?? ringRepliesOff
            rain = v?["rain"]?.bool ?? rain
            waste = v?["waste"]?.bool ?? waste
            person = v?["person"]?.bool ?? person
            faults = v?["faults"]?.bool ?? faults
            live = v?["live"]?.bool ?? live
        }

        var json: JSONObject {
            ["ring": .bool(ring), "ringPicture": .bool(ringPicture), "ringSound": .string(ringSound.rawValue),
             "ringRepliesOff": .array(ringRepliesOff.map(JSONValue.string)), "rain": .bool(rain), "waste": .bool(waste),
             "person": .bool(person), "faults": .bool(faults), "live": .bool(live)]
        }

        /// Only what differs from `old`: another device may have changed something else meanwhile.
        func changes(from old: Prefs) -> JSONObject {
            let before = old.json
            return json.filter { before[$0.key] != $0.value }
        }
    }

    /// Two replies fit next to "Öffnen" and "Live ansehen".
    public static let maxReplies = 2

    /// How iOS lets the app notify on this device.
    public enum Permission: String, Sendable {
        case allowed, quiet, denied, unasked
    }

    /// What this installation tells the service about itself.
    public struct Registration: Equatable, Sendable {
        public var id: String
        /// Apple's address of the app on this device, hexadecimal; "" while iOS gives none
        public var token: String
        /// installed straight from a Mac: Apple's test servers
        public var sandbox: Bool
        public var name: String
        public var pad: Bool
        public var permission: Permission
        public var critical: Bool
        /// the device's language with its region ("de-DE"), for the clock
        public var locale: String
        /// where this device reaches HAPulse, for the pictures
        public var origin: String

        public init(id: String, token: String, sandbox: Bool, name: String, pad: Bool, permission: Permission, critical: Bool,
                    locale: String, origin: String) {
            self.id = id
            self.token = token
            self.sandbox = sandbox
            self.name = name
            self.pad = pad
            self.permission = permission
            self.critical = critical
            self.locale = locale
            self.origin = origin
        }

        var json: JSONObject {
            ["id": .string(id), "token": .string(token), "env": .string(sandbox ? "sandbox" : "production"), "name": .string(name),
             "model": .string(pad ? "ipad" : "iphone"), "permission": .string(permission.rawValue), "critical": .bool(critical),
             "locale": .string(locale), "origin": .string(origin)]
        }
    }

    /// A device in the service's list.
    public struct Device: Hashable, Sendable, Identifiable {
        public enum State: String, Sendable {
            case active, denied, unasked
            /// Apple does not know it any more, or has not given it an address yet
            case lost
        }

        public var id: String
        public var name: String
        public var pad: Bool
        /// whose it is
        public var user: String
        public var state: State
        public var seenAt: Double

        public init(id: String, name: String, pad: Bool, user: String, state: State, seenAt: Double) {
            self.id = id
            self.name = name
            self.pad = pad
            self.user = user
            self.state = state
            self.seenAt = seenAt
        }

        init?(_ v: JSONValue) {
            guard let id = v["id"]?.string, !id.isEmpty else { return nil }
            self.init(id: id, name: v["name"]?.string ?? "", pad: v["model"]?.string == "ipad", user: v["user"]?.string ?? "",
                      state: v["state"]?.string.flatMap(State.init(rawValue:)) ?? .lost, seenAt: v["seenAt"]?.number ?? 0)
        }
    }

    /// A message of the family, sent by the house assistant to this person and kept to be read again.
    public struct Message: Hashable, Sendable, Identifiable {
        /// the same as the notification's
        public var id: String
        /// who wrote
        public var from: String
        public var text: String
        /// ms since 1970
        public var at: Double
        public var read: Bool

        public init(id: String, from: String, text: String, at: Double, read: Bool) {
            self.id = id
            self.from = from
            self.text = text
            self.at = at
            self.read = read
        }

        init?(_ v: JSONValue) {
            guard let id = v["id"]?.string, !id.isEmpty, let text = v["text"]?.string else { return nil }
            self.init(id: id, from: v["from"]?.string ?? "", text: text, at: v["at"]?.number ?? 0, read: v["read"]?.bool ?? false)
        }
    }

    /// The person's own page: what they chose, their devices and their messages, newest first.
    public struct Mine: Equatable, Sendable {
        public var prefs: Prefs
        public var devices: [Device]
        public var messages: [Message]

        public init(prefs: Prefs, devices: [Device], messages: [Message] = []) {
            self.prefs = prefs
            self.devices = devices
            self.messages = messages
        }

        init?(_ v: JSONValue) {
            guard let prefs = v["prefs"], prefs.object != nil else { return nil }
            // an older service has no messages
            self.init(prefs: Prefs(prefs), devices: (v["devices"]?.array ?? []).compactMap(Device.init),
                      messages: (v["messages"]?.array ?? []).compactMap(Message.init))
        }
    }

    /// The admins' page.
    public struct Overview: Equatable, Sendable {
        public var homeConnected: Bool
        /// Apple's key lies on the server, for installs from the App Store or TestFlight and for those from a Mac
        public var keyProduction: Bool
        public var keySandbox: Bool
        /// the newest thing sent (ms since 1970)
        public var lastAt: Double?
        /// Apple refused the newest attempt
        public var problem: Bool
        public var devices: [Device]

        public var hasKey: Bool { keyProduction || keySandbox }

        public init(homeConnected: Bool, keyProduction: Bool, keySandbox: Bool, lastAt: Double?, problem: Bool, devices: [Device]) {
            self.homeConnected = homeConnected
            self.keyProduction = keyProduction
            self.keySandbox = keySandbox
            self.lastAt = lastAt
            self.problem = problem
            self.devices = devices
        }

        init?(_ v: JSONValue) {
            guard let key = v["key"], key.object != nil else { return nil }
            self.init(homeConnected: v["state"]?["home"]?.string != "off", keyProduction: key["production"]?.bool ?? false,
                      keySandbox: key["sandbox"]?.bool ?? false, lastAt: v["last"]?["at"]?.number,
                      problem: v["problem"]?.object != nil, devices: (v["devices"]?.array ?? []).compactMap(Device.init))
        }
    }

    /// What came of "Probe an dieses iPhone".
    public enum TestResult: String, Sendable {
        case ok, denied, unasked, lost, key, apple
        /// the service did not answer, or not in time
        case failed
    }

    public enum Problem: Error, Equatable, Sendable {
        /// nothing at this address: this home has no such service
        case absent
        /// it is there but does not work just now
        case failed
        case signedOut
        /// what the notification was about is over
        case over
    }
}

/// The service behind HAPulse's address (`PushHTTP`), or the demo home's (`DemoPush`).
public protocol PushService: Sendable {
    func mine() async throws -> Push.Mine
    /// Changes only what is in `changes`; answers with everything as it is then.
    func save(_ changes: JSONObject) async throws -> Push.Prefs
    func register(_ device: Push.Registration) async throws
    func forget(device id: String) async throws
    func test(device id: String) async throws -> Push.TestResult
    /// Apple's address for new cards on the Lock Screen of this device.
    func live(device id: String, start token: String) async throws
    /// Apple's address of the card `card`; "": it is gone from the screen.
    func live(device id: String, card: String, token: String) async throws
    /// "Ich kümmere mich" on the notification `note`
    func take(note id: String) async throws
    /// These messages have been read.
    func read(messages ids: [String]) async throws
    func delete(message id: String) async throws
    /// no more rain warnings today
    func quietRainToday() async throws
    func overview() async throws -> Push.Overview
}
