import Foundation
import Testing
@testable import HAPulseKit

/// Main room, climate and blinds of the overview.
@Suite struct OverviewControlsTests {
    private func entity(_ id: String, _ state: String, _ a: [String: JSONValue] = [:]) -> HAEntity {
        HAEntity(entityId: id, state: state, attributes: a, context: [:], lastChangedMs: 0, lastUpdatedMs: 0)
    }
    private func room(_ id: String, _ domains: [String: [String]]) -> Room {
        Room(id: id, name: id.uppercased(), icon: nil, picture: nil, entityIds: domains.values.flatMap { $0 }, domains: domains, domainOrder: domains.keys.sorted())
    }
    private func lookup(_ list: [HAEntity]) -> (String) -> HAEntity? {
        let map = Dictionary(uniqueKeysWithValues: list.map { ($0.entityId, $0) })
        return { map[$0] }
    }

    @Test func mainRoom() {
        let rooms = [room("a", ["light": ["light.a"]]), room("b", ["media_player": ["media_player.b"], "binary_sensor": ["binary_sensor.b"]]),
                     room("c", ["light": ["light.c"]])]
        func pick(_ a: String, _ c: String, playing: Bool = true, held: String? = nil) -> String? {
            MainRoom.pick(rooms, held: held, lookup([entity("light.a", a), entity("light.c", c), entity("media_player.b", playing ? "playing" : "idle"),
                                                     entity("binary_sensor.b", "on", ["device_class": "motion"])]))?.id
        }
        #expect(pick("off", "on") == "c")
        #expect(pick("on", "on") == "a") // equal: the first
        #expect(pick("off", "off") == "b")
        #expect(pick("off", "off", playing: false) == "b") // motion alone
        #expect(pick("on", "off", held: "c") == "c")
        #expect(pick("on", "off", held: "gone") == "a")
        #expect(MainRoom.pick([], { _ in nil }) == nil)
        #expect(MainRoom.pick(rooms, { _ in nil })?.id == "a") // nothing active: the first room
    }

    @Test func climateRooms() {
        let rooms = [room("a", ["climate": ["climate.a", "climate.a2"], "sensor": ["sensor.a"]]), room("b", ["light": ["light.b"]]),
                     room("c", ["climate": ["climate.c"]]), room("d", ["climate": ["climate.gone"]])]
        let find = lookup([entity("climate.a", "heat", ["current_temperature": 19]), entity("climate.c", "off", ["current_temperature": 17.3]),
                           entity("sensor.a", "20.4", ["device_class": "temperature", "unit_of_measurement": "°C"])])
        let list = ClimateRoom.list(rooms, find)
        #expect(list.map(\.id) == ["a", "c"])
        #expect(list.map(\.temperature?.value) == [20.4, 17.3])
        #expect(ClimateRoom.list(rooms, source: { $0 == "a" ? "climate.a" : nil }, find).first?.temperature?.value == 19)
    }

    /// The point on the ring at a fraction, for the finger.
    private func point(_ f: Double) -> (x: Double, y: Double) {
        let a = (SetpointRing.start + SetpointRing.sweep * f) * .pi / 180
        return (70 * cos(a), 70 * sin(a))
    }

