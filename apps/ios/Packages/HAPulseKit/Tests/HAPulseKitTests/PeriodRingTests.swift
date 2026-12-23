import Testing
@testable import HAPulseKit

/// The ring of the period editor: its geometry against the web's, moving a whole period (only in the app) by hand.
struct PeriodRingTests {
    let g: JSONValue

    init() throws { g = try Golden.load("period-ring", as: JSONValue.self) }

    @Test func geometryLikeTheWeb() throws {
        let angles = g["angle"]?.array ?? [], turns = g["turn"]?.array ?? []
        #expect(angles.count == 8 && turns.count == 81)
        for c in angles {
            let a = PeriodRing.angle(x: try #require(c["x"]?.number), y: try #require(c["y"]?.number), cx: 145, cy: 145)
            #expect(abs(a - (c["angle"]?.number ?? -1)) < 1e-9)
        }
        for c in turns {
            let t = PeriodRing.turn(from: try #require(c["from"]?.number), to: try #require(c["to"]?.number))
            #expect(abs(t - (c["turn"]?.number ?? 999)) < 1e-9)
        }
    }

    @Test func overlappingKnobsLikeTheWeb() throws {
        let cases = g["overlap"]?.array ?? []
        #expect(!cases.isEmpty)
        for c in cases {
            let edge = PeriodRing.overlapEdge(HeatingTests.blocks(c["periods"]), Int(try #require(c["index"]?.number)), clockwise: c["clockwise"]?.bool == true)
            #expect(edge.rawValue == c["edge"]?.string, "\(c)")
        }
    }

    @Test func periodUnderTheFinger() {
        let p = [TimePeriod(from: "06:00", to: "12:00"), TimePeriod(from: "13:00", to: "24:00")]
        #expect(PeriodRing.period(p, at: 135) == 0)
        #expect(PeriodRing.period(p, at: 300) == 1)
        #expect(PeriodRing.period(p, at: 45) == nil)
        #expect(PeriodRing.period(p, at: 85) == nil)
        #expect(PeriodRing.period(p, at: 85, slack: 9) == 0)
        // between two the nearer one; the cap of a period that ends at midnight reaches past it
        #expect(PeriodRing.period(p, at: 184, slack: 14) == 0)
        #expect(PeriodRing.period(p, at: 191, slack: 14) == 1)
        #expect(PeriodRing.period(p, at: 5, slack: 9) == 1)
    }

    @Test func shiftKeepsTheLengthAndStops() {
        let p = [TimePeriod(from: "02:00", to: "03:00"), TimePeriod(from: "12:00", to: "13:15"), TimePeriod(from: "20:00", to: "24:00")]
        #expect(TimePeriods.shift(p, 1, from: 843)[1] == TimePeriod(from: "14:05", to: "15:20"))
        #expect(TimePeriods.shift(p, 1, from: 1400)[1] == TimePeriod(from: "18:45", to: "20:00"))
        #expect(TimePeriods.shift(p, 1, from: 0)[1] == TimePeriod(from: "03:00", to: "04:15"))
        #expect(TimePeriods.shift(p, 0, from: -50)[0] == TimePeriod(from: "00:00", to: "01:00"))
        #expect(TimePeriods.shift(p, 2, from: 1435)[2] == p[2])
        let whole = [TimePeriod(from: "00:00", to: "24:00")]
        #expect(TimePeriods.shift(whole, 0, from: 300) == whole)
        // the others stay
        #expect(TimePeriods.shift(p, 1, from: 843)[0] == p[0] && TimePeriods.shift(p, 1, from: 843)[2] == p[2])
    }
}
