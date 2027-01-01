import SwiftUI
import HAPulseKit
import HAPulseUI
import SentinelKit

/// The security page (web `pages/Security.tsx` in Glas, rules in `Home/SecurityPage.swift`): the tafel with the alarm,
/// the people and the protections, then the cards in the user's order (`securitySectionOrder`, hidden ones left out,
/// widths `SecurityPage.span`) on the overview's grid: cameras, people, the front door, locks, garage doors, doors,
/// windows, motion, and the alarm card with its modes (`AlarmPanelCard`). Locks and garage doors act like in their windows
/// (`lockRequests`, `doorRequests`), with "all" buttons; unlocking and opening ask and then want Face ID. With Sentinel
/// its cameras and events stand in place of Home Assistant's. An admin edits the page (`Shell/PageEditing.swift`).
struct SecurityPageView: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(AppController.self) private var app
    @Environment(WindowNav.self) private var nav
    @Environment(SentinelOverviewStore.self) private var nvr
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var lockRequest: LockRequest?
    @State private var doorRequest: DoorRequest?
    @State private var alarmPad: AlarmCodeRequest?
    @State private var editing = false
    /// The sensor cards that show all their lines.
    @State private var expanded: Set<String> = []

    var body: some View {
        let l = model.localizer
        let c = session.settings
        let client = NvrAccess.client(session), sentinel = client != nil
        let lists = SecurityPage.lists(session.entities.entities, hidden: c.hiddenEntities, editing: editing, sentinel: sentinel,
                                       cameraOrder: c.customization["entityOrder"]?["__security:cameras"]?.array?.compactMap(\.string),
                                       door: session.doorController?.lock)
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let now = max(context.date, Date.now)
            PageScroll {
                if !session.loaded {
                    PagePlaceholder(.security)
                } else if SecurityPage.isEmpty(lists, nvr: sentinel) {
                    ChipWindowEmpty(icon: "lucide.shield", title: l.t("security.empty.title"), text: l.t("security.empty.description"))
                        .accessibilityIdentifier("hp.securityPage.empty")
                } else {
                    let ids = SecurityPage.sections(lists, editing: editing, nvr: sentinel, alarmCard: true, nvrCard: true,
                                                    order: c.strings("securitySectionOrder"), hidden: c.strings("hiddenSecuritySections"),
                                                    mobileHidden: c.strings("mobileHiddenSecuritySections"), compact: sizeClass == .compact)
                    let spans = ids.map { SecurityPage.span($0, cameras: $0 == "nvr" ? NvrHomeCard.count(nvr) : lists.cameras.count) }
                    // while editing in their order, so that a card moved with an arrow is seen to move
                    let level = !editing && sizeClass == .regular && !typeSize.isAccessibilitySize
                    OverviewGrid(singleColumn: typeSize.isAccessibilitySize, maxColumns: 2, spans: spans, flex: level ? ids.map { flex($0, lists) } : nil,
                                 halves: ids.map(SecurityPage.isHalf)) {
                        ForEach(ids, id: \.self) { id in
                            PageEditCard(.security, id, shown: ids, editing: editing, scope: "hp.securityPage", acts: true) {
                                card(id, lists, client: client, now: now)
                            }
                        }
                        .reorderable()
                    }
                    .environment(\.hpLevel, level)
                    .pageReorder(.security, shown: ids, editing: editing, session: session)
                }
            }
        }
        .hpArrives(session.loaded)
        .remembersPage("security", complete: session.loaded && !editing)
        .pageEditButton($editing, available: session.loaded && !SecurityPage.isEmpty(lists, nvr: sentinel), scope: "hp.securityPage")
        .followsSentinel(every: 10)
        .lockRequests($lockRequest)
        .doorRequests($doorRequest)
        .alarmCodePad($alarmPad)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.securityPage")
    }

    /// The cards are switched off in edit mode; should one ask all the same, nothing comes of it.
    private func unlessEditing<T>(_ request: Binding<T?>) -> Binding<T?> {
        Binding { request.wrappedValue } set: { if !editing { request.wrappedValue = $0 } }
    }

    /// What each card can give so that both columns end on one line.
    private func flex(_ id: String, _ lists: SecurityPage.Lists) -> CardFlex {
        func rows(_ count: Int) -> CardFlex { .stretch(CardFlex.spread * Double(count)) }
        func sensors(_ count: Int) -> CardFlex {
            .rows(least: expanded.contains(id) ? count : min(SecurityPage.leastSensors, count), most: count, spread: CardFlex.spread)
        }
        return switch id {
        case "security_hero": .stretch(28)
        case "alarm_panel": rows(lists.alarm.map { Alarm.actions($0).count } ?? 0)
        case "nvr": NvrHomeCard.flex(nvr)
        case "people": rows(lists.people.count)
        case "locks": rows(lists.listedLocks.count)
        case "garage": rows(lists.garages.count)
        case "doors": sensors(lists.doors.count)
        case "windows": sensors(lists.windows.count)
        case "motion": sensors(lists.motion.count)
        default: .fixed
        }
    }

    private func isExpanded(_ kind: SecuritySensorCard.Kind) -> Binding<Bool> {
        Binding { expanded.contains(kind.rawValue) } set: { if $0 { expanded.insert(kind.rawValue) } else { expanded.remove(kind.rawValue) } }
    }

    @ViewBuilder
    private func card(_ id: String, _ lists: SecurityPage.Lists, client: SentinelClient?, now: Date) -> some View {
        switch id {
        case "security_hero":
            SecurityTafelCard(tafel: SecurityPage.tafel(lists, cameraCount: client != nil ? nvr.cameras.count : lists.cameras.count,
                                                        model.localizer, session.stateTranslations,
                                                        name: { session.settings.ownName($0.entityId) ?? $0.friendlyName }),
                              people: lists.people, base: app.isDemo ? nil : app.address)
        case "alarm_panel":
            if let alarm = lists.alarm {
                AlarmPanelCard(panel: alarm, place: .page(named: Alarm.sortPanels(Array(session.visibleEntities.values)).count > 1),
                               pad: unlessEditing($alarmPad))
            }
        case "cameras": SecurityCamerasCard(cameras: lists.cameras, motion: lists.motion, base: app.isDemo ? nil : app.address)
        case "nvr":
            if let client {
                NvrSecuritySection(client: client, now: now.timeIntervalSince1970 * 1000) {
                    nav.open(.nvr, compact: sizeClass == .compact, more: session.nav.more)
                }
            }
        case "people": SecurityPeopleCard(people: lists.people, now: now)
        // the front door with its own page; its lock does not stand among the others then
        case "door": if let door = session.doorController { DoorRowCard(door: door, request: unlessEditing($lockRequest)) }
        case "locks": SecurityLocksCard(locks: lists.listedLocks, request: unlessEditing($lockRequest))
        case "garage": SecurityGarageCard(garages: lists.garages, request: unlessEditing($doorRequest))
        case "doors": SecuritySensorCard(kind: .doors, sensors: lists.doors, now: now, expanded: isExpanded(.doors))
        case "windows": SecuritySensorCard(kind: .windows, sensors: lists.windows, now: now, expanded: isExpanded(.windows))
        case "motion": SecuritySensorCard(kind: .motion, sensors: lists.motion, now: now, expanded: isExpanded(.motion))
        default: EmptyView()
        }
    }
}

