import SwiftUI

extension EnvironmentValues {
    /// How high the surface of the card here may get (the page's edit mode, "Höhe begrenzen"); nil: as high as its content.
    /// `HPCard` and `HPListGroup` keep to it by themselves, a card of tiles with `hpCapped()`.
    @Entry public var hpCardCap: CGFloat?
    /// The card is in size L: it shows more (a higher chart, more rows), never just empty room.
    @Entry public var hpCardTall: Bool = false
}

extension View {
    /// Not higher than `hpCardCap`; what is more scrolls, and fades out at the lower edge while there is more below.
    public func hpCapped() -> some View { modifier(Capped()) }

    /// Something that stands above the surface and does not scroll (the buttons "Alle …") takes its height off the cap.
    public func hpCapLess(_ height: CGFloat) -> some View {
        transformEnvironment(\.hpCardCap) { cap in cap = cap.map { max(100, $0 - height) } }
    }
}

private struct Capped: ViewModifier {
    @Environment(\.hpCardCap) private var cap
    @State private var more = false

    func body(content: Content) -> some View {
        if let cap {
            CapLayout(most: cap) {
                ScrollView(.vertical) {
                    // a card in the card has no cap of its own
                    content.environment(\.hpCardCap, nil)
                }
                // a card that fits leaves the finger to the page
                .scrollBounceBehavior(.basedOnSize)
                .onScrollGeometryChange(for: Bool.self) { g in
                    g.contentOffset.y + g.containerSize.height < g.contentSize.height - 4
                } action: { _, now in more = now }
                .mask {
                    VStack(spacing: 0) {
                        Color.black
                        LinearGradient(colors: [.black, .black.opacity(more ? 0 : 1)], startPoint: .top, endPoint: .bottom).frame(height: 36)
                    }
                }
                .animation(.easeOut(duration: 0.2), value: more)
            }
        } else {
            content
        }
    }
}

/// As high as its content, at most `most`: a scroll view alone would take all the height it is offered.
private struct CapLayout: Layout {
    let most: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let view = subviews.first else { return .zero }
        let natural = view.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? natural.width, height: min(natural.height, most))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
