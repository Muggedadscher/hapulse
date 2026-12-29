import SwiftUI
import HAPulseKit
import HAPulseUI

extension HomeSession {
    /// Calls a service on several entities at once (one call, like the web's `entity_id: [...]`).
    func run(_ ids: [String], _ domain: String, _ service: String, feel kind: Feedback.Kind? = nil) {
        guard !ids.isEmpty else { return }
        send(domain, service, target: ["entity_id": .array(ids.map { .string($0) })], feel: kind)
    }

    /// Turns off every visible light that is on (the lights window's button, the lights chip's menu).
    func allLightsOff() {
        run(ChipWindows.lightsOn(entities.entities, hidden: settings.hiddenEntities), "light", "turn_off", feel: .success)
    }
}

/// The chips that open a window: all of them.
extension SummaryChips.Chip {
    /// The window's title.
    var windowTitleKey: String {
        switch self {
        case .lights: "home.chipmodals.lights.title"
        case .locks: "security.locks.title"
        case .garage: "garage.title"
        case .pool: "pool.title"
        case .people: "home.chipmodals.people.title"
        case .media: "home.chipmodals.media.title"
        case .alarm: "home.chipmodals.alarm.title"
        case .doors: "home.chipmodals.doors.title"
        }
    }
}

/// A chip's window as a sheet (web `LightsModal`/`DoorsModal` in Glas): head with the chip's label as subtitle, then
/// the window's list. It reads the session live, so a switched light updates in place.
struct ChipWindowSheet: View {
    let chip: SummaryChips.Chip
    let onClose: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @State private var height: CGFloat = 0
    @State private var safeBottom: CGFloat = 0
    @State private var pulled = false
    @State private var alarmPad: AlarmCodeRequest?

