import SwiftUI
import HAPulseKit

/// The title row above a card (web `.g-card-head`): at least 44 high, title 600 20/25 `label`, optional icon 18
/// `label2` and a trailing link 15/20 `label2`, with a chevron when it leads somewhere;
/// without one it acts here and has the accent of a button. With an action and no link the title itself leads there,
/// with a chevron behind it (a card that shows the first rows of a longer list).
extension EnvironmentValues {
    /// A page in edit mode (cards are moved, not used): the link in a card head ("Details") is hidden and nothing
    /// to tap, like the web (`.overview-grid__cell--editing .en-bat__more { visibility: hidden }`), so the whole head
    /// grabs the card.
    @Entry public var hpCardLinksOff: Bool = false
    /// The heads of the overview, as in Apple's Home app: a larger title that leads on itself, without a symbol before it
    /// and without a link at its end (Jannick, 26.12.2026).
    @Entry public var hpPlainHeads: Bool = false
}

public struct HPCardHead: View {
    @Environment(\.hpCardLinksOff) private var linksOff
    let title: String
    let icon: String?
    let link: String?
    let chevron: Bool
    let iconInk: GlasColor
    let note: Text?
    let action: (() -> Void)?

    /// `iconInk`: another colour for the symbol, only to tell a state (red: something is wrong); `note`: a few words
    /// behind the title, where there is room for them (iPad).
    public init(_ title: String, icon: String? = nil, link: String? = nil, chevron: Bool = true, iconInk: GlasColor = .label2,
                note: Text? = nil, action: (() -> Void)? = nil) {
        self.title = title
        self.icon = icon
        self.link = link
        self.chevron = chevron
        self.iconInk = iconInk
        self.note = note
        self.action = action
    }

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.hpPlainHeads) private var plain

    public var body: some View {
        if plain, chevron || link == nil { plainHead } else { fullHead }
    }

    /// The title itself leads on and nothing stands at its end (`hpPlainHeads`).
    @ViewBuilder private var plainHead: some View {
        let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 8))
        row {
            if let action, !linksOff {
                Button(action: action) { titleText(chevron: true).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .hpPointer(.text)
                    .accessibilityHint(link ?? "")
            } else {
                titleText(chevron: false)
            }
            if let note { note.hpText(.subhead).foregroundStyle(.glas(.label2)) }
        }
        .padding(.leading, 4)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }

    @ViewBuilder private var fullHead: some View {
        // with the accessibility text sizes the link stands under the title, so the title keeps the whole width and
        // never breaks inside a word (as Apple's list headers do)
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 0) {
                titleRow
                if let note { note.hpText(.subhead).foregroundStyle(.glas(.label2)) }
                linkButton
            }
        } else {
            HStack(spacing: 8) {
                titleRow
                if let note { note.hpText(.subhead).foregroundStyle(.glas(.label2)).lineLimit(1) }
                Spacer(minLength: 8)
                linkButton
            }
            .frame(minHeight: 44)
        }
    }

    @ViewBuilder private var titleRow: some View {
        // with the links off no button rather than a disabled one: that would grey the title
        if link == nil, let action, !linksOff {
            Button(action: action) { titleText(chevron: true).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .hpPointer(.text)
        } else {
            titleText(chevron: link == nil && action != nil)
        }
    }

    private func titleText(chevron: Bool) -> some View {
        HStack(spacing: 8) {
            // a plain head keeps the symbol only when its colour tells a state
            if let icon, !plain || iconInk != .label2 {
                HPIcon(icon, size: 18, strokeWidth: 2).foregroundStyle(.glas(iconInk))
            }
            HPWordText(title, style: plain ? .title2 : .title3, lineLimit: 2)
                .foregroundStyle(.glas(.label))
                .accessibilityAddTraits(.isHeader)
            if chevron {
                HPIcon("lucide.chevron-right", size: 16, strokeWidth: 2.5).foregroundStyle(.glas(.label3))
                    .padding(.leading, -4)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 44)
    }

    @ViewBuilder private var linkButton: some View {
        if let link, let action {
            if linksOff {
                // keeps its place (the head does not jump), but is neither seen nor a button
                linkLabel(link).hidden().accessibilityHidden(true)
            } else {
                Button(action: action) { linkLabel(link) }
                    .buttonStyle(.plain)
                    .hpPointer(.text)
            }
        }
    }

    private func linkLabel(_ link: String) -> some View {
        HStack(spacing: 2) {
            Text(link).hpText(.subhead)
            if chevron { HPIcon("lucide.chevron-right", size: 16, strokeWidth: 2) }
        }
        .foregroundStyle(chevron ? AnyShapeStyle(.glas(.label2)) : AnyShapeStyle(.accentPart(.accentInk)))
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

/// A head and its card, 6 points apart (web: card surface starts 44 + 6 below the head).
public struct HPSection<Content: View>: View {
    let head: HPCardHead
    let content: Content

    public init(_ head: HPCardHead, @ViewBuilder content: () -> Content) {
        self.head = head
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            head
            HPCard { content }
        }
    }
}

/// The line between two rows of a list: from where the text begins to where the row's content ends, as in a list of iOS
/// itself (never to the card's edge).
public struct HPSeparator: View {
    let leading: CGFloat
    let grows: Bool
    @ScaledMetric(relativeTo: .body) private var unit: CGFloat = 100

    /// - Parameter grows: before the text stands a symbol, which grows with large text; false = a picture, which does not
    public init(leading: CGFloat = 16, grows: Bool = true) {
        self.leading = leading
        self.grows = grows
    }

    /// 16 to the row's edge, the symbol, 12 to the text
    private var start: CGFloat {
        let symbol = leading - 28
        guard grows, symbol > 0 else { return leading }
        return leading - symbol + CGFloat(SymbolGrowth.frame(Double(symbol), unit: Double(unit / 100)))
    }

    public var body: some View {
        Rectangle()
            .fill(.glas(.sep))
            .frame(height: 0.5)
            .padding(.leading, start)
            .padding(.trailing, 16)
            .accessibilityHidden(true)
    }
}

/// An inset grouped list (web `.g-group`): `group` surface, radius 22, rows without padding of their own, a hairline
/// (`HPSeparator`) between rows that starts at `separatorInset` (16 without, 60 with a leading circle) and none after the last.
public struct HPListGroup<Content: View>: View {
    let separatorInset: CGFloat
    /// false = the rows begin with a picture, which keeps its size with large text
    let separatorGrows: Bool
    /// `card` beside cards on a page: in the dark `group` is lighter than they are
    let surface: GlasColor
    let content: Content
    @Environment(\.hpLevel) private var level

    public init(separatorInset: CGFloat = 16, separatorGrows: Bool = true, surface: GlasColor = .group, @ViewBuilder content: () -> Content) {
        self.separatorInset = separatorInset
        self.separatorGrows = separatorGrows
        self.surface = surface
        self.content = content()
    }

    public var body: some View {
        (level ? AnyLayout(HPSpreadRows()) : AnyLayout(VStackLayout(spacing: 0))) {
            Group(subviews: content) { rows in
                // by the row itself, not its place: in a list that sorts anew a switch stays with its device
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    VStack(spacing: 0) {
                        if index > 0 {
                            HPSeparator(leading: separatorInset, grows: separatorGrows)
                        }
                        row.hpFillsRow()
                    }
                }
            }
        }
        .background(.glas(surface), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// A row of an `HPListGroup`: optional leading circle 32 (glyph 18), name 400 17/22 `label`, secondary 13/18 `label2`,
/// a trailing view; at least 44 high, 16 inside.
public struct HPListRow<Trailing: View>: View {
    let icon: String?
    /// an SF Symbol instead of `icon` (pages, as in the tab bar)
    let symbol: String?
    let tone: HPTone?
    let title: String
    let subtitle: String?
    let minHeight: CGFloat
    /// Home Assistant does not reach it: the title steps back to `label2`
    let dimmed: Bool
    /// the symbol as a plain line, without the circle behind it (settings list, draft 2: one-colour line symbols)
    let bare: Bool
    /// a small picture in the place of the symbol (the visitor at the door)
    let picture: Image?
    let trailing: Trailing
    @Environment(\.dynamicTypeSize) private var typeSize

    public init(_ title: String, subtitle: String? = nil, icon: String? = nil, symbol: String? = nil, tone: HPTone? = nil,
                minHeight: CGFloat = 44, dimmed: Bool = false, bare: Bool = false, picture: Image? = nil,
                @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.picture = picture
        self.bare = bare
        self.subtitle = subtitle
        self.icon = icon
        self.symbol = symbol
        self.tone = tone
        self.minHeight = minHeight
        self.dimmed = dimmed
        self.trailing = trailing()
    }

    public var body: some View {
        HStack(spacing: 12) {
            if let picture {
                picture.resizable().scaledToFill()
                    .frame(width: 48, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .transition(.opacity)
                    .accessibilityHidden(true)
            } else if icon != nil || symbol != nil {
                ZStack {
                    if !bare { Circle().fill(tone?.fill ?? AnyShapeStyle(.glas(.fill))) }
                    Group {
                        if let symbol {
                            Image(systemName: symbol).hpSymbolFont(bare ? 19 : 15, weight: bare ? .regular : .medium)
                        } else if let icon {
                            HPIcon(icon, size: bare ? 22 : 18, strokeWidth: bare ? 1.75 : 2)
                                .hpSymbolFade(icon)
                        }
                    }
                    // without its circle the symbol stands on the row itself
                    .foregroundStyle((bare ? tone?.ink : tone?.glyph) ?? AnyShapeStyle(.glas(.label2)))
                }
                .hpSymbolFrame(32)
                .hpStateFade(tone)
                .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 1) {
                // never broken inside a word, and as many lines as it needs
                HPWordText(title, style: .body, lineLimit: 10, smallest: typeSize.isAccessibilitySize ? 0.5 : 0.8)
                    .foregroundStyle(dimmed ? .glas(.label2) : .glas(.label))
                if let subtitle {
                    Text(subtitle).hpText(.footnote).foregroundStyle(.glas(.label2)).hpCounting(subtitle)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(minHeight: minHeight)
        .accessibilityElement(children: .combine)
    }
}

extension HPListRow where Trailing == EmptyView {
    public init(_ title: String, subtitle: String? = nil, icon: String? = nil, symbol: String? = nil, tone: HPTone? = nil,
                minHeight: CGFloat = 44, bare: Bool = false) {
        self.init(title, subtitle: subtitle, icon: icon, symbol: symbol, tone: tone, minHeight: minHeight, bare: bare) { EmptyView() }
    }
}
