import SwiftUI

// Cards whose columns end on one line (`OverviewGrid(flex:)`, `LevelGrid`): the grid names a card's height, and what
// can give way inside it does. Everywhere else nothing of this shows.

extension EnvironmentValues {
    /// The cards stand in a grid that names their heights: rows share what is left over, lists show as many rows as fit.
    @Entry public var hpLevel: Bool = false
}

/// Rows below each other, each as high as it wants to be (offered any height it takes it, so a stack lays it out last); is the whole taller, every row gets the same share of the rest.
public struct HPSpreadRows: Layout {
    public init() {}

    private func heights(_ width: CGFloat?, _ subviews: Subviews) -> [CGFloat] {
        subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let width = proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        let own = heights(width, subviews).reduce(0, +)
        guard let height = proposal.height else { return CGSize(width: width, height: own) }
        return CGSize(width: width, height: subviews.isEmpty ? 0 : max(own, height))
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        let own = heights(bounds.width, subviews)
        let more = max(0, bounds.height - own.reduce(0, +)) / CGFloat(max(1, subviews.count))
        var y = bounds.minY
        for (row, height) in zip(subviews, own) {
            row.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: height + more))
            y += height + more
        }
    }
}

/// A list that shows `most` rows, in a card of a named height (`hpLevel`) as many as fit, never fewer than `least`.
public struct HPRowsThatFit<List: View>: View {
    let least: Int
    let most: Int
    let list: (Int) -> List
    @Environment(\.hpLevel) private var level

    public init(least: Int, most: Int, @ViewBuilder list: @escaping (Int) -> List) {
        self.least = least
        self.most = most
        self.list = list
    }

    public var body: some View {
        if level, most > least {
            ViewThatFits(in: .vertical) {
                ForEach(Array(stride(from: most, through: least, by: -1)), id: \.self) { list($0) }
            }
        } else {
            list(most)
        }
    }
}

extension View {
    /// A row's own surface (what is tapped, its highlight) fills the height `HPSpreadRows` gives it.
    public func hpFillsRow() -> some View { modifier(FillsRow()) }
}

private struct FillsRow: ViewModifier {
    @Environment(\.hpLevel) private var level

    func body(content: Content) -> some View { content.frame(maxHeight: level ? .infinity : nil) }
}
