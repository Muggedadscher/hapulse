import SwiftUI
import HAPulseKit
import HAPulseUI
import SentinelKit

extension HomeSession {
    /// What the chips count. A speaker that Home Assistant knows twice plays once, as in its window.
    var chipCounts: ChipCounts {
        var c = ChipCounts.count(visibleEntities, poolPump: SummaryChips.poolPump, poolRequired: SummaryChips.poolRequired)
        if c.mediaPlaying > 1 { c.mediaPlaying = musicSpeakers().count { !$0.hidden && $0.isPlaying } }
        return c
    }
}

/// The summary chips at the top of the overview (web `SummaryChips` in Glas, there on every page; the app shows them
/// only on the overview, as Apple Home shows its status; the window opens from `AppShell`): the user's chips in the
/// user's order, each with its name and below it how it stands; the circle's colour tells the kind (lights yellow, media blue, pool
/// teal, armed alarm green), a warning or danger also the weight. A tap opens the chip's window.
///
/// While the overview is edited all chips in rows instead of one that scrolls, the hidden ones faded: each with an eye and
/// dragged to its place (web `SummaryChipsBar`). The last one shown cannot be hidden: no chip at all would mean "all".
struct SummaryChipsRow: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav

    var body: some View {
        let l = model.localizer
        let c = session.chipCounts
        let order = session.settings.customization["entityOrder"]?[SummaryChips.orderKey]?.array?.compactMap(\.string)
        let editing = nav.overviewEditing
        let chips = SummaryChips.visible(c, homeChips: session.settings.strings("homeChips"), order: order, editing: editing)
        Group {
            if editing { edited(chips, c, l) } else { row(chips, c, l) }
        }
        .transition(.opacity)
    }

    private func row(_ chips: [SummaryChips.Chip], _ c: ChipCounts, _ l: Localizer) -> some View {
        // the climate stands behind the lights, without them at the end
        let climateAfter = chips.contains(.lights) ? SummaryChips.Chip.lights : chips.last
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(chips, id: \.self) { chip in
                    let look = Self.look(chip, c, l, session.stateTranslations)
                    let lines = words(chip, look.text, c, l)
                    HPSummaryChip(icon: look.icon, title: lines.title, value: lines.value, state: Self.circle(chip, look.state),
                                  action: { nav.show(chip, from: "chip.\(chip.rawValue)") })
                        .hpWindowSource("chip.\(chip.rawValue)")
                        .modifier(LightsChipMenu(on: chip == .lights && c.lightsOn > 0))
                        .accessibilityIdentifier("hp.chip.\(chip.rawValue)")
                    if chip == climateAfter { ClimateChip() }
                }
            }
            .hpRowsMove(chips)
        }
        .scrollClipDisabled()
    }

    /// Someone at home is no state worth a colour (the draft's grey circle).
    private static func circle(_ chip: SummaryChips.Chip, _ state: HPChipState) -> HPChipState {
        chip == .people ? .normal : state
    }

    /// The chip's two lines: what it is and how it stands. `text`: the one line of the chip's window (`look`).
    private func words(_ chip: SummaryChips.Chip, _ text: String, _ c: ChipCounts, _ l: Localizer) -> (title: String, value: String) {
        switch chip {
        case .people:
            guard !c.peopleHome.isEmpty else { return (l.t("home.chipmodals.people.title"), text) }
            let names = c.peopleHome.map { e in
                let name = session.settings.ownName(e.entityId) ?? e.friendlyName ?? String(e.entityId.dropFirst("person.".count))
                return Greeting.first(name) ?? name
            }
            return (l.t("home.chipmodals.people.homeLabel"), HintsCard.nameList(names, l))
        case .lights: return (l.t("home.chipmodals.lights.title"), text)
        case .doors:
            let calm = c.openDoorWindow == 0 && c.unreachableDoorWindow == 0
            return (l.t("home.chipmodals.doors.title"), calm ? l.t("glas.chips.doorsShut") : text)
        case .alarm: return (l.t("home.chipmodals.alarm.title"), text)
        case .media: return (l.t("nav.music"), text)
        case .pool: return (l.t("pool.title"), l.t(c.poolRunning ? "home.summaryChips.poolRunning" : "pool.pump.idle"))
        case .garage:
            let calm = c.garages.open == 0 && c.garages.unavailable == 0
            return (l.t("garage.chip"), calm ? l.t("glas.tafel.garageClosed") : text)
        case .locks: return (l.t("security.locks.title"), text)
        }
    }

    private func edited(_ chips: [SummaryChips.Chip], _ c: ChipCounts, _ l: Localizer) -> some View {
        let shown = SummaryChips.enabled(session.settings.strings("homeChips"))
        let ids = chips.map(\.rawValue)
        return HPFlow(spacing: 10) {
            ForEach(ids, id: \.self) { id in
                if let chip = SummaryChips.Chip(rawValue: id), let i = ids.firstIndex(of: id) {
                    let look = Self.look(chip, c, l, session.stateTranslations)
                    let hidden = !shown.contains(id)
                    let last = shown == [id]
                    // what it counts, not its count
                    let name = l.t(chip == .alarm ? "home.chipmodals.alarm.title" : chip.windowTitleKey)
                    let lines = words(chip, look.text, c, l)
                    HPSummaryChip(icon: look.icon, title: lines.title, value: lines.value, state: Self.circle(chip, look.state),
                                  dimmed: hidden, accessory: AnyView(
                        EditEye(hidden: hidden, label: l.t(hidden ? "editBadge.show" : "editBadge.hide", ["label": .text(name)]), place: .chip) {
                            save(.showChip(chip, hidden))
                        }
                        .disabled(last)
                        .opacity(last ? 0.35 : 1)
                        .editSteps(name, l, back: i == 0 ? nil : { move(chip, before: chips[i - 1], chips) },
                                   forward: i == ids.count - 1 ? nil : { move(chip, before: i + 2 < chips.count ? chips[i + 2] : nil, chips) })
                        .accessibilityIdentifier("hp.chip.\(id).eye")))
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("hp.chip.\(id)")
                }
            }
            .reorderable()
        }
        .dragReorder(true) { id, before in
            if let chip = SummaryChips.Chip(rawValue: id) { move(chip, before: before.flatMap(SummaryChips.Chip.init(rawValue:)), chips) }
        }
    }

    private func save(_ step: LayoutEdit) {
        HPMotion.run(.snappy) { _ = session.updateLayout(step) }
    }

    private func move(_ chip: SummaryChips.Chip, before: SummaryChips.Chip?, _ chips: [SummaryChips.Chip]) {
        save(.moveChip(chip, before: before, shown: chips))
    }

    /// Icon, words (`chipLabels`) and state of one chip.
    static func look(_ chip: SummaryChips.Chip, _ c: ChipCounts, _ l: Localizer,
                     _ res: EntityDisplay.StateTranslations) -> (icon: String, text: String, state: HPChipState) {
        func count(_ key: String, _ n: Int) -> String { l.t(key, ["count": .number(Double(n))]) }
        switch chip {
        case .people:
            let n = c.peopleHome.count
            return ("lucide.users", n > 0 ? count("home.summaryChips.peopleCount", n) : l.t("home.summaryChips.nobodyHome"),
                    n > 0 ? .active(.accent) : .normal)
        case .lights:
            return ("lucide.lightbulb", c.lightsOn > 0 ? count("home.summaryChips.lightsCount", c.lightsOn) : l.t("home.summaryChips.allOff"),
                    c.lightsOn > 0 ? .active(.yellow) : .normal)
        case .doors:
            let s = Contacts.Summary(open: c.openDoorWindow, unavailable: c.unreachableDoorWindow)
            return ("lucide.door-open", Contacts.text(l, s, openKey: "home.summaryChips.openCount", calm: l.t("home.summaryChips.doorsClosed")),
                    Contacts.tone(s) == .closed ? .normal : .alert)
        case .alarm:
            let state = c.alarm?.state ?? ""
            let text = state.isEmpty ? l.t("home.summaryChips.unknown") : EntityDisplay.label(l, res, domain: "alarm_control_panel", state: state)
            let look: HPChipState = switch SummaryChips.alarmTone(c.alarm?.state) {
            case .none: .normal
            case .armed: .active(.green)
            case .triggered: .danger
            case .other: .alert
            }
            return ("lucide.shield-alert", text, look)
        case .media:
            return ("lucide.music-2", c.mediaPlaying > 0 ? count("home.summaryChips.mediaCount", c.mediaPlaying) : l.t("home.summaryChips.nothingPlaying"),
                    c.mediaPlaying > 0 ? .active(.blue) : .normal)
        case .pool:
            return ("lucide.waves", l.t(c.poolRunning ? "home.summaryChips.poolRunning" : "home.summaryChips.poolIdle"),
                    c.poolRunning ? .active(.teal) : .normal)
        case .garage:
            let g = c.garages
            if g.open > 0 { return ("mdi.mdiGarageOpen", count("garage.openCount", g.open), .danger) }
            if g.unavailable > 0 { return ("mdi.mdiGarageAlert", count("garage.unavailableCount", g.unavailable), .alert) }
            return ("mdi.mdiGarage", count("home.summaryChips.garageClosed", max(g.total, 1)), .normal)
        case .locks:
            let s = c.locks
            if s.open > 0 { return ("lucide.lock-open", count("home.security.unlockedCount", s.open), .danger) }
            if s.problem > 0 { return ("lucide.lock", Locks.problemText(l, s), .alert) }
            return ("lucide.lock", l.t("home.summaryChips.locksAllLocked"), .normal)
        }
    }
}

