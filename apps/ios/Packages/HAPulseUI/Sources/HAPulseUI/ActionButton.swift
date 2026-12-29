import SwiftUI

/// A wide capsule button with a symbol and a word (web `.cover-card__btn`, `.vacuum-card__btn`, garage): 44 high,
/// `fill`, text 600 15/20. Several share a row's width; in large text they stack (`HPActionRow`).
public struct HPActionButton: View {
    let icon: String
    let title: String
    let iconSize: CGFloat
    let label: String?
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    @Environment(\.hpActionLine) private var line

    /// - Parameter label: what VoiceOver reads instead of the title ("Öffnen: Garage")
    public init(_ title: String, icon: String, iconSize: CGFloat = 15, label: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.iconSize = iconSize
        self.label = label
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if line != .words { HPIcon(icon, size: iconSize, strokeWidth: 1.75).hpSymbolFade(icon) }
                // side by side a word is never broken, the row takes its next form instead
                Text(title).hpText(.subhead, weight: .semibold).fixedSize(horizontal: line != .own, vertical: false)
                    .hpCounting(title)
            }
            .foregroundStyle(.glas(.label))
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(.glas(.fill), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(HPPressButtonStyle())
        .opacity(enabled ? 1 : 0.4)
        .hpStateFade(enabled)
        .accessibilityLabel(Text(verbatim: label ?? title))
    }
}

/// How the buttons of an `HPActionRow` stand: each on a line of its own, side by side, side by side without symbols.
enum HPActionLine { case own, full, words }

extension EnvironmentValues {
    @Entry var hpActionLine = HPActionLine.own
}

/// `HPActionButton`s side by side. Where they do not fit (a narrow column on the iPad) their symbols go first, then
/// they stand one under the other, as with the accessibility text sizes.
public struct HPActionRow<Content: View>: View {
    let content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(@ViewBuilder content: () -> Content) { self.content = content() }

    public var body: some View {
        if typeSize.isAccessibilitySize {
            stacked
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { content }.environment(\.hpActionLine, .full)
                HStack(spacing: 8) { content }.environment(\.hpActionLine, .words)
                stacked
            }
        }
    }

    private var stacked: some View {
        VStack(spacing: 8) { content }.environment(\.hpActionLine, .own)
    }
}

/// Views in lines, a new line where the width ends (choice pills).
public struct HPFlow: Layout {
    let spacing: CGFloat
    public init(spacing: CGFloat = 8) { self.spacing = spacing }

    private func lines(_ width: CGFloat, _ subviews: Subviews) -> (size: CGSize, origins: [CGPoint]) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0, y: CGFloat = 0, height: CGFloat = 0, widest: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + size.width > width {
                x = 0
                y += height + spacing
                height = 0
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            widest = max(widest, x - spacing)
            height = max(height, size.height)
        }
        return (CGSize(width: widest, height: y + height), origins)
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        lines(proposal.width ?? .infinity, subviews).size
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (s, p) in zip(subviews, lines(bounds.width, subviews).origins) {
            s.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }
}
