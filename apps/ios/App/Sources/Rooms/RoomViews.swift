import SwiftUI
import HAPulseKit
import HAPulseUI
import SentinelKit

/// A room's look in the list: the status symbol (open window, door, gate, water, smoke) replaces the room's own and
/// tints it, else yellow while a visible light is on (web `roomDisplayIcon`, `roomTone`, `roomStatusText`).
struct RoomBadge {
    let icon: String
    let tone: HPTone?
    /// nil: nothing to say (no status, no light on), like the web's rooms menu
    let subtitle: String?

    @MainActor
    init(_ room: Room, session: HomeSession, l: Localizer) {
        let look = RoomTileLook(room, session: session)
        icon = "lucide.\(look.iconName)"
        tone = look.tone.map(\.hpTone)
        subtitle = RoomTile.statusText(l, iconName: look.iconName, isStatus: look.isStatus)
            ?? (look.lightsOn > 0 ? l.t("glas.hero.lightsOn", ["count": .number(Double(look.lightsOn))]) : nil)
    }
}

/// What the room tiles and the rooms list read from a room: its symbol (status or own), its visible lights, its
/// temperature and humidity (the chosen temperature source), its device count.
struct RoomTileLook {
    let iconName: String
    let isStatus: Bool
    let lights: Int
    let lightsOn: Int
    let devices: Int
    let temperature: Double?
    let humidity: Double?
    var tone: RoomTile.Tone? { RoomTile.tone(iconName: iconName, isStatus: isStatus, lightsOn: lightsOn) }

    @MainActor
    init(_ room: Room, session: HomeSession) {
        let hidden = Set(session.settings.hiddenEntities)
        let entity: (String) -> HAEntity? = { session.entities[$0] }
        let visible: (String) -> HAEntity? = { hidden.contains($0) ? nil : session.entities[$0] }
        if let status = RoomLook.statusIconName(room, entity: visible) {
            iconName = status
            isStatus = true
        } else {
            iconName = RoomLook.iconName(name: room.name, icon: room.icon)
            isStatus = false
        }
        let visibleLights = (room.domains["light"] ?? []).filter { !hidden.contains($0) }
        lights = visibleLights.count
        lightsOn = visibleLights.filter { session.entities[$0]?.state == "on" }.count
        devices = room.domains.values.reduce(0) { $0 + $1.count }
        let source = session.settings.customization["roomTemperatureSource"]?[room.id]
        let summary = RoomClimate.withTemperature(Rooms.summary(room, entity: entity), room, entity: entity, source: source)
        temperature = summary.temperature
        humidity = summary.humidity
    }
}

extension RoomTileLook {
    /// The two lines of a room card and what it says to VoiceOver.
    func lines(_ l: Localizer, name: String) -> RoomTile.Lines {
        RoomTile.lines(l, name: name, iconName: iconName, isStatus: isStatus, temperature: temperature, humidity: humidity,
                       lights: lights, lightsOn: lightsOn, devices: devices)
    }
}

extension RoomTile.Tone {
    var cardTone: HPRoomCardTone {
        switch self {
        case .on: .on
        case .warn: .warn
        case .alarm: .alarm
        }
    }

    /// The circle's colour: yellow while a light is on; a status warns (orange) or alarms (red).
    var hpTone: HPTone {
        switch self {
        case .on: .yellow
        case .warn: .orange
        case .alarm: .red
        }
    }
}