/// The climate's chip (only in the app, as in Apple Home): from the coldest to the warmest room with a thermostat, orange
/// while one heats, blue while one cools; a tap opens the climate window. The web's list of chips does not know it, so it
/// is neither moved nor hidden while editing. Without a room temperature there is none.
private struct ClimateChip: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav

    var body: some View {
        let l = model.localizer
        let sources = session.settings.customization["roomTemperatureSource"]
        let rooms = ClimateRoom.list(RoomsOverview.rooms(session), source: { sources?[$0]?.string }) { session.entities[$0] }
        if let span = ClimateSpan(rooms) {
            HPSummaryChip(icon: "lucide.thermometer", title: l.t("home.climate.title"), value: span.text(l),
                          state: span.heating ? .active(.orange) : span.cooling ? .active(.blue) : .normal) { nav.show(.climate, from: "chip.climate") }
                .hpWindowSource("chip.climate")
                .accessibilityIdentifier("hp.chip.climate")
        }
    }
}

/// The overview's "Notices" (web `HintsCard` with `useHints`): only what deviates from normal, critical first. Shown
/// only while there is a hint. Recomputed every minute too, so a door counts once it is open long enough and a bin's
/// "today"/"tomorrow" moves at midnight without an entity update.
/// The hints of the overview, recomputed by the page's minute timeline (waste "today/tomorrow" and so on).
enum HintsSection {
    @MainActor static func hints(_ session: HomeSession, _ l: Localizer, now: Date, cameras: [SentinelCamera],
                                 doorbellMissed: (rings: [Int64], entityIds: [String])? = nil,
                                 twoFactorMissing: Bool = false) -> [Hints.Hint] {
        let locale = Locale(identifier: l.locale.rawValue)
        let list = session.visibleSorted
        let waste = Waste.bins(list, now: now, locale: locale)
        return Hints.collect(list, now: now, waste: waste, camerasNotRecording: SentinelRooms.notRecording(cameras).count,
                             heatingMissing: session.heatingMissing, doorbellMissed: doorbellMissed,
                             doorControllers: session.doorControllers, doorGuestsExpired: session.expiredDoorGuests(now: now),
                             twoFactorMissing: twoFactorMissing, locale: locale).hints
    }
}