    var body: some View {
        let l = model.localizer
        let c = session.chipCounts
        let look = SummaryChipsRow.look(chip, c, l, session.stateTranslations)
        ScrollView {
            VStack(spacing: 0) {
                HPDetailHeader(title: l.t(chip.windowTitleKey), subtitle: chip == .pool || chip == .alarm ? nil : subtitle(c, look.text, l),
                               subtitleInk: look.state == .alert ? .warnInk : .label2, closeLabel: l.t("common.close"), onClose: onClose)
                    .accessibilityIdentifier("hp.scene.chip")
                if chip == .lights { LightsAllOffButton() }
                Group {
                    switch chip {
                    case .lights: LightsWindowBody()
                    case .locks: LocksWindowBody()
                    case .garage: GarageWindowBody()
                    case .people: PeopleWindowBody()
                    case .media: MediaWindowBody()
                    // the pump's state stands in the window's first card, the alarm's above its modes
                    case .pool: PoolWindowBody()
                    case .alarm: AlarmWindowBody(pad: $alarmPad)
                    case .doors: DoorsWindowBody()
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, chip == .alarm ? HPWindowFoot.padding(safeBottom: safeBottom) : 24)
            }
            .hpRowsMove(chip == .lights && c.lightsOn == 0) // "Alle aus" goes with the last light
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .hpSafeBottom($safeBottom)
        .scrollBounceBehavior(chip == .alarm ? .basedOnSize : .automatic)
        .swipeActionsContainer()
        .environment(\.poolInWindow, true)
        // the groups are cards on the ground of a window, as in the web
        .background(.glas(.sheetSolid))
        .modifier(ChipWindowSize(fits: chip == .alarm, height: height > 0 ? height : nil, pulled: $pulled))
        .hpSheetSurface()
        // outside the size: that lays the window out anew when an iPad window becomes narrow, and the pad must stay
        .alarmCodePad($alarmPad)
    }

    /// The chip has room for the open doors only, the window also names the ones without a connection.
    private func subtitle(_ c: ChipCounts, _ label: String, _ l: Localizer) -> String {
        guard chip == .doors, c.openDoorWindow > 0, c.unreachableDoorWindow > 0 else { return label }
        return "\(label), \(Contacts.unavailableText(l, c.unreachableDoorWindow))"
    }
}

extension View {
    /// A row that swipes to the left to one action (web Glas `SwipeRow`, here the swipe actions of iOS), only while
    /// the action can run; never for opening or unlocking. The action runs on a tap on it, not by pulling through.
    func chipSwipe(_ title: String, tone: HPSwipeTone, enabled: Bool, action: @escaping () -> Void) -> some View {
        modifier(ChipSwipe(title: title, tone: tone, enabled: enabled, action: action))
    }
}

/// With and without its action a row is a new view (`hpSwipeAction`; outside a `List` iOS 27 reads the swipe actions of a
/// row only once). It stays one place in the list: the new row stands in the place of the old one, which fades, and both
/// move along when the rows above come or go.
private struct ChipSwipe: ViewModifier {
    let title: String
    let tone: HPSwipeTone
    let enabled: Bool
    let action: () -> Void

    func body(content: Content) -> some View {
        ZStack {
            if enabled {
                content.hpSwipeAction(title, tone: tone, action: action).transition(Self.fade)
            } else {
                content.hpSwipeAction(title, tone: tone, enabled: false, action: action).transition(Self.fade)
            }
        }
        .geometryGroup()
    }

    private static var fade: AnyTransition { .asymmetric(insertion: .identity, removal: .opacity) }
}

/// The alarm's window is as high as its modes; the others are lists that open half way.
private struct ChipWindowSize: ViewModifier {
    let fits: Bool
    let height: CGFloat?
    @Binding var pulled: Bool

    @ViewBuilder func body(content: Content) -> some View {
        if fits { content.hpWindowHeight(height, pulled: $pulled) } else { content.presentationDetents([.medium, .large]) }
    }
}

/// Every alarm panel that is not hidden, the most severe first (web `AlarmModal`): a home can have one for the house and
/// one per area. Their modes and the code pad are the security page's.
private struct AlarmWindowBody: View {
    @Binding var pad: AlarmCodeRequest?
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    /// The order the window opened with: a panel that changes its state must not slide under the finger.
    @State private var order: [String] = []

    var body: some View {
        let l = model.localizer
        let sorted = Alarm.sortPanels(Array(session.visibleEntities.values))
        let panels = order.compactMap { id in sorted.first { $0.entityId == id } } + sorted.filter { !order.contains($0.entityId) }
        VStack(spacing: 22) {
            if panels.isEmpty {
                ChipWindowEmpty(icon: "lucide.shield-alert", title: l.t("home.chipmodals.alarm.emptyTitle"),
                                text: l.t("home.chipmodals.alarm.emptyDescription"))
            } else {
                ForEach(panels, id: \.entityId) { AlarmPanelCard(panel: $0, place: panels.count == 1 ? .alone : .named, pad: $pad) }
            }
        }
        // the big shield has its own room, a panel's name would stand right below the window's title
        .padding(.top, panels.count > 1 ? 14 : 0)
        .onChange(of: panels.map(\.entityId), initial: true) { _, now in order = now }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.window.alarm")
    }
}

/// An empty window: icon, title, description (web `EmptyState`).
struct ChipWindowEmpty: View {
    let icon: String
    let title: String
    let text: String

    var body: some View {
        VStack(spacing: 8) {
            HPIcon(icon, size: 32, strokeWidth: 1.5).foregroundStyle(.glas(.label3))
            Text(title).hpText(.headline).foregroundStyle(.glas(.label))
            Text(text).hpText(.subhead).foregroundStyle(.glas(.label2)).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .accessibilityElement(children: .combine)
    }
}

/// A group title over a list: 15/20 600, `label2`.
private struct ChipWindowGroupTitle<Trailing: View>: View {
    let title: String
    let trailing: Trailing

    init(_ title: String, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(title).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label2))
            Spacer(minLength: 0)
            trailing
        }
        .padding(.horizontal, 4)
        .padding(.top, 6)
        .accessibilityAddTraits(.isHeader)
    }
}

/// "Turn all off" in the lights window's head, as text like the buttons of an iOS bar (web: a prominent button above
/// the list); only while a light is on.
private struct LightsAllOffButton: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let on = ChipWindows.lightsOn(session.entities.entities, hidden: session.settings.hiddenEntities)
        if !on.isEmpty {
            HPActionButton(model.localizer.t("home.chipmodals.lights.turnAllOff"), icon: "lucide.power") { session.allLightsOff() }
                .accessibilityIdentifier("hp.lights.allOff")
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
        }
    }
}