// MARK: - Frame

/// A card's head on the security page (Glas: the bare 18-point symbol, the title, a count on the right).
struct SecurityHead: View {
    let icon: String
    let title: String
    var count: String?
    var countStyle: AnyShapeStyle = AnyShapeStyle(.glas(.label2))

    var body: some View {
        HStack(spacing: 8) {
            HPIcon(icon, size: 18, strokeWidth: 2).hpSymbolFade(icon).foregroundStyle(.glas(.label2)).accessibilityHidden(true)
            Text(title).hpText(.title3).foregroundStyle(.glas(.label)).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let count {
                Text(verbatim: count).hpText(.subhead, weight: .semibold).foregroundStyle(countStyle).lineLimit(1).layoutPriority(1)
                    .hpCounting(count)
            }
        }
        .frame(minHeight: 44)
        .padding(.leading, 4)
    }
}

/// A head and what belongs to it, 10 apart.
private struct SecuritySection<Content: View>: View {
    let id: String
    let head: SecurityHead
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            head
            content
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.securityPage.\(id)")
    }
}

private extension SecurityPage.Tone {
    var ink: AnyShapeStyle {
        switch self {
        case .none: AnyShapeStyle(.glas(.label2))
        case .ok: AnyShapeStyle(.glas(.greenInk))
        case .warn: AnyShapeStyle(.glas(.warnInk))
        case .danger: AnyShapeStyle(.glas(.redInk))
        }
    }