/// Rooms: the session's rooms in the user's order (hidden rooms left out), each with its state and temperature;
/// a row pushes the room's page. Regular width (iPad): a grid of room cards that uses the width.
struct RoomsPage: View {
    @Environment(AppController.self) private var app
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let l = model.localizer
        let c = session.settings.customization
        let rooms = Rooms.ordered(session.rooms, roomOrder: session.settings.strings("roomOrder"),
                                  hiddenRooms: session.settings.strings("hiddenRooms"), locale: Locale(identifier: l.locale.rawValue))
        Group {
            let waits = rooms.isEmpty && session.registries == nil && session.registryFetches == 0
            if waits, sizeClass != .regular {
                // as many as the last time
                RoomsListPlaceholder(count: PageMemory.title(PageMemory.roomCount, demo: app.isDemo).flatMap { Int($0) } ?? 8)
            } else if rooms.isEmpty {
                PageScroll {
                    if waits {
                        PagePlaceholder(.rooms)
                    } else {
                        HPCard {
                            Text(l.t("rooms.empty")).hpText(.body).foregroundStyle(.glas(.label2))
                                .frame(maxWidth: .infinity, minHeight: 120)
                                .multilineTextAlignment(.center)
                        }
                        .accessibilityIdentifier("hp.scene.rooms")
                    }
                }
            } else if sizeClass == .regular {
                PageScroll {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 12)], spacing: 12) {
                        ForEach(rooms) { room in
                            let look = RoomTileLook(room, session: session)
                            let lines = look.lines(l, name: room.name)
                            HPRoomCard(name: room.name, icon: "lucide.\(look.iconName)", line1: lines.line1, line2: lines.line2,
                                       line2IsStatus: lines.isStatus, tone: look.tone.map(\.cardTone),
                                       label: lines.accessibilityLabel) { nav.openRoom(room.id) }
                                .hpZoomSource(zoomRoom(room.id))
                                .roomMenu(room) { nav.openRoom(room.id) }
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("hp.scene.rooms")
                }
            } else {
                // the list of iOS (press state, chevron, pointer effect on the iPad), not a rebuilt one
                PageList {
                    ForEach(rooms) { room in
                        let badge = RoomBadge(room, session: session, l: l)
                        let temperature = RoomClimate.temperature(room, entity: { session.entities[$0] },
                                                                  source: c["roomTemperatureSource"]?[room.id])
                        NavigationLink(value: PageStep.room(room.id)) {
                            HPListRow(room.name, subtitle: badge.subtitle, icon: badge.icon, tone: badge.tone, minHeight: 60) {
                                if let temperature {
                                    let text = l.number(temperature.value, maxDecimals: 1) + " " + (temperature.unit ?? "°C")
                                    Text(text).hpText(.subhead).foregroundStyle(.glas(.label2)).hpCounting(text)
                                }
                            }
                            .hpZoomSource(zoomRoom(room.id))
                        }
                        .roomMenu(room) { nav.openRoom(room.id) }
                        .pageListRow()
                    }
                }
                .accessibilityIdentifier("hp.scene.rooms")
            }
        }
        .remembersPage("rooms", complete: !rooms.isEmpty && session.loaded)
        .onChange(of: session.loaded ? rooms.count : 0, initial: true) { _, count in
            if count > 0 { PageMemory.keep(title: String(count), of: PageMemory.roomCount, demo: app.isDemo) }
        }
        .hpRefreshable()
    }
}

/// The zoom id of a room's card, row or heading.
func zoomRoom(_ id: String) -> String { "room-page.\(id)" }

/// One room: its temperature and humidity, then its sections in the web's order (`roomSections`: the user's order,
/// hidden entities left out), each a title and its tiles. A tile switches what can be switched, runs a scene or button,
/// else opens the detail; a long press shows the context menu. "Light" switches all its lights; "climate" has the
/// thermostats with their target and the room's heating plan.
///
/// "Bearbeiten" (admins, web `EditToggle`; on the phone in the avatar's menu): every device of the room, the hidden ones
/// faded, each with an eye and dragged within its section; a bar above each section moves it, on the iPad also half or all
/// of the page wide; the row on top chooses where the room's temperature comes from. Nothing switches meanwhile. The
/// favourite's star stays in the long-press menu and the detail (the web also shows it here).
struct RoomPage: View {
    let roomId: String
    @Environment(AppController.self) private var app
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(SentinelOverviewStore.self) private var sentinel
    @Environment(WindowNav.self) private var nav
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    /// the page's width, for the iPad's columns
    @State private var width: CGFloat = 0
    /// setting up a heating plan, then its times
    @State private var heating: HeatingSheet?
    /// the window to open once the one in front has gone
    @State private var heatingNext: HeatingSheet?

