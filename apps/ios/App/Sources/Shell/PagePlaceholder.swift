import HAPulseKit
import HAPulseUI
import SwiftUI

/// A page while the home is on its way, for instance after a cold start: the cards, rows and tiles this page has, in grey.
/// Only the page's title is real. The overview has its own (`OverviewPlaceholder`), and a page that knows its labels keeps
/// them and greys only the values (`valueToCome`). The web has the same pages (`PageWaiting.tsx`).
struct PagePlaceholder: View {
    enum Page { case rooms, room, devices, scenes, automations, system, security, energy, pool, door, music, nvr, everyone }

    private enum Card: Equatable {
        /// circle, two lines, then so many figures and the page's one large button
        case tafel(figures: Int, button: Bool = false)
        case rings
        case list(Int)
        case chart
        case picture
        case gauge
        case tiles(Int)
    }

    let page: Page
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ page: Page) { self.page = page }

    private var regular: Bool { sizeClass == .regular }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .waits(model.localizer.t("common.loading"))
            .accessibilityIdentifier("hp.page.waits")
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .rooms: rooms
        case .room: room
        case .devices: grid([.tafel(figures: 4), .list(4), .list(3), .list(5)], first: 2, columns: 4)
        case .automations: grid([.tafel(figures: 4), .list(4), .list(3), .list(3)], first: 2, columns: 4)
        case .scenes: grid([.tafel(figures: 3), .tiles(4), .tiles(4), .list(3)], first: 1, columns: 3)
        case .system: grid([.rings, .list(5), .list(4), .list(4)], first: 1, columns: 2)
        case .security: grid([.tafel(figures: 6), .list(3), .picture, .list(3)], first: 1, columns: 2)
        case .energy: grid([.tafel(figures: 4), .chart, .chart, .list(4)], first: 1, columns: 2)
        case .pool: grid([.tafel(figures: 0), .gauge, .list(2), .list(4)], first: regular ? 2 : 1, columns: 2)
        case .door: grid([.tafel(figures: 2, button: true), .list(5), .list(2)], first: regular ? 2 : 1, columns: 2)
        case .music: music
        case .nvr: grid([.tafel(figures: 4), .picture, .picture, .chart], first: 2, columns: 2)
        case .everyone: everyone
        }
    }

    // MARK: Pages

    @ViewBuilder private var rooms: some View {
        if regular {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 12)], spacing: 12) {
                ForEach(0..<9, id: \.self) { i in roomCard(i) }
            }
        } else {
            GreyRows(count: 8, minHeight: 60)
        }
    }

    private func roomCard(_ i: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            GreyLine(GreyRows.names[i % 4] * 0.8, 15).padding(.top, 3)
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                HPGrey(Circle()).hpSymbolFrame(26)
                VStack(alignment: .leading, spacing: 7) {
                    GreyLine(96, 9)
                    GreyLine(68, 9)
                }
            }
        }
        .padding(EdgeInsets(top: 13, leading: 16, bottom: 12, trailing: 12))
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
        .background(.glas(.card), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    @ViewBuilder private var room: some View {
        HStack(spacing: 10) {
            GreyLine(88, 15)
            GreyLine(64, 15)
        }
        ForEach([4, 2, 4], id: \.self) { count in
            VStack(alignment: .leading, spacing: 6) {
                GreyHead()
                tiles(count, wide: regular)
            }
        }
    }

    @ViewBuilder private var music: some View {
        let cover = HPGrey(RoundedRectangle(cornerRadius: 18, style: .continuous)).aspectRatio(1, contentMode: .fit)
        HPCard {
            if regular {
                HStack(alignment: .center, spacing: 28) {
                    cover.frame(maxWidth: 300)
                    player.frame(maxWidth: .infinity)
                }
                .padding(.vertical, 8)
            } else {
                VStack(spacing: 24) {
                    cover.padding(.horizontal, 24)
                    player
                }
            }
        }
        VStack(alignment: .leading, spacing: 6) {
            GreyHead()
            GreyRows(count: 3, minHeight: 56)
        }
    }

    private var player: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 10) {
                GreyLine(190, 18)
                GreyLine(120, 12)
            }
            HPGrey(Capsule()).frame(height: 5)
            HStack(spacing: 28) {
                HPGrey(Circle()).hpSymbolFrame(32)
                HPGrey(Circle()).hpSymbolFrame(68)
                HPGrey(Circle()).hpSymbolFrame(32)
            }
            .frame(maxWidth: .infinity)
            HPGrey(Capsule()).frame(height: 5)
        }
    }

    @ViewBuilder private var everyone: some View {
        HPCard { GreyTitle(circle: 48) }
        GreyRows(count: 4, minHeight: 52)
    }

    // MARK: Cards

    /// The cards on the page's grid, the first across `first` columns where there are so many.
    private func grid(_ cards: [Card], first: Int, columns: Int) -> some View {
        OverviewGrid(singleColumn: typeSize.isAccessibilitySize, maxColumns: columns, spans: cards.indices.map { $0 == 0 ? first : 1 }) {
            ForEach(cards.indices, id: \.self) { i in card(cards[i], wide: i == 0 && first > 1 && regular) }
        }
    }

    @ViewBuilder private func card(_ card: Card, wide: Bool) -> some View {
        switch card {
        case .tafel(let figures, let button):
            HPCard {
                VStack(alignment: .leading, spacing: 18) {
                    GreyTitle(circle: 52)
                    if figures > 0 { self.figures(figures, perRow: wide || figures == 3 ? figures : 2) }
                    if button { HPGrey(Capsule()).frame(height: 44) }
                }
            }
        case .rings:
            HPCard {
                VStack(alignment: .leading, spacing: 18) {
                    GreyTitle(circle: 48)
                    HStack {
                        ForEach(0..<3, id: \.self) { _ in
                            HPGrey(Circle().inset(by: 4).stroke(lineWidth: 8)).frame(width: 72, height: 72).frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        case .list(let rows):
            headed { GreyRows(count: rows, minHeight: 52) }
        case .chart:
            headed {
                HPCard {
                    VStack(alignment: .leading, spacing: 16) {
                        GreyLine(108, 22)
                        HPGreyColumns(regular ? 24 : 12, spacing: 4, widest: 26).frame(height: 150)
                    }
                }
            }
        case .picture:
            headed { HPGrey(RoundedRectangle(cornerRadius: 26, style: .continuous)).aspectRatio(16 / 10, contentMode: .fit) }
        case .gauge:
            headed {
                HPCard {
                    HStack(spacing: 20) {
                        HPGrey(Circle().inset(by: 5.5).stroke(lineWidth: 11)).frame(width: 128, height: 128)
                        VStack(alignment: .leading, spacing: 14) {
                            GreyLine(92, 12)
                            GreyLine(124, 12)
                            GreyLine(76, 12)
                        }
                    }
                }
            }
        case .tiles(let count):
            headed { tiles(count, wide: false) }
        }
    }

    private func headed(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            GreyHead()
            content()
        }
    }

    private func figures(_ count: Int, perRow: Int) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 18) {
            ForEach(Array(stride(from: 0, to: count, by: perRow)), id: \.self) { start in
                GridRow {
                    ForEach(start..<min(count, start + perRow), id: \.self) { i in
                        VStack(alignment: .leading, spacing: 9) {
                            GreyLine([68, 54, 76, 60][i % 4], 9)
                            GreyLine(44, 16)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    private func tiles(_ count: Int, wide: Bool) -> some View {
        let columns = wide ? [GridItem(.adaptive(minimum: 170), spacing: 10)] : Array(repeating: GridItem(.flexible(), spacing: 10), count: 2)
        return LazyVGrid(columns: columns, spacing: 10) {
            ForEach(0..<count, id: \.self) { i in
                HStack(spacing: 10) {
                    HPGrey(Circle()).hpSymbolFrame(36)
                    VStack(alignment: .leading, spacing: 9) {
                        GreyLine([72, 58, 66, 80][i % 4], 11)
                        GreyLine(40, 9)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .frame(minHeight: 76)
                .background(.glas(.card), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        }
    }
}

/// A section's heading that is not there yet.
struct GreyHead: View {
    var body: some View { GreyLine(120, 18).padding(.leading, 4).frame(minHeight: 44) }
}

/// The head of a card: a circle, a small line, a large one.
struct GreyTitle: View {
    let circle: CGFloat

    var body: some View {
        HStack(spacing: 12) {
            HPGrey(Circle()).hpSymbolFrame(circle)
            VStack(alignment: .leading, spacing: 10) {
                GreyLine(84, 10)
                GreyLine(164, 17)
            }
        }
    }
}

/// The rows of a list: symbol, name, value.
struct GreyRows: View {
    static let names: [CGFloat] = [150, 118, 176, 132]

    let count: Int
    let minHeight: CGFloat
    var surface: GlasColor = .card
    /// A second, smaller line below the name.
    var sub = false

    var body: some View {
        HPListGroup(separatorInset: 60, surface: surface) {
            ForEach(0..<count, id: \.self) { i in
                HStack(spacing: 12) {
                    HPGrey(Circle()).hpSymbolFrame(32)
                    VStack(alignment: .leading, spacing: 8) {
                        GreyLine(Self.names[i % 4], 12)
                        if sub { GreyLine(Self.names[(i + 1) % 4] * 0.6, 9) }
                    }
                    Spacer(minLength: 8)
                    GreyLine(40, 12)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: minHeight)
            }
        }
    }
}
