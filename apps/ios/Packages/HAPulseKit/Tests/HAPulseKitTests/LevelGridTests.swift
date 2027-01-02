import Foundation
import Testing
@testable import HAPulseKit

/// "Alles endet auf einer Linie": the columns of a page end together (`LevelGrid`).
@Suite struct LevelGridTests {
    typealias Card = LevelGrid.Card

    /// The overview's cards as measured on the approved drawings: how high each can be.
    private static func home(_ columns: Int, without hidden: Set<String> = [], grown: Double = 0) -> (ids: [String], cards: [Card]) {
        let camera = Card(span: 2, heights: [columns == 4 ? 538...643 : 558...663])
        let energy = columns == 4 ? 487.0 : 445, climate = (columns == 4 ? 412.0 : 431) + grown, blinds = columns == 4 ? 286.0 : 302
        let security = columns == 4 ? 380.0 : 364
        let all: [(String, Card)] = [
            ("nvr", camera),
            ("climate", Card(height: climate)),
            ("energy", Card(heights: [energy...(energy + 40)])),
            ("security", Card(heights: [security...(security + 84)])),
            ("blinds", Card(height: blinds)),
            ("waste", Card(heights: LevelGrid.rows(2, 5, low: 172, high: 352, spread: 14))),
            ("activity", Card(heights: LevelGrid.rows(2, 10, low: 162, high: 610, spread: 14)))
        ]
        let shown = all.filter { !hidden.contains($0.0) }
        return (shown.map(\.0), shown.map(\.1))
    }

    /// Nothing lies on another card, everything is inside, and every height is one the card can take (the last few points excepted).
    private func check(_ cards: [Card], _ r: LevelGrid.Result, _ note: String) {
        for (i, a) in r.slots.enumerated() {
            #expect(a.column >= 0 && a.column + a.span <= a.columns, "\(note): \(i)")
            #expect(a.y + a.height <= r.height + 0.01, "\(note): \(i)")
            #expect(cards[i].heights.contains { $0.lowerBound - 0.01 <= a.height && a.height <= $0.upperBound + (r.open > 0.5 && $0.upperBound > $0.lowerBound ? 16 : 0) + 0.01 }, "\(note): \(i) \(a.height)")
            for (j, b) in r.slots.enumerated() where j > i && a.columns == b.columns && a.column < b.column + b.span && b.column < a.column + a.span {
                #expect(a.y + a.height + LevelGrid.gap <= b.y + 0.01 || b.y + b.height + LevelGrid.gap <= a.y + 0.01, "\(note): \(i) and \(j)")
            }
        }
    }

    /// The end of each column of a page that is one block.
    private func ends(_ r: LevelGrid.Result) -> [Double] {
        let n = r.slots.map(\.columns).max() ?? 1
        return (0..<n).map { c in r.slots.filter { $0.column <= c && c < $0.column + $0.span }.map { $0.y + $0.height }.max() ?? 0 }
    }

    @Test(arguments: [3, 4]) func theOverviewEndsOnOneLine(_ columns: Int) {
        let ids = Self.home(columns).ids
        for hidden in [[]] + ids.map({ [$0] }) {
            let (_, cards) = Self.home(columns, without: Set(hidden))
            var r = LevelGrid.place(cards, columns: columns)
            if r.open > 8 { r = LevelGrid.place(cards, columns: columns - 1) } // as the page does
            let note = "\(columns), without \(hidden)"
            check(cards, r, note)
            #expect(r.open <= 1, "\(note): \(r.open)")
            let e = ends(r)
            #expect((e.max() ?? 0) - (e.min() ?? 0) <= 1, "\(note): \(e)")
        }
    }

    @Test func aCardKeepsItsColumn() {
        // a line more in "Klima": the other cards give way, none changes its column
        let first = LevelGrid.place(Self.home(3).cards, columns: 3)
        let before = first.slots.map(\.column)
        let grown = LevelGrid.place(Self.home(3, grown: 20).cards, columns: 3, before: before)
        #expect(grown.slots.map(\.column) == before)
        #expect(grown.open <= 1)
        // the same cards, the same places
        #expect(LevelGrid.place(Self.home(3).cards, columns: 3) == first)
    }

    @Test func listsShowWhatFits() {
        #expect(LevelGrid.rows(2, 4, low: 100, high: 220, spread: 10) == [100...120, 160...190, 220...260])
        #expect(LevelGrid.rows(3, 3, low: 100, high: 100, spread: 10) == [100...130])
        // beside a card of 300 the list shows its fifth row (280) and spreads by 20
        let r = LevelGrid.place([Card(height: 300), Card(heights: LevelGrid.rows(1, 9, low: 80, high: 480, spread: 6))], columns: 2)
        #expect(r.slots.map(\.height) == [300, 300])
        #expect(r.open == 0)
    }