    /// What the steps of edit mode start from.
    private struct Edit {
        /// the room's entities per section, hidden ones included
        let ids: [RoomSectionKey: [String]]
        /// the sections on the page
        let shown: [RoomSectionKey]
    }

    /// The title keys of the sections (`room.section.label.*`).
    private static func titleKey(_ key: RoomSectionKey) -> String? {
        switch key {
        case .scene: "room.section.label.scene"
        case .light: "room.section.label.light"
        case .climate: "room.section.label.climate"
        case .mediaPlayer: "room.section.label.mediaPlayer"
        case .cover: "room.section.label.cover"
        case .garage: "room.section.label.garage"
        case .switches: "room.section.label.switches"
        case .button: "room.section.label.button"
        case .vacuum: "room.section.label.vacuum"
        case .sensor: "room.section.label.sensor"
        case .other: "room.section.label.misc"
        case .nvrCameras: "cameraSource.room.title"
        case .binarySensor: nil
        }
    }

    private var editing: Bool { nav.roomEditing == roomId }

    var body: some View {
        let l = model.localizer
        let room = session.rooms.first { $0.id == roomId }
        PageScroll {
            if let room {
                content(room, l)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("hp.scene.room")
            } else if session.registryFetches > 0 {
                // the room was removed or renamed in Home Assistant; back is in the bar
                ContentUnavailableView(Self.sentence(l.t("room.notFound.title"), l), systemImage: "door.left.hand.closed")
                    .accessibilityIdentifier("hp.room.missing")
            } else {
                PagePlaceholder(.room)
            }
        }
        .hpArrives(room == nil)
        .remembersPage("room.\(roomId)", complete: room != nil && session.loaded && !editing)
        .followsSentinel(every: 30)
        // no pull to refresh here: pulling a zoomed page down is iOS's way back, a quick pull closed the room instead
        // of refreshing it (iOS 27.2; `interactiveDismissDisabled` does not change that)
        .environment(\.hpRoomOnPage, roomId)
        // its name from the last time while it waits
        .pageTitle(room?.name ?? (session.registryFetches > 0 ? nil : PageMemory.title("room.\(roomId)", demo: app.isDemo)) ?? "", pushed: true)
        .onChange(of: room?.name, initial: true) { _, name in
            if let name { PageMemory.keep(title: name, of: "room.\(roomId)", demo: app.isDemo) }
        }
        .pageEditButton(Binding(get: { nav.roomEditing == roomId }, set: { nav.roomEditing = $0 ? roomId : nil }),
                        available: room != nil, scope: "hp.room")
        .hpPageToolbar()
        .onChange(of: nav.roomInFront) { _, front in
            if front != roomId, nav.roomEditing == roomId { nav.roomEditing = nil }
        }
        .onDisappear {
            if nav.roomEditing == roomId { nav.roomEditing = nil }
        }
        .sheet(item: $heating, onDismiss: {
            heating = heatingNext
            heatingNext = nil
        }) { sheet in
            switch sheet {
            case .setup(let room): HeatingSetupSheet(room: room) { heatingNext = .times(room.areaId) }
            case .times(let area): HeatingTimesSheet(areaId: area)
            }
        }
        .onChange(of: editing) { _, now in
            if now { nav.closeWindows() } // on the iPad a detail would stay beside the page, its switch in use
        }
    }