/// Lights by room in the user's order, then the rest; a row's switch (or a tap on
/// the row) toggles the light; a light that is on swipes to "Off".
private struct LightsWindowBody: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer
        let entities = session.entities.entities
        let hidden = session.settings.hiddenEntities
        let groups = ChipWindows.lightGroups(entities, rooms: session.rooms, roomOrder: session.settings.strings("roomOrder"),
                                             hidden: hidden)
        VStack(alignment: .leading, spacing: 18) {
            if groups.isEmpty {
                ChipWindowEmpty(icon: "lucide.lightbulb", title: l.t("home.chipmodals.lights.emptyTitle"),
                                text: l.t("home.chipmodals.lights.emptyDescription"))
            } else {
                ForEach(groups, id: \.key) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        ChipWindowGroupTitle(group.room?.name ?? l.t("home.chipmodals.lights.otherLabel"))
                        HPListGroup(separatorInset: 60) {
                            ForEach(group.ids, id: \.self) { id in
                                if let e = entities[id] { LightRow(entity: e, room: group.room?.name) }
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct LightRow: View {
    let entity: HAEntity
    /// The group's room: its name stands above and is left out of the light's (VoiceOver still says it).
    let room: String?
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer
        let isOn = entity.state == "on"
        let own = session.settings.ownName(entity.entityId)
        let name = own ?? ChipWindows.name(entity)
        let state: String? = isOn
            ? ChipWindows.brightnessPercent(entity).map { "\($0) %" } // like the tiles
            : l.t("home.chipmodals.lights.offState")
        // an own name stays as the user wrote it
        let short = own ?? room.map { RoomSections.stripRoomName(name, $0) } ?? name
        HPListRow(short, subtitle: state, icon: "lucide.lightbulb", tone: isOn ? .yellow : nil, minHeight: 56) {
            Toggle(l.t("home.chipmodals.lights.toggleAria", ["name": .text(name)]),
                   isOn: Binding(get: { isOn }, set: { _ in toggle(isOn) }))
                .hpSwitch(showsLabel: false)
        }
        .contentShape(Rectangle())
        // one label for the row, like the web (`rowAriaOn`/`rowAriaOff`); the switch keeps its value and action
        .accessibilityElement(children: .combine)
        .accessibilityLabel(l.t(isOn ? "home.chipmodals.lights.rowAriaOn" : "home.chipmodals.lights.rowAriaOff",
                                ["name": .text(name)]))
        // a tap on the row toggles (web `SwipeRow onTap`)
        .onTapGesture { toggle(isOn) }
        .chipSwipe(l.t("glas.swipe.off"), tone: .neutral, enabled: isOn) {
            session.run(entity.entityId, "light", "turn_off", feel: .tap)
        }
        .hpMenuRow()
        .entityMenu(entity.entityId)
    }

    private func toggle(_ isOn: Bool) {
        session.run(entity.entityId, "light", isOn ? "turn_off" : "turn_on", feel: .tap)
    }
}

/// Doors (door, garage door, opening) and windows, open ones first, then the ones without a connection, each with its
/// state; a group's count: "1 open", "1 not reachable", else 0 of how many.
private struct DoorsWindowBody: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer
        let entities = session.entities.entities
        let o = ChipWindows.openings(entities, hidden: session.settings.hiddenEntities)
        VStack(alignment: .leading, spacing: 10) {
            if o.isEmpty {
                ChipWindowEmpty(icon: "lucide.door-open", title: l.t("home.chipmodals.doors.emptyTitle"),
                                text: l.t("home.chipmodals.doors.emptyDescription"))
            } else {
                if !o.doors.isEmpty { group(l.t("home.chipmodals.doors.doorsLabel"), o.doors, entities, l) }
                if !o.windows.isEmpty { group(l.t("home.chipmodals.doors.windowsLabel"), o.windows, entities, l) }
            }
        }
    }

    private func group(_ title: String, _ ids: [String], _ entities: [String: HAEntity], _ l: Localizer) -> some View {
        let sum = Contacts.summary(ids.compactMap { entities[$0] })
        let tone = Contacts.tone(sum)
        let calm = "\(l.number(0, maxDecimals: 0))/\(l.number(Double(ids.count), maxDecimals: 0))"
        return VStack(alignment: .leading, spacing: 8) {
            ChipWindowGroupTitle(title) {
                Text(verbatim: Contacts.text(l, sum, openKey: "home.summaryChips.openCount", calm: calm))
                    .hpText(.subhead, weight: tone == .closed ? nil : .semibold)
                    .foregroundStyle(.glas(tone == .open ? .redInk : tone == .unavailable ? .warnInk : .label2))
                    .hpCounting(Contacts.text(l, sum, openKey: "home.summaryChips.openCount", calm: calm))
            }
            HPListGroup {
                ForEach(ids, id: \.self) { id in
                    if let e = entities[id] {
                        let (key, kind): (String, HPPillKind) = switch Contacts.status(e.state) {
                        case .open: ("home.chipmodals.doors.open", .danger)
                        case .unavailable: ("energy.battery.unavailable", .unavailable)
                        case .closed: ("home.chipmodals.doors.closed", .quiet)
                        }
                        HPListRow(session.settings.ownName(id) ?? ChipWindows.name(e), minHeight: 54) {
                            HPStatusPill(l.t(key), kind: kind)
                        }
                        .hpMenuRow()
                        .entityMenu(id)
                    }
                }
            }
            .hpRowsMove(ids)
        }
    }
}

/// Every visible lock, the ones not locked first (web `LocksModal` with `LocksList` in Glas): circle (locked green,
/// without a connection amber, otherwise red), name, room, state under the name, one button: "Unlock" while locked, else "Lock", disabled while
/// the lock moves, is jammed or unreachable. Unlocking always asks; locking asks only for a code. A lock that can be
/// locked swipes to "Lock". The question is a system alert: it closes on confirm, and a refused call
/// (wrong code) opens it again with an empty field (the web keeps its dialog open and shows a toast). Names sort in
/// the UI language (the web: the browser's language).
private struct LocksWindowBody: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @State private var request: LockRequest?

    var body: some View {
        let l = model.localizer
        let entities = session.entities.entities
        let ids = ChipWindows.locks(entities, hidden: session.settings.hiddenEntities,
                                    locale: Locale(identifier: l.locale.rawValue), ownName: session.settings.ownName)
        VStack(alignment: .leading, spacing: 10) {
            if ids.isEmpty {
                ChipWindowEmpty(icon: "lucide.lock", title: l.t("locks.emptyTitle"), text: l.t("locks.emptyDescription"))
            } else {
                HPListGroup(separatorInset: 66) {
                    ForEach(ids, id: \.self) { id in
                        if let e = entities[id] { LockRow(entity: e, request: $request) }
                    }
                }
                .hpRowsMove(ids)
            }
        }
        .lockRequests($request)
    }
}

