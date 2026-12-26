import SwiftUI
import HAPulseKit

/// The overview's cards in columns (`HomeGrid`): one on the phone, two to four on the iPad, as many as the page's
/// width holds at that moment (sidebar, an open detail and Split View narrow it). Accessibility sizes: one column.
struct OverviewGrid: Layout {
    var singleColumn = false
    /// At most so many columns, also where more fit.
    var maxColumns = Int.max
    /// The cards' columns in their order, for a grid whose `ForEach` is `reorderable()`: there a card's `layoutValue` does
    /// not reach the grid (iOS 27.2: every card one column wide). nil: each card brings its `Span`.
    var spans: [Int]?
    /// Twice as many columns, each half as wide, so that a card can take half of an odd number of them (the room page's
    /// `RoomWidth.units`).
    var halves = false
    /// The narrowest column; a page whose cards need more room has fewer columns.
    var narrowest = HomeGrid.minColumnWidth

    struct Span: LayoutValueKey { static let defaultValue = 1 }

    struct Cache {
        var width: CGFloat = -1
        var columns = 0
        var spans: [Int] = []
        var slots: [HomeGrid.Slot] = []
        var heights: [CGFloat] = []
        var columnWidth: CGFloat = 0
        var height: CGFloat = 0
    }

    func makeCache(subviews: Subviews) -> Cache { Cache() }
    // a card changed: measure again
    func updateCache(_ cache: inout Cache, subviews: Subviews) { cache = Cache() }

    private func arrange(_ width: CGFloat, _ subviews: Subviews, _ cache: inout Cache) {
        let columns = singleColumn ? 1 : min(maxColumns, HomeGrid.columns(width, narrowest: narrowest)) * (halves ? 2 : 1)
        let spans = subviews.enumerated().map { i, card in
            // while a card is dragged there can be more views than cards: one column then
            min(columns, max(1, self.spans.map { $0.indices.contains(i) ? $0[i] : 1 } ?? card[Span.self]))
        }
        guard cache.width != width || cache.columns != columns || cache.spans != spans else { return }
        let gap = CGFloat(HomeGrid.gap)
        cache.width = width
        cache.columns = columns
        cache.spans = spans
        cache.columnWidth = max(0, (width - gap * CGFloat(columns - 1)) / CGFloat(columns))
        cache.heights = zip(subviews, spans).map { $0.sizeThatFits(ProposedViewSize(width: cardWidth($1, cache), height: nil)).height }
        let placed = HomeGrid.place(zip(spans, cache.heights).map { ($0, Double($1)) }, columns: columns)
        cache.slots = placed.slots
        cache.height = placed.height
    }

    private func cardWidth(_ span: Int, _ cache: Cache) -> CGFloat {
        cache.columnWidth * CGFloat(span) + CGFloat(HomeGrid.gap) * CGFloat(span - 1)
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
        for (i, slot) in cache.slots.enumerated() {
            let x = bounds.minX + CGFloat(slot.column) * (cache.columnWidth + CGFloat(HomeGrid.gap))
            subviews[i].place(at: CGPoint(x: x, y: bounds.minY + CGFloat(slot.y)), anchor: .topLeading,
                              // as it was measured: with its height named, every card would be laid out a second time
                              proposal: ProposedViewSize(width: cardWidth(slot.span, cache), height: nil))
        }
    }
}