    @Test func nearlyLevelBecomesLevel() {
        // the second cards would begin at 220 and 233: the rows above and below give the difference
        let two = [Card(heights: [200...228]), Card(height: 213), Card(heights: [180...208]), Card(heights: [167...195])]
        let r = LevelGrid.place(two, columns: 2)
        check(two, r, "level")
        #expect(r.open <= 1)
        #expect(abs(r.slots[2].y - 233) < 0.05 && abs(r.slots[3].y - 233) < 0.05)
        // three columns, and one that cannot give: what begins on one line stays there
        let three = [Card(heights: [200...230]), Card(height: 210), Card(heights: [205...235]),
                     Card(heights: [300...340]), Card(heights: [290...330]), Card(heights: [295...335])]
        let t = LevelGrid.place(three, columns: 3)
        check(three, t, "three")
        #expect(Set(t.slots[3...].map { Int($0.y.rounded()) }).count == 1)
        // the security page of the iPad, upright: one column has nothing left to give, so both end 6 lower
        let ipad = [178.5...206.5, 184.5...198.5, 226...240, 119.5...133.5, 119.5...133.5, 184.5...212.5].map { Card(heights: [$0]) }
        for before in [nil, [0, 1, 0, 1, 0, 1]] {
            let s = LevelGrid.place(ipad, columns: 2, before: before)
            check(ipad, s, "ipad")
            #expect(s.open <= 1)
            for a in s.slots where a.column == 0 {
                for b in s.slots where b.column == 1 { #expect(abs(a.y - b.y) <= 0.5 || abs(a.y - b.y) > 24, "\(a.y) beside \(b.y)") }
            }
            #expect(s.slots[0].column == 0, "the first card on the left")
            if before != nil {
                #expect(abs(s.slots[2].y - 204.5) < 0.05 && abs(s.slots[3].y - 204.5) < 0.05)
                #expect(abs(s.height - 570) < 0.05)
            }
        }
        // nothing to give: another place for the cards if one is as good, else they stay as they are
        #expect(LevelGrid.place([200, 213, 180, 167].map { Card(height: $0) }, columns: 2).open <= 1)
    }

    @Test func fullRowsStandAlone() {
        let r = LevelGrid.place([Card(span: 4, height: 50), Card(height: 100), Card(height: 100), Card(span: 4, height: 30), Card(height: 70)], columns: 3)
        #expect(r.slots.map(\.y) == [0, 70, 70, 190, 240])
        // two cards for three columns: each takes a half; one alone takes the row
        #expect(r.slots.map(\.columns) == [3, 2, 2, 3, 1])
        #expect(r.height == 310)
        #expect(LevelGrid.place([], columns: 3) == LevelGrid.Result(slots: [], height: 0, open: 0))
    }

    @Test func theNextCardsFillABlock() {
        // "Sicherheit": state and door beside the alarm leave a gap above the cameras; the people below them fill it
        let full = Card(span: 4, height: 300)
        let cards = [Card(height: 160), Card(height: 120), Card(height: 420), full] + [100, 200, 180, 200, 180].map { Card(height: $0) }
        let r = LevelGrid.place(cards, columns: 2)
        check(cards, r, "filled")
        #expect(r.open <= 1)
        #expect(r.slots[4].y < r.slots[3].y)
        #expect(r.slots.dropFirst(5).allSatisfy { $0.y > r.slots[3].y })
        // a second time with the columns they have: nothing moves
        #expect(LevelGrid.place(cards, columns: 2, before: r.slots.map(\.column)) == r)
        // not the next ones, but the first ones that close both blocks: the people and the garage
        let some = [518.0, 66, 336, 0, 176, 188, 262, 192, 130, 208].enumerated().map { i, h in
            i == 3 ? Card(span: 4, height: 265) : i < 3 ? Card(height: h) : Card(heights: [h...h + (i % 3 == 0 ? 14 : 28)])
        }
        let o = LevelGrid.place(some, columns: 2)
        check(some, o, "some")
        #expect(o.open <= 1)
        #expect(o.slots.enumerated().filter { $0.offset > 3 && $0.element.y < o.slots[3].y }.count > 1)
        // where it does not help all stay below: one more would leave the other alone, with the whole width
        let no = [Card(height: 160), Card(height: 180), full, Card(height: 400), Card(height: 400)]
        #expect(LevelGrid.place(no, columns: 2).slots.dropFirst(3).allSatisfy { $0.y > 300 })
    }

    @Test func aPageWithFewCards() {
        // "System" without any activity: batteries (rows of 56 points), monitor (six rows that grow)
        func batteries(_ least: Int) -> Card { Card(heights: (least...5).map(Double.init).map { (52 + 56 * $0)...(52 + 70 * $0) }) }
        let hero = Card(height: 202), monitor = Card(heights: [352...436])
        #expect(LevelGrid.place([hero, batteries(4), monitor], columns: 2).rest > 40)
        let few = LevelGrid.place([hero, batteries(2), monitor], columns: 2)
        #expect(few.rest == 0)
        #expect(few.slots.map(\.column) == [0, 0, 1])
        // only the two: no column can end with the other
        #expect(LevelGrid.place([hero, monitor], columns: 2).rest > 100)
        #expect(LevelGrid.place([Card(span: 2, height: 202), monitor], columns: 2).rest == 0)
    }

    @Test func theLastFewPointsAreClosed() {
        // a list whose rows are as high as they should be, 8 points short: they take that too; `open` still says it, so the page can try other columns
        let few = LevelGrid.place([Card(height: 400), Card(heights: [364...392])], columns: 2)
        #expect(few.slots.map(\.height) == [400, 400])
        #expect(few.open == 8)
        #expect(few.rest == 0)
        // what stays open is what one would see
        #expect(LevelGrid.place([Card(height: 400), Card(heights: [380...392])], columns: 2).rest == 8)
        // by at most half as much again
        #expect(LevelGrid.place([Card(height: 400), Card(heights: [380...392])], columns: 2).slots[1].height == 392)
        // two that can only do it together
        let both = LevelGrid.place([Card(height: 400), Card(heights: [162...174]), Card(heights: [172...192])], columns: 2)
        for (slot, height) in zip(both.slots, [400, 179.25, 200.75]) { #expect(abs(slot.height - height) < 0.01) }
        // 20 points are no rest, and a card that cannot give stays as it is
        #expect(LevelGrid.place([Card(height: 400), Card(heights: [300...380])], columns: 2).slots[1].height == 380)
        #expect(LevelGrid.place([Card(height: 400), Card(height: 392)], columns: 2).slots[1].height == 392)
    }

    @Test func aWideCardWaitsForCompany() {
        // the camera, then the scenes in a row of their own, then what stands beside the camera
        #expect(LevelGrid.blocks([4, 2, 4, 1, 1], columns: 3) == [[0], [2], [1, 3, 4]])
        #expect(LevelGrid.blocks([2, 4], columns: 3) == [[1], [0]])
        #expect(LevelGrid.shape([2, 4], columns: 3).map(\.span) == [3, 3])
        // two columns: it is a full row where it stands
        #expect(LevelGrid.blocks([4, 2, 4, 1, 1], columns: 2) == [[0], [1], [2], [3, 4]])
        #expect(LevelGrid.blocks([1, 1], columns: 1) == [[0, 1]])
    }

    @Test func oneColumnKeepsTheOrder() {
        let r = LevelGrid.place([Card(span: 4, height: 50), Card(span: 2, height: 100), Card(height: 10)], columns: 1)
        #expect(r.slots.map(\.y) == [0, 70, 190])
        #expect(r.slots.allSatisfy { $0.columns == 1 && $0.span == 1 && $0.column == 0 })
    }

    @Test func manyCardsAreQuick() {
        // a page with twenty rooms: not everything is tried, still nothing overlaps and the end is nearly even
        let cards = (0..<20).map { Card(height: Double(90 + ($0 * 37) % 160)) }
        for columns in 2...4 {
            let r = LevelGrid.place(cards, columns: columns)
            check(cards, r, "\(columns)")
            #expect(r.open <= 12, "\(columns): \(r.open)")
        }
        #expect(ContinuousClock().measure { _ = LevelGrid.place(cards, columns: 4) } < .seconds(4))
    }

    @Test func wideCardsBelow() {
        // "Szenen": two columns of rooms over a wide one, the activity beside them
        let cards = [Card(span: 2, height: 180), Card(height: 200), Card(heights: [190...218]), Card(height: 120), Card(heights: [118...146]),
                     Card(heights: LevelGrid.rows(3, 10, low: 200, high: 600, spread: 14))]
        let r = LevelGrid.place(cards, columns: 3, wideBelow: true)
        check(cards, r, "below")
        #expect(r.open <= 1)
        #expect(r.slots[0].column == 0 && abs(r.slots[0].y + r.slots[0].height - r.height) <= 1)
        #expect(r.slots[1...4].allSatisfy { $0.column < 2 && $0.y + $0.height < r.slots[0].y })
        // alone it is a row of its own, and does not begin with a gap
        #expect(LevelGrid.place([Card(span: 2, height: 180), Card(height: 200)], columns: 3, wideBelow: true).slots[0].y == 0)
    }

    @Test func shortCardsStandSideBySide() {
        #expect(LevelGrid.units(halves: [false, true, false, true, true]) == [[0], [1, 3], [2], [4]])
        #expect(LevelGrid.units(halves: [false, true, false, true, true], apart: [1]) == [[0], [1], [2], [3], [4]])
        #expect(LevelGrid.pair([100...120, 150...170], [110...155]) == [110...120, 150...155])
        #expect(LevelGrid.pair([100...120], [130...140]) == nil)
    }
}