/// The lights chip's second action: all lights off (the window's button), while one is on.
private struct LightsChipMenu: ViewModifier {
    let on: Bool
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    func body(content: Content) -> some View {
        if on {
            content.contextMenu {
                MenuEntry(model.localizer.t("home.chipmodals.lights.turnAllOff"), "lightbulb.slash") { session.allLightsOff() }
            }
        } else {
            content
        }
    }
}

/// A hint about one entity has that entity's menu.
private struct HintMenu: ViewModifier {
    let hint: Hints.Hint

    func body(content: Content) -> some View {
        if hint.entityIds.count == 1, let id = hint.entityIds.first {
            content.entityMenu(id, source: "hint.\(hint.id)")
        } else {
            content
        }
    }
}

struct HintsCard: View {
    let hints: [Hints.Hint]
    /// Opens a bin's window; the page keeps it, so it outlives the card.
    let onOpenBin: (OpenBin) -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(DoorbellModel.self) private var doorbell
    @Environment(SentinelOverviewStore.self) private var sentinel
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// who rang last, for the notice about it; the bell until it is there and when there is none
    @State private var visitor: (ring: String, image: UIImage)?

    var body: some View {
        let l = model.localizer
        let ring = lastRing(l)
        VStack(alignment: .leading, spacing: 6) {
            HPCardHead(l.t("hints.title"), icon: "lucide.bell")
            if sizeClass == .compact || typeSize.isAccessibilitySize {
                HPListGroup(separatorInset: 60) { ForEach(hints) { row($0, l) } }
            } else {
                // the iPad (web from 900 px: a row of capsules): side by side, each on a surface of its own
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 290), spacing: 10)], spacing: 10) {
                    ForEach(hints) { h in
                        row(h, l)
                            .background(.glas(.group), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }
                }
            }
        }
        .hpAnimation(HPMotion.smooth, value: visitor?.ring)
        .task(id: ring?.id) {
            guard let ring else { return visitor = nil }
            guard ring.id != visitor?.ring else { return }
            let image = await RingThumb.load(ring.client, ring.camera, ring.at)
            if !Task.isCancelled { visitor = image.map { (ring.id, $0) } }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.hints")
    }

    /// The last missed ring and the camera that saw it.
    private func lastRing(_ l: Localizer) -> (id: String, client: SentinelClient, camera: String, at: Int64)? {
        guard let at = hints.first(where: { $0.kind == .doorbellMissed })?.lastAt, let client = doorbell.sentinel(session) else { return nil }
        let doors = doorbell.doorbells(session, locale: Locale(identifier: l.locale.rawValue))
        guard let camera = doors.first(where: { doorbell.state.rings[$0.id]?.contains(at) == true })?.cameraId else { return nil }
        return ("\(camera)|\(at)", client, camera, at)
    }

    private func row(_ h: Hints.Hint, _ l: Localizer) -> some View {
        let words = text(h, l)
        let picture = h.kind == .doorbellMissed ? visitor.map { Image(uiImage: $0.image) } : nil
        return Button {
            act(h)
        } label: {
            HPListRow(words.title, subtitle: words.sub.isEmpty ? nil : words.sub, icon: Self.icon(h.kind),
                      tone: Self.tone(h.severity), minHeight: 60, picture: picture) {
                HPIcon("lucide.chevron-right", size: 16, strokeWidth: 2).foregroundStyle(.glas(.label3))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hpPointer(.row)
        .hpMenuRow()
        .modifier(HintSource(hint: h))
        .modifier(HintMenu(hint: h))
        .accessibilityIdentifier("hp.hint.\(h.kind.rawValue)")
    }

    static func icon(_ kind: Hints.Kind) -> String {
        switch kind {
        case .alarmTriggered, .alarmPending: "lucide.shield-alert"
        case .leak: "lucide.droplets"
        case .smoke: "lucide.flame"
        case .garageOpen: "mdi.mdiGarageOpen"
        case .garageFault: "mdi.mdiGarageAlert"
        case .lockOpen: "lucide.lock-open"
        case .lockFault: "lucide.lock"
        case .windowOpen: "lucide.grid-2x2"
        case .doorOpen: "lucide.door-open"
        case .cameraNotRecording: "lucide.cctv"
        case .heatingMissing: "lucide.calendar-clock"
        case .doorbellMissed: "lucide.bell-ring"
        case .twoFactor: "lucide.shield-check"
        case .doorControllerOffline: "lucide.wifi-off"
        case .doorFingerLockout: "lucide.fingerprint-pattern"
        case .doorGuestExpired: "lucide.users"
        case .wasteSoon: "lucide.trash-2"
        }
    }

    static func tone(_ severity: Hints.Severity) -> HPTone {
        switch severity {
        case .critical: .red
        case .warning: .orange
        case .info: .blue
        }
    }

    /// "Zuletzt 10:08" today, "Zuletzt Mo., 21. Dez., 10:08" before (web `ringWhen`).
    static func ringWhen(_ ms: Int64, _ l: Localizer, now: Date = .now) -> String {
        let date = Date(timeIntervalSince1970: Double(ms) / 1000)
        let locale = Locale(identifier: l.locale.rawValue)
        let style = Calendar.current.isDate(date, inSameDayAs: now)
            ? Date.FormatStyle(locale: locale).hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits)
            : Date.FormatStyle(locale: locale).weekday(.abbreviated).day().month(.abbreviated).hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits)
        return l.t("doorbell.hintLast", ["time": .text(date.formatted(style))])
    }

    /// At most three names, then "+N" (`nameList`).
    static func nameList(_ names: [String], _ l: Localizer) -> String {
        var seen = Set<String>()
        let unique = names.filter { !$0.isEmpty && seen.insert($0).inserted }
        if unique.count <= 3 { return unique.joined(separator: ", ") }
        return unique.prefix(3).joined(separator: ", ") + " " + l.t("hints.more", ["n": .number(Double(unique.count - 3))])
    }

    /// The bin's date, "Fri, 21 Nov" (`formatWasteDate`: weekday, day, month; the year only when it is not this year).
    static func wasteDate(_ iso: String, locale: Locale, now: Date = .now) -> String {
        let parts = iso.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return iso }
        var style = Date.FormatStyle(locale: locale).weekday(.abbreviated).day().month(.abbreviated)
        if parts[0] != Calendar.current.component(.year, from: now) { style = style.year() }
        return date.formatted(style)
    }

    private func text(_ h: Hints.Hint, _ l: Localizer) -> (title: String, sub: String) {
        var roomOf: [String: String] = [:]
        for room in session.rooms {
            for id in room.entityIds { roomOf[id] = room.name }
        }
        func name(_ id: String) -> String { session.settings.ownName(id) ?? session.entities[id]?.friendlyName ?? String(id.split(separator: ".").last ?? Substring(id)) }
        let places = Self.nameList(h.entityIds.map { roomOf[$0] ?? name($0) }, l)
        let names = Self.nameList(h.entityIds.map(name), l)
        func count(_ key: String) -> String { l.t(key, ["count": .number(Double(h.count))]) }
        switch h.kind {
        case .alarmTriggered, .alarmPending:
            let id = h.entityIds.first ?? ""
            let state = EntityDisplay.label(l, session.stateTranslations, domain: "alarm_control_panel", state: session.entities[id]?.state ?? "")
            return (l.t("hints.alarm", ["state": .text(state)]), name(id))
        case .leak: return (l.t("hints.leak"), places)
        case .smoke: return (l.t("hints.smoke"), places)
        case .garageOpen: return (count("hints.garageOpen"), l.t("hints.tapToClose"))
        case .garageFault: return (count("hints.garageFault"), names)
        case .lockOpen: return (count("hints.lockOpen"), l.t("hints.tapToLock"))
        case .lockFault: // a fault only when one is jammed
            let gone = h.entityIds.allSatisfy { Locks.unreachable(session.entities[$0]?.state ?? "unknown") }
            return (count(gone ? "hints.lockUnreachable" : "hints.lockFault"), names)
        case .windowOpen: return (count("hints.windowOpen"), places)
        case .doorOpen: return (count("hints.doorOpen"), places)
        case .cameraNotRecording: return (count("hints.cameraNotRecording"), Self.nameList(SentinelRooms.notRecording(sentinel.cameras).map(\.name), l))
        case .heatingMissing: return (l.t("hints.heatingMissing"), h.room?.name ?? places)
        case .doorbellMissed:
            // the web names the first doorbell by its own name (`useDoorbellNameOf`), then when it last rang
            let door = doorbell.doorbells(session, locale: Locale(identifier: l.locale.rawValue))
                .first { $0.entityId == h.entityIds.first }?.name
            let when = h.lastAt.map { Self.ringWhen($0, l) }
            return (count("doorbell.hintMissed"), [door, when].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
        case .twoFactor: return (l.t("twoFactor.setUp"), l.t("twoFactor.hintSub"))
        case .doorControllerOffline: return (l.t("hints.doorOffline"), names)
        case .doorFingerLockout: return (l.t("hints.doorLockout"), l.t("hints.doorLockoutSub"))
        case .doorGuestExpired: return (count("hints.doorGuestExpired"), Self.nameList(h.names ?? [], l))
        case .wasteSoon:
            let bin = h.bin
            let title = l.t(bin?.daysTo == 0 ? "hints.wasteToday" : "hints.wasteTomorrow", ["name": .text(bin?.name ?? "")])
            return (title, bin?.nextDate.map { Self.wasteDate($0, locale: Locale(identifier: l.locale.rawValue)) } ?? "")
        }
    }

    /// What a hint opens, as in the web: the garage, locks or doors window, the bin, the room without a heating plan;
    /// a sensor's detail.
    private func act(_ h: Hints.Hint) {
        switch h.kind {
        case .garageOpen, .garageFault: nav.show(.garage, from: "hint.\(h.id)")
        case .lockOpen, .lockFault: nav.show(.locks, from: "hint.\(h.id)")
        case .windowOpen, .doorOpen: nav.show(.doors, from: "hint.\(h.id)")
        case .wasteSoon:
            if let bin = h.bin { onOpenBin(OpenBin(bin: bin, source: "hint.\(h.id)")) }
        case .cameraNotRecording:
            nav.open(.nvr, compact: sizeClass == .compact, more: session.nav.more)
        case .heatingMissing:
            if let room = h.room { nav.openRoom(room.areaId) }
        case .doorbellMissed:
            doorbell.state.historyOpen = true
        case .twoFactor: nav.twoFactor = .setup
        case .doorControllerOffline, .doorFingerLockout, .doorGuestExpired: nav.openDoor()
        case .alarmTriggered, .alarmPending: nav.show(.alarm, from: "hint.\(h.id)")
        case .leak, .smoke:
            if let id = h.entityIds.first { nav.showDetail(id, from: "hint.\(h.id)") }
        }
    }
}