    var soft: AnyShapeStyle {
        switch self {
        case .none: AnyShapeStyle(.glas(.fill))
        case .ok: AnyShapeStyle(.glas(.greenSoft))
        case .warn: AnyShapeStyle(.glas(.warnSoft))
        case .danger: AnyShapeStyle(.glas(.redSoft))
        }
    }
}

// MARK: - Tafel

/// The page's head (web `SecurityTafel`): the alarm with its name and state, the people as faces with who is at home,
/// then the protections in words: locks, garage doors, doors, windows, motion, cameras. Colour only where something
/// differs.
private struct SecurityTafelCard: View {
    let tafel: SecurityPage.Tafel
    let people: [HAEntity]
    let base: URL?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HPCard {
            VStack(alignment: .leading, spacing: 0) {
                head
                if !tafel.faces.isEmpty { faces.padding(.top, 14) }
                if !tafel.figures.isEmpty { figures.padding(.top, 12) }
            }
            .hpFillsRow() // a little more room above and below, where the page's columns end on one line
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.securityPage.security_hero")
    }

    private var head: some View {
        HStack(spacing: 12) {
            HPIcon(tafel.icon, size: 28, strokeWidth: 1.75)
                .hpSymbolFade(tafel.icon)
                .foregroundStyle(tafel.tone.ink)
                .hpSymbolFrame(56)
                .background(tafel.tone.soft, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                if !tafel.kicker.isEmpty {
                    Text(verbatim: tafel.kicker).hpText(.footnote).foregroundStyle(.glas(.label2)).lineLimit(1)
                }
                Text(verbatim: tafel.title).hpText(.title2)
                    .foregroundStyle(tafel.tone == .none ? AnyShapeStyle(.glas(.label)) : tafel.tone.ink)
                    .lineLimit(2).minimumScaleFactor(0.8)
                    .hpCounting(tafel.title)
            }
        }
        .hpStateFade(tafel.tone)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hp.securityPage.alarm")
    }

    private var faces: some View {
        HStack(spacing: 10) {
            HStack(spacing: -8) {
                ForEach(tafel.faces) { f in
                    face(f, picture: people.first { $0.entityId == f.id }.flatMap { UserAvatar.pictureURL($0.attributes["entity_picture"]?.string, base: base) })
                }
            }
            if let text = tafel.peopleText {
                Text(verbatim: text).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label2))
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                    .hpCounting(text)
            }
        }
        .hpRowsMove(tafel.faces.map(\.id))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hp.securityPage.people.faces")
    }

    private func face(_ f: SecurityPage.Face, picture: URL?) -> some View {
        ZStack {
            Circle().fill(f.home ? AnyShapeStyle(.accentPart(.accentSoft)) : AnyShapeStyle(.glas(.fill)))
            Text(verbatim: f.initial).hpText(.subhead, weight: .semibold)
                .foregroundStyle(f.home ? AnyShapeStyle(.accentPart(.accentInk)) : AnyShapeStyle(.glas(.label2)))
            if let picture {
                AsyncImage(url: picture) { image in image.resizable().scaledToFill() } placeholder: { Color.clear }
                    .clipShape(Circle())
                    .opacity(f.home ? 1 : 0.5)
            }
        }
        .hpSymbolFrame(32)
        .overlay(Circle().stroke(.glas(.card), lineWidth: 2))
        .hpStateFade(f.home)
        .accessibilityLabel(Text(verbatim: f.label))
    }

    /// two columns, one with the accessibility text sizes; an odd last one takes the row
    private var figures: some View {
        let items = tafel.figures
        let perRow = typeSize.isAccessibilitySize ? 1 : 2
        let rows = stride(from: 0, to: items.count, by: perRow).map { Array(items[$0..<min($0 + perRow, items.count)]) }
        return VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(rows[r]) { f in
                        cell(f)
                            .overlay(alignment: .leading) { if f.id != rows[r][0].id { Rectangle().fill(.glas(.sep)).frame(width: 0.5) } }
                    }
                }
                .overlay(alignment: .top) { Rectangle().fill(.glas(.sep)).frame(height: 0.5) }
            }
        }
        .padding(.horizontal, -4)
    }

    private func cell(_ f: SecurityPage.Figure) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                HPIcon(f.icon, size: 15, strokeWidth: 2).hpSymbolFade(f.icon).foregroundStyle(f.tone.ink).accessibilityHidden(true)
                Text(f.label).lineLimit(1).foregroundStyle(.glas(.label2))
            }
            .hpText(.footnote, weight: .semibold)
            Text(verbatim: f.value).hpText(.headline)
                .foregroundStyle(f.tone == .none ? AnyShapeStyle(.glas(.label)) : f.tone.ink)
                .lineLimit(2).minimumScaleFactor(0.8)
                .hpCounting(f.value)
        }
        .hpStateFade(f.tone)
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 8))
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hp.securityPage.figure.\(f.id)")
    }
}