/// A lock's row, in the locks window and on the security page (web `LocksList` in Glas, shared since stage 5).
struct LockRow: View {
    let entity: HAEntity
    @Binding var request: LockRequest?
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer
        let e = entity
        let locked = e.state == "locked"
        let busy = Locks.busy(e.state)
        let service: Locks.Service = locked ? .unlock : .lock
        let name = session.name(of: e)
        let room = ChipWindows.roomName(e.entityId, rooms: session.rooms)
        // without a connection nobody knows whether it is open: amber, the closed lock
        let gone = Locks.unreachable(e.state)
        let state = gone ? l.t("energy.battery.unavailable")
            : EntityDisplay.label(l, session.stateTranslations, domain: "lock", state: e.state)
        let ink: GlasColor = locked ? .greenInk : gone ? .warnInk : .redInk
        let soft: GlasColor = locked ? .greenSoft : gone ? .warnSoft : .redSoft
        let icon = locked || gone ? "lucide.lock" : "lucide.lock-open"
        return HStack(spacing: 12) {
            HPIcon(icon, size: 18, strokeWidth: 1.75)
                .hpSymbolFade(icon)
                .foregroundStyle(.glas(ink))
                .frame(width: 40, height: 40)
                .background(.glas(soft), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(name).hpText(.body, weight: .semibold).foregroundStyle(.glas(.label)).lineLimit(2)
                if let room {
                    Text(room).hpText(.footnote).foregroundStyle(.glas(.label2)).lineLimit(1)
                }
                Text(state).hpText(.footnote, weight: locked ? nil : .semibold)
                    .foregroundStyle(.glas(locked ? .label2 : ink))
                    .hpCounting(state)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button {
                request = LockRequest(service: service, entity: e)
            } label: {
                Text(l.t(locked ? "security.locks.unlock" : "security.locks.lock")).hpText(.subhead, weight: .semibold)
                    .foregroundStyle(.glas(.label))
                    .padding(.horizontal, 14)
                    .frame(minHeight: 40)
                    .background(.glas(.fill), in: Capsule())
                    .hpCounting(l.t(locked ? "security.locks.unlock" : "security.locks.lock"))
            }
            .buttonStyle(HPPressButtonStyle())
            .disabled(busy)
            .opacity(busy ? 0.4 : 1)
            .accessibilityLabel(Text(verbatim: "\(l.t(locked ? "security.locks.unlock" : "security.locks.lock")), \(name)"))
        }
        .hpStateFade(e.state)
        .padding(.vertical, 12)
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .chipSwipe(l.t("security.locks.lock"), tone: .ok, enabled: !locked && !busy) {
            request = LockRequest(service: .lock, entity: e)
        }
        .hpMenuRow()
        .entityMenu(e.entityId)
    }
}

