import SwiftUI
import HAPulseKit
import HAPulseUI

/// The scenes page (web `pages/Scenes.tsx` in Glas, rules in `Home/ScenesPage.swift`): the tafel with the scene used
/// last and three counts, a section per room with its scenes, last the scenes used lately; in the user's order
/// (`sceneSectionOrder`, hidden ones left out, widths `ScenesPage.span`) on the overview's grid. A tap runs a scene, a
/// long press shows its menu, a room's heading opens the room. An admin edits the page (`Shell/PageEditing.swift`).
struct ScenesPageView: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    /// the page's width: the activity takes one of three columns, but both of two
    @State private var width: CGFloat = 0
    @State private var editing = false
    /// a letter of a tile's name at 90 %; grows with the text size
    @ScaledMetric(relativeTo: .subheadline) private var letter = 7.3

    var body: some View {
        let l = model.localizer
        let c = session.settings
        let all = session.entities.entities
        let list = SceneList(session, l)
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let now = max(context.date, Date.now)
            PageScroll {
                if !session.loaded {
                    PagePlaceholder(.scenes)
                } else if list.items.isEmpty {
                    ChipWindowEmpty(icon: "lucide.sparkles", title: l.t("scenes.empty.title"), text: l.t("scenes.empty.description"))
                        .accessibilityIdentifier("hp.scenesPage.empty")
                } else {
                    let usage = ScenesPage.usage(list.items.map(\.scene), now: now)
                    let active = ActiveScenes.ids(list.items.map(\.scene), states: { all[$0] }, now: now)
                    // the list would only say the tafel once more while there is one scene; the web shows it, so it can be
                    // moved and hidden all the same
                    let sections = [ScenesPage.hero] + list.areas.map(ScenesPage.sectionId(area:))
                        + ((editing || list.items.count > 1) && !usage.activated.isEmpty ? [ScenesPage.activity] : [])
                    let ordered = ScenesPage.sections(sections, order: c.strings("sceneSectionOrder"), hidden: c.strings("hiddenSceneSections"),
                                                  mobileHidden: c.strings("mobileHiddenSceneSections"), editing: editing, compact: sizeClass == .compact)
                    let columns = min(ScenesPage.maxColumns, HomeGrid.columns(Double(width), narrowest: ScenesPage.minColumnWidth))
                    let level = !editing && columns > 1 && !typeSize.isAccessibilitySize
                    let wide = level ? wideRooms(ordered, list, columns: columns) : []
                    // the wide rooms stand below the others
                    let ids = wide.isEmpty ? ordered : ScenesPage.wideLast(ordered, wide)
                    let span = { (id: String) in wide.contains(id) ? 2 : ScenesPage.span(id, columns: columns) }
                    let spans = ids.map(span)
                    let recent = min(level && columns > 2 ? ScenesPage.recentBeside : ScenesPage.activityMax, usage.activated.count)
                    let flex = ids.map { id -> CardFlex in
                        switch id {
                        case ScenesPage.hero: .fixed
                        case ScenesPage.activity: .rows(least: min(3, recent), most: recent, spread: CardFlex.spread)
                        default: .stretch(ScenesHead.give)
                        }
                    }
                    OverviewGrid(singleColumn: typeSize.isAccessibilitySize, maxColumns: ScenesPage.maxColumns, spans: spans, flex: level ? flex : nil,
                                 wideBelow: true, narrowest: ScenesPage.minColumnWidth) {
                        ForEach(ids, id: \.self) { id in
                            // the activity only opens details, and switched off its rows would turn grey
                            PageEditCard(.scenes, id, shown: ids, editing: editing, scope: "hp.scenesPage", acts: id != ScenesPage.activity,
                                         name: ScenesPage.areaId(section: id).flatMap { list.roomName($0) }) {
                                section(id, list, usage: usage, recent: recent, active: active, span: span(id), columns: columns, now: now)
                            }
                        }
                        .cardsReorderable()
                    }
                    .environment(\.hpLevel, level)
                    .pageReorder(.scenes, shown: ids, editing: editing, session: session)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                    // a scene that ran moves up in the list, a new one slides in
                    .hpAnimation(HPMotion.smooth, value: usage.recent.map(\.entityId))
                }
            }
        }
        .hpArrives(session.loaded)
        .remembersPage("scenes", complete: session.loaded && !editing)
        // without the registries every scene is without a room: an order saved then would lose the rooms
        .pageEditButton($editing, available: session.loaded && session.registries != nil && !list.items.isEmpty, scope: "hp.scenesPage")
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.scenesPage")
    }

    private func tiles(_ items: [SceneList.Item], span: Int, columns: Int) -> Int {
        let own = ScenesPage.tileColumns(span: span, columns: columns, width: Double(width), names: items.map(\.name), letter: Double(letter))
        return span > 1 ? ScenesPage.wideTiles(items.count, else: own) : own
    }

    /// The rooms that stand across two columns, so that the rooms' columns end on one line.
    private func wideRooms(_ ids: [String], _ list: SceneList, columns: Int) -> Set<String> {
        let rooms = ids.filter { ScenesPage.areaId(section: $0) != nil }
        let items = rooms.map { id in list.items.filter { $0.area == ScenesPage.areaId(section: id) } }
        let rows = items.map { room in
            let side = max(1, tiles(room, span: 1, columns: columns))
            return (room.count + side - 1) / side
        }
        return Set(ScenesPage.wideRooms(rows: rows, scenes: items.map(\.count)).map { rooms[$0] })
    }

    @ViewBuilder
    private func section(_ id: String, _ list: SceneList, usage: ScenesPage.Usage, recent: Int, active: Set<String>,
                         span: Int, columns: Int, now: Date) -> some View {
        switch id {
        case ScenesPage.hero:
            let last = usage.last.flatMap { list.item($0.entityId) }
            ScenesTafelCard(last: last, isActive: last.map { active.contains($0.id) } ?? false, count: list.items.count, today: usage.today,
                            rooms: list.areas.filter { $0 != ScenesPage.general }.count, now: now)
        case ScenesPage.activity:
            ScenesActivityCard(items: usage.activated.prefix(recent).compactMap { list.item($0.entityId) }, now: now)
        default:
            if let area = ScenesPage.areaId(section: id) {
                let items = list.items.filter { $0.area == area }
                ScenesRoomSection(area: area, name: list.roomName(area) ?? model.localizer.t("scenes.section.generalLabel"),
                                  items: items, active: active,
                                  tileColumns: sizeClass == .regular ? tiles(items, span: span, columns: columns) : nil)
            }
        }
    }
}