// MARK: - People, locks, garage doors

/// "Personen" (web `PeopleList`): who is at home of how many, the ones at home first, how long ago it changed.
private struct SecurityPeopleCard: View {
    let people: [HAEntity]
    let now: Date
    @Environment(AppModel.self) private var model

    var body: some View {
        let l = model.localizer
        let home = people.filter { $0.state == "home" }.count
        SecuritySection(id: "people", head: SecurityHead(icon: "lucide.users", title: l.t("security.people.title"),
                                                         count: l.t("security.people.count", ["home": .number(Double(home)), "total": .number(Double(people.count))]))) {
            HPListGroup(separatorInset: 66) {
                ForEach(SecurityPage.homeFirst(people), id: \.entityId) { p in PersonRow(entity: p, now: now) }
            }
            .hpRowsMove(SecurityPage.homeFirst(people).map(\.entityId))
        }
    }
}

/// "Schlösser" (web `LocksSectionCard`): how many are locked, "Alle verriegeln" (only the locks that can lock now), then
/// the rows of the locks window (unlocking one asks, then Face ID). No "Alle entriegeln": Jannick removed it on
/// 22.12.2026, web and app, because a door opener reports itself like any lock and would buzz the door open.
private struct SecurityLocksCard: View {
    let locks: [HAEntity]
    @Binding var request: LockRequest?
    @Environment(AppModel.self) private var model

    var body: some View {
        let l = model.localizer
        let locked = locks.filter { $0.state == "locked" }.count
        SecuritySection(id: "locks", head: SecurityHead(icon: Locks.summary(locks).open == 0 ? "lucide.lock" : "lucide.lock-open", title: l.t("security.locks.title"),
                                                        count: l.t("security.locks.count", ["locked": .number(Double(locked)), "total": .number(Double(locks.count))]))) {
            HPActionRow {
                HPActionButton(l.t("security.locks.lockAll"), icon: "lucide.lock") {
                    request = LockRequest(service: .lock, entities: locks.filter { $0.state != "locked" && !Locks.busy($0.state) })
                }
                .disabled(locked == locks.count)
                .accessibilityIdentifier("hp.securityPage.locks.lockAll")
            }
            HPListGroup(separatorInset: 66) {
                ForEach(locks, id: \.entityId) { e in LockRow(entity: e, request: $request) }
            }
            .hpRowsMove(locks.map(\.entityId))
        }
    }
}

/// "Garagentore" (web `GarageSectionCard`): how many are closed, "Alle schließen" at once and "Alle öffnen" (asks, then
/// Face ID), each only for the doors that can act now, then the rows of the garage window.
private struct SecurityGarageCard: View {
    let garages: [HAEntity]
    @Binding var request: DoorRequest?
    @Environment(AppModel.self) private var model

    var body: some View {
        let l = model.localizer
        let s = Garage.summary(garages)
        let icon = s.open > 0 ? "mdi.mdiGarageOpen" : s.unavailable > 0 ? "mdi.mdiGarageAlert" : "mdi.mdiGarage"
        SecuritySection(id: "garage", head: SecurityHead(icon: icon, title: l.t("garage.title"),
                                                         count: l.t("garage.count", ["closed": .number(Double(s.closed)), "total": .number(Double(s.total))]))) {
            HPActionRow {
                HPActionButton(l.t("garage.closeAll"), icon: "lucide.arrow-down") {
                    request = DoorRequest(action: .close, entities: garages)
                }
                .disabled(Garage.targets(garages, .close).isEmpty)
                .accessibilityIdentifier("hp.securityPage.garage.closeAll")
                HPActionButton(l.t("garage.openAll"), icon: "lucide.arrow-up") {
                    request = DoorRequest(action: .open, entities: garages)
                }
                .disabled(Garage.targets(garages, .open).isEmpty)
                .accessibilityIdentifier("hp.securityPage.garage.openAll")
            }
            HPListGroup(separatorInset: 66) {
                ForEach(garages, id: \.entityId) { e in GarageRow(entity: e, request: $request) }
            }
            .hpRowsMove(garages.map(\.entityId))
        }
    }
}

// MARK: - Sensors

