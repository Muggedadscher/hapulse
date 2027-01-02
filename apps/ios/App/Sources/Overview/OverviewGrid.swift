import SwiftUI
import HAPulseKit

/// The overview's cards in columns (`HomeGrid`): one on the phone, two to four on the iPad, as many as the page's
/// width holds at that moment (sidebar, an open detail and Split View narrow it). Accessibility sizes: one column.
/// With `flex` all columns between two full rows end on one line (`LevelGrid`, Jannick, 30.12.2026).
struct OverviewGrid: Layout {
    var singleColumn = false
    /// At most so many columns, also where more fit.
    var maxColumns = Int.max
    /// The cards' columns in their order, for a grid whose `ForEach` is `reorderable()`: there a card's `layoutValue` does
    /// not reach the grid (iOS 27.2: every card one column wide). nil: each card brings its `Span`.
    var spans: [Int]?
    /// What each card can give, for columns that end on one line; nil (while editing): each card its own height. The grid
    /// names the height of the cards that can give, the others keep theirs.
    var flex: [CardFlex]?
    /// Short cards that stand side by side in one column where the page is wide enough (security, energy, system); only with `flex`.
    var halves: [Bool]?
    /// A page that can have few cards: do they not end on a line, its lists may be as short as `CardFlex.rows` says, and does
    /// that not do either, the first of these cards that helps takes a row for itself; only with `flex`.
    var sparse: [Int] = []
    /// The wide cards of a block stand under the narrow ones (scenes); only with `flex`.
    var wideBelow = false
    /// The narrowest column; a page whose cards need more room has fewer columns.
    var narrowest = HomeGrid.minColumnWidth

    struct Span: LayoutValueKey { static let defaultValue = 1 }

    struct Cache {
        /// The columns the cards had before one of them changed: they keep them if they can.
        var before: (columns: Int, cards: [Int])?
        /// While a page loads its cards still grow: only after two seconds they keep their columns, else what came first would
        /// decide where they stand and the order would be another one each time.
        var since = ContinuousClock.now
        var width: CGFloat = -1
        var columns = 0
        var spans: [Int] = []
        var places: [Place] = []
        var height: CGFloat = 0
    }

    struct Place {
        var x: CGFloat
        var y: CGFloat
        var width: CGFloat
        /// nil: as it was measured; with its height named, every card would be laid out a second time
        var height: CGFloat?
    }

    func makeCache(subviews: Subviews) -> Cache { Cache() }
    // a card changed: measure again
    func updateCache(_ cache: inout Cache, subviews: Subviews) { cache = Cache(before: cache.before, since: cache.since) }

    private func arrange(_ width: CGFloat, _ subviews: Subviews, _ cache: inout Cache) {
        let columns = singleColumn ? 1 : min(maxColumns, HomeGrid.columns(width, narrowest: narrowest))
        let spans = subviews.enumerated().map { i, card in
            // while a card is dragged there can be more views than cards: one column then
            max(1, self.spans.map { $0.indices.contains(i) ? $0[i] : 1 } ?? card[Span.self])
        }
        guard cache.width != width || cache.columns != columns || cache.spans != spans else { return }
        cache.width = width
        cache.columns = columns
        cache.spans = spans
        if let flex, columns > 1, flex.count == subviews.count {
            level(width, subviews, flex, &cache)
        } else {
            let own = spans.map { min(columns, $0) }
            let heights = zip(subviews, own).map { height($0, Self.width($1, of: columns, in: width)) }
            let placed = HomeGrid.place(zip(own, heights).map { ($0, Double($1)) }, columns: columns)
            cache.places = placed.slots.map { place($0.column, $0.span, columns, $0.y, width) }
            cache.height = placed.height
        }
    }