/// Every visible garage door and gate, open ones first (web `GarageModal` with `GarageList` in Glas): circle with the
/// door's status icon (closed green, open or moving red, unreachable amber), name, room, the state in its colour on
/// the right, then a row of buttons: Stop (only while it moves and when it can), Close, Open. Closing runs at once,
/// opening always asks; only a door that can act right now gets the call. A door that can close swipes to "Close". A
/// refused opening asks again (the web keeps its dialog open); every refusal shows its notice (`doorRequests`).
private struct GarageWindowBody: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @State private var request: DoorRequest?

    var body: some View {
        let l = model.localizer
        let entities = session.entities.entities
        let ids = ChipWindows.garages(entities, hidden: session.settings.hiddenEntities,
                                      locale: Locale(identifier: l.locale.rawValue), ownName: session.settings.ownName)
        VStack(alignment: .leading, spacing: 10) {
            if ids.isEmpty {
                ChipWindowEmpty(icon: "mdi.mdiGarage", title: l.t("garage.emptyTitle"), text: l.t("garage.emptyDescription"))
            } else {
                HPListGroup(separatorInset: 66) {
                    ForEach(ids, id: \.self) { id in
                        if let e = entities[id] { GarageRow(entity: e, request: $request) }
                    }
                }
            }
        }
        .doorRequests($request)
    }
}

