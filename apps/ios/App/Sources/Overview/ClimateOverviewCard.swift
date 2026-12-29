import SwiftUI
import HAPulseKit
import HAPulseUI

/// The overview's "Climate" (web `ClimateCard` in Glas): the chosen room's target as a ring to drag, with − and + beside
/// it, the rooms as a strip, and the rooms' (de)humidifiers. "Show all" opens the climate window.
struct ClimateOverviewCard: View {
    let content: Content
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @State private var chosen: String?
    @State private var width: CGFloat = 0

    struct Content: Equatable {
        var rooms: [ClimateRoom]
        var humidifiers: [RoomHumidifier]
        var isEmpty: Bool { rooms.isEmpty && humidifiers.isEmpty }

        @MainActor
        init(_ session: HomeSession, _ rooms: [Room]) {
            let sources = session.settings.customization["roomTemperatureSource"]
            self.rooms = ClimateRoom.list(rooms, source: { sources?[$0]?.string }) { session.entities[$0] }
            humidifiers = RoomHumidifier.list(rooms, session)
        }
    }

    var body: some View {
        let l = model.localizer
        let room = content.rooms.first { $0.id == chosen } ?? content.rooms.first
        VStack(alignment: .leading, spacing: 6) {
            HPCardHead(l.t("home.climate.title"), icon: "lucide.thermometer", link: l.t("home.climate.seeAll")) { nav.show(.climate, from: "card.climate") }
                .hpWindowSource("card.climate")
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("hp.climate.all")
            VStack(alignment: .leading, spacing: 14) {
                if let room {
                    ClimateControl(room: room, narrow: width > 0 && width < 340)
                        .id(room.entity.entityId) // another thermostat is a new value, not a step
                        .padding(.horizontal, 16)
                    if content.rooms.count > 1 {
                        OverviewStrip(items: content.rooms, selected: room.id, label: l.t("glas.climate.pickAria"), id: "hp.climate.room",
                                      onTap: { r in
                                          if r.id != room.id { session.feel(.tick) }
                                          chosen = r.id
                                      }) { r, on in
                            chip(r, on, l)
                        }
                    }
                }
                if !content.humidifiers.isEmpty { humidity(l, below: room != nil) }
            }
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.glas(.card), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .cardWidth($width)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.climate")
    }

    private func chip(_ r: ClimateRoom, _ on: Bool, _ l: Localizer) -> some View {
        let look = ClimateLook(r.entity, session, l)
        let works = r.entity.state != "off" && r.entity.state != "unavailable" ? look.tone : nil
        return VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: r.name).hpText(.footnote, weight: .semibold)
                .foregroundStyle(on ? AnyShapeStyle(.accentPart(.accentInk)) : AnyShapeStyle(.glas(.label)))
            HStack(spacing: 3) {
                if let works {
                    HPIcon(works == .blue ? "lucide.snowflake" : "lucide.flame", size: 13, strokeWidth: 2).foregroundStyle(works.ink)
                        .accessibilityLabel(look.action)
                }
                let text = r.temperature.map { l.number($0.value, maxDecimals: 1, minDecimals: 1) + "°" } ?? "–"
                Text(verbatim: text).hpText(.subhead).foregroundStyle(.glas(.label2)).monospacedDigit().hpCounting(text)
            }
        }
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 13)
        .padding(.vertical, 8)
    }

    private func humidity(_ l: Localizer, below: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if below { HPSeparator(leading: 16) }
            Text(l.t("home.climate.humidity")).hpText(.footnote, weight: .semibold).foregroundStyle(.glas(.label2))
                .padding(.horizontal, 16)
                .padding(.top, below ? 10 : 0)
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(content.humidifiers.enumerated()), id: \.element.id) { i, h in
                if i > 0 { HPSeparator(leading: 48) }
                HumidifierLine(humidifier: h) { nav.showDetail(h.id, from: "climate.\(h.id)") }
                    .padding(.horizontal, 16)
                    .hpZoomSource("climate.\(h.id)")
                    .entityMenu(h.id, source: "climate.\(h.id)", hides: true)
            }
        }
        .padding(.bottom, -10) // the rows bring their own room
    }
}