/// Where a hint's window grows from: a chip's window belongs to the frame, a bin's and a sensor's to the page.
private struct HintSource: ViewModifier {
    let hint: Hints.Hint

    func body(content: Content) -> some View {
        switch hint.kind {
        case .garageOpen, .garageFault, .lockOpen, .lockFault, .windowOpen, .doorOpen, .alarmTriggered, .alarmPending:
            content.hpWindowSource("hint.\(hint.id)")
        default: content.hpZoomSource("hint.\(hint.id)")
        }
    }
}

/// The overview's favourite scenes (web `ScenesCard` in Glas): two columns of scene tiles, "Active" while the scene
/// still holds (`ActiveScenes`), otherwise how many devices it sets; "All scenes" opens the scenes page. Without
/// favourite scenes it is not shown, like the web in Glas; a scene is pinned in its context menu. The web keeps Home
/// Assistant's order of the entities; the app has none and sorts by entity id.
struct ScenesCard: View {
    let scenes: [HAEntity]
    @Environment(\.hpCardTall) private var tall
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(\.horizontalSizeClass) private var sizeClass

    @MainActor
    static func scenes(_ session: HomeSession) -> [HAEntity] {
        Set(session.settings.favorites).filter { $0.hasPrefix("scene.") }.sorted().compactMap { session.entities[$0] }
    }

