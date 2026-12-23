import Foundation
import HAPulseKit
import HAPulseUI

/// A switchable device of the session (lights, switches, fans, media players) as the frame's tiles show it. This is
/// the frame's stand-in until the real overview and rooms (stages 4 and 5) build on the Kit's rules; the data are
/// already the session's (demo or Home Assistant), and switching goes to Home Assistant.
struct ShellDevice: Identifiable, Hashable {
    let id: String
    let name: String
    /// `name` is the user's own one from the web's settings: shown as it is, the room's name stays in it
    let named: Bool
    let roomId: String?
    let room: String?
    let domain: String
    let state: String
    let isOn: Bool
    /// 0…100, dimmable lights that are on.
    let level: Double?
    /// a light with brightness (a colour mode other than `onoff`)
    let dimmable: Bool
    let icon: String
    let tone: HPTone

    static let domains: Set<String> = ["light", "switch", "fan", "media_player"]
    /// What the overview's favourites show (web `DEVICE_DOMAINS` of the devices card).
    static let favorable: Set<String> = domains.union(["vacuum"])
    /// What a tap runs (scene, button, script): their state is the time they last ran, not a state to show.
    static let runnable: Set<String> = ["scene", "button", "input_button", "script"]

    /// The session's devices, sorted by entity id, each with its room (Home Assistant area). Like the web, only what
    /// a user should see and switch: no hidden or disabled entities and no configuration or diagnostic ones (a
    /// child lock or auto-update switch); in a room, exactly the room's entities (`Room.domains`).
    @MainActor
    static func list(_ session: HomeSession) -> [ShellDevice] {
        var roomOf: [String: Room] = [:]
        for room in session.rooms {
            for (domain, ids) in room.domains where domains.contains(domain) {
                for id in ids { roomOf[id] = room }
            }
        }
        var entries: [String: EntityEntry] = [:]
        for entry in session.registries?.entities ?? [] { entries[entry.entityId] = entry }
        let all = session.visibleEntities
        let ids = all.keys.filter { id in
            guard domains.contains(Rooms.domainOf(id)) else { return false }
            if roomOf[id] != nil { return true }
            guard let entry = entries[id] else { return true } // no registry entry (or none loaded): nothing hides it
            return entry.entityCategory == nil && entry.hiddenBy == nil && entry.disabledBy == nil
        }
        return ids.sorted().compactMap { id in all[id].map { make($0, room: roomOf[id], ownName: session.settings.ownName(id)) } }
    }

    /// The name under the room's heading: without the room's name ("Bedroom Ceiling" → "Ceiling").
    var shortName: String { named ? name : room.map { RoomSections.stripRoomName(name, $0) } ?? name }

    /// The name where no heading names the room (favourites): with the room's name, once.
    var fullName: String {
        guard !named, let room, shortName == name, name.localizedCaseInsensitiveCompare(room) != .orderedSame else { return name }
        return "\(room) \(name)"
    }

    /// The detail's head has a switch: what toggles, and a humidifier (its tile opens the detail, as in the web).
    var hasSwitch: Bool { EntityDisplay.isToggleable(domain) || domain == "humidifier" }

    /// Switched by the app; not while Home Assistant does not reach the device (a tap then opens the detail).
    var canSwitch: Bool { EntityDisplay.isToggleable(domain) && reachable }

    /// The colour of its symbol: none while it is off, and never one for a blind.
    var symbolTone: HPTone? { isOn && tone != .neutral ? tone : nil }

    var reachable: Bool { state != "unavailable" && state != "unknown" }