/// A (de)humidifier of a room, named after the room; by its own name where the room has several (web
/// `roomHumidifiers`).
struct RoomHumidifier: Identifiable, Equatable {
    let entity: HAEntity
    let name: String
    var id: String { entity.entityId }

    @MainActor
    static func list(_ rooms: [Room], _ session: HomeSession) -> [RoomHumidifier] {
        rooms.flatMap { room in
            let found = (room.domains["humidifier"] ?? []).compactMap { session.entities[$0] }
            return found.map { RoomHumidifier(entity: $0, name: found.count == 1 ? room.name : session.name(of: $0)) }
        }
    }
}

/// "Bad  Entfeuchtet  58 %  ›"
private struct HumidifierLine: View {
    let humidifier: RoomHumidifier
    let action: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let l = model.localizer
        let look = ClimateLook(humidifier.entity, session, l)
        let value = look.current ?? "–"
        let name = Text(verbatim: humidifier.name).hpText(.body).foregroundStyle(.glas(.label)).lineLimit(1)
        let works = Text(verbatim: look.action).hpText(.subhead, weight: look.tone == nil ? nil : .semibold)
            .foregroundStyle(look.tone?.ink ?? AnyShapeStyle(.glas(.label2))).lineLimit(1)
        let number = Text(verbatim: value).hpText(.body, weight: .semibold).foregroundStyle(.glas(.label)).monospacedDigit().hpCounting(value)
        Button(action: action) {
            HStack(spacing: 12) {
                HPIcon("lucide.droplets", size: 20, strokeWidth: 1.75).foregroundStyle(.glas(.label2))
                if typeSize.isAccessibilitySize {
                    // whole words: smaller where one is wider than the line
                    VStack(alignment: .leading, spacing: 0) {
                        HPWordText(humidifier.name, style: .body, lineLimit: 4, smallest: 0.5).foregroundStyle(.glas(.label))
                        HPWordText(look.action, style: .subhead, weight: look.tone == nil ? nil : .semibold, lineLimit: 3, smallest: 0.5)
                            .foregroundStyle(look.tone?.ink ?? AnyShapeStyle(.glas(.label2)))
                        number
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    // in a narrow column what it does stands below the name instead of cutting both off
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { name; Spacer(minLength: 0); works; number }
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 0) { name; works }
                            Spacer(minLength: 0)
                            number
                        }
                        .padding(.vertical, 6)
                    }
                }
                HPIcon("lucide.chevron-right", size: 16, strokeWidth: 2.25).foregroundStyle(.glas(.label3))
            }
            .frame(minHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(HPSteadyButtonStyle())
        .hpPointer(.row)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hp.climate.humidifier.\(humidifier.id)")
    }
}

/// A room's thermostat: the ring, what it does now, and − +. The value under the finger or just sent shows at once; it is
/// sent when the finger lifts.
private struct ClimateControl: View {
    let room: ClimateRoom
    let narrow: Bool
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var pending = PendingSetpoint()
    @State private var hold: Task<Void, Never>?
    @State private var dragging: Double?

