import HAPulseKit
import HAPulseUI
import SwiftUI

/// A page while the home is on its way, for instance after a cold start: the cards, rows and tiles this page has, in grey, as
/// large and in as many columns as they come. Only the page's title is real. The overview has its own
/// (`OverviewPlaceholder`), and a page that knows its labels keeps them and greys only the values (`valueToCome`; energy, NVR
/// once the home is there). The web has the same pages (`PageWaiting.tsx`).
struct PagePlaceholder: View {
    enum Page { case rooms, room, devices, scenes, automations, system, security, energy, pool, door, music, everyone }

    let page: Page
    /// At most so many columns, by the page's own rule.
    let columns: Int
    /// The head's parts stand side by side, or the cover beside the controls.
    let wide: Bool
    /// The head's columns (music).
    let span: Int
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ page: Page, columns: Int = .max, wide: Bool = false, span: Int = 1) {
        self.page = page
        self.columns = columns
        self.wide = wide
        self.span = span
    }

    private var large: Bool { typeSize.isAccessibilitySize }
    private var regular: Bool { sizeClass == .regular && !large }
    private var label: String { model.localizer.t("common.loading") }

    var body: some View {
        // as it looked the last time; the shapes below are for the first time
        KeptPage {
            VStack(alignment: .leading, spacing: 20) { content }
        } own: {
            player.greyPart(.head, label)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .allowsHitTesting(false)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.page.waits")
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .rooms: rooms.greyPart(.head, label)
        case .room: room
        case .devices: devices
        case .automations: automations
        case .scenes: scenes
        case .system: system
        case .security: security
        case .energy: energy
        case .pool: pool
        case .door: door
        case .music: music
        case .everyone: everyone
        }
    }

    // MARK: Rooms

    /// The iPad's cards; the phone's list is `RoomsListPlaceholder`.
    private var rooms: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 12)], spacing: 12) {
            ForEach(0..<9, id: \.self) { i in
                VStack(alignment: .leading, spacing: 8) {
                    GreyText(.headline, GreyRows.names[i % 4] * 0.8)
                    Spacer(minLength: 0)
                    HStack(spacing: 8) {
                        HPGrey(Circle()).hpSymbolFrame(26)
                        VStack(alignment: .leading, spacing: 0) {
                            GreyText(.footnote, 96)
                            GreyText(.footnote, 68)
                        }
                    }
                }
                .padding(EdgeInsets(top: 13, leading: 16, bottom: 12, trailing: 12))
                .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
                .background(.glas(.card), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        }
    }

    /// The tiles of a room's sections, as in the web (`RoomShapes`).
    private static let roomTiles = [3, 3, 2, 2]

    @ViewBuilder private var room: some View {
        HStack(spacing: 8) {
            HPGrey(Capsule()).frame(width: 110, height: 44)
            HPGrey(Capsule()).frame(width: 90, height: 44)
        }
        .greyPart(.head, label)
        if regular {
            // placed like the real tiles: sections side by side, every row from edge to edge
            RoomGridLayout {
                ForEach(0..<4, id: \.self) { s in
                    let id = "waits.\(s)"
                    GreyHead().roomGrid(id)
                    ForEach(0..<Self.roomTiles[s], id: \.self) { GreyTile(index: $0).roomGrid(id, .tile) }
                }
            }
            .environment(\.hpLevel, true)
        } else {
            ForEach(0..<4, id: \.self) { s in
                headed { HPTileGrid { ForEach(0..<Self.roomTiles[s], id: \.self) { GreyTile(index: $0) } } }
            }
        }
    }

    // MARK: Lists

    @ViewBuilder private var devices: some View {
        HPCard {
            VStack(alignment: .leading, spacing: 12) {
                GreyTitle(circle: 48)
                listFigures
            }
        }
        .greyPart(.head, label)
        grid([], columns: columns) {
            ForEach([4, 3, 5, 2], id: \.self) { rows in
                list(rows, minHeight: 52, sub: true, head: 36, spacing: 4)
            }
        }
    }

    private var automations: some View {
        grid([2], columns: columns) {
            HPCard {
                VStack(alignment: .leading, spacing: 14) {
                    if wide {
                        HStack(alignment: .center, spacing: 28) {
                            GreyTitle(circle: 48, third: .subhead).frame(maxWidth: 330)
                            // the real hours: grey until the day's runs are in
                            AutomationDay().frame(maxWidth: .infinity)
                        }
                    } else {
                        GreyTitle(circle: 48, third: .subhead)
                        AutomationDay()
                    }
                    listFigures
                }
            }
            .greyPart(.head, label)
            ForEach([4, 3, 5], id: \.self) { rows in
                list(rows, minHeight: 60, sub: true, head: 36, spacing: 4)
            }
        }
    }

    /// The four counts in the head of devices and automations.
    private var listFigures: some View {
        GreyFigures(count: 4, perRow: large ? 1 : wide ? 4 : 2, value: .title2, inset: EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 8))
            .padding(.leading, -12)
    }

    private var scenes: some View {
        grid([HomeGrid.maxColumns], columns: ScenesPage.maxColumns, narrowest: ScenesPage.minColumnWidth) {
            HPCard {
                VStack(alignment: .leading, spacing: 12) {
                    GreyTitle(circle: 56, spacing: 14, third: .subhead)
                    GreyFigures(count: 3, perRow: large ? 1 : 3, value: .title2, inset: EdgeInsets(top: 6, leading: 14, bottom: 6, trailing: 8), ruled: false)
                        .padding(.leading, -14)
                }
            }
            .greyPart(.head, label)
            ForEach([4, 5, 2], id: \.self) { count in
                headed { tiles(count, minHeight: 64) }.greyPart(.section, label)
            }
            headed { GreyRows(count: 3, minHeight: 56, sub: true) }
        }
    }

    private var system: some View {
        grid([1], columns: 2) {
            HPCard {
                VStack(alignment: .leading, spacing: 18) {
                    GreyTitle(circle: 48)
                    let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
                    layout {
                        ForEach(0..<3, id: \.self) { _ in
                            let ring = large ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(spacing: 8))
                            ring {
                                HPGrey(Circle().inset(by: 3.5).stroke(lineWidth: 7)).frame(width: 72, height: 72)
                                GreyText(.footnote, 58)
                            }
                            .frame(maxWidth: .infinity, alignment: large ? .leading : .center)
                        }
                    }
                }
            }
            .greyPart(.head, label)
            list(5, minHeight: 56, sub: true)
            list(4, minHeight: 52)
            list(4, minHeight: 56, sub: true)
        }
    }

    // MARK: Security

    private var security: some View {
        grid([1], columns: 2) {
            HPCard {
                VStack(alignment: .leading, spacing: 0) {
                    GreyTitle(circle: 56)
                    HStack(spacing: 10) {
                        HStack(spacing: -8) {
                            ForEach(0..<3, id: \.self) { _ in
                                HPGrey(Circle()).hpSymbolFrame(32)
                                    .background(.glas(.card), in: Circle())
                                    .overlay(Circle().stroke(.glas(.card), lineWidth: 2))
                            }
                        }
                        GreyText(.subhead, 104)
                    }
                    .padding(.top, 14)
                    GreyFigures(count: 6, perRow: large ? 1 : 2, value: .headline)
                        .padding(.horizontal, -4)
                        .padding(.top, 12)
                }
            }
            .greyPart(.head, label)
            headed(10) {
                surface {
                    ForEach(0..<5, id: \.self) { GreyRow(index: $0, minHeight: 52) }
                }
            }
            headed(10) { HPGrey(RoundedRectangle(cornerRadius: 26, style: .continuous)).aspectRatio(16 / 10, contentMode: .fit) }
            headed(10) { GreyRows(count: 3, minHeight: 60, sub: true) }
        }
    }

    // MARK: Energy

    private var energy: some View {
        grid([1], columns: 2) {
            HPCard {
                VStack(alignment: .leading, spacing: 0) {
                    segment
                    VStack(alignment: .leading, spacing: 2) {
                        GreyText(.footnote, 108)
                        GreyText(.figure, 152)
                        GreyText(.subhead, 168).padding(.top, 2)
                        GreyText(.footnote, 120)
                    }
                    .padding(.top, 14)
                    VStack(spacing: 0) {
                        GreyFigures(count: 4, perRow: 2, value: .title1)
                        // an odd last one takes the row
                        GreyFigures(count: 1, perRow: 1, value: .title1)
                    }
                    .padding(.horizontal, -4)
                    .padding(.top, 12)
                }
            }
            .greyPart(.head, label)
            chart
            chart
            headed(10) { GreyRows(count: 4, minHeight: 52) }
        }
    }

    private var chart: some View {
        headed(10) {
            HPCard {
                VStack(alignment: .leading, spacing: 8) {
                    GreyText(.figure, 168)
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(0..<3, id: \.self) { GreyText(.footnote, [118, 132, 96][$0]) }
                    }
                    HPGreyColumns(24, spacing: 3, widest: 14).frame(height: large ? 200 : 150).padding(.top, 10)
                    GreyText(.footnote, 128)
                }
            }
        }
    }

    /// A native segment.
    private var segment: some View { HPGrey(Capsule()).frame(height: 32) }

    // MARK: Pool

    @ViewBuilder private var pool: some View {
        HPCard {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    GreyTitle(circle: 56, spacing: 14, third: .footnote)
                    VStack(alignment: .trailing, spacing: 0) {
                        GreyText(.footnote, 36)
                        GreyText(.title2, 62)
                    }
                }
                segment
            }
        }
        .greyPart(.head, label)
        grid([], columns: 2) {
            headed {
                surface {
                    HStack(spacing: 18) {
                        HPGrey(Circle().inset(by: 5.5).stroke(lineWidth: 11)).frame(width: 128, height: 128)
                        VStack(alignment: .leading, spacing: 10) {
                            HPGrey(Capsule()).frame(width: 92, height: 26)
                            GreyText(.footnote, 116)
                            HPGrey(Capsule()).frame(width: 124, height: 36)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(16)
                    PoolHairline()
                    line
                }
                GreyText(.footnote, 210).padding(.horizontal, 16).padding(.top, 2)
            }
            .greyPart(.section, label)
            headed {
                surface {
                    VStack(alignment: .leading, spacing: 12) {
                        GreyText(.body, 220)
                        HPGrey(Capsule()).frame(height: 50)
                    }
                    .padding(16)
                    PoolHairline()
                    line
                }
            }
            .greyPart(.section, label)
            headed { GreyRows(count: 4, minHeight: 52) }
        }
    }

    /// A name and its stepper.
    private var line: some View {
        HStack(spacing: 12) {
            GreyText(.body, 120)
            Spacer(minLength: 0)
            HPGrey(Capsule()).frame(width: 124, height: 36)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 60)
    }

    // MARK: Door

    @ViewBuilder private var door: some View {
        let beside = columns > 1 && LastOverview.doorCamera
        let card = RoundedRectangle(cornerRadius: 26, style: .continuous)
        Group {
            if beside {
                DoorSplit(fraction: DoorSplit.picture) {
                    HPGrey(Rectangle())
                    doorWords.padding(20)
                }
            } else {
                VStack(spacing: 0) {
                    if LastOverview.doorCamera { HPGrey(Rectangle()).aspectRatio(4 / 3, contentMode: .fit) }
                    doorWords.padding(16)
                }
            }
        }
        .background(.glas(.card), in: card)
        .clipShape(card)
        .greyPart(.head, label)
        let rows = [5, 2, 2]
        if columns > 1 {
            HStack(alignment: .top, spacing: 20) {
                ForEach(0..<min(columns, 3), id: \.self) { c in
                    VStack(alignment: .leading, spacing: 20) {
                        list(rows[c], minHeight: 58, sub: true)
                        if columns == 2, c == 1 { list(rows[2], minHeight: 58, sub: true) }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
        } else {
            ForEach(0..<3, id: \.self) { list(rows[$0], minHeight: 58, sub: true) }
        }
    }

    private var doorWords: some View {
        VStack(alignment: .leading, spacing: 14) {
            GreyTitle(circle: 60)
            HStack(spacing: 16) {
                ForEach(0..<2, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 2) {
                        GreyText(.footnote, 52)
                        GreyText(.headline, 96)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            HPGrey(Capsule()).frame(height: 50).frame(maxWidth: columns > 1 ? 360 : .infinity)
        }
    }

    // MARK: Music

    @ViewBuilder private var music: some View {
        if columns > 1 {
            grid([span], columns: 2) {
                player.greyPart(.head, label)
                list(4, minHeight: 56, sub: true)
                speakers
                list(3, minHeight: 56, sub: true)
            }
        } else {
            player.greyPart(.head, label)
            speakers
            list(2, minHeight: 56, sub: true)
            list(3, minHeight: 56, sub: true)
        }
    }

    private var speakers: some View { headed { tiles(4, minHeight: 76) }.greyPart(.section, label) }

    private var player: some View {
        let side: CGFloat = wide ? 264 : 252
        let cover = HPGrey(RoundedRectangle(cornerRadius: 18, style: .continuous)).frame(width: side, height: side)
        return Group {
            if wide {
                HStack(spacing: 26) {
                    cover
                    controls
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 22)
            } else {
                VStack(spacing: 16) {
                    cover.frame(maxWidth: .infinity)
                    controls
                }
                .padding(.horizontal, 18)
                .padding(.top, 20)
                .padding(.bottom, 14)
            }
        }
        .background(.glas(.card), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 0) {
            GreyText(.title2, 190)
            GreyText(.subhead, 128)
            HPGrey(Capsule()).frame(height: 5).frame(height: 44)
            HStack {
                GreyText(.footnote, 30)
                Spacer()
                GreyText(.footnote, 30)
            }
            .padding(.top, -12)
            HStack(spacing: 0) {
                dot(22, in: 44)
                Spacer(minLength: 0)
                dot(28, in: 48)
                Spacer(minLength: 0)
                dot(68, in: 68)
                Spacer(minLength: 0)
                dot(28, in: 48)
                Spacer(minLength: 0)
                dot(22, in: 44)
            }
            .padding(.top, 8)
            .padding(.bottom, 14)
            HPGrey(Capsule()).frame(height: 5).frame(height: 32)
            HPGrey(Capsule()).frame(height: 44).padding(.top, 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func dot(_ size: CGFloat, in side: CGFloat) -> some View {
        HPGrey(Circle()).frame(width: size, height: size).frame(width: side, height: side)
    }

    // MARK: Settings

    @ViewBuilder private var everyone: some View {
        HPCard { GreyTitle(circle: 48) }.greyPart(.head, label)
        GreyRows(count: 4, minHeight: 52)
    }

    // MARK: Cards

    /// The page's grid: the cards' `spans` in their order, the others one column wide.
    private func grid(_ spans: [Int], columns: Int, narrowest: Double = HomeGrid.minColumnWidth, @ViewBuilder _ cards: () -> some View) -> some View {
        OverviewGrid(singleColumn: large, maxColumns: columns, spans: spans, narrowest: narrowest) { cards() }
    }

    private func headed(_ spacing: CGFloat = 6, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: spacing) {
            GreyHead()
            content()
        }
    }

    private func list(_ rows: Int, minHeight: CGFloat, sub: Bool = false, head: CGFloat = 44, spacing: CGFloat = 6) -> some View {
        VStack(alignment: .leading, spacing: spacing) {
            GreyHead(minHeight: head)
            GreyRows(count: rows, minHeight: minHeight, sub: sub)
        }
        .greyPart(.section, label)
    }

    private func tiles(_ count: Int, minHeight: CGFloat) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: large ? 1 : 2), spacing: 10) {
            ForEach(0..<count, id: \.self) { GreyTile(index: $0, minHeight: minHeight) }
        }
    }

    /// A card whose rows bring their own room.
    private func surface(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            .padding(page == .security ? 6 : 0)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.glas(.card), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

/// The phone's list of rooms while the home is on its way, in the same list of iOS.
struct RoomsListPlaceholder: View {
    let count: Int
    @Environment(AppModel.self) private var model

    var body: some View {
        PageList {
            ForEach(0..<max(1, count), id: \.self) { i in
                GreyRow(index: i, minHeight: 60, sub: true)
                    .waits(model.localizer.t("common.loading"))
                    // heard once, not per row
                    .accessibilityHidden(i > 0)
                    .pageListRow()
            }
        }
        .scrollDisabled(true)
        .accessibilityIdentifier("hp.page.waits")
    }
}

extension View {
    /// For `testPagesBeforeTheHome` only: a head's own frame. That of its container also holds what its picture hides at the
    /// edges (the blurred cover, the camera's still).
    func measuredHead() -> some View {
        overlay {
            if LaunchOptions.current.startWait != nil {
                Color.clear.allowsHitTesting(false).accessibilityElement().accessibilityIdentifier("hp.page.head")
            }
        }
    }
}

private enum GreyPart: String { case head, section }

private extension View {
    /// The head says for VoiceOver that the page loads; the other parts are only there for the UI test, which compares where
    /// they stand with the page that comes (`testPagesBeforeTheHome`).
    func greyPart(_ part: GreyPart, _ label: String) -> some View {
        waits(label)
            .accessibilityIdentifier("hp.page.waits.\(part.rawValue)")
            .accessibilityHidden(part != .head && LaunchOptions.current.startWait == nil)
    }
}
