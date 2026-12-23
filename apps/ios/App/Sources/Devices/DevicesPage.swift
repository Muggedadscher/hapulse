import SwiftUI
import HAPulseKit
import HAPulseUI
import SentinelKit

/// The devices page (web `pages/Devices.tsx` in Glas, rules in `Home/Devices.swift`): the home's health with four counts,
/// then every device by room, as a list or as tiles; a tap opens the device's window. Search and the filters by room and
/// integration (the bar's button, with the view) turn the page into one list of results. Not like the web: a room is one
/// list under its name instead of a card per device, and the devices without a room stand on a page of their own (in
/// Heimbach two thirds, mostly network devices); the search on this page finds them too.
struct DevicesPage: View {
    /// Only the devices without a room (the page behind "Nicht zugewiesen").
    private let unassigned: Bool
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The home's devices, put together once per change of the registries, not with every state.
    @State private var all: DeviceSearch?
    @State private var filter = DeviceSearch.Filter()
    @State private var size = CGSize.zero
    @State private var showsUnassigned = false
    /// An admin looks at the hidden devices too, dimmed (the web's edit mode of the page), to show them again.
    @State private var showsHidden: Bool
    /// There are devices all of whose entities are hidden.
    @State private var hasHidden = false
    /// This device's choice, like the web's (kept in its browser): tiles instead of the list.
    @AppStorage(DevicesPage.tilesKey) private var tiles = false
    static let tilesKey = "hp.devices.tiles"

    init(unassigned: Bool = false, showsHidden: Bool = false) {
        self.unassigned = unassigned
        _showsHidden = State(initialValue: showsHidden)
    }