    var body: some View {
        let l = model.localizer
        let e = room.entity
        let sp = ClimateSetpoint(e.attributes, unit: session.temperatureUnit)
        let gone = e.state == "unavailable"
        let adjustable = !gone && e.state != "off" && sp.value != nil && sp.min < sp.max
        let shown = gone ? nil : dragging ?? pending.shown(sp.value)
        let look = ClimateLook(e, session, l)
        let tone = gone || e.state == "off" ? nil : look.tone
        let action = gone ? l.t("energy.battery.unavailable") : look.action
        let target = shown.map { l.number($0, maxDecimals: 1, minDecimals: sp.decimals) + "°" } ?? "–"
        let current = room.temperature.map { l.number($0.value, maxDecimals: 1, minDecimals: 1) + "\u{00A0}" + ($0.unit ?? session.temperatureUnit?.rawValue ?? "°C") }
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: narrow ? 10 : 14))
        layout {
            HPSetpointDial(ring: SetpointRing(unit: session.temperatureUnit), limits: adjustable ? sp : nil, value: shown,
                           current: room.temperature?.value, tone: tone, glows: tone != nil, size: narrow ? 144 : 164,
                           text: target, caption: shown == nil ? nil : l.t("glas.climate.target"),
                           onChange: { v in
                               dragging = v
                               session.feel(.tick)
                           },
                           onCommit: { v in
                               dragging = nil
                               send(v, from: shown)
                           },
                           onCancel: { dragging = nil })
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(l.t("glas.climate.gaugeAria", ["room": .text(room.name), "target": .text(target),
                                                                  "current": .text(current ?? "–"), "action": .text(action)]))
                .accessibilityAdjustableAction { direction in
                    guard adjustable, let shown else { return }
                    switch direction {
                    case .increment: send(sp.stepped(from: shown, up: true), from: shown)
                    case .decrement: send(sp.stepped(from: shown, up: false), from: shown)
                    @unknown default: break
                    }
                }
                .accessibilityIdentifier("hp.climate.ring")
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: room.name).hpText(.headline).foregroundStyle(.glas(.label)).lineLimit(2).minimumScaleFactor(0.8)
                    if let current {
                        let words = l.t("cards.climate.current") + " " + current
                        Text(verbatim: words).hpText(.subhead).foregroundStyle(.glas(.label2)).lineLimit(1).minimumScaleFactor(0.8).hpCounting(words)
                    }
                    HStack(spacing: 5) {
                        if let tone { HPIcon(tone == .blue ? "lucide.snowflake" : "lucide.flame", size: 15, strokeWidth: 2) }
                        Text(verbatim: action).hpText(.subhead, weight: tone == nil ? nil : .semibold).lineLimit(2)
                    }
                    .foregroundStyle(tone?.ink ?? AnyShapeStyle(.glas(.label2)))
                }
                .accessibilityElement(children: .combine)
                HStack(spacing: 10) {
                    step("lucide.minus", "home.climate.lowerAria", up: false, shown, sp, adjustable, l)
                    step("lucide.plus", "home.climate.raiseAria", up: true, shown, sp, adjustable, l)
                }
                .padding(.top, 14)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(l.t("glas.climate.stepAria", ["room": .text(room.name)]))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // the overview gives a card its measured height: without this the lines that may shrink do
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func step(_ icon: String, _ key: String, up: Bool, _ shown: Double?, _ sp: ClimateSetpoint, _ adjustable: Bool, _ l: Localizer) -> some View {
        let open = adjustable && shown.map { up ? $0 < sp.max : $0 > sp.min } == true
        return HPRoundButton(icon: icon, label: l.t(key)) {
            if let shown { send(sp.stepped(from: shown, up: up), from: shown) }
        }
        .disabled(!open)
        .opacity(open ? 1 : 0.35)
        .accessibilityIdentifier(up ? "hp.climate.raise" : "hp.climate.lower")
    }

    private func send(_ value: Double, from: Double?) {
        // the finger came back to where it was
        guard value != pending.shown(ClimateSetpoint(room.entity.attributes, unit: session.temperatureUnit).value) else { return }
        pending.sent(value)
        session.feel(.tap)
        hold?.cancel()
        hold = Task {
            try? await Task.sleep(for: .seconds(PendingSetpoint.hold))
            if !Task.isCancelled { pending.clear() }
        }
        let id = room.entity.entityId
        Task {
            // a refusal shows its notice; the value goes back unless a newer one is on its way
            do {
                try await session.call("climate", "set_temperature", data: ["temperature": .number(value)], target: ["entity_id": .string(id)])
            } catch {
                if pending.shown(nil) == value { pending.clear() }
            }
        }
    }
}

/// All thermostats (web `ClimateAllModal`), by room name, each with its room's heating plan, then the humidifiers.
struct ClimateWindow: View {
    let onClose: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(\.hpWideWindow) private var wide
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var headHeight: CGFloat = 0
    @State private var safeBottom: CGFloat = 0
    @State private var listHeight: CGFloat = 0

    private struct Row: View, Identifiable {
        let entity: HAEntity
        let title: String
        let current: String?
        let plan: (room: Room, entities: HeatingPlanEntities)?
        nonisolated var id: String { entity.entityId }

