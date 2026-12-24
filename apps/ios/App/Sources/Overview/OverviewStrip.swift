import SwiftUI
import HAPulseKit
import HAPulseUI

/// A row of chips along a card of the overview, from edge to edge and scrolling sideways: the rooms of the climate and
/// the blinds card (web: a list of radios below each other). The chosen one is ringed in the accent and comes into
/// sight. In size L all of them at once, in rows.
struct OverviewStrip<Item: Identifiable, Face: View>: View where Item.ID == String {
    let items: [Item]
    /// The chosen one; nil where a tap opens something instead of choosing.
    let selected: String?
    let label: String
    let id: String
    let onTap: (Item) -> Void
    /// A chip's content; `true` for the chosen one.
    @ViewBuilder let face: (Item, Bool) -> Face
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hpCardTall) private var tall

    var body: some View {
        Group {
            if tall {
                HPFlow(spacing: 8) { chips }.padding(.horizontal, 16)
            } else {
                strip
            }
        }
        .hpAnimation(HPMotion.snappy, value: selected)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private var strip: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) { chips }.padding(.horizontal, 16)
            }
            .onChange(of: selected, initial: true) { old, now in
                guard let now else { return }
                if old == now || reduceMotion {
                    reader.scrollTo(now, anchor: .center)
                } else {
                    withAnimation(HPMotion.snappy) { reader.scrollTo(now, anchor: .center) }
                }
            }
        }
    }

    private var chips: some View {
        ForEach(items) { item in
            let on = item.id == selected
            let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
            Button { onTap(item) } label: {
                face(item, on)
                    .frame(minHeight: 56)
                    .background(on ? AnyShapeStyle(.accentPart(.accentSoft)) : AnyShapeStyle(.glas(.fill)), in: shape)
                    .overlay { if on { shape.strokeBorder(.accentPart(.accent), lineWidth: 2) } }
                    .contentShape(shape)
            }
            .buttonStyle(HPPressButtonStyle(scale: 0.96, pointer: .tile))
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityIdentifier("\(id).\(item.id)")
            .id(item.id)
        }
    }
}

/// Cards below each other, or in pairs of the same height where a window is wide.
struct HPPairs<Cell: View & Identifiable>: View {
    let items: [Cell]
    let pairs: Bool

    private struct Line: Identifiable {
        let cells: [Cell]
        var id: Cell.ID { cells[0].id }
    }

    var body: some View {
        let lines = stride(from: 0, to: items.count, by: pairs ? 2 : 1).map { Line(cells: Array(items[$0..<min($0 + (pairs ? 2 : 1), items.count)])) }
        VStack(spacing: 10) {
            ForEach(lines) { line in
                HStack(spacing: 10) {
                    ForEach(line.cells) { $0 }
                    // a last one alone keeps its half
                    if pairs, line.cells.count == 1 { Color.clear.frame(maxWidth: .infinity, maxHeight: 0) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

extension View {
    /// The width a card has right now: some of the overview's cards arrange themselves by it, not by the device.
    func cardWidth(_ width: Binding<CGFloat>) -> some View {
        onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width.wrappedValue = $0 }
    }
}