    private func content(_ room: Room, _ l: Localizer) -> some View {
        let plan = session.heatingPlans[roomId].flatMap { session.entities[$0.automation] == nil ? nil : $0 }
        let cameras = NvrAccess.client(session)
        let built = Rooms.sections(room, entity: { session.entities[$0] }, settings: session.settings, editMode: editing, sentinel: cameras != nil,
                                   cameraIds: cameras == nil ? [] : NvrRoomCameras.ids(room.id, sentinel, session),
                                   heatingPlan: plan != nil)
        let sections = built.sections.filter { Self.titleKey($0.key) != nil }
        let edit = editing ? Edit(ids: built.snapshot, shown: sections.map(\.key)) : nil
        // on the iPad the sections stand side by side and end on one line (`RoomGrid`); while editing in the overview's
        // columns, each as wide as its tiles need (accessibility sizes: one column)
        let columns = sizeClass == .regular && !typeSize.isAccessibilitySize ? HomeGrid.columns(Double(width)) : 1
        return VStack(alignment: .leading, spacing: 20) {
            if edit == nil {
                RoomGlanceRow(room: room)
            } else {
                RoomTemperatureRow(room: room)
                    .frame(maxWidth: columns > 1 ? (width - CGFloat(HomeGrid.gap)) / 2 : .infinity)
            }
            if sections.isEmpty { empty(room, l) }
            if columns > 1, edit == nil {
                RoomGridLayout {
                    ForEach(sections, id: \.key) { section in
                        if let key = Self.titleKey(section.key) { gridSection(section, key: key, room: room, plan: plan, l) }
                    }
                }
                .environment(\.hpLevel, true)
            } else if columns > 1 {
                OverviewGrid {
                    ForEach(sections, id: \.key) { section in
                        if let key = Self.titleKey(section.key) {
                            let span = Self.span(section, plan: plan != nil, columns: columns), tiles = section.ids.count
                            // one column per tile while they fit
                            sectionView(section, key: key, room: room, plan: plan, edit: edit, tileColumns: tiles <= span ? tiles : nil, l)
                                .layoutValue(key: OverviewGrid.Span.self, value: span)
                        }
                    }
                }
            } else {
                ForEach(sections, id: \.key) { section in
                    if let key = Self.titleKey(section.key) {
                        sectionView(section, key: key, room: room, plan: plan, edit: edit, tileColumns: nil, l)
                    }
                }
            }
        }
    }

    /// A room without a section: nothing assigned to it in Home Assistant, or everything hidden.
    private func empty(_ room: Room, _ l: Localizer) -> some View {
        let hidden = Set(session.settings.hiddenEntities)
        let hides = room.domains.values.contains { $0.contains { hidden.contains($0) && session.entities[$0] != nil } }
        return ContentUnavailableView {
            Label { Text(l.t("room.empty.devices")) } icon: { HPIcon("lucide.package-open", size: 44, strokeWidth: 1.5) }
        } description: {
            if !hides { Text(l.t("room.empty.devicesHint")) }
        }
        .accessibilityIdentifier("hp.room.empty")
    }

    /// A section on the iPad: its title and its tiles, each placed by the page's grid.
    @ViewBuilder
    private func gridSection(_ section: RoomSection, key: String, room: Room, plan: HeatingPlanEntities?, _ l: Localizer) -> some View {
        let id = section.key.rawValue, ids = section.ids
        head(section, l.t(key), l).roomGrid(id)
        switch section.key {
        case .climate:
            let split = RoomSections.climateOrder(ids, hasPlan: plan != nil)
            ForEach(split.before, id: \.self) { gridTile($0, .climate, room).roomGrid(id, .stepper) }
            if let plan {
                HeatingPlanCard(room: room, plan: plan).roomGrid(id, .card)
            } else if let missing = session.heatingSetupRooms.first(where: { $0.areaId == room.id }) {
                HeatingSetupCard(room: missing) { heating = .setup(missing) }.roomGrid(id, .card)
            }
            ForEach(split.after, id: \.self) { gridTile($0, .climate, room).roomGrid(id, .stepper) }
        case .nvrCameras:
            if let client = NvrAccess.client(session) {
                NvrRoomCameras(client: client, ids: ids, columns: ids.count > 1 && ids.count % 3 == 0 ? 3 : min(2, ids.count))
                    .roomGrid(id, ids.count > 1 ? .broad : .card)
            }
        default:
            ForEach(ids, id: \.self) {
                gridTile($0, section.key, room, index: ids.firstIndex(of: $0) ?? 0).roomGrid(id, section.key == .cover ? .wide : .tile)
            }
        }
    }