/// "Türen", "Fenster", "Bewegung" (web `SensorSectionCard` with `DoorWindowList` / `MotionList`): how many are open
/// (detected), else how many have no connection (not for motion), else how many there are; the open ones first, then
/// the ones without a connection, each with its room, "Offen"/"Nicht erreichbar"/"Geschlossen" (motion:
/// "Bewegung"/"Ruhig") and how long ago it changed. An open door is red, an open window, motion and a missing
/// connection amber.
private struct SecuritySensorCard: View {
    enum Kind: String { case doors, windows, motion }
    let kind: Kind
    let sensors: [HAEntity]
    let now: Date
    /// All lines, also where a list shows only as many as fit beside the other cards.
    @Binding var expanded: Bool
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer
        let on = sensors.contains { $0.state == "on" }
        let gone = !on && kind != .motion && Contacts.summary(sensors).unavailable > 0
        let icon = switch kind {
        case .doors: "lucide.door-open"
        case .windows: "lucide.grid-2x2"
        case .motion: "lucide.activity"
        }
        let countTone: AnyShapeStyle = gone ? AnyShapeStyle(.glas(.warnInk)) : !on ? AnyShapeStyle(.glas(.label2))
            : kind == .doors ? AnyShapeStyle(.glas(.redInk)) : AnyShapeStyle(.glas(.warnInk))
        SecuritySection(id: kind.rawValue, head: SecurityHead(icon: icon, title: l.t("security.section.label.\(kind.rawValue)"),
                                                              count: SecurityPage.sensorCount(l, sensors, motion: kind == .motion), countStyle: countTone)) {
            let sorted = kind == .motion ? SecurityPage.onFirst(sensors) : Contacts.sorted(sensors)
            HPRowsThatFit(least: expanded ? sorted.count : min(SecurityPage.leastSensors, sorted.count), most: sorted.count) { n in
                // the last line leads to the rest, so it never stands for a single one
                let shown = n < sorted.count ? Array(sorted.prefix(n - 1)) : sorted
                HPListGroup(separatorInset: 66) {
                    ForEach(shown, id: \.entityId) { e in row(e, l) }
                    if shown.count < sorted.count {
                        MoreRow(text: l.t("system.batteries.more", ["count": .number(Double(sorted.count - shown.count))]), id: "hp.securityPage.\(kind.rawValue).more") {
                            withAnimation(HPMotion.smooth) { expanded = true }
                        }
                    }
                }
                .hpRowsMove(shown.map(\.entityId))
            }
        }
    }

    private func row(_ e: HAEntity, _ l: Localizer) -> some View {
        let isOn = e.state == "on"
        let window = SecurityPage.isWindow(e)
        let gone = kind != .motion && Contacts.status(e.state) == .unavailable
        let pill: HPPillKind = gone ? .unavailable : !isOn ? .quiet : kind == .motion || window ? .active : .danger
        let icon: String = switch kind {
        case .motion: ["presence", "occupancy"].contains(e.attributes["device_class"]?.string ?? "") ? "lucide.user-check" : "lucide.activity"
        default: window ? "lucide.grid-2x2" : isOn ? "lucide.door-open" : "lucide.door-closed"
        }
        let ink: AnyShapeStyle = pill == .quiet ? AnyShapeStyle(.glas(.label2)) : pill == .danger ? AnyShapeStyle(.glas(.redInk)) : AnyShapeStyle(.glas(.warnInk))
        let soft: AnyShapeStyle = pill == .quiet ? AnyShapeStyle(.glas(.fill)) : pill == .danger ? AnyShapeStyle(.glas(.redSoft)) : AnyShapeStyle(.glas(.warnSoft))
        let state = kind == .motion ? l.t(isOn ? "security.sensor.motion" : "security.sensor.clear")
            : gone ? l.t("energy.battery.unavailable") : l.t(isOn ? "security.sensor.open" : "security.sensor.closed")
        let room = ChipWindows.roomName(e.entityId, rooms: session.rooms)
        return HStack(spacing: 12) {
            HPIcon(icon, size: 18, strokeWidth: 1.75)
                .hpSymbolFade(icon)
                .foregroundStyle(ink)
                .hpSymbolFrame(40)
                .background(soft, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(session.name(of: e)).hpText(.body, weight: .semibold).foregroundStyle(.glas(.label)).lineLimit(2)
                if let room {
                    Text(room).hpText(.footnote).foregroundStyle(.glas(.label2)).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 4) {
                HPStatusPill(state, kind: pill)
                Text(ChipWindows.relativeTime(l, since: e.lastChanged, now: now)).hpText(.caption1).foregroundStyle(.glas(.label2))
            }
        }
        .hpStateFade(pill)
        .padding(.vertical, 10)
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .accessibilityElement(children: .combine)
        .hpMenuRow()
        .entityMenu(e.entityId)
    }
}