    /// The columns end on one line. Do they not with as many as fit, fewer, as long as no card becomes a full row by it.
    private func level(_ width: CGFloat, _ subviews: Subviews, _ flex: [CardFlex], _ cache: inout Cache) {
        let cards = Array(zip(subviews, flex)), spans = cache.spans
        let before = ContinuousClock.now - cache.since > .seconds(2) ? cache.before : nil
        // side by side only where each still has a column's width
        let halves = HomeGrid.columns(width) == HomeGrid.maxColumns ? self.halves : nil
        func attempt(_ columns: Int, few: Bool = false, alone: Int? = nil, apart: Set<Int> = []) -> (at: LevelGrid.Result, units: [[Int]]) {
            let units = halves.map { halves in
                LevelGrid.units(halves: halves.enumerated().map { $1 && $0 != alone }, apart: apart)
            } ?? cards.indices.map { [$0] }
            let wide = units.map { $0[0] == alone ? columns : spans[$0[0]] }
            var measured: [LevelGrid.Card] = []
            for (k, shape) in LevelGrid.shape(wide, columns: columns).enumerated() {
                let unit = units[k]
                let own = Self.width(shape.span, of: shape.columns, in: width) / CGFloat(unit.count) - CGFloat(HomeGrid.gap / 2) * CGFloat(unit.count - 1)
                let each = unit.map { heights(cards[$0].0, own, shape.span == shape.columns ? .fixed : cards[$0].1, few: few) }
                guard let both = each.count == 1 ? each[0] : LevelGrid.pair(each[0], each[1]) else {
                    return attempt(columns, few: few, alone: alone, apart: apart.union([unit[0]]))
                }
                measured.append(LevelGrid.Card(span: wide[k], heights: both))
            }
            return (LevelGrid.place(measured, columns: columns, before: before?.columns == columns ? before?.cards : nil, wideBelow: wideBelow), units)
        }
        var columns = cache.columns
        var best = attempt(columns)
        for fewer in stride(from: columns - 1, to: 1, by: -1) {
            guard best.at.open > 8, !spans.contains(fewer) else { break }
            let next = attempt(fewer)
            if next.at.open < best.at.open - 8 { (best, columns) = (next, fewer) }
        }
        let tries: [Int?] = sparse.isEmpty ? [] : [nil] + sparse
        for alone in tries {
            if best.at.rest <= 1 { break }
            let next = attempt(cache.columns, few: true, alone: alone)
            if next.at.rest < best.at.rest - 1 { (best, columns) = (next, cache.columns) }
        }
        cache.before = (columns, best.at.slots.map(\.column))
        cache.places = Array(repeating: Place(x: 0, y: 0, width: 0), count: cards.count)
        for (unit, slot) in zip(best.units, best.at.slots) {
            for (k, i) in unit.enumerated() {
                var at = place(slot.column, slot.span, slot.columns, slot.y, width)
                if unit.count > 1 {
                    at.width = (at.width - CGFloat(HomeGrid.gap)) / 2
                    at.x += CGFloat(k) * (at.width + CGFloat(HomeGrid.gap))
                }
                if flex[i] != .fixed, slot.span < slot.columns { at.height = slot.height }
                cache.places[i] = at
            }
        }
        cache.height = best.at.height
    }

    private func height(_ card: LayoutSubview, _ width: CGFloat, _ proposed: CGFloat? = nil) -> CGFloat {
        card.sizeThatFits(ProposedViewSize(width: width, height: proposed)).height
    }

    private func heights(_ card: LayoutSubview, _ width: CGFloat, _ flex: CardFlex, few: Bool) -> [ClosedRange<Double>] {
        let own = Double(height(card, width))
        switch flex {
        case .fixed: return [own...own]
        case .stretch(let more): return [own...(own + more)]
        case .picture(let less, let more): return [(own - less)...(own + more)]
        case .rows(let usual, let most, let spread, let fewer):
            let least = usual - fewer
            // a point more than they were measured, so no row is left out for a rounded one; what they can give stays the same
            return LevelGrid.rows(least, most, low: least < most ? Double(height(card, width, 0)) : own, high: own, spread: spread)
                .dropFirst(few ? 0 : fewer).map { ($0.lowerBound + 1)...($0.upperBound + 1) }
        }
    }

    private static func width(_ span: Int, of columns: Int, in width: CGFloat) -> CGFloat {
        let gap = CGFloat(HomeGrid.gap)
        return max(0, (width - gap * CGFloat(columns - 1)) / CGFloat(columns)) * CGFloat(span) + gap * CGFloat(span - 1)
    }

    private func place(_ column: Int, _ span: Int, _ columns: Int, _ y: Double, _ width: CGFloat) -> Place {
        Place(x: CGFloat(column) * (Self.width(1, of: columns, in: width) + CGFloat(HomeGrid.gap)), y: y, width: Self.width(span, of: columns, in: width))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        // without a width (an ideal size) the narrowest iPhone's
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 343, height: 0)).width
        guard width.isFinite else { return CGSize(width: 343, height: 0) }
        arrange(width, subviews, &cache)
        return CGSize(width: width, height: cache.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        arrange(bounds.width, subviews, &cache)
        for (card, at) in zip(subviews, cache.places) {
            card.place(at: CGPoint(x: bounds.minX + at.x, y: bounds.minY + at.y), anchor: .topLeading,
                       proposal: ProposedViewSize(width: at.width, height: at.height))
        }
    }
}

/// What a card can give so that its column ends on the line; its look stays.
enum CardFlex: Equatable {
    case fixed
    /// Up to so much higher (rows with a little more room, a chart).
    case stretch(Double)
    /// A list of as many rows as fit (`HPRowsThatFit`), each up to `spread` higher. `fewer`: so many
    /// rows less than `least` where the page does not end on a line otherwise (`OverviewGrid.sparse`).
    case rows(least: Int, most: Int, spread: Double, fewer: Int = 0)
    /// A picture may be lower or higher than its own shape.
    case picture(less: Double, more: Double)

    /// How much higher a row may be: more and the list looks stretched.
    static let spread = 14.0

    /// A list of a page with `sparse`: usually at least `least` rows, `fewest` where that helps.
    static func list(least: Int, fewest: Int, most: Int) -> CardFlex {
        let usual = min(least, most)
        return .rows(least: usual, most: most, spread: spread, fewer: usual - min(fewest, usual))
    }
}
