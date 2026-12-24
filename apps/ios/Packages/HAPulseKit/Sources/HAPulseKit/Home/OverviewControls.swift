import Foundation

/// The overview's main room (web `HeroRoomCard`): the most active one.
public enum MainRoom {
    /// The room you act in stays the card's room this long. It would otherwise jump to the next one under the finger,
    /// e.g. when the room's last light goes off.
    public static let hold: TimeInterval = 60

    /// Lights that are on count most, then music, then motion; the first of equal rooms wins.
    public static func pick(_ rooms: [Room], held: String? = nil, _ entity: (String) -> HAEntity?) -> Room? {
        if let held, let room = rooms.first(where: { $0.id == held }) { return room }
        var best: (room: Room, score: Int)?
        for room in rooms {
            let s = Rooms.summary(room, entity: entity)
            let score = s.lightsOn * 10 + (s.mediaPlaying ? 5 : 0) + (s.anyMotion ? 3 : 0)
            if score > (best?.score ?? -1) { best = (room, score) }
        }
        return best?.room
    }
}

/// The rooms of the climate card (web `ClimateCard`): a room's first thermostat and the room's temperature.
public struct ClimateRoom: Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var entity: HAEntity
    public var temperature: RoomGlance?

    /// - Parameter source: the admin's temperature source of a room (`customization.roomTemperatureSource`).
    public static func list(_ rooms: [Room], source: (String) -> String? = { _ in nil }, _ entity: (String) -> HAEntity?) -> [ClimateRoom] {
        rooms.compactMap { room in
            guard let id = room.domains["climate"]?.first, let e = entity(id) else { return nil }
            return ClimateRoom(id: room.id, name: room.name, entity: e,
                               temperature: RoomGlance.temperature(room, source: source(room.id), entity))
        }
    }
}

/// The climate card's ring: three quarters of a circle, open at the bottom, 10–30 °C (50–86 °F) as in the web.
public struct SetpointRing: Equatable, Sendable {
    /// Where the ring starts, in degrees clockwise from three o'clock, and how far it goes.
    public static let start = 135.0
    public static let sweep = 270.0

    public var low: Double
    public var high: Double

    public init(unit: TemperatureUnit?) {
        (low, high) = unit == .fahrenheit ? (50, 86) : (10, 30)
    }

    /// 0…1 along the ring; a value beyond its ends stays at the end.
    public func fraction(_ value: Double) -> Double { Swift.max(0, Swift.min(1, (value - low) / (high - low))) }

    /// The setpoint under the finger at `x`, `y` from the ring's centre (y downwards), on the thermostat's grid and
    /// within its limits.
    ///
    /// `from`: the value shown now. The gap at the bottom belongs to the end the finger comes from, so that sliding on
    /// past an end never jumps to the other one.
    public func value(x: Double, y: Double, from: Double, _ sp: ClimateSetpoint) -> Double {
        guard sp.step > 0, x != 0 || y != 0 else { return from }
        var turn = (atan2(y, x) * 180 / .pi - Self.start).truncatingRemainder(dividingBy: 360)
        if turn < 0 { turn += 360 }
        let was = fraction(from)
        var f = turn / Self.sweep
        if f > 1 || abs(f - was) > 0.5 { f = was < 0.5 ? 0 : 1 }
        // an end of the ring is not the thermostat's end: a target beyond it stays until the finger is half a step away
        // from the end
        let near = sp.step / 2 / (high - low)
        if (from < low && f < near) || (from > high && f > 1 - near) { return from }
        let raw = low + f * (high - low)
        let grid = (raw / sp.step + 0.5).rounded(.down) * sp.step
        return (Swift.min(sp.max, Swift.max(sp.min, grid)) * 100).rounded() / 100
    }
}

/// The rooms of the blinds card (web `BlindsCard`), without garage doors and blinds that cannot be reached.
public struct BlindRoom: Equatable, Sendable, Identifiable {
    public enum State: Equatable, Sendable {
        case open, closed, moving
        /// Percent open.
        case partly(Int)
    }

    public var id: String
    public var name: String
    public var covers: [HAEntity]

    public init(id: String, name: String, covers: [HAEntity]) {
        self.id = id
        self.name = name
        self.covers = covers
    }

    public static func list(_ rooms: [Room], _ entity: (String) -> HAEntity?) -> [BlindRoom] {
        rooms.compactMap { room in
            let covers = (room.domains["cover"] ?? []).compactMap(entity).filter { $0.state != "unavailable" && !Garage.isGarageDoor($0) }
            return covers.isEmpty ? nil : BlindRoom(id: room.id, name: room.name, covers: covers)
        }
    }

    /// Whether the room has one blind only, counting those without a connection, which `covers` leaves out: then it can go by
    /// the room's name.
    public static func isAlone(_ room: Room, _ entity: (String) -> HAEntity?) -> Bool {
        (room.domains["cover"] ?? []).compactMap(entity).count { !Garage.isGarageDoor($0) } == 1
    }

    /// Percent open on average; a blind without a position counts as open unless it is closed.
    public var open: Int {
        guard !covers.isEmpty else { return 0 }
        let closed = covers.map { e in
            e.attributes["current_position"]?.number.map { 100 - $0 } ?? (e.state == "closed" ? 100 : 0)
        }
        // rounded as "closed", like the web: 49.5 % closed are 50, so 50 open
        let average = closed.reduce(0, +) / Double(closed.count)
        return 100 - Int(Swift.max(0, Swift.min(100, (average + 0.5).rounded(.down))))
    }

    public var state: State {
        if covers.contains(where: { $0.state == "opening" || $0.state == "closing" }) { return .moving }
        return open >= 100 ? .open : open <= 0 ? .closed : .partly(open)
    }

    /// Whether "Open" and "Close" can still do something: a blind that does not say how far it is open may stand anywhere
    /// unless it is closed.
    public var canOpen: Bool { state == .moving || !covers.allSatisfy { Self.position($0) == 100 } }
    public var canClose: Bool {
        state == .moving || !covers.allSatisfy { Self.position($0).map { $0 == 0 } ?? ($0.state == "closed") }
    }

    /// Every blind that takes a position already stands there, and none is on its way.
    public func stands(at position: Int) -> Bool {
        let ids = positionable
        return state != .moving && covers.allSatisfy { !ids.contains($0.entityId) || Self.position($0) == Double(position) }
    }

    private static func position(_ e: HAEntity) -> Double? { e.attributes["current_position"]?.number }

    /// The blinds that take a position (`CoverEntityFeature.SET_POSITION` = 4): dragging moves only these.
    public var positionable: [String] {
        covers.filter { e in
            e.attributes["supported_features"]?.number.flatMap { Int(exactly: $0) }.map { $0 & 4 != 0 } ?? false
        }.map(\.entityId)
    }
}