// MARK: - Cameras

/// Home Assistant's cameras (web `CameraGrid`, only without Sentinel): the still every 10 s, a camera while there is
/// none (also in the demo), "Bewegung" while a motion sensor of its room is on, name and room below; a tap opens the
/// camera's detail.
private struct SecurityCamerasCard: View {
    let cameras: [HAEntity]
    let motion: [HAEntity]
    let base: URL?
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize

    private var hasRooms: Bool { cameras.contains { ChipWindows.roomName($0.entityId, rooms: session.rooms) != nil } }

    var body: some View {
        let l = model.localizer
        SecuritySection(id: "cameras", head: SecurityHead(icon: "lucide.camera", title: l.t("home.security.camerasLabel"))) {
            TimelineView(.periodic(from: .now, by: 10)) { context in
                let tick = Int(context.date.timeIntervalSince1970 / 10)
                LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(cameras, id: \.entityId) { cam in tile(cam, tick: tick, l) }
                }
            }
        }
    }

    /// Two or three share the row on the iPad (as many as fit would leave a hole beside them), more fill it.
    private var columns: [GridItem] {
        guard sizeClass == .regular, !typeSize.isAccessibilitySize, cameras.count <= 3 else { return [GridItem(.adaptive(minimum: 240), spacing: 12)] }
        // two stand over the page's two columns: with the gap between those the edges meet
        return Array(repeating: GridItem(.flexible(), spacing: cameras.count == 2 ? CGFloat(HomeGrid.gap) : 12), count: max(1, cameras.count))
    }

    private func tile(_ cam: HAEntity, tick: Int, _ l: Localizer) -> some View {
        let room = ChipWindows.roomName(cam.entityId, rooms: session.rooms)
        let moving = SecurityPage.cameraMotion(cam, motion: motion, rooms: session.rooms)
        return Button {
            nav.showDetail(cam.entityId)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .topTrailing) {
                    // the 16:9 box comes from an empty shape, so a tile without a picture keeps it too (a bare symbol
                    // has a size of its own and squeezed the box to a strip)
                    Color.clear
                        .aspectRatio(16 / 9, contentMode: .fit)
                        .frame(maxWidth: .infinity)
                        .overlay { CameraStill(url: SecurityPage.cameraURL(cam, base: base, tick: tick)) }
                        .background(.glas(.fill))
                        .clipped()
                    if moving {
                        Text(l.t("security.sensor.motion")).hpText(.footnote, weight: .semibold)
                            .foregroundStyle(.glas(.onBadge))
                            .padding(.horizontal, 10).padding(.vertical, 3)
                            .background(.glas(.actDel), in: Capsule())
                            .padding(10)
                            .accessibilityLabel(Text(l.t("security.cameras.motionDetectedAria")))
                            .transition(.scale(scale: 0.8, anchor: .topTrailing).combined(with: .opacity))
                    }
                }
                .hpAnimation(HPMotion.snappy, value: moving)
                VStack(alignment: .leading, spacing: 0) {
                    Text(session.name(of: cam)).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label)).lineLimit(1)
                    // beside a camera with a room one without keeps the line: tiles of one height
                    if let room = room ?? (hasRooms ? " " : nil) { Text(verbatim: room).hpText(.footnote).foregroundStyle(.glas(.label2)).lineLimit(1) }
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .background(.glas(.card), in: RoundedRectangle(cornerRadius: 18))
            .clipShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(HPPressButtonStyle())
        .accessibilityIdentifier("hp.securityPage.camera.\(cam.entityId)")
    }
}

/// A camera's still: the last picture stays until the next one is there (no flashing), a camera symbol without one.
private struct CameraStill: View {
    let url: URL?
    @State private var shown: Image?

    var body: some View {
        ZStack {
            if let shown {
                shown.resizable().scaledToFill()
            } else {
                HPIcon("lucide.camera", size: 32, strokeWidth: 1.5).foregroundStyle(.glas(.label2))
            }
        }
        .task(id: url) {
            guard let url else {
                shown = nil
                return
            }
            guard let (data, response) = try? await URLSession.shared.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200, let image = UIImage(data: data) else { return }
            shown = Image(uiImage: image)
        }
    }
}