/// A garage door's row, in the garage window and on the security page (web `GarageList` in Glas).
struct GarageRow: View {
    let entity: HAEntity
    @Binding var request: DoorRequest?
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer
        let e = entity
        let status = Garage.status(e.state)
        let (soft, ink): (AnyShapeStyle, AnyShapeStyle) = switch status {
        case .closed: (AnyShapeStyle(.glas(.greenSoft)), AnyShapeStyle(.glas(.greenInk)))
        case .unavailable: (AnyShapeStyle(.glas(.warnSoft)), AnyShapeStyle(.glas(.warnInk)))
        case .open, .moving: (AnyShapeStyle(.glas(.redSoft)), AnyShapeStyle(.glas(.redInk)))
        }
        let name = session.name(of: e)
        let room = ChipWindows.roomName(e.entityId, rooms: session.rooms)
        let state = EntityDisplay.label(l, session.stateTranslations, domain: "cover", state: e.state,
                                        deviceClass: e.attributes["device_class"]?.string)
        return VStack(spacing: 10) {
            HStack(spacing: 12) {
                HPIcon(ChipWindows.appIcon(mdi: Garage.mdiIcon(e)), size: 18, strokeWidth: 1.75)
                    .hpSymbolFade(ChipWindows.appIcon(mdi: Garage.mdiIcon(e)))
                    .foregroundStyle(ink)
                    .frame(width: 40, height: 40)
                    .background(soft, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(name).hpText(.body, weight: .semibold).foregroundStyle(.glas(.label)).lineLimit(2)
                    if let room {
                        Text(room).hpText(.footnote).foregroundStyle(.glas(.label2)).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(state).hpText(.subhead, weight: .semibold).foregroundStyle(ink).hpCounting(state)
            }
            .hpStateFade(status)
            .accessibilityElement(children: .combine)
            DoorButtons(door: e, request: $request)
        }
        .padding(.vertical, 12)
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .chipSwipe(l.t("garage.close"), tone: .ok, enabled: Garage.canAct(e, .close)) {
            request = DoorRequest(action: .close, entity: e)
        }
        .hpMenuRow()
        .entityMenu(e.entityId)
    }
}

/// Every visible person (web `PeopleModal` in Glas): avatar 40 with the initial (accent at home), a zone dot on its
/// edge (green at home), name, zone (green at home), and how long ago it changed. The photo (`entity_picture`) is not
/// shown yet: it needs the Home Assistant address, which the session does not hand out.
private struct PeopleWindowBody: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer
        let entities = session.entities.entities
        let ids = ChipWindows.people(entities, hidden: session.settings.hiddenEntities)
        if ids.isEmpty {
            ChipWindowEmpty(icon: "lucide.users", title: l.t("home.chipmodals.people.emptyTitle"),
                            text: l.t("home.chipmodals.people.emptyDescription"))
        } else {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                let now = max(context.date, Date.now)
                HPListGroup(separatorInset: 66) {
                    ForEach(ids, id: \.self) { id in
                        if let e = entities[id] { PersonRow(entity: e, now: now) }
                    }
                }
                .hpRowsMove(ids)
            }
        }
    }
}

/// A person's row, in the people window and on the security page (web `PeopleModal`, `PeopleList`).
struct PersonRow: View {
    let entity: HAEntity
    let now: Date
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer
        let e = entity
        let home = e.state == "home"
        let name = session.settings.ownName(e.entityId) ?? ChipWindows.name(e)
        let time = ChipWindows.relativeTime(l, since: e.lastChanged, now: now)
        return HStack(spacing: 12) {
            Text(ChipWindows.initial(name)).hpText(.headline)
                .foregroundStyle(home ? AnyShapeStyle(.accentPart(.accentInk)) : AnyShapeStyle(.glas(.label2)))
                .frame(width: 40, height: 40)
                .background(home ? AnyShapeStyle(.accentPart(.accentSoft)) : AnyShapeStyle(.glas(.fill)), in: Circle())
                .overlay(alignment: .bottomTrailing) {
                    Circle().fill(home ? AnyShapeStyle(.glas(.green)) : AnyShapeStyle(.glas(.label3)))
                        .frame(width: 12, height: 12)
                        .overlay(Circle().stroke(.glas(.group), lineWidth: 2))
                        .offset(x: 2, y: 2)
                }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(name).hpText(.body, weight: .semibold).foregroundStyle(.glas(.label)).lineLimit(1)
                Text(ChipWindows.zoneText(l, state: e.state)).hpText(.subhead, weight: home ? .semibold : nil)
                    .foregroundStyle(home ? AnyShapeStyle(.glas(.greenInk)) : AnyShapeStyle(.glas(.label2)))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(time).hpText(.footnote).foregroundStyle(.glas(.label2))
                .accessibilityLabel(Text(verbatim: l.t("home.chipmodals.people.lastChangedAria", ["time": .text(time)])))
        }
        .hpStateFade(home)
        .frame(minHeight: 62)
        .padding(.leading, 14)
        .padding(.trailing, 16)
        .accessibilityElement(children: .combine)
        .hpMenuRow()
        .entityMenu(e.entityId)
    }
}