    @ViewBuilder
    private func gridTile(_ id: String, _ section: RoomSectionKey, _ room: Room, index: Int = 0) -> some View {
        if let e = session.entities[id] {
            switch section {
            case .climate: ClimateTile(entity: e, roomName: room.name)
            case .cover: CoverTile(entity: e, roomName: room.name)
            case .scene: SceneTileCell(scene: e, index: index, name: tileName(e, room), showsSubtitle: false)
            default: EntityRoomTile(entity: e, roomName: room.name)
            }
        }
    }

    /// While editing, the columns a section takes on the iPad: one per tile (a climate or blind tile, the heating plan and a camera need two), at
    /// most the page's.
    private static func span(_ section: RoomSection, plan: Bool, columns: Int) -> Int {
        let tiles = max(1, section.ids.count)
        let wanted = switch section.key {
        case .climate, .cover: max(2, tiles * 2)
        case .nvrCameras: min(4, tiles * 2)
        default: tiles
        }
        return min(columns, wanted)
    }

    /// A section: its title and its tiles, while editing with its bar above. `tileColumns` fixes the tile columns (the iPad,
    /// a section as wide as its tiles); nil leaves them to the grid.
    private func sectionView(_ section: RoomSection, key: String, room: Room, plan: HeatingPlanEntities?, edit: Edit?,
                             tileColumns: Int?, _ l: Localizer) -> some View {
        // while editing only the devices, in one list; the plan just where "Klima" has nothing else (its thermostat has no state)
        let plan = edit == nil || section.ids.isEmpty ? plan : nil
        return VStack(alignment: .leading, spacing: 6) {
            if let edit { bar(section, l.t(key), edit, l) }
            head(section, l.t(key), l)
                .environment(\.hpCardLinksOff, edit != nil)
            tiles(section, room: room, plan: plan, edit: edit, tileColumns: tileColumns)
                .dragReorder(edit != nil && section.key != .nvrCameras) { id, before in
                    // no animation of ours: iOS is still putting the tile down and has moved the others already
                    if let edit { _ = session.updateLayout(moved(id, before: before, in: section.key, edit)) }
                }
            if edit != nil, section.key != .nvrCameras, !section.ids.isEmpty, Set(section.ids).isSubset(of: session.settings.hiddenEntities) {
                Text(l.t("room.edit.allHidden")).hpText(.footnote).foregroundStyle(.glas(.label2)).padding(.horizontal, 4)
            }
        }
    }