/// The house's scenes with their rooms and names, in the order of their entity ids.
@MainActor
private struct SceneList {
    struct Item: Identifiable {
        let scene: HAEntity
        let area: String
        /// the name next to the room: without the room's name
        let name: String
        let room: String?
        /// the position in the room, which colours the plain sparkles
        let index: Int
        var id: String { scene.entityId }
        // the look follows the scene, not the name the user gave it
        var icon: String { "lucide.\(SceneLook.icon(SceneLook.name(scene)))" }
        var tone: HPSceneTone { HPSceneTone(name: SceneLook.name(scene), index: index) }
    }

    let items: [Item]
    let areas: [String]
    private let names: [String: String]

    init(_ session: HomeSession, _ l: Localizer) {
        let scenes = session.entities.entities.values.filter { $0.domain == "scene" }.sorted { $0.entityId < $1.entityId }
        let registries = session.registries ?? Registries()
        let names = Dictionary(registries.areas.map { ($0.areaId, $0.name) }) { first, _ in first }
        let areaOf = ScenesPage.areas(scenes, registries: registries)
        var counts: [String: Int] = [:]
        items = scenes.map { scene in
            let area = areaOf[scene.entityId] ?? ScenesPage.general
            let index = counts[area, default: 0]
            counts[area] = index + 1
            let room = names[area]
            return Item(scene: scene, area: area, name: ScenesPage.name(scene, own: session.settings.ownName(scene.entityId), room: room),
                        room: room, index: index)
        }
        areas = ScenesPage.areaIds(items.map(\.area), name: { names[$0] }, locale: Locale(identifier: l.locale.rawValue))
        self.names = names
    }

    func item(_ id: String) -> Item? { items.first { $0.id == id } }

    /// A room's name; nil for the scenes without a room. A room that is gone goes by its id, as in the web.
    func roomName(_ area: String) -> String? { area == ScenesPage.general ? nil : names[area] ?? area }
}

// MARK: - Tafel