    var body: some View {
        let l = model.localizer
        TimelineView(.everyMinute) { context in
            let active = ActiveScenes.ids(scenes, states: { session.entities[$0] }, now: max(context.date, Date.now))
            VStack(alignment: .leading, spacing: 6) {
                HPCardHead(l.t("home.scenes.title"), icon: "lucide.sparkles", link: l.t("home.scenes.allScenes")) {
                    nav.open(.scenes, compact: sizeClass == .compact, more: session.nav.more)
                }
                if scenes.count <= 4 || tall {
                    HPTileGrid {
                        ForEach(Array(scenes.enumerated()), id: \.element.entityId) { i, scene in
                            SceneTileCell(scene: scene, index: i, isActive: active.contains(scene.entityId))
                        }
                    }
                    .hpCapped()
                } else {
                    // more than four: two rows that scroll sideways, filled column by column, a column half as wide
                    // as the card (web `.scenes-card__scroll-track`); in size L all at once
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 10) {
                            ForEach(Array(stride(from: 0, to: scenes.count, by: 2)), id: \.self) { start in
                                VStack(spacing: 10) {
                                    ForEach(start..<min(start + 2, scenes.count), id: \.self) { i in
                                        SceneTileCell(scene: scenes[i], index: i, isActive: active.contains(scenes[i].entityId))
                                    }
                                }
                                .containerRelativeFrame(.horizontal, count: 2, spacing: 10)
                            }
                        }
                    }
                    .scrollClipDisabled()
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hp.scenes")
        }
    }
}