    @ViewBuilder
    private func tiles(_ section: RoomSection, room: Room, plan: HeatingPlanEntities?, edit: Edit?, tileColumns: Int?) -> some View {
        let ids = section.ids
        switch section.key {
        case .climate:
            // the thermostats, their heating plan, then the humidifiers (web room page)
            let split = RoomSections.climateOrder(ids, hasPlan: plan != nil)
            VStack(alignment: .leading, spacing: 10) {
                if !split.before.isEmpty { climateTiles(split.before, room: room, edit: edit) }
                if let plan {
                    HeatingPlanCard(room: room, plan: plan).frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : 600, alignment: .leading)
                        .environment(\.hpCardLinksOff, edit != nil)
                        .disabled(edit != nil)
                } else if edit == nil, let missing = session.heatingSetupRooms.first(where: { $0.areaId == room.id }) {
                    HeatingSetupCard(room: missing) { heating = .setup(missing) }.frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : 600, alignment: .leading)
                }
                if !split.after.isEmpty { climateTiles(split.after, room: room, edit: edit) }
            }
        case .nvrCameras:
            if let client = NvrAccess.client(session) {
                // which cameras a room has is chosen in the settings: here they only keep still
                NvrRoomCameras(client: client, ids: ids, columns: sizeClass == .regular ? min(2, ids.count) : 1)
                    .environment(\.hpCardLinksOff, edit != nil)
                    .disabled(edit != nil)
                    .overlay {
                        if edit != nil { Color.clear.contentShape(Rectangle()).accessibilityHidden(true) }
                    }
            }
        case .cover:
            LazyVGrid(columns: wide, alignment: .leading, spacing: 10) {
                ForEach(ids, id: \.self) { id in
                    if let e = session.entities[id] {
                        CoverTile(entity: e, roomName: room.name).modifier(tileEdit(id, .cover, ids, room, edit))
                    }
                }
                .reorderable()
            }
        case .scene:
            // scene tiles like the overview's, name only (web room page), in the same columns as the devices below
            HPTileGrid(columns: tileColumns) {
                ForEach(ids, id: \.self) { id in
                    if let scene = session.entities[id] {
                        SceneTileCell(scene: scene, index: ids.firstIndex(of: id) ?? 0, name: tileName(scene, room), showsSubtitle: false)
                            .modifier(tileEdit(id, .scene, ids, room, edit))
                    }
                }
                .reorderable()
            }
        default:
            HPTileGrid(columns: tileColumns) {
                ForEach(ids, id: \.self) { id in
                    if let e = session.entities[id] {
                        EntityRoomTile(entity: e, roomName: room.name).modifier(tileEdit(id, section.key, ids, room, edit))
                    }
                }
                .reorderable()
            }
        }
    }

    /// The columns of the wide tiles (climate, blinds); one with the accessibility text sizes, like `HPTileGrid`.
    private var wide: [GridItem] { [typeSize.isAccessibilitySize ? GridItem(.flexible()) : GridItem(.adaptive(minimum: 320), spacing: 10)] }

    private func climateTiles(_ ids: [String], room: Room, edit: Edit?) -> some View {
        LazyVGrid(columns: wide, alignment: .leading, spacing: 10) {
            ForEach(ids, id: \.self) { id in
                if let e = session.entities[id] {
                    ClimateTile(entity: e, roomName: room.name).modifier(tileEdit(id, .climate, ids, room, edit))
                }
            }
            .reorderable()
        }
    }

    /// The web writes these texts in small letters (its classic look); here they start a line.
    private static func sentence(_ text: String, _ l: Localizer) -> String {
        text.prefix(1).uppercased(with: Locale(identifier: l.locale.rawValue)) + text.dropFirst()
    }

    /// A section's title; "Light" switches all its lights (web: the light pill of the room's card): off while one is on,
    /// else on.
    private func head(_ section: RoomSection, _ title: String, _ l: Localizer) -> some View {
        let reachable = section.key == .light && !editing
            ? section.ids.filter { id in session.entities[id].map { $0.state == "on" || $0.state == "off" } == true } : []
        let on = reachable.filter { session.entities[$0]?.state == "on" }
        // only the lights act from their head; any other title with an action would show a chevron that does nothing
        let act: (() -> Void)? = reachable.isEmpty ? nil : {
            session.run(on.isEmpty ? reachable : on, "light", on.isEmpty ? "turn_on" : "turn_off", feel: .success)
        }
        return HPCardHead(title, link: reachable.isEmpty ? nil : l.t(on.isEmpty ? "home.hero.lightsOnAria" : "home.hero.lightsOffAria"),
                          chevron: false, action: act)
    }

    // MARK: edit mode

    /// The bar above a section: its place among the sections.
    private func bar(_ section: RoomSection, _ title: String, _ edit: Edit, _ l: Localizer) -> some View {
        let compact = sizeClass == .compact
        let id = section.key.rawValue
        return HStack(spacing: 6) {
            Spacer(minLength: 0)
            EditBarButton(icon: compact ? "lucide.chevron-up" : "lucide.chevron-left",
                          label: compact ? l.t("settings.rooms.moveUpAria", ["name": .text(title)]) : l.t("editBadge.moveLeftTitle"),
                          disabled: section.key == edit.shown.first) {
                save(.moveSection(area: roomId, section: section.key, by: -1, shown: edit.shown))
            }
            .accessibilityIdentifier("hp.room.edit.\(id).back")
            EditBarButton(icon: compact ? "lucide.chevron-down" : "lucide.chevron-right",
                          label: compact ? l.t("settings.rooms.moveDownAria", ["name": .text(title)]) : l.t("editBadge.moveRightTitle"),
                          disabled: section.key == edit.shown.last) {
                save(.moveSection(area: roomId, section: section.key, by: 1, shown: edit.shown))
            }
            .accessibilityIdentifier("hp.room.edit.\(id).forward")
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
        .accessibilityIdentifier("hp.room.edit.\(id)")
    }

    private func save(_ step: LayoutEdit) {
        HPMotion.run(.snappy) { _ = session.updateLayout(step) }
    }

    private func move(_ id: String, before: String?, in section: RoomSectionKey, _ edit: Edit) {
        save(moved(id, before: before, in: section, edit))
    }

    private func moved(_ id: String, before: String?, in section: RoomSectionKey, _ edit: Edit) -> LayoutEdit {
        .moveTile(area: roomId, section: section, id: id, before: before, ids: edit.ids)
    }

    /// A tile's name: the user's own, else Home Assistant's without the room's.
    private func tileName(_ e: HAEntity, _ room: Room) -> String {
        session.settings.ownName(e.entityId)
            ?? RoomSections.stripRoomName(e.friendlyName ?? e.entityId, room.name).replacingOccurrences(of: "_", with: " ")
    }

    private func tileEdit(_ id: String, _ section: RoomSectionKey, _ ids: [String], _ room: Room, _ edit: Edit?) -> EditTile {
        guard let edit, let e = session.entities[id], let i = ids.firstIndex(of: id) else { return EditTile(id: id, name: "", editing: false) }
        return EditTile(id: id, name: tileName(e, room), editing: true,
                        back: i == 0 ? nil : { move(id, before: ids[i - 1], in: section, edit) },
                        forward: i == ids.count - 1 ? nil : { move(id, before: i + 2 < ids.count ? ids[i + 2] : nil, in: section, edit) })
    }
}

