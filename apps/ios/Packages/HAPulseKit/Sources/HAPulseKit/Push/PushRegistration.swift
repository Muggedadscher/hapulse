import Foundation
import HAPulsePush

/// When this device tells the service about itself: after anything that matters has changed, and once a day, so the service
/// knows that somebody still uses it (it forgets a device after 90 days).
public struct PushRegistration: Sendable {
    public static let interval: TimeInterval = 24 * 3600

    /// What was told last, to whom, and when.
    struct Told: Codable, Equatable {
        var fingerprint: String
        var at: Date
    }

    private static let idKey = "hp.push.device"
    private static let toldKey = "hp.push.told"
    private static let originKey = "hp.push.origin"
    private static let ringKey = "hp.push.ring"

    private nonisolated(unsafe) let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    /// This installation's own id, made up once.
    public var deviceID: String {
        if let id = defaults.string(forKey: Self.idKey), !id.isEmpty { return id }
        let id = UUID().uuidString.lowercased()
        defaults.set(id, forKey: Self.idKey)
        return id
    }

    /// Where the service was reached last, for a button pressed while the app is closed.
    public var origin: String? { defaults.string(forKey: Self.originKey) }

    /// The home's only doorbell as its notification comes, so that the right buttons stand there from the first moment, also
    /// when the app was started by the notification. nil: none, or several with different buttons.
    public var ring: PushNote? { defaults.data(forKey: Self.ringKey).flatMap { try? JSONDecoder().decode(PushNote.self, from: $0) } }

    /// true: it is another one than before.
    public func noteRing(_ note: PushNote?) -> Bool {
        guard note != ring else { return false }
        defaults.set(note.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.ringKey)
        return true
    }

    /// `user`: another person on this device is told anew.
    private static func fingerprint(_ r: Push.Registration, user: String) -> String {
        [user, r.origin, r.id, r.token, String(r.sandbox), r.name, r.permission.rawValue, String(r.critical), r.locale].joined(separator: "|")
    }

    public func isDue(_ r: Push.Registration, user: String, now: Date = Date()) -> Bool {
        guard let data = defaults.data(forKey: Self.toldKey), let told = try? JSONDecoder().decode(Told.self, from: data) else { return true }
        let age = now.timeIntervalSince(told.at)
        return told.fingerprint != Self.fingerprint(r, user: user) || age < 0 || age >= Self.interval
    }

    public func noteTold(_ r: Push.Registration, user: String, now: Date = Date()) {
        defaults.set(try? JSONEncoder().encode(Told(fingerprint: Self.fingerprint(r, user: user), at: now)), forKey: Self.toldKey)
        defaults.set(r.origin, forKey: Self.originKey)
    }

    /// After signing out: the next sign-in tells everything again. The id stays, it is the installation's.
    public func forget() {
        defaults.removeObject(forKey: Self.toldKey)
        defaults.removeObject(forKey: Self.originKey)
        defaults.removeObject(forKey: Self.ringKey)
    }

    /// Apple's test servers or the real ones, from the app's provisioning profile: a build from a Mac carries one that says
    /// "development", TestFlight one that says "production", and the App Store removes it.
    public static func isSandbox(profile: Data?) -> Bool {
        guard let profile, let start = profile.range(of: Data("<?xml".utf8)),
              let end = profile.range(of: Data("</plist>".utf8), in: start.lowerBound..<profile.endIndex),
              let plist = try? PropertyListSerialization.propertyList(from: profile[start.lowerBound..<end.upperBound], format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any] else { return false }
        return entitlements["aps-environment"] as? String == "development"
    }
}