extension HPSceneTone {
    /// The colour of a scene by its name, the plain sparkles by its position in the list.
    init(name: String, index: Int) { self = HPSceneTone(rawValue: SceneLook.tone(name, index: index)) ?? .yellow }
}

/// One scene tile: runs the scene; the subtitle says "Active", how many devices it sets (`members`) or that Home
/// Assistant cannot reach it.
struct SceneTileCell: View {
    let scene: HAEntity
    let index: Int
    var isActive = false
    /// The room page shows only the name (web room page), the overview also the subtitle.
    var name: String? = nil
    var showsSubtitle = true
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav

    var body: some View {
        let l = model.localizer
        // the icon and its colour follow the scene, not the name the user gave it
        let look = SceneLook.name(scene)
        let shown = name ?? session.settings.ownName(scene.entityId) ?? look
        let zoomID = "scene.\(scene.entityId)"
        let members = ActiveScenes.members(scene).count
        let available = scene.state != "unavailable"
        let subtitle: String? = !available ? l.t("entityState.unavailable") : !showsSubtitle ? nil
            : members > 0 ? l.t("home.scenes.members", ["count": .number(Double(members))]) : nil
        HPSceneTile(icon: "lucide.\(SceneLook.icon(look))", name: shown, subtitle: subtitle,
                    activeText: showsSubtitle ? l.t("home.scenes.active") : nil, tone: HPSceneTone(name: look, index: index),
                    isActive: isActive && available, isAvailable: available,
                    // the room page words it as the web's room page does
                    label: l.t(showsSubtitle ? "home.scenes.activateAria" : "room.scene.activate", ["name": .text(shown)])) {
            session.run(scene.entityId, "scene", "turn_on", feel: .success)
        }
        .hpZoomSource(zoomID)
        // hiding takes a scene off its room's page only (as on the web), so it is offered there
        .entityMenu(scene.entityId, source: zoomID, hides: !showsSubtitle)
    }
}