/// The page's head (web `ScenesTafel`): the scene used last with its symbol, room and time, "Active" while it still
/// holds, then the counts in one row. After a tap it follows: name and symbol fade over, the number counts up.
private struct ScenesTafelCard: View {
    let last: SceneList.Item?
    let isActive: Bool
    let count: Int
    let today: Int
    let rooms: Int
    let now: Date
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HPCard {
            VStack(alignment: .leading, spacing: 12) {
                head
                figures
            }
        }
        .hpAnimation(.easeInOut(duration: 0.35), value: last?.id)
        .hpAnimation(.easeInOut(duration: 0.35), value: isActive)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.scenesPage.hero")
    }

    private var head: some View {
        let l = model.localizer
        let title = last?.name ?? l.t("scenes.time.never")
        // room and time on one line, with the accessibility text sizes on two
        let parts = when(l)
        let lines = typeSize.isAccessibilitySize || parts.isEmpty ? parts : [parts.joined(separator: " · ")]
        return HStack(spacing: 14) {
            HPSceneCircle(icon: last?.icon ?? "lucide.sparkles", tone: last?.tone ?? .yellow, isActive: isActive, size: 56, glyph: 24, ring: 64)
                // the ring needs its place beside the circle
                .padding(.horizontal, isActive ? 4 : 0)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: l.t("scenes.hero.lastUsed")).hpText(.footnote).foregroundStyle(.glas(.label2)).lineLimit(1)
                // the pill stands beside the name only: room and time keep the whole line ("Wohnzimmer · Gerade eben")
                HStack(spacing: 8) {
                    HPWordText(title, style: .title2).foregroundStyle(.glas(.label)).contentTransition(.opacity)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if isActive, !typeSize.isAccessibilitySize { activePill(l) }
                }
                ForEach(lines.indices, id: \.self) { i in
                    Text(verbatim: lines[i]).hpText(.subhead).foregroundStyle(.glas(.label2)).lineLimit(1).contentTransition(.opacity)
                }
                // with the accessibility text sizes below the lines, so the name keeps its width
                if isActive, typeSize.isAccessibilitySize { activePill(l).padding(.top, 6) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hp.scenesPage.last")
    }

    private func activePill(_ l: Localizer) -> some View {
        Text(verbatim: l.t("home.scenes.active")).hpText(.footnote, weight: .semibold).foregroundStyle(.glas(.label))
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(.glas(.fill), in: Capsule())
            .transition(.opacity)
    }

    /// The room and the time: "Küche", "Vor 1h"
    private func when(_ l: Localizer) -> [String] {
        guard let last, let at = ScenesPage.activatedAt(last.scene) else { return [] }
        return [last.room, ScenesPage.timeText(l, at, now: now)].compactMap { $0 }
    }

    private struct Figure: Identifiable {
        let id: String
        let label: String
        let value: Int
    }

    private var figures: some View {
        let l = model.localizer
        let items = [Figure(id: "total", label: l.t("scenes.title"), value: count),
                     Figure(id: "today", label: l.t("scenes.hero.statUsedToday"), value: today),
                     Figure(id: "rooms", label: l.t("scenes.hero.roomLabel", ["count": .number(Double(rooms))]), value: rooms)]
        // side by side; with the accessibility text sizes below each other, so no label is cut
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            ForEach(items) { f in
                let first = f.id == "total" || typeSize.isAccessibilitySize
                let text = l.number(Double(f.value), maxDecimals: 0)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: f.label).hpText(.footnote, weight: .semibold).foregroundStyle(.glas(.label2)).lineLimit(1).minimumScaleFactor(0.8)
                    Text(verbatim: text).hpText(.title2).foregroundStyle(.glas(.label)).hpCounting(text)
                }
                .padding(.vertical, 6)
                .padding(.leading, first ? 0 : 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .leading) { if !first { Rectangle().fill(.glas(.sep)).frame(width: 0.5) } }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("hp.scenesPage.figure.\(f.id)")
            }
        }
    }
}

// MARK: - Rooms

/// A head on the scenes page, as on the security page: the bare 18-point symbol, the title, on the right the count; a
/// chevron behind the title where it opens a room.
private struct ScenesHead: View {
    let icon: String
    let title: String
    var opens = false
    var count: String?
    /// A room's head is a little higher where its column has to end on a line with the other.
    var gives = false
    static let give = 12.0