    @Test func ringUnderTheFinger() {
        let ring = SetpointRing(unit: .celsius)
        let sp = ClimateSetpoint(["temperature": 21, "min_temp": 5, "max_temp": 30, "target_temp_step": 0.5], unit: .celsius)
        func value(_ f: Double, from: Double = 20, _ s: ClimateSetpoint? = nil) -> Double {
            let p = point(f)
            return ring.value(x: p.x, y: p.y, from: from, s ?? sp)
        }
        for v in stride(from: 10.0, through: 30, by: 0.5) { #expect(value(ring.fraction(v), from: v) == v) }
        #expect(value(0.511) == 20) // 20.22 → the nearest step
        #expect(value(0.52) == 20.5)
        // the gap at the bottom keeps the end the finger came from
        let bottom = (x: 0.0, y: 70.0)
        #expect(ring.value(x: bottom.x, y: bottom.y, from: 28, sp) == 30)
        #expect(ring.value(x: bottom.x, y: bottom.y, from: 12, sp) == 10)
        #expect(value(0.02, from: 29) == 30 && value(0.98, from: 11) == 10)
        // a target beyond the ring (frost guard at 5°) stays while the finger is at the end
        #expect(value(0, from: 5) == 5 && value(0.1, from: 5) == 12)
        #expect(value(0.01, from: 5) == 5 && value(0.03, from: 5) == 10.5)
        let hot = ClimateSetpoint(["temperature": 32, "min_temp": 5, "max_temp": 35, "target_temp_step": 0.5], unit: .celsius)
        #expect(value(1, from: 32, hot) == 32 && value(0.99, from: 32, hot) == 32 && value(0.9, from: 32, hot) == 28)
        // the thermostat's own limits win
        let narrow = ClimateSetpoint(["temperature": 21, "min_temp": 16, "max_temp": 25], unit: .celsius)
        #expect(value(0.05, from: 17, narrow) == 16 && value(0.95, from: 24, narrow) == 25)
        #expect(ring.value(x: 0, y: 0, from: 21, sp) == 21)
        #expect(SetpointRing(unit: .fahrenheit).fraction(68) == 0.5)
        #expect(ring.fraction(5) == 0 && ring.fraction(40) == 1)
    }

    @Test func blindRooms() {
        let rooms = [room("a", ["cover": ["cover.1", "cover.2", "cover.gone"]]), room("b", ["cover": ["cover.garage"]]), room("c", ["cover": ["cover.off"]])]
        let list = BlindRoom.list(rooms, lookup([
            entity("cover.1", "open", ["current_position": 40, "supported_features": 15]), entity("cover.2", "closed", ["supported_features": 11]),
            entity("cover.garage", "open", ["device_class": "garage"]), entity("cover.off", "unavailable"),
        ]))
        #expect(list.map(\.id) == ["a"])
        #expect(list.first?.open == 20 && list.first?.state == .partly(20))
        #expect(list.first?.positionable == ["cover.1"])
        func state(_ covers: HAEntity...) -> BlindRoom.State { BlindRoom(id: "x", name: "x", covers: covers).state }
        #expect(state(entity("cover.1", "open")) == .open)
        #expect(state(entity("cover.1", "closed")) == .closed)
        #expect(state(entity("cover.1", "open", ["current_position": 100]), entity("cover.2", "closing", ["current_position": 100])) == .moving)
        #expect(state(entity("cover.1", "open", ["current_position": 50]), entity("cover.2", "open", ["current_position": 51])) == .partly(50))
    }

    /// The only blind of a room goes by the room's name; one without a connection still counts, a garage door does not.
    @Test func aRoomsOnlyBlind() {
        let states = lookup([entity("cover.1", "open"), entity("cover.off", "unavailable"), entity("cover.garage", "open", ["device_class": "garage"])])
        #expect(BlindRoom.isAlone(room("a", ["cover": ["cover.1"]]), states))
        #expect(BlindRoom.isAlone(room("a", ["cover": ["cover.1", "cover.garage", "cover.gone"]]), states))
        #expect(!BlindRoom.isAlone(room("a", ["cover": ["cover.1", "cover.off"]]), states))
        #expect(!BlindRoom.isAlone(room("a", [:]), states))
    }

    @Test func whatABlindCanStillDo() {
        func room(_ covers: HAEntity...) -> BlindRoom { BlindRoom(id: "x", name: "x", covers: covers) }
        func at(_ id: String, _ p: Double, _ state: String = "open", _ features: Double = 15) -> HAEntity {
            entity(id, state, ["current_position": .number(p), "supported_features": .number(features)])
        }
        #expect(!room(at("cover.1", 100)).canOpen && room(at("cover.1", 100)).canClose)
        #expect(room(at("cover.1", 0, "closed")).canOpen && !room(at("cover.1", 0, "closed")).canClose)
        #expect(room(at("cover.1", 100, "opening")).canOpen)
        // without a position "open" can mean halfway
        #expect(room(entity("cover.1", "open")).canOpen && room(entity("cover.1", "open")).canClose)
        #expect(room(entity("cover.1", "unknown")).canOpen && room(entity("cover.1", "unknown")).canClose)
        #expect(!room(entity("cover.1", "closed")).canClose)
        // one up and one down are 50 on average, but neither stands there
        #expect(!room(at("cover.1", 0, "closed"), at("cover.2", 100)).stands(at: 50))
        #expect(room(at("cover.1", 50), at("cover.2", 100, "open", 3)).stands(at: 50))
        #expect(!room(at("cover.1", 50, "closing")).stands(at: 50))
    }
}