/// The overview's favourites (web `DevicesCard`): the starred devices, the ones that are off too, so a tap turns them on
/// again (the web lists only what is on). Without favourites the section is not shown, like in the web.
struct FavoritesSection: View {
    let devices: [ShellDevice]
    @Environment(AppModel.self) private var model

    /// What the web's card takes (`DEVICE_DOMAINS`), in the order the user starred them; nothing unreachable.
    @MainActor
    static func devices(_ session: HomeSession) -> [ShellDevice] {
        session.settings.favorites.compactMap { id in
            guard ShellDevice.favorable.contains(Rooms.domainOf(id)), let d = session.device(id), d.state != "unavailable" else { return nil }
            return d
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HPCardHead(model.localizer.t("home.favorites.title"), icon: "lucide.star")
            HPTileGrid {
                ForEach(devices) { DeviceTileCell(device: $0, name: $0.fullName, place: "favorites") }
            }
            .hpCapped()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.favorites")
    }
}

/// The overview's rooms as in Apple Home: per room a heading that opens the room (its symbol, an open window or door,
/// the climate: what the web's `GlasRoomTile` says) and the room's switchable devices; last, without a link, the
/// devices without a room.
struct RoomsOverview: View {
    struct Shown: Equatable {
        let rooms: [Room]
        let devices: [ShellDevice]
    }

