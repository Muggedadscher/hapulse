import SwiftUI
import HAPulseKit
import HAPulseUI

/// A thermostat or humidifier of the room page: a wide tile with what it does now and what it measures, and − + for its
/// target (the web's card has them on the page too). A tap beside them opens the detail with the modes.
struct ClimateTile: View {
    let entity: HAEntity
    let roomName: String
    /// The tile stands among other rooms' ones and is named after its room (the climate window).
    var title: String?
    /// The room's temperature in place of what the thermostat measures (the climate window).
    var current: String?
    /// The room's heating plan as a line below (the climate window; the room page has the plan's own card).
    var plan: (room: Room, entities: HeatingPlanEntities)?
    /// As high as its neighbour (two in a row in the climate window).
    var fills = false
    @Environment(\.poolInWindow) private var inWindow
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.hpTileCorner) private var corner

    var body: some View {
        let l = model.localizer
        let e = entity
        let d = ShellDevice.make(e, room: nil, ownName: session.settings.ownName(e.entityId))
        let look = ClimateLook(e, session, l)
        let zoomID = "page.\(e.entityId)"
        let name = title ?? (d.named ? d.name : RoomSections.stripRoomName(d.name, roomName))
        let stepper = e.domain == "climate" ? SetpointStepper(climate: e, session, l) : SetpointStepper(humidifier: e, session, l)
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        VStack(spacing: 0) {
            layout {
                Button { nav.showDetail(e.entityId, from: zoomID) } label: {
                    HStack(spacing: 10) {
                        HPIcon(d.icon, size: 20, strokeWidth: 1.75)
                            .foregroundStyle(look.tone?.glyph ?? AnyShapeStyle(.glas(.label2)))
                            .hpSymbolFrame(36)
                            .background(look.tone?.fill ?? AnyShapeStyle(.glas(.fill)), in: Circle())
                            .hpStateFade(look.tone)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(name)
                                .hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label)).lineLimit(2)
                            let state = [look.action, current ?? look.current].compactMap { $0 }.joined(separator: " · ")
                            Text(state).hpText(.footnote).foregroundStyle(.glas(.label2)).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                                .hpCounting(state)
                        }
                        Spacer(minLength: 0)
                    }
                    .opacity(d.reachable ? 1 : 0.6)
                    .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(HPSteadyButtonStyle())
                .hpPointer(.row)
                .accessibilityElement(children: .combine)
                if let stepper {
                    stepper
                        // in edit mode it does nothing
                        .opacity(corner ? 0.5 : 1)
                        // a room can have several thermostats
                        .accessibilityLabel("\(name), \(l.t("cards.climate.target"))")
                        .accessibilityIdentifier("hp.setpoint.\(e.entityId)")
                }
            }
            if let plan { HeatingPlanStrip(room: plan.room, plan: plan.entities).padding(.leading, typeSize.isAccessibilitySize ? 0 : 46) }
        }
        .padding(.leading, 10)
        .padding(.trailing, corner ? 14 : 10)
        .padding(.vertical, 8)
        .hpFillsRow()
        .frame(maxHeight: fills ? .infinity : nil, alignment: .top)
        .background(.glas(inWindow ? .group : .card), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .hpZoomSource(zoomID)
        .entityMenu(e.entityId, source: zoomID, hides: true)
    }
}

/// The room's temperature and humidity under its title; a tap opens the sensor (or thermostat) they come from.
struct RoomGlanceRow: View {
    let room: Room
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav

    var body: some View {
        let l = model.localizer
        let glances = RoomGlance.list(room, temperatureSource: session.settings.customization["roomTemperatureSource"]?[room.id]?.string) { session.entities[$0] }
        if !glances.isEmpty {
            HPFlow {
                ForEach(glances) { g in
                    let warm = g.kind == .temperature
                    let text = warm ? l.number(g.value, maxDecimals: 1, minDecimals: 1) + " " + (g.unit ?? session.temperatureUnit?.rawValue ?? "°C")
                                    : l.number(g.value, maxDecimals: 0) + "\u{00A0}%"
                    let source = "glance.\(g.entityId)"
                    HPStatusChip(icon: warm ? "lucide.thermometer" : "lucide.droplets", text: text) { nav.showDetail(g.entityId, from: source) }
                        .accessibilityLabel(l.t(warm ? "glas.hero.temperatureAria" : "glas.hero.humidityAria", ["value": .text(text)]))
                        .hpZoomSource(source)
                        .entityMenu(g.entityId, source: source, hides: true)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hp.room.glance")
        }
    }
}