/// Where the room's temperature comes from (web `RoomTemperatureSource`), on the room page while editing: the source in use,
/// a tap opens the choice. With fewer than two sources there is nothing to choose and no row.
private struct RoomTemperatureRow: View {
    let room: Room
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @State private var choosing = false

    var body: some View {
        let l = model.localizer
        let look = RoomTemperatureChoice(room, session, l)
        if look.sources.count >= 2 {
            Button { choosing = true } label: {
                HPListRow(l.t("roomTemp.label"), subtitle: look.status, icon: "lucide.thermometer", minHeight: 64) {
                    Image(systemName: "chevron.right").hpSymbolFont(13, weight: .semibold).foregroundStyle(.glas(.label3))
                }
                .background(.glas(.card), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .buttonStyle(HPPressButtonStyle(pointer: .tile))
            .accessibilityIdentifier("hp.room.temperature")
            .sheet(isPresented: $choosing) {
                RoomTemperatureSheet(room: room) { choosing = false }.hpFeedback()
            }
        }
    }
}

/// The sources of a room's temperature in words.
@MainActor
private struct RoomTemperatureChoice {
    struct Row: Identifiable {
        /// nil: automatic
        let source: String?
        let name: String
        let value: String
        var id: String { source ?? "auto" }
    }

    let sources: [RoomClimate.Source]
    let rows: [Row]
    /// The row with the check; a stored source that left the room counts as automatic.
    let selected: Row.ID
    let status: String

    init(_ room: Room, _ session: HomeSession, _ l: Localizer) {
        let entity: (String) -> HAEntity? = { session.entities[$0] }
        func name(_ id: String) -> String {
            session.settings.ownName(id) ?? RoomSections.stripRoomName(entity(id)?.friendlyName ?? id, room.name)
        }
        func text(_ value: Double?, _ unit: String?) -> String {
            guard let value else { return l.t("roomTemp.noValue") }
            return l.number(value, maxDecimals: 1, minDecimals: 1) + " " + (unit ?? session.temperatureUnit?.rawValue ?? "°C")
        }
        let sources = RoomClimate.sources(room, entity: entity)
        let stored = session.settings.customization["roomTemperatureSource"]?[room.id]
        let auto = RoomClimate.automatic(room, entity: entity).map { "\(name($0.entityId)) · \(text($0.value, $0.unit))" } ?? l.t("roomTemp.noValue")
        self.sources = sources
        rows = [Row(source: nil, name: l.t("roomTemp.auto"), value: auto)]
            + sources.map { Row(source: $0.entityId, name: name($0.entityId), value: text($0.value, $0.unit)) }
        if let id = stored?.string, RoomClimate.isSource(room, entity: entity, stored) {
            let now = RoomClimate.temperature(room, entity: entity, source: stored)
            selected = id
            status = "\(name(id)) · \(text(now?.value, now?.unit))"
        } else {
            selected = "auto"
            status = stored?.string != nil ? l.t("roomTemp.gone") : "\(l.t("roomTemp.auto")) · \(auto)"
        }
    }
}

/// The choice of the source: it counts at once and the sheet stays open, the check moves along (as on the web).
private struct RoomTemperatureSheet: View {
    let room: Room
    let onClose: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer
        let look = RoomTemperatureChoice(room, session, l)
        VStack(spacing: 0) {
            HPDetailHeader(title: l.t("roomTemp.title"), subtitle: room.name, closeLabel: l.t("common.close"), onClose: onClose)
                .accessibilityIdentifier("hp.room.temperature.sheet")
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    HPListGroup {
                        ForEach(look.rows) { row in
                            let on = row.id == look.selected
                            // "Automatisch" also when it has the check: that clears a source that left the room
                            Button { session.updateLayout(.temperatureSource(area: room.id, entityId: row.source)) } label: {
                                HPListRow(row.name, subtitle: row.value, minHeight: 56) {
                                    HPIcon("lucide.check", size: 18, strokeWidth: 2.5).foregroundStyle(.accentPart(.accentInk))
                                        .opacity(on ? 1 : 0)
                                        .accessibilityHidden(true)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .hpPointer(.row)
                            .accessibilityAddTraits(on ? .isSelected : [])
                            .accessibilityIdentifier("hp.room.temperature.\(row.id)")
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(l.t("roomTemp.listAria"))
                    Text(l.t("roomTemp.foot")).hpText(.footnote).foregroundStyle(.glas(.label2)).padding(.horizontal, 16)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .sensoryFeedback(.selection, trigger: look.selected)
        .background(.glas(.sheetSolid))
        .presentationDetents([.medium, .large])
        .hpSheetSurface()
    }
}

/// A tile of the room page for any entity: its icon, its name without the room's name, its state in words.
struct EntityRoomTile: View {
    let entity: HAEntity
    let roomName: String
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav

    var body: some View {
        let l = model.localizer
        let e = entity
        let d = ShellDevice.make(e, room: nil, ownName: session.settings.ownName(e.entityId))
        // a scene or button tile shows only its name (its state is the time it last ran), like the web's scene tile
        let runs = ShellDevice.runnable.contains(d.domain)
        let stripped = d.named ? d.name : RoomSections.stripRoomName(d.name, roomName)
        let name = d.domain == "scene" ? stripped.replacingOccurrences(of: "_", with: " ") : stripped
        let zoomID = "page.\(e.entityId)"
        HPRoomTile(icon: d.icon, name: name, state: runs ? "" : d.stateText(l, session), chip: chip(d), dimmed: e.state == "unavailable") {
            act(d)
        }
        .hpZoomSource(zoomID)
        .entityMenu(e.entityId, source: zoomID, hides: true)
    }

    private func chip(_ d: ShellDevice) -> HPChipTone {
        switch SensorTone(entity) {
        case .danger: return .soft(.red)
        case .positive: return .soft(.green)
        case .info: return .warn
        case .accent: return .soft(.blue)
        case nil: break
        }
        return d.symbolTone.map { .lit($0) } ?? .neutral
    }

    private func act(_ d: ShellDevice) {
        if d.canSwitch {
            session.toggle(d.id)
        } else if d.domain == "scene" {
            session.run(d.id, "scene", "turn_on", feel: .success)
        } else if d.domain == "button" || d.domain == "input_button" {
            session.run(d.id, d.domain, "press", feel: .success)
        } else if d.domain == "script" {
            session.run(d.id, "script", "turn_on", feel: .success)
        } else {
            nav.showDetail(d.id, from: "page.\(d.id)")
        }
    }
}