    let rooms: [Room]
    let devices: [ShellDevice]
    @Environment(AppModel.self) private var model

    /// The rooms with devices in the stored order (`roomsWithDevices`; hidden rooms stay, like the web's overview).
    @MainActor
    static func rooms(_ session: HomeSession) -> [Room] {
        let withDevices = session.rooms.filter { !$0.domains.isEmpty }
        return RoomSections.applyStoredOrder(withDevices.map(\.id), session.settings.strings("roomOrder"))
            .compactMap { id in withDevices.first { $0.id == id } }
    }

    var body: some View {
        let l = model.localizer
        let byRoom = Dictionary(grouping: devices, by: \.roomId)
        // not lazy: with a lazy stack the iPad's accessibility tree, which VoiceOver reads too, once held only the first
        // room although all were drawn (24.12.2026, UI tests); a house has few rooms, and the edit grid measures its cards
        VStack(alignment: .leading, spacing: 20) { list(byRoom, l) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.rooms")
    }

    @ViewBuilder
    private func list(_ byRoom: [String?: [ShellDevice]], _ l: Localizer) -> some View {
        ForEach(rooms) { room in
            VStack(alignment: .leading, spacing: 6) {
                RoomsOverviewHead(room: room)
                if let list = byRoom[room.id] { grid(list) }
            }
        }
        if let rest = byRoom[nil] {
            VStack(alignment: .leading, spacing: 6) {
                HPCardHead(l.t("room.section.label.misc"))
                grid(rest)
            }
        }
    }

    private func grid(_ list: [ShellDevice]) -> some View {
        HPTileGrid {
            ForEach(list) { DeviceTileCell(device: $0, name: $0.shortName, place: "room") }
        }
    }
}

/// A room's heading. It reads the room's entities itself, so a new temperature draws this line, not all rooms.
private struct RoomsOverviewHead: View {
    let room: Room
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav

    var body: some View {
        let look = RoomTileLook(room, session: session)
        let lines = look.lines(model.localizer, name: room.name)
        HPRoomHead(name: room.name, icon: "lucide.\(look.iconName)", status: lines.isStatus ? lines.line2 : nil,
                   // without a climate line 1 counts the devices, which stand right below
                   climate: look.temperature != nil || look.humidity != nil ? lines.line1 : nil,
                   tone: look.tone.map(\.cardTone), label: lines.accessibilityLabel) {
            // back from the room leads to the overview again (like the web and Apple Home)
            nav.openRoom(room.id)
        }
        .hpZoomSource(zoomRoom(room.id))
        .roomMenu(room) { nav.openRoom(room.id) }
        .accessibilityIdentifier("hp.roomhead.\(room.id)")
    }
}
