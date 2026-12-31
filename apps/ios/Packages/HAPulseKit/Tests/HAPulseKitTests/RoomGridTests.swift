import Foundation
import Testing
@testable import HAPulseKit

/// Every room follows one rule (`RoomGrid`): rows reach both edges, neighbours end on one line, the order stays.
struct RoomGridTests {
    typealias Section = RoomGrid.Section
    typealias Item = RoomGrid.Item

    static func tiles(_ n: Int, _ item: Item = .tile) -> Section { Section(head: 24, items: Array(repeating: item, count: n)) }
    static let plan = Section(head: 24, items: [.stepper, .card])

    /// The heights on the iPad: tile 76, thermostat 76, blind 120, the heating plan 290 (to set up: 126), a camera 16:9 with its line.
    static func place(_ sections: [Section], _ width: Double, card: Double = 290, blinds: Int? = nil) -> RoomGrid.Result {
        RoomGrid.place(sections, width: width) { s, i, _ in sections[s].items[i] == .card ? card : s == blinds ? 120 : 76 }
    }

    /// What must hold in every room: nothing overlaps, everything inside, both edges reached in every row.
    static func check(_ result: RoomGrid.Result, _ width: Double, edges: Bool = true, _ note: String = "") {
        let all = result.sections.flatMap { [$0.head] + $0.items }
        for (i, a) in all.enumerated() {
            #expect(a.x >= -0.01 && a.x + a.width <= width + 0.01 && a.y >= -0.01 && a.bottom <= result.height + 0.01, "\(note)")
            for b in all[(i + 1)...] {
                let apart = a.x + a.width <= b.x + 0.01 || b.x + b.width <= a.x + 0.01 || a.bottom <= b.y + 0.01 || b.bottom <= a.y + 0.01
                #expect(apart, "\(note): \(a) \(b)")
            }
        }
        let items = result.sections.flatMap(\.items)
        #expect(abs((items.map(\.bottom).max() ?? 0) - result.height) < 0.5, "\(note)")
        guard edges else { return }
        // the lowest line: what ends there reaches from edge to edge
        let last = items.filter { abs($0.bottom - result.height) < 1 }
        #expect((last.map(\.x).min() ?? 9) < 0.5 && (last.map { $0.x + $0.width }.max() ?? 0) > width - 0.5, "\(note)")
    }

    /// Lights, climate with its card, media, switch, sensors: the card's column and the three small sections end together.
    @Test func aHighCardStandsBesideWhatIsAsHigh() {
        let room = [Self.tiles(4), Self.plan, Self.tiles(1), Self.tiles(1), Self.tiles(3)]
        let r = Self.place(room, 1430, card: 126)
        Self.check(r, 1430)
        #expect(r.open < 1)
        #expect(Set(r.sections[0].items.map(\.y)).count == 1) // the lights are one row
        #expect(r.sections[2].head.y == r.sections[1].head.y && r.sections[2].head.x > 1430 / 2)
        #expect(r.sections[2].head.y == r.sections[3].head.y) // media and switch beside each other
        #expect(abs(r.sections[1].items[1].bottom - r.sections[4].items[0].bottom) < 1)
    }

    /// One light, climate, blinds, sensors.
    @Test func smallSectionsShareARow() {
        let room = [Self.tiles(1), Self.plan, Self.tiles(4, .wide), Self.tiles(5)]
        let r = Self.place(room, 1430, card: 126, blinds: 2)
        Self.check(r, 1430)
        #expect(r.open < 1)
        #expect(r.sections[0].items[0].y == r.sections[1].items[0].y)
        // with the plan set up its card is high: still on one line
        let high = Self.place(room, 1430, blinds: 2)
        Self.check(high, 1430)
        #expect(high.open < 1)
    }

    /// A high heating plan with little beside it: it stands by itself, the thermostat and the light share the other column.
    @Test func aHighCardWithLittleElse() {
        let r = Self.place([Self.plan, Self.tiles(1)], 1120)
        Self.check(r, 1120)
        #expect(r.open < 1 && r.height == 320)
        #expect(r.sections[0].items[1].x > 560 && r.sections[1].items[0].x == 0)
        // between two sections: a column of its own, the others keep their order beside it
        let middle = Self.place([Self.tiles(2), Self.plan, Self.tiles(3)], 870)
        #expect(middle.open < 1 && middle.sections[1].head.x > 435 && middle.sections[2].head.x == 0)
    }

    @Test func aRoomOfOneSmallSectionStaysSmall() {
        let r = Self.place([Self.tiles(1)], 1100)
        #expect(r.sections[0].items[0].width == 420)
        #expect(Self.place([], 1100).height == 0)
        // three small ones are one row
        let row = Self.place([Self.tiles(1), Self.tiles(1), Self.tiles(2)], 1100)
        Self.check(row, 1100)
        #expect(Set(row.sections.map(\.head.y)).count == 1)
    }

    /// Any room, on every width an iPad has: nothing overlaps, no tile gets much higher, the ends meet.
    @Test("Nothing gets narrower than its name and buttons need")
    func nothingTooNarrow() {
        let r = Self.place([Self.tiles(1), Self.plan, Self.tiles(2), Self.tiles(1)], 568, card: 126)
        Self.check(r, 568)
        #expect(r.sections[1].items.map(\.width) == [568, 568])
        #expect(Self.place([Self.tiles(4, .stepper)], 600).sections[0].items[0].width == 600)
        #expect(Self.place([Self.tiles(4, .wide)], 600).sections[0].items[0].width == 295)
    }

    @Test func everyRoomEndsOnOneLine() {
        var seed: UInt64 = 7
        func next(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int((seed >> 33) % UInt64(n)) }
        for _ in 0..<150 {
            var room: [Section] = []
            if next(5) > 0 { room.append(Self.tiles(1 + next(6))) }
            let plan = next(2) == 0
            if plan { room.append(Section(head: 24, items: Array(repeating: .stepper, count: 1 + next(2)) + [.card])) }
            var blinds: Int?
            if next(2) == 0 { blinds = room.count; room.append(Self.tiles(1 + next(5), .wide)) }
            for _ in 0..<next(4) { room.append(Self.tiles(1 + next(5))) }
            if room.count < 2 { continue }
            for width in [568.0, 700, 780, 870, 1000, 1120, 1430] {
                let note = "\(room.map { $0.items.count }) plan \(plan) at \(width)"
                let r = Self.place(room, width, card: next(2) == 0 ? 126 : 290, blinds: blinds)
                // a room of two tiles stays as small as they are
                let small = Double(room.flatMap(\.items).count) * RoomGrid.widestAlone < width
                Self.check(r, width, edges: r.open < 1 && !small, note)
                if r.open > 8 { Issue.record("open \(Int(r.open)): \(note)") }
            }
        }
    }
}
