import Foundation

/// What this home can report: only that stands on the page, so nobody waits for a notification that cannot come.
public struct PushOffers: Equatable, Sendable {
    public enum Danger: String, CaseIterable, Sendable {
        case smoke, gas, leak, alarm
    }

    public var ring = false
    public var rain = false
    public var waste = false
    /// the names of the cameras that recognise people; empty: no such row
    public var cameras: [String] = []
    public var dangers: [Danger] = []
    /// something for the Lock Screen: an oven or a garage door
    public var live = false

    public init() {}

    /// The service's own rules (`apps/push/src/rules.ts`): danger sensors by their device class, hidden ones too.
    public static func dangers(_ entities: some Sequence<HAEntity>) -> [Danger] {
        var found: Set<Danger> = []
        for e in entities {
            if e.domain == "alarm_control_panel" { found.insert(.alarm) }
            guard e.domain == "binary_sensor" else { continue }
            switch e.attributes["device_class"]?.string {
            case "smoke": found.insert(.smoke)
            case "gas", "carbon_monoxide": found.insert(.gas)
            case "moisture": found.insert(.leak)
            default: break
            }
        }
        return Danger.allCases.filter(found.contains)
    }

    /// The service's rule (`apps/push/src/live.ts`): an oven of Home Connect, or a garage door.
    public static func hasLive(_ entities: some Sequence<HAEntity>, _ registries: Registries?) -> Bool {
        registries?.entities.contains { $0.platform == "home_connect" && $0.translationKey == "oven_current_cavity_temperature" } == true
            || entities.contains { Garage.isGarageDoor($0) }
    }

    public static func hasRain(_ entities: some Sequence<HAEntity>) -> Bool {
        var weather = false, window = false
        for e in entities {
            if e.domain == "weather" { weather = true }
            if e.domain == "binary_sensor", e.attributes["device_class"]?.string == "window" { window = true }
        }
        return weather && window
    }
}

/// The page's words that depend on something.
public enum PushText {
    /// "Rauch, Wasser und Alarm"
    public static func dangers(_ d: [PushOffers.Danger], _ l: Localizer) -> String {
        list(d.map { l.t("notify.danger.\($0.rawValue)") }, l)
    }

    /// "Pool, nur wenn niemand zu Hause ist"; with many cameras without their names.
    public static func person(_ cameras: [String], _ l: Localizer) -> String {
        guard !cameras.isEmpty, cameras.count <= 2 else { return l.t("notify.person.noteAll") }
        return l.t("notify.person.note", ["cameras": .text(list(cameras, l))])
    }

    public static func ring(_ p: Push.Prefs, _ l: Localizer) -> String {
        l.t(!p.ring ? "notify.off" : p.ringPicture ? "notify.ring.withPicture" : "notify.ring.noPicture")
    }

    public static func device(_ s: Push.Device.State, _ l: Localizer) -> String { l.t("notify.device.\(s.rawValue)") }

    /// A name nobody has to type: iOS tells an app only "iPhone".
    public static func deviceName(pad: Bool, person: String?, _ l: Localizer) -> String {
        let device = pad ? "iPad" : "iPhone"
        guard let first = person?.split(separator: " ").first, !first.isEmpty else { return device }
        return l.t("notify.device.name", ["device": .text(device), "name": .text(String(first))])
    }

    public static func list(_ parts: [String], _ l: Localizer) -> String {
        parts.formatted(.list(type: .and).locale(Locale(identifier: l.locale.rawValue)))
    }

    /// The replies as the page lists them, each with whether it stands in the notification: those not switched off, and of
    /// them only as many as fit.
    public static func replies(_ options: [String], off: [String]) -> [(text: String, on: Bool)] {
        var left = Push.maxReplies
        return options.map { text in
            let on = !off.contains(text) && left > 0
            if on { left -= 1 }
            return (text, on)
        }
    }

    /// `ringRepliesOff` after a tap on the switch of `text`. Switching on a third switches off the last of the others.
    public static func setReply(_ text: String, on: Bool, options: [String], off: [String]) -> [String] {
        var shown = replies(options, off: off).filter(\.on).map(\.text)
        if on, !shown.contains(text) {
            if shown.count >= Push.maxReplies { shown.removeLast() }
            shown.append(text)
        } else if !on {
            shown.removeAll { $0 == text }
        }
        // replies of a doorbell that is away just now stay as they were
        return off.filter { !options.contains($0) } + options.filter { !shown.contains($0) }
    }
}
