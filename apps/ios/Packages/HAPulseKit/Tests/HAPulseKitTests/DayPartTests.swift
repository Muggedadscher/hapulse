import Foundation
import Testing
@testable import HAPulseKit

/// The overview's greeting, its sky and the climate chip.
@Suite struct DayPartTests {
    static func entity(_ id: String, _ state: String = "home", _ attributes: [String: JSONValue] = [:]) -> HAEntity {
        HAEntity(entityId: id, state: state, attributes: attributes, context: [:], lastChangedMs: 0, lastUpdatedMs: 0)
    }

    @Test func theNightBelongsToTheEvening() {
        let parts = [0: DayPart.evening, 4: .evening, 5: .morning, 11: .morning, 12: .day, 16: .day, 17: .evening, 23: .evening]
        for (hour, part) in parts { #expect(DayPart(hour: hour) == part, "\(hour)") }
    }

    @Test func greets() {
        let l = Localizer(locale: .de)
        #expect(DayPart.morning.greeting(l, name: "Jannick") == "Guten Morgen, Jannick")
        #expect(DayPart.day.greeting(l, name: nil) == "Guten Tag")
        #expect(DayPart.evening.greeting(l, name: "") == "Guten Abend")
    }

    @Test func theFirstNameOfTheLinkedPerson() {
        let user = HAUser(id: "u1", name: "admin", isAdmin: true, isOwner: false)
        let anna = Self.entity("person.anna", "home", ["friendly_name": "Anna Muster", "user_id": "u1"])
        let bob = Self.entity("person.bob", "home", ["friendly_name": "Bob", "user_id": "u2"])
        #expect(Greeting.name(user: user, persons: ["person.bob": bob, "person.anna": anna]) == "Anna")
        #expect(Greeting.name(user: user, persons: ["person.bob": bob]) == "admin")
        #expect(Greeting.name(user: nil, persons: ["person.anna": anna]) == nil)
    }

    /// Date and weather stand on the sky in `label2`.
    @Test func theSkyLeavesTheWordsReadable() {
        func light(_ c: RGBA) -> Double {
            func f(_ v: Double) -> Double { v / 255 <= 0.03928 ? v / 255 / 12.92 : pow((v / 255 + 0.055) / 1.055, 2.4) }
            return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b)
        }
        for part in DayPart.allCases {
            for dark in [false, true] {
                let words = light(GlasColor.label2.value(dark: dark)), sky = part.sky(dark: dark)
                for ground in [light(sky.top), light(sky.middle)] {
                    #expect((max(words, ground) + 0.05) / (min(words, ground) + 0.05) >= 4.5, "\(part) dark \(dark)")
                }
            }
        }
    }

    @Test func theClimateFromColdToWarm() throws {
        func room(_ id: String, _ value: Double?, _ action: String = "idle") -> ClimateRoom {
            ClimateRoom(id: id, name: id, entity: Self.entity("climate.\(id)", "heat", ["hvac_action": .string(action)]),
                        temperature: value.map { RoomGlance(kind: .temperature, entityId: "climate.\(id)", value: $0) })
        }
        let l = Localizer(locale: .de)
        let span = try #require(ClimateSpan([room("a", 20.6), room("b", 15.8, "heating"), room("c", nil)]))
        #expect(span.text(l) == "16 bis 21°" && span.heating && !span.cooling)
        #expect(ClimateSpan([room("a", 20.6), room("b", 21.2)])?.text(l) == "21°")
        #expect(ClimateSpan([room("a", nil)]) == nil && ClimateSpan([]) == nil)
    }
}
