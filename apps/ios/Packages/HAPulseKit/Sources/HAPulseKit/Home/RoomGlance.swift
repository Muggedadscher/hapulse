import Foundation

/// The room's temperature or humidity with the entity it comes from (port of `roomGlance.ts` and
/// `roomTemperature.ts`): a tap on it opens that entity's detail.
public struct RoomGlance: Equatable, Sendable, Identifiable {
    public enum Kind: String, Sendable { case temperature, humidity }
    public var kind: Kind
    public var entityId: String
    public var value: Double
    /// The sensor's unit; nil for a thermostat's current temperature (Home Assistant's unit).
    public var unit: String?
    public var id: Kind { kind }

    /// - Parameter temperatureSource: the admin's choice (`customization.roomTemperatureSource[area]`). A chosen
    ///   source without a number shows nothing; a choice that no longer belongs to the room counts as none.
    public static func list(_ room: Room, temperatureSource: String? = nil, _ entity: (String) -> HAEntity?) -> [RoomGlance] {
        [temperature(room, source: temperatureSource, entity), humidity(room, entity)].compactMap { $0 }
    }

    public static func temperature(_ room: Room, source: String? = nil, _ entity: (String) -> HAEntity?) -> RoomGlance? {
        let climates = room.domains["climate"] ?? []
        let sensors = room.domains["sensor"] ?? []
        func isTemperature(_ e: HAEntity) -> Bool { e.attributes["device_class"]?.string == "temperature" }
        func climate(_ e: HAEntity) -> RoomGlance? {
            e.attributes["current_temperature"]?.number.map { RoomGlance(kind: .temperature, entityId: e.entityId, value: $0) }
        }
        if let source {
            if climates.contains(source) { return entity(source).flatMap(climate) }
            if sensors.contains(source) {
                // a room entity without a state yet still counts: it shows nothing, never the automatic one
                guard let e = entity(source) else { return nil }
                if isTemperature(e) { return sensor(e, .temperature) }
            }
        }
        for id in sensors {
            if let e = entity(id), isTemperature(e), let g = sensor(e, .temperature) { return g }
        }
        // only the first thermostat that exists
        return climates.lazy.compactMap(entity).first.flatMap(climate)
    }

    private static func humidity(_ room: Room, _ entity: (String) -> HAEntity?) -> RoomGlance? {
        for id in room.domains["sensor"] ?? [] {
            if let e = entity(id), e.attributes["device_class"]?.string == "humidity", let g = sensor(e, .humidity) { return g }
        }
        return nil
    }

    private static func sensor(_ e: HAEntity, _ kind: Kind) -> RoomGlance? {
        let unit = e.attributes["unit_of_measurement"]?.string
        return JSCompare.parseFloat(e.state).map {
            RoomGlance(kind: kind, entityId: e.entityId, value: $0, unit: unit?.isEmpty == false ? unit : nil)
        }
    }
}