    var body: some View {
        let l = model.localizer
        PageScroll {
            content(l)
                // list and tiles, page and results: one fades into the other
                .hpAnimation(HPMotion.snappy, value: tiles)
                .hpAnimation(HPMotion.snappy, value: showsHidden)
                .hpAnimation(HPMotion.snappy, value: filter.isEmpty)
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .modifier(DevicesSourceWatch { load($0, l) })
        .onChange(of: showsHidden) { load(DevicesSource(session), l) }
        .onChange(of: session.canEditLayout) { _, allowed in
            if !allowed { showsHidden = false }
            load(DevicesSource(session), l)
        }
        // (the page below the subpage hears of a change there too: only one of the two answers)
        .sensoryFeedback(.selection, trigger: unassigned ? false : tiles)
        // on the phone always there, under the title; on the iPad in the bar's row
        .searchable(text: $filter.text, placement: sizeClass == .compact ? .navigationBarDrawer(displayMode: .always) : .toolbar,
                    prompt: l.t("devices.toolbar.searchPlaceholder"))
        .autocorrectionDisabled()
        .toolbar {
            if filter.hasChoice {
                // the bar draws a menu's button style as plain glass, only with an orange symbol: the filled button
                // brings its own surface instead, like the avatar beside it
                ToolbarItem(placement: .topBarTrailing) { filterMenu(l) { FilledFilterFace() } }
                    .sharedBackgroundVisibility(.hidden)
            } else {
                ToolbarItem(placement: .topBarTrailing) {
                    filterMenu(l) {
                        Label(l.t("devices.toolbar.filterAria"), systemImage: "line.3.horizontal.decrease").foregroundStyle(.glas(.label))
                    }
                }
            }
        }
        .navigationDestination(isPresented: $showsUnassigned) {
            DevicesPage(unassigned: true, showsHidden: showsHidden)
                .pageTitle(l.t("devices.card.unassigned"), pushed: true)
                .hpPageToolbar()
        }
        .hpRefreshable()
    }

    private func load(_ source: DevicesSource, _ l: Localizer) {
        guard let registries = source.registries else { return }
        let locale = Locale(identifier: l.locale.rawValue)
        let entities = session.entities.entities
        var devices = Devices.build(registries, hidden: source.hidden, locale: locale) { entities[$0] }
        let stored = session.settings.hiddenEntities
        if session.canEditLayout, !stored.isEmpty {
            let every = Devices.build(registries, hidden: session.sentinelsCameras, locale: locale) { entities[$0] }
            hasHidden = every.contains { Devices.isHidden($0, stored) && (!unassigned || $0.areaName == nil) }
            if showsHidden { devices = every }
        } else {
            hasHidden = false
        }
        // the window that is open follows, or closes when its device went away; one that was just hidden stays open, so
        // hiding can be taken back
        if let open = nav.deviceWindow {
            let now = devices.first { $0.id == open.id }
                ?? (session.canEditLayout ? Devices.device(open.id, registries, hidden: session.sentinelsCameras, locale: locale) { entities[$0] } : nil)
            if now != open {
                // with its device gone the detail on top closes too, else it would open again as a sheet of its own
                if now == nil { nav.detailID = nil }
                nav.deviceWindow = now
            }
        }
        if unassigned { devices = devices.filter { $0.areaName == nil } }
        all = DeviceSearch(devices, l, locale: locale)
    }

    // MARK: Content

    @ViewBuilder
    private func content(_ l: Localizer) -> some View {
        if let all, session.loaded {
            if all.devices.isEmpty {
                ChipWindowEmpty(icon: "lucide.cpu", title: l.t("devices.empty.title"), text: l.t("devices.empty.description"))
                    .accessibilityIdentifier("hp.scene.page.devices")
            } else if filter.isEmpty {
                VStack(alignment: .leading, spacing: 20) {
                    if unassigned {
                        section(DeviceSearch.Section(id: nil, name: l.t("nav.devices"), devices: all.devices), l)
                    } else {
                        tafel(all, l)
                        rooms(DeviceSearch.sections(all.devices), l)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier(unassigned ? "hp.devices.unassigned" : "hp.scene.page.devices")
            } else {
                results(all.matches(filter), l)
            }
        } else {
            LoadingCard().accessibilityLabel(l.t("devices.loading"))
        }
    }

    private func tafel(_ all: DeviceSearch, _ l: Localizer) -> some View {
        DevicesTafelCard(summary: Devices.summary(all.devices), wide: columns > 1)
    }

    /// Columns of rooms as on the overview; taller than wide (iPad in portrait, beside an open window) at most two.
    private var columns: Int {
        guard !typeSize.isAccessibilitySize else { return 1 }
        let fit = HomeGrid.columns(size.width - (sizeClass == .compact ? 32 : 40))
        return size.height > size.width ? min(fit, 2) : fit
    }

    @ViewBuilder
    private func rooms(_ sections: [DeviceSearch.Section], _ l: Localizer) -> some View {
        let rooms = sections.filter { $0.id != nil }
        let rest = sections.first { $0.id == nil }?.devices.count ?? 0
        if tiles {
            ForEach(rooms) { section($0, l) }
        } else if columns > 1 {
            HStack(alignment: .top, spacing: 16) {
                ForEach(Array(DeviceColumns.split(rooms, into: columns).enumerated()), id: \.offset) { _, column in
                    VStack(alignment: .leading, spacing: 20) { ForEach(column) { section($0, l) } }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
        } else {
            ForEach(rooms) { section($0, l) }
        }
        if rest > 0 {
            HPListGroup(separatorInset: 60, surface: .card) {
                Button { showsUnassigned = true } label: {
                    HPListRow(l.t("devices.card.unassigned"), icon: "lucide.inbox", minHeight: 52) {
                        Text(verbatim: l.number(Double(rest))).hpText(.body).foregroundStyle(.glas(.label2))
                        RowChevron()
                    }
                    .contentShape(Rectangle()) // else only the words take the tap, not the gap between them
                }
                .buttonStyle(.plain)
                .hpPointer(.row)
                .accessibilityIdentifier("hp.devices.unassigned.open")
            }
        }
    }

    /// A room's name with its count, then its devices.
    private func section(_ s: DeviceSearch.Section, _ l: Localizer) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            DevicesHead(title: s.name ?? "", count: s.devices.count, l: l)
            list(s.devices, l, withRoom: false)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.devices.section.\(s.id ?? "none")")
    }

    @ViewBuilder
    private func results(_ found: [DeviceModel], _ l: Localizer) -> some View {
        if found.isEmpty {
            NoResults(text: l.t("devices.emptyFilter"), page: "devices", l: l) { filter = DeviceSearch.Filter() }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                DevicesHead(title: l.t("devices.results.title"), count: found.count, l: l)
                list(found, l, withRoom: true)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hp.devices.results")
        }
    }

    @ViewBuilder
    private func list(_ devices: [DeviceModel], _ l: Localizer, withRoom: Bool) -> some View {
        if tiles {
            HPTileGrid { ForEach(devices) { DeviceTile(device: $0) } }
        } else {
            // lazy, without a room there can be hundreds: each row brings its part of the group's surface
            LazyVStack(spacing: 0) {
                ForEach(devices) { d in
                    DeviceRow(device: d, withRoom: withRoom, first: d.id == devices.first?.id, last: d.id == devices.last?.id)
                }
            }
        }
    }

    // MARK: Filter

    /// Room, integration and the view. With a choice made the button is filled with the accent.
    private func filterMenu<Face: View>(_ l: Localizer, @ViewBuilder face: () -> Face) -> some View {
        Menu {
            if !unassigned {
                FilterChoice(title: l.t("devices.toolbar.room"), none: l.t("devices.toolbar.allRooms"), symbol: "door.left.hand.open",
                             options: (all?.rooms ?? []).map { ($0.id, $0.label) }, selection: $filter.room)
            }
            FilterChoice(title: l.t("devices.toolbar.integration"), none: l.t("devices.toolbar.allIntegrations"), symbol: "square.stack.3d.up",
                         options: (all?.integrations ?? []).map { ($0.id, $0.label) }, selection: $filter.integration)
            Picker(l.t("devices.toolbar.viewModeAria"), selection: $tiles) {
                Label(l.t("devices.toolbar.list"), systemImage: "list.bullet").tag(false)
                Label(l.t("devices.toolbar.tiles"), systemImage: "square.grid.2x2").tag(true)
            }
            .pickerStyle(.inline)
            .labelsHidden()
            if hasHidden || showsHidden {
                Toggle(isOn: $showsHidden) { Label(l.t("devices.toolbar.showHidden"), systemImage: "eye") }
            }
        } label: {
            face()
        }
        // in the text's colour like the back button, the menu's symbols too: colour only says that a filter is on
        .tint(GlasStyle.glas(.label))
        .accessibilityLabel(Text(verbatim: l.t("devices.toolbar.filterAria")))
        .accessibilityIdentifier("hp.devices.filter")
    }
}

/// What the list of devices is made of. It is put together anew when this changes: the registries, what is left out, and
/// which entities there are under which names, but not their states.
private struct DevicesSource: Equatable {
    let registries: Registries?
    let hidden: Set<String>
    let names: Int

    @MainActor
    init(_ session: HomeSession) {
        // while the entities are not there (yet) nothing is put together: a list without them would be empty
        registries = session.loaded ? session.registries : nil
        let entities = session.entities.entities
        hidden = session.hiddenEverywhere
        names = entities.reduce(entities.count) { sum, e in
            var h = Hasher()
            h.combine(e.key)
            h.combine(e.value.friendlyName)
            return sum ^ h.finalize()
        }
    }
}

extension HomeSession {
    /// What the app shows nowhere: the user's hidden entities, and with Sentinel, whose cameras then are the home's, all
    /// of Home Assistant's (web `cameraSource.ts`).
    var hiddenEverywhere: Set<String> { sentinelsCameras.union(settings.hiddenEntities) }

    /// Home Assistant's cameras while Sentinel is the source: not even editing shows them.
    var sentinelsCameras: Set<String> {
        guard SentinelClient.from(settings: settings.customization) != nil else { return [] }
        return Set(entities.entities.keys.filter { $0.hasPrefix("camera.") })
    }
}

/// Reports what the list is made of, at first and with every change. On its own, so that a state somewhere in the house
/// draws only this anew and not the page (an open filter menu, a search).
private struct DevicesSourceWatch: ViewModifier {
    let changed: (DevicesSource) -> Void
    @Environment(HomeSession.self) private var session

    func body(content: Content) -> some View {
        content.onChange(of: DevicesSource(session), initial: true) { _, source in changed(source) }
    }
}

/// The rooms in columns, each below the shortest one so far, so they read from left to right.
enum DeviceColumns {
    static func split(_ sections: [DeviceSearch.Section], into count: Int) -> [[DeviceSearch.Section]] {
        var columns = Array(repeating: [DeviceSearch.Section](), count: max(1, count))
        var heights = Array(repeating: 0, count: columns.count)
        for s in sections {
            let i = heights.indices.min { heights[$0] < heights[$1] } ?? 0
            columns[i].append(s)
            // in rows: the head with its gap counts about as much as one
            heights[i] += s.devices.count + 1
        }
        return columns
    }
}

/// The search or the filter found nothing: a word about it and the way back.
struct NoResults: View {
    let text: String
    /// the page's part of the identifiers
    let page: String
    let l: Localizer
    let reset: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            HPIcon("lucide.search-x", size: 44, strokeWidth: 1.6).foregroundStyle(.glas(.label2)).accessibilityHidden(true)
            Text(l.t("devices.results.none")).hpText(.title2).foregroundStyle(.glas(.label)).padding(.top, 8)
            Text(verbatim: text).hpText(.body).foregroundStyle(.glas(.label2))
            Button(l.t("devices.results.reset"), action: reset)
                .hpText(.body, weight: .semibold)
                .foregroundStyle(.accentPart(.accentInk))
                .frame(minHeight: 44)
                .hpPointer(.text)
                .accessibilityIdentifier("hp.\(page).reset")
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 64)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.\(page).none")
    }
}

/// A heading with its count or a note on the right (rooms, results, the groups of a device's window, automations).
struct DevicesHead: View {
    let title: String
    let note: String

    init(title: String, note: String) {
        self.title = title
        self.note = note
    }

    init(title: String, count: Int, l: Localizer) {
        self.init(title: title, note: l.number(Double(count)))
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    private var name: some View {
        HPWordText(title, style: .title3, smallest: typeSize.isAccessibilitySize ? 0.5 : 0.8).foregroundStyle(.glas(.label))
    }

    private var noteText: some View {
        Text(verbatim: note).hpText(.subhead).foregroundStyle(.glas(.label2)).hpCounting(note)
    }

    var body: some View {
        // the note stands under the title where the two do not fit side by side without breaking a word (large text)
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                name
                Spacer(minLength: 8)
                noteText.fixedSize()
            }
            VStack(alignment: .leading, spacing: 0) {
                name
                if !note.isEmpty { noteText }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 36)
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// The chevron of a row that opens something.
struct RowChevron: View {
    var body: some View {
        HPIcon("lucide.chevron-right", size: 16, strokeWidth: 2.2).foregroundStyle(.glas(.label3)).accessibilityHidden(true)
    }
}

// MARK: - Tafel

/// The page's head (web `DevicesTafel`): the home's health, then how many integrations, devices, entities and rooms.
private struct DevicesTafelCard: View {
    let summary: DevicesSummary
    /// all four in one row (iPad)
    let wide: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer
        let health = SystemHealth(session.entities.entities, registries: session.registries ?? Registries(),
                                  hidden: Set(session.settings.hiddenEntities))
        let (icon, soft, ink) = look(health.level)
        HPCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    HPIcon(icon, size: 24, strokeWidth: 1.75)
                        .hpSymbolFade(icon)
                        .foregroundStyle(ink)
                        .frame(width: 48, height: 48)
                        .background(soft, in: Circle())
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(l.t("system.title")).hpText(.footnote).foregroundStyle(.glas(.label2))
                        HPWordText(health.title(l), style: .title2)
                            .foregroundStyle(health.level == .healthy || health.level == .unknown ? AnyShapeStyle(.glas(.label)) : ink)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("hp.devices.health")
                figures(l)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.devices.tafel")
    }

    private func look(_ level: SystemHealth.Level) -> (icon: String, soft: AnyShapeStyle, ink: AnyShapeStyle) {
        switch level {
        case .healthy: ("lucide.circle-check", AnyShapeStyle(.glas(.greenSoft)), AnyShapeStyle(.glas(.greenInk)))
        case .warning: ("lucide.triangle-alert", AnyShapeStyle(.glas(.warnSoft)), AnyShapeStyle(.glas(.warnInk)))
        case .critical: ("lucide.circle-alert", AnyShapeStyle(.glas(.redSoft)), AnyShapeStyle(.glas(.redInk)))
        case .unknown: ("lucide.monitor", AnyShapeStyle(.glas(.fill)), AnyShapeStyle(.glas(.label2)))
        }
    }

    private func figures(_ l: Localizer) -> some View {
        let items = [("integrations", "lucide.boxes", summary.integrations), ("devices", "lucide.cpu", summary.devices),
                     ("entities", "lucide.layout-grid", summary.entities), ("rooms", "lucide.door-open", summary.rooms)]
        // with the accessibility text sizes one per row, else "Integrationen" is cut off
        let perRow = wide ? 4 : typeSize.isAccessibilitySize ? 1 : 2
        return VStack(spacing: 0) {
            ForEach(Array(stride(from: 0, to: items.count, by: perRow)), id: \.self) { start in
                HStack(spacing: 0) {
                    ForEach(start..<start + perRow, id: \.self) { i in
                        cell(items[i].1, l.t("devices.hero.stat.\(items[i].0)"), l.number(Double(items[i].2)))
                            .overlay(alignment: .leading) {
                                if i > start { Rectangle().fill(.glas(.sep)).frame(width: 0.5) }
                            }
                            .accessibilityIdentifier("hp.devices.figure.\(items[i].0)")
                    }
                }
                .overlay(alignment: .top) {
                    if start > 0 { Rectangle().fill(.glas(.sep)).frame(height: 0.5).padding(.leading, 12) }
                }
            }
        }
        .padding(.leading, -12)
    }

    private func cell(_ icon: String, _ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                HPIcon(icon, size: 14, strokeWidth: 2).accessibilityHidden(true)
                Text(label).lineLimit(1).minimumScaleFactor(0.7)
            }
            .hpText(.footnote, weight: .semibold).foregroundStyle(.glas(.label2))
            Text(verbatim: value).hpText(.title2).monospacedDigit().foregroundStyle(.glas(.label))
                .lineLimit(1).minimumScaleFactor(0.6)
                .hpCounting(value)
        }
        .padding(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 8))
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Device

extension DeviceLook.Tone {
    var hpTone: HPTone {
        switch self {
        case .light: .yellow
        case .heat: .orange
        case .cool, .media: .blue
        case .fan: .teal
        case .power: .green
        case .open: .red
        }
    }
}

/// A device as the page and its window show it now.
@MainActor
struct DeviceFace {
    let icon: String
    let tone: HPTone?
    let unavailable: Bool
    /// all its entities are hidden: only there on request (`showsHidden`), stepped back
    let hidden: Bool

    init(_ d: DeviceModel, _ session: HomeSession) {
        let entity: (String) -> HAEntity? = { session.entities[$0] }
        let look = DeviceLook(d, entity: entity)
        icon = "lucide.\(look.icon)"
        tone = look.tone?.hpTone
        unavailable = Devices.isUnavailable(d, entity: entity)
        hidden = Devices.isHidden(d, session.settings.hiddenEntities)
    }

    /// "5 Entitäten", that nothing of the device answers, or that it is hidden.
    func count(_ d: DeviceModel, _ l: Localizer) -> String {
        if hidden { return l.t("settings.roomsPage.hidden") }
        return unavailable ? l.t("entityState.unavailable") : l.t("devices.card.entityCount", ["count": .number(Double(d.entities.count))])
    }
}

/// A device's row: symbol in the colour of its state, name, integration and number of entities. The integration tells
/// devices of one name apart.
private struct DeviceRow: View {
    let device: DeviceModel
    let withRoom: Bool
    let first: Bool
    let last: Bool
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav

    var body: some View {
        let l = model.localizer
        let face = DeviceFace(device, session)
        let selected = !nav.compact && nav.deviceWindow?.id == device.id
        let zoomID = "device.\(device.id)"
        let shape = UnevenRoundedRectangle(topLeadingRadius: first ? 22 : 0, bottomLeadingRadius: last ? 22 : 0,
                                           bottomTrailingRadius: last ? 22 : 0, topTrailingRadius: first ? 22 : 0, style: .continuous)
        let line = [withRoom ? device.areaName : nil, Devices.integrationLabel(device.integration, l), face.count(device, l)]
        Button { nav.showDeviceWindow(device, from: zoomID) } label: {
            HPListRow(device.name, subtitle: line.compactMap { $0 }.joined(separator: " · "), icon: face.icon, tone: face.tone,
                      minHeight: 52, dimmed: face.unavailable || face.hidden) { RowChevron() }
                .background { if selected { Rectangle().fill(.glas(.fill)) } }
                .overlay(alignment: .top) {
                    if !first { Rectangle().fill(.glas(.sep)).frame(height: 0.5).padding(.leading, 60).accessibilityHidden(true) }
                }
                .background(.glas(.card)) // like the tafel and the tiles (`group` is lighter in the dark)
                .clipShape(shape)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hpPointer(.row)
        .opacity(face.hidden ? 0.5 : 1)
        .hpZoomSource(zoomID)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("hp.devices.device.\(device.id)")
    }
}

/// A device's tile.
private struct DeviceTile: View {
    let device: DeviceModel
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav

    var body: some View {
        let face = DeviceFace(device, session)
        let zoomID = "device.\(device.id)"
        HPRoomTile(icon: face.icon, name: device.name, state: face.count(device, model.localizer),
                   chip: face.tone.map(HPChipTone.lit) ?? .neutral, dimmed: face.unavailable || face.hidden) {
            nav.showDeviceWindow(device, from: zoomID)
        }
        .opacity(face.hidden ? 0.5 : 1)
        .hpZoomSource(zoomID)
        .accessibilityIdentifier("hp.devices.device.\(device.id)")
    }
}

/// The filter button while a filter is on: the bar's round button of 44, filled with the accent. Its symbol is drawn from
/// shapes with the measures of `line.3.horizontal.decrease` in the bar: of a label with a system image the bar takes only
/// the image, in its own colour, and drops the surface behind it.
struct FilledFilterFace: View {
    var body: some View {
        ZStack {
            Circle().fill(.accentPart(.prominent))
            VStack(spacing: 3.6) {
                line(21.7)
                line(17.3)
                line(12.7)
            }
        }
        .frame(width: 44, height: 44)
        .contentShape(Circle())
        // the bar adds 10 on both sides of a face without its glass: without this the button and the avatar beside it
        // jump to the left as soon as a filter is on
        .padding(.horizontal, -10)
    }

    private func line(_ width: CGFloat) -> some View {
        Capsule().fill(.accentPart(.onProminent)).frame(width: width, height: 1.9)
    }
}

/// A filter in a page's filter menu, with what is chosen under its name.
struct FilterChoice: View {
    let title: String
    /// the entry that lifts the filter
    let none: String
    let symbol: String
    let options: [(id: String, label: String)]
    @Binding var selection: String?

    var body: some View {
        Menu {
            Picker(title, selection: $selection) {
                Text(none).tag(String?.none)
                ForEach(options, id: \.id) { Text(verbatim: $0.label).tag(Optional($0.id)) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Text(title)
            Text(verbatim: options.first { $0.id == selection }?.label ?? none)
            Image(systemName: symbol)
        }
    }
}
