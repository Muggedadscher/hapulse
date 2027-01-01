import HAPulseKit
import HAPulseUI
import SwiftUI

/// The parts a page still to come is made of (`PagePlaceholder`). They measure themselves by real text, so a grey line is as
/// high as the one that comes, also with larger text.

/// A line of text in `style` that is not there yet.
struct GreyText: View {
    let style: HPText
    let width: CGFloat

    init(_ style: HPText, _ width: CGFloat) {
        self.style = style
        self.width = width
    }

    var body: some View {
        Text(verbatim: "0").hpText(style).lineLimit(1).hidden()
            // leading, for a list's separators begin where the row's first text does
            .frame(width: width, alignment: .leading)
            .overlay { HPGrey(GreyPill()) }
    }
}

/// As high as the letters of a line, not as the line.
private struct GreyPill: Shape {
    func path(in rect: CGRect) -> Path { Capsule().path(in: rect.insetBy(dx: 0, dy: rect.height * 0.2)) }
}

/// A section's heading.
struct GreyHead: View {
    var minHeight: CGFloat = 44

    var body: some View { GreyText(.title3, 120).padding(.leading, 4).frame(minHeight: minHeight) }
}

/// The head of a card: a circle, a small line, a large one, and where the card has it a third.
struct GreyTitle: View {
    let circle: CGFloat
    var spacing: CGFloat = 12
    /// A line below the large one.
    var third: HPText?

    var body: some View {
        HStack(spacing: spacing) {
            HPGrey(Circle()).hpSymbolFrame(circle)
            VStack(alignment: .leading, spacing: 0) {
                GreyText(.footnote, 84)
                GreyText(.title2, 164)
                if let third { GreyText(third, 112) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The figures of a card's head, with the hairlines they have.
struct GreyFigures: View {
    let count: Int
    let perRow: Int
    let value: HPText
    var inset = EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 8)
    /// The line above each row.
    var ruled = true

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(stride(from: 0, to: count, by: perRow)), id: \.self) { start in
                HStack(spacing: 0) {
                    ForEach(start..<min(count, start + perRow), id: \.self) { i in
                        VStack(alignment: .leading, spacing: 2) {
                            GreyText(.footnote, [68, 54, 76, 60][i % 4])
                            GreyText(value, 48)
                        }
                        .padding(inset)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(alignment: .leading) { if i > start { Rectangle().fill(.glas(.sep)).frame(width: 0.5) } }
                    }
                }
                .overlay(alignment: .top) { if ruled { Rectangle().fill(.glas(.sep)).frame(height: 0.5) } }
            }
        }
    }
}

/// A row of a list: symbol, name, value.
struct GreyRow: View {
    let index: Int
    let minHeight: CGFloat
    /// A second, smaller line below the name.
    var sub = false

    var body: some View {
        HStack(spacing: 12) {
            HPGrey(Circle()).hpSymbolFrame(32)
            VStack(alignment: .leading, spacing: 1) {
                GreyText(.body, GreyRows.names[index % 4])
                if sub { GreyText(.footnote, GreyRows.names[(index + 1) % 4] * 0.6) }
            }
            Spacer(minLength: 8)
            GreyText(.body, 40)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(minHeight: minHeight)
    }
}

/// The rows of a list.
struct GreyRows: View {
    static let names: [CGFloat] = [150, 118, 176, 132]

    let count: Int
    let minHeight: CGFloat
    var surface: GlasColor = .card
    var sub = false

    var body: some View {
        HPListGroup(separatorInset: 60, surface: surface) {
            ForEach(0..<count, id: \.self) { GreyRow(index: $0, minHeight: minHeight, sub: sub) }
        }
    }
}

/// A tile of a room, a scene or a speaker.
struct GreyTile: View {
    let index: Int
    var minHeight: CGFloat = 76

    var body: some View {
        HStack(spacing: 10) {
            HPGrey(Circle()).hpSymbolFrame(36)
            VStack(alignment: .leading, spacing: 0) {
                GreyText(.subhead, [72, 58, 66, 80][index % 4])
                GreyText(.footnote, 40)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
        .hpFillsRow()
        .background(.glas(.card), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
