import SwiftUI
import HAPulseKit
import HAPulseUI

/// A room's titles and tiles on the iPad, placed by `RoomGrid`: every row reaches both edges, neighbours end on one line.
struct RoomGridLayout: Layout {
    /// Which section a view belongs to, and as what; a title has no `item`.
    struct Slot: LayoutValueKey, Equatable {
        static let defaultValue: Slot? = nil
        var section: String
        var item: RoomGrid.Item?
    }

    struct Cache {
        var width: CGFloat = -1
        /// Every view's place, in their order.
        var frames: [CGRect] = []
        var height: CGFloat = 0
    }

    func makeCache(subviews: Subviews) -> Cache { Cache() }
    // a tile changed: measure again
    func updateCache(_ cache: inout Cache, subviews: Subviews) { cache = Cache() }

    private func arrange(_ width: CGFloat, _ subviews: Subviews, _ cache: inout Cache) {
        guard cache.width != width else { return }
        var heads: [Int] = [], items: [[Int]] = [], at: [String: Int] = [:]
        for (i, view) in subviews.enumerated() {
            guard let slot = view[Slot.self] else { continue }
            if slot.item == nil {
                at[slot.section] = heads.count
                heads.append(i)
                items.append([])
            } else if let section = at[slot.section] {
                items[section].append(i)
            }
        }
        let sections = zip(heads, items).map { head, items in
            RoomGrid.Section(head: Double(height(subviews[head], width / 2)), items: items.map { subviews[$0][Slot.self]?.item ?? .tile })
        }
        let placed = RoomGrid.place(sections, width: Double(width)) { s, i, wide in Double(height(subviews[items[s][i]], CGFloat(wide))) }
        cache.width = width
        cache.height = CGFloat(placed.height)
        cache.frames = Array(repeating: .zero, count: subviews.count)
        for (s, section) in placed.sections.enumerated() {
            cache.frames[heads[s]] = Self.rect(section.head)
            for (i, frame) in zip(items[s], section.items) { cache.frames[i] = Self.rect(frame) }
        }
    }

    private static func rect(_ f: RoomGrid.Frame) -> CGRect { CGRect(x: f.x, y: f.y, width: f.width, height: f.height) }

    private func height(_ view: LayoutSubview, _ width: CGFloat) -> CGFloat {
        view.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 600, height: 0)).width
        guard width.isFinite, width > 0 else { return CGSize(width: 600, height: 0) }
        arrange(width, subviews, &cache)
        return CGSize(width: width, height: cache.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        arrange(bounds.width, subviews, &cache)
        for (view, frame) in zip(subviews, cache.frames) {
            // a card keeps its own height, a tile fills the row's
            let card = view[Slot.self]?.item.map { $0 == .card || $0 == .broad } ?? false
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
                       proposal: ProposedViewSize(width: frame.width, height: card ? nil : frame.height))
        }
    }
}

extension View {
    /// Its place in the page's `RoomGridLayout`: a section's title, or one of its tiles.
    func roomGrid(_ section: String, _ item: RoomGrid.Item? = nil) -> some View {
        layoutValue(key: RoomGridLayout.Slot.self, value: RoomGridLayout.Slot(section: section, item: item))
    }
}