        var body: some View { ClimateTile(entity: entity, roomName: "", title: title, current: current, plan: plan, fills: true) }
    }

    private func rows(_ l: Localizer) -> [Row] {
        let rooms = session.rooms
        let plans = session.heatingPlans
        let sources = session.settings.customization["roomTemperatureSource"]
        return session.entities.entities.values.filter { $0.domain == "climate" }.map { e in
            let room = rooms.first { $0.domains["climate"]?.contains(e.entityId) == true }
            let own = session.settings.ownName(e.entityId)
            // a room's only thermostat is called like the room, as on the card
            let alone = room?.domains["climate"]?.count == 1
            let plan = room.flatMap { plans[$0.id] }.flatMap { session.entities[$0.automation] == nil ? nil : $0 }
            // the plan stands under the room's first thermostat only
            let first = room?.domains["climate"]?.first == e.entityId
            let line = first ? room.flatMap { r in plan.map { (room: r, entities: $0) } } : nil
            // and says the room's temperature like the card, not what the thermostat measures at the radiator
            let warm = alone ? room.flatMap { r in RoomGlance.temperature(r, source: sources?[r.id]?.string) { session.entities[$0] } } : nil
            var current = warm.map { l.number($0.value, maxDecimals: 1, minDecimals: 1) + "\u{00A0}" + ($0.unit ?? session.temperatureUnit?.rawValue ?? "°C") }
            // the sensor the admin chose says nothing: neither does the card
            if alone, current == nil, e.attributes["current_temperature"]?.number != nil { current = "–" }
            return Row(entity: e, title: own ?? (alone ? room?.name : nil) ?? session.name(of: e), current: current, plan: line)
        }
        .sorted {
            let order = $0.title.compare($1.title, options: [.caseInsensitive, .numeric], locale: Locale(identifier: l.locale.rawValue))
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    var body: some View {
        let l = model.localizer
        let rows = rows(l)
        let humidifiers = RoomHumidifier.list(session.rooms, session)
        VStack(spacing: 0) {
            HPDetailHeader(title: l.t("home.chipmodals.climateAll.title"),
                           subtitle: rows.isEmpty ? nil : subtitle(rows.map(\.entity), l),
                           closeLabel: l.t("common.close"), onClose: onClose)
                .accessibilityIdentifier("hp.scene.climate")
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headHeight = $0 }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if rows.isEmpty, humidifiers.isEmpty {
                        ChipWindowEmpty(icon: "lucide.thermometer", title: l.t("home.chipmodals.climateAll.emptyTitle"),
                                        text: l.t("home.chipmodals.climateAll.emptyDescription"))
                    }
                    HPPairs(items: rows, pairs: wide && !typeSize.isAccessibilitySize)
                    if !humidifiers.isEmpty {
                        HPCardHead(l.t("home.climate.humidity"), icon: "lucide.droplets").padding(.top, 10)
                        HPListGroup(separatorInset: 48) {
                            ForEach(humidifiers) { h in
                                HumidifierLine(humidifier: h) { nav.showDetail(h.id) }.padding(.horizontal, 16)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, HPWindowFoot.padding(safeBottom: safeBottom))
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
            }
            .hpSafeBottom($safeBottom)
        }
        .environment(\.poolInWindow, true)
        .background(.glas(.sheetSolid))
        .hpPageWindow(headHeight > 0 && listHeight > 0 ? headHeight + listHeight : nil)
        .hpSheetSurface()
    }

    /// "4 heizen · 1 kühlt"
    private func subtitle(_ entities: [HAEntity], _ l: Localizer) -> String {
        let tones = entities.filter { $0.state != "off" && $0.state != "unavailable" }.map { ClimateTone(climate: $0) }
        let heat = tones.count { $0 == .heat }, cool = tones.count { $0 == .cool }
        let parts = [heat > 0 ? l.t("glas.climate.heating", ["count": .number(Double(heat))]) : nil,
                     cool > 0 ? l.t("glas.climate.cooling", ["count": .number(Double(cool))]) : nil].compactMap { $0 }
        return parts.isEmpty ? l.t("glas.climate.idle") : parts.joined(separator: " · ")
    }
}