    /// One entity as a tile shows it: icon and tone by domain, whether it is on, a light's brightness.
    static func make(_ e: HAEntity, room: Room?, ownName: String? = nil) -> ShellDevice {
        let id = e.entityId
        // a media player counts as on unless it is off (idle or paused players are on: toggling turns them off)
        let on: Bool = switch e.domain {
        case "media_player": !["off", "standby", "unavailable", "unknown"].contains(e.state)
        // a scene's or button's state is the time it last ran, not "on"
        case "sensor", "number", "input_number", "weather", "sun", "person", "binary_sensor", "scene", "button", "input_button", "script": false
        default: EntityDisplay.isFavoriteRelevant(e)
        }
        let level = e.attributes["brightness"]?.number.map { ($0 / 255 * 100).rounded() }
        let (icon, tone): (String, HPTone) = switch e.domain {
        case "fan": ("lucide.fan", .teal)
        case "media_player": ("lucide.tv", .blue)
        // yellow means light (Apple Home); the web also colours switches yellow
        case "switch", "input_boolean": ("lucide.power", .green)
        case "vacuum": ("lucide.\(EntityDisplay.icon(e))", .green)
        case "light": (id.contains("lamp") || id.contains("nightstand") || id.contains("desk") ? "lucide.lamp" : "lucide.lightbulb", .yellow)
        case "climate": ("lucide.\(EntityDisplay.icon(e))", .orange)
        case "humidifier": ("lucide.\(EntityDisplay.icon(e))", .blue)
        // a blind's colour would say heating (orange, as the accent): open is no state to warn of
        case "cover" where !Garage.isGarageDoor(e): ("lucide.\(EntityDisplay.icon(e))", .neutral)
        default: ("lucide.\(EntityDisplay.icon(e))", .accent)
        }
        let modes = e.attributes["supported_color_modes"]?.array?.compactMap(\.string) ?? []
        let dimmable = e.domain == "light" && (modes.contains { $0 != "onoff" } || (e.attributes["brightness"] ?? .null) != .null)
        return ShellDevice(id: id, name: ownName ?? e.friendlyName ?? id, named: ownName != nil, roomId: room?.id, room: room?.name, domain: e.domain,
                           state: e.state, isOn: on, level: on ? level : nil, dimmable: dimmable, icon: icon, tone: tone)
    }

    /// The state line of a tile: "80 %" for a dimmed light, otherwise Home Assistant's word for the state (the app's
    /// own on/off while Home Assistant's words are not loaded or miss the state).
    /// - Parameter withLevel: false where the brightness stands beside (the detail's slider): then "On"
    @MainActor
    func stateText(_ l: Localizer, _ session: HomeSession, withLevel: Bool = true) -> String {
        if withLevel, let level { return l.number(level, maxDecimals: 0) + " %" }
        let word = session.stateWord(l)
        // values with their unit, numbers and timestamps in the UI language (`formatEntityState`), else the word
        guard let e = session.entities[id] else { return word(domain, state, nil) }
        // a thermostat and a humidifier say what they do now ("Heizt"), not their mode
        if domain == "climate" || domain == "humidifier", reachable { return ClimateLook(e, session, l).action }
        // a blind says how far it is open, unless its word says it all (closed, moving)
        if domain == "cover", state == "open", !Garage.isGarageDoor(e), let p = e.attributes["current_position"]?.number, p < 100 {
            return l.t("cards.cover.percentOpen", ["percent": .number(p)])
        }
        return EntityDisplay.formatState(e, locale: l.locale.rawValue, label: word)
    }
}

extension HomeSession {
    /// The word for a state: Home Assistant's own one, the app's on/off while those are not loaded or miss the state.
    func stateWord(_ l: Localizer) -> EntityDisplay.Label {
        let res = stateTranslations
        return { domain, state, deviceClass in
            if let ha = EntityDisplay.lookup(res, domain: domain, state: state, deviceClass: deviceClass) { return ha }
            if state == "on" || state == "off" { return l.t(state == "on" ? "cards.sensor.on" : "cards.sensor.off") }
            return EntityDisplay.label(l, res, domain: domain, state: state, deviceClass: deviceClass)
        }
    }

    /// Any entity as the detail shows it, with the room it belongs to.
    func device(_ id: String?) -> ShellDevice? {
        guard let id, let e = entities[id] else { return nil }
        return ShellDevice.make(e, room: rooms.first { $0.domains[e.domain]?.contains(id) == true }, ownName: settings.ownName(id))
    }

    /// The name an entity goes by: the user's own one, else Home Assistant's.
    func name(of e: HAEntity) -> String { settings.ownName(e.entityId) ?? e.friendlyName ?? e.entityId }

    /// Runs a service on one entity (a scene, a button); the result arrives with the entity subscription, a failure
    /// shows its notice.
    func run(_ id: String, _ domain: String, _ service: String, feel kind: Feedback.Kind? = nil) {
        send(domain, service, target: ["entity_id": .string(id)], feel: kind)
    }

    /// Switches a device on or off (`<domain>.toggle`); the new state arrives with the entity subscription.
    func toggle(_ id: String) {
        send(Rooms.domainOf(id), "toggle", target: ["entity_id": .string(id)], feel: .tap)
    }

    /// Sets a light's brightness (0…100); below 3 turns it off, like the web.
    func setLevel(_ id: String, _ level: Double) {
        if level >= 3 {
            send("light", "turn_on", data: ["brightness": .number((level / 100 * 255).rounded())], target: ["entity_id": .string(id)])
        } else {
            send("light", "turn_off", target: ["entity_id": .string(id)])
        }
    }
}