    var body: some View {
        HStack(spacing: 8) {
            HPIcon(icon, size: 18, strokeWidth: 2).foregroundStyle(.glas(.label2))
            HStack(spacing: 4) {
                HPWordText(title, style: .title3, lineLimit: 1).foregroundStyle(.glas(.label))
                if opens { HPIcon("lucide.chevron-right", size: 16, strokeWidth: 2.5).foregroundStyle(.glas(.label3)) }
            }
            Spacer(minLength: 8)
            if let count { Text(verbatim: count).hpText(.subhead).foregroundStyle(.glas(.label2)).hpCounting(count) }
        }
        .frame(minHeight: 44, maxHeight: gives ? 44 + Self.give : nil)
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
    }
}

/// A room and its scenes (web `SceneRoomCard`), the tiles of the overview; the heading opens the room. The scenes
/// without a room stand under "Allgemein", which opens nothing.
private struct ScenesRoomSection: View {
    let area: String
    let name: String
    let items: [SceneList.Item]
    let active: Set<String>
    let tileColumns: Int?
    @Environment(\.hpLevel) private var level
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav

    var body: some View {
        let l = model.localizer
        let count = l.number(Double(items.count), maxDecimals: 0)
        let spoken = "\(name), \(l.t("scenes.room.countAria", ["count": .number(Double(items.count))]))"
        VStack(alignment: .leading, spacing: 6) {
            if let room = session.rooms.first(where: { $0.id == area }) {
                Button { nav.openRoom(room.id) } label: {
                    ScenesHead(icon: "lucide.\(RoomLook.iconName(name: room.name, icon: room.icon))", title: name, opens: true, count: count, gives: level)
                }
                .buttonStyle(HPPressButtonStyle(pointer: .text))
                .accessibilityLabel(spoken)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("hp.scenesPage.room.\(area)")
                .hpZoomSource(zoomRoom(room.id))
                .roomMenu(room) { nav.openRoom(room.id) }
            } else {
                ScenesHead(icon: "lucide.sparkles", title: name, count: count, gives: level)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(spoken)
                    .accessibilityAddTraits(.isHeader)
            }
            HPTileGrid(columns: tileColumns) {
                ForEach(items) { item in
                    SceneTileCell(scene: item.scene, index: item.index, isActive: active.contains(item.id), name: item.name)
                        .accessibilityIdentifier("hp.scenesPage.tile.\(item.id)")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.scenesPage.section.\(area)")
    }
}

// MARK: - Activity

/// "Letzte Aktivität" (web `SceneActivityFeed`): the scenes used last, each with its room and when. A tap opens the
/// scene's detail (the web's rows open nothing).
private struct ScenesActivityCard: View {
    let items: [SceneList.Item]
    let now: Date
    @Environment(AppModel.self) private var model
    @Environment(WindowNav.self) private var nav

    var body: some View {
        let l = model.localizer
        VStack(alignment: .leading, spacing: 6) {
            ScenesHead(icon: "lucide.clock", title: l.t("scenes.activity.title"))
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            // beside the tiles: in the dark `group` is lighter than they are
            HPRowsThatFit(least: min(3, items.count), most: items.count) { n in
                HPListGroup(separatorInset: 60, surface: .card) {
                    ForEach(items.prefix(n)) { row($0, l) }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.scenesPage.activity")
    }

    private func row(_ item: SceneList.Item, _ l: Localizer) -> some View {
        let source = "scene-activity.\(item.id)"
        let time = ScenesPage.activatedAt(item.scene).map { ScenesPage.timeText(l, $0, now: now) } ?? ""
        return Button { nav.showDetail(item.id, from: source) } label: {
            HStack(spacing: 12) {
                HPIcon(item.icon, size: 18, strokeWidth: 2).foregroundStyle(.glas(item.tone.ink))
                    .hpSymbolFrame(32)
                    .background(.glas(.fill), in: Circle())
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: item.name).hpText(.body).foregroundStyle(.glas(.label)).lineLimit(1)
                    if let room = item.room {
                        Text(verbatim: room).hpText(.footnote).foregroundStyle(.glas(.label2)).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(verbatim: time).hpText(.subhead).foregroundStyle(.glas(.label2)).lineLimit(1).layoutPriority(1)
                    .accessibilityLabel(l.t("scenes.activity.activatedAria", ["time": .text(time)]))
                HPIcon("lucide.chevron-right", size: 16, strokeWidth: 2.5).foregroundStyle(.glas(.label3)).accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hpPointer(.row)
        .hpMenuRow(on: .card)
        .hpZoomSource(source)
        .entityMenu(item.id, source: source)
        .accessibilityIdentifier("hp.scenesPage.activity.\(item.id)")
    }
}
