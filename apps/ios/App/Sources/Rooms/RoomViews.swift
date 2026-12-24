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
            if session.registries == nil || rooms.isEmpty {
                PageScroll {
                    if session.registries == nil {
                        LoadingCard()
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
        .hpRefreshable()
    }
}

/// The zoom id of a room's card, row or heading.
func zoomRoom(_ id: String) -> String { "room-page.\(id)" }

/// One room: its temperature and humidity, then its sections in the web's order (`roomSections`: the user's order,
/// hidden entities left out), each a title and its tiles. A tile switches what can be switched, runs a scene or button,
/// else opens the detail; a long press shows the context menu. "Light" switches all its lights; "climate" has the
/// thermostats with their target and the room's heating plan.
struct RoomPage: View {
    let roomId: String
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(SentinelOverviewStore.self) private var sentinel
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    /// the page's width, for the iPad's columns
    @State private var width: CGFloat = 0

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

    var body: some View {
        let l = model.localizer
        let room = session.rooms.first { $0.id == roomId }
        let plan = session.heatingPlans[roomId].flatMap { session.entities[$0.automation] == nil ? nil : $0 }
        PageScroll {
            if let room {
                let cameras = NvrAccess.client(session)
                let sections = Rooms.sections(room, entities: session.entities, settings: session.settings, sentinel: cameras != nil,
                                              cameraIds: cameras == nil ? [] : NvrRoomCameras.ids(room.id, sentinel, session),
                                              heatingPlan: plan != nil).sections
                    .filter { Self.titleKey($0.key) != nil }
                VStack(alignment: .leading, spacing: 20) {
                    RoomGlanceRow(room: room)
                    if sections.isEmpty {
                        ContentUnavailableView(Self.sentence(l.t("room.empty.title"), l), systemImage: "square.dashed")
                    }
                    // on the iPad the sections stand side by side in the overview's columns, each as wide as its tiles need,
                    // so a section of two lights does not leave the row half empty (accessibility sizes: one column)
                    let columns = sizeClass == .regular && !typeSize.isAccessibilitySize ? HomeGrid.columns(Double(width)) : 1
                    if columns > 1 {
                        OverviewGrid {
                            ForEach(sections, id: \.key) { section in
                                if let key = Self.titleKey(section.key) {
                                    let span = Self.span(section, plan: plan != nil, columns: columns)
                                    sectionView(section, key: key, room: room, plan: plan,
                                                tileColumns: section.ids.count <= span ? section.ids.count : nil, l)
                                        .layoutValue(key: OverviewGrid.Span.self, value: span)
                                }
                            }
                        }
                    } else {
                        ForEach(sections, id: \.key) { section in
                            if let key = Self.titleKey(section.key) {
                                sectionView(section, key: key, room: room, plan: plan, tileColumns: nil, l)
                            }
                        }
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("hp.scene.room")
            } else if session.registries != nil {
                // the room was removed or renamed in Home Assistant; back is in the bar
                ContentUnavailableView(Self.sentence(l.t("room.notFound.title"), l), systemImage: "door.left.hand.closed")
                    .accessibilityIdentifier("hp.room.missing")
            } else {
                LoadingCard()
            }
        }
        .followsSentinel(every: 30)
        // no pull to refresh here: pulling a zoomed page down is iOS's way back, a quick pull closed the room instead
        // of refreshing it (iOS 27.2; `interactiveDismissDisabled` does not change that)
        .environment(\.hpRoomOnPage, roomId)
        .pageTitle(room?.name ?? "", pushed: true)
        .hpPageToolbar()
    }

    /// Columns a section takes on the iPad: one per tile (a climate or blind tile, the heating plan and a camera need two), at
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

    /// A section: its title and its tiles. `tileColumns` fixes the tile columns (the iPad, a section as wide as its
    /// tiles); nil leaves them to the grid.
    @ViewBuilder
    private func sectionView(_ section: RoomSection, key: String, room: Room, plan: HeatingPlanEntities?, tileColumns: Int?,
                             _ l: Localizer) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            head(section, l.t(key), l)
            if section.key == .climate {
                // the thermostats, their heating plan, then the humidifiers (web room page)
                let split = RoomSections.climateOrder(section.ids, hasPlan: plan != nil)
                climateTiles(split.before, room: room)
                if let plan { HeatingPlanCard(room: room, plan: plan).frame(maxWidth: 600, alignment: .leading).padding(.top, split.before.isEmpty ? 0 : 4) }
                if !split.after.isEmpty { climateTiles(split.after, room: room).padding(.top, 4) }
            } else if section.key == .nvrCameras {
                if let client = NvrAccess.client(session) {
                    NvrRoomCameras(client: client, ids: section.ids, columns: sizeClass == .regular ? min(2, section.ids.count) : 1)
                }
            } else if section.key == .cover {
                LazyVGrid(columns: Self.wide, alignment: .leading, spacing: 10) {
                    ForEach(section.ids, id: \.self) { id in
                        if let e = session.entities[id] { CoverTile(entity: e, roomName: room.name) }
                    }
                }
            } else if section.key == .scene {
                // scene tiles like the overview's, name only (web room page)
                let scenes = section.ids.compactMap { session.entities[$0] }
                // the same columns as the devices below
                HPTileGrid(columns: tileColumns) {
                    ForEach(Array(scenes.enumerated()), id: \.element.entityId) { i, scene in
                        SceneTileCell(scene: scene, index: i,
                                      name: session.settings.ownName(scene.entityId)
                                          ?? RoomSections.stripRoomName(scene.friendlyName ?? scene.entityId, room.name)
                                          .replacingOccurrences(of: "_", with: " "),
                                      showsSubtitle: false)
                    }
                }
            } else {
                HPTileGrid(columns: tileColumns) {
                    ForEach(section.ids, id: \.self) { id in
                        if let e = session.entities[id] {
                            EntityRoomTile(entity: e, roomName: room.name)
                        }
                    }
                }
            }
        }
    }

    /// The columns of the wide tiles (climate, blinds).
    private static let wide = [GridItem(.adaptive(minimum: 320), spacing: 10)]

    @ViewBuilder
    private func climateTiles(_ ids: [String], room: Room) -> some View {
        if !ids.isEmpty {
            LazyVGrid(columns: Self.wide, alignment: .leading, spacing: 10) {
                ForEach(ids, id: \.self) { id in
                    if let e = session.entities[id] { ClimateTile(entity: e, roomName: room.name) }
                }
            }
        }
    }

    /// The web writes these two texts in small letters (its classic look); here they start a line.
    private static func sentence(_ text: String, _ l: Localizer) -> String {
        text.prefix(1).uppercased(with: Locale(identifier: l.locale.rawValue)) + text.dropFirst()
    }

    /// A section's title; "Light" switches all its lights (web: the light pill of the room's card): off while one is on,
    /// else on.
    private func head(_ section: RoomSection, _ title: String, _ l: Localizer) -> some View {
        let reachable = section.key == .light ? section.ids.filter { id in session.entities[id].map { $0.state == "on" || $0.state == "off" } == true } : []
        let on = reachable.filter { session.entities[$0]?.state == "on" }
        // only the lights act from their head; any other title with an action would show a chevron that does nothing
        let act: (() -> Void)? = reachable.isEmpty ? nil : {
            session.run(on.isEmpty ? reachable : on, "light", on.isEmpty ? "turn_on" : "turn_off", feel: .success)
        }
        return HPCardHead(title, link: reachable.isEmpty ? nil : l.t(on.isEmpty ? "home.hero.lightsOnAria" : "home.hero.lightsOffAria"),
                          chevron: false, action: act)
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
