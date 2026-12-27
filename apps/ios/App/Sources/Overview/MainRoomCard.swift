import SwiftUI
import HAPulseKit
import HAPulseUI

/// The overview's main room (web `HeroRoomCard` in Glas): the most active room with its climate, all its lights at once,
/// the thermostat's target and a pause for the music; its name leads to the room. Where the card is wide (iPad) every
/// light has its own circle. The room someone acts in stays for a minute (`MainRoom.hold`).
struct MainRoomCard: View {
    let rooms: [Room]
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var held: String?
    @State private var hold: Task<Void, Never>?
    @State private var width: CGFloat = 0

    private var wide: Bool { width >= 480 && !typeSize.isAccessibilitySize }

    var body: some View {
        if let room = MainRoom.pick(rooms, held: held, { session.entities[$0] }) {
            content(room, model.localizer)
        }
    }

    private func content(_ room: Room, _ l: Localizer) -> some View {
        let look = RoomTileLook(room, session: session)
        let hidden = Set(session.settings.hiddenEntities)
        let lights = (room.domains["light"] ?? []).filter { !hidden.contains($0) }.compactMap { session.entities[$0] }
        let on = lights.count { $0.state == "on" }
        let climate = (room.domains["climate"] ?? []).lazy.filter { !hidden.contains($0) }.compactMap { session.entities[$0] }.first
        let music = (room.domains["media_player"] ?? []).lazy.compactMap { session.entities[$0] }.first { $0.state == "playing" }
        let devices = l.t("home.hero.deviceCount", ["count": .number(Double(room.domains.values.reduce(0) { $0 + $1.count }))])
        let lightsText = on > 0 ? l.t("glas.hero.lightsOn", ["count": .number(Double(on))]) : l.t("glas.hero.lightsOff")
        let about = [l.t("glas.hero.main"), devices, wide && !lights.isEmpty ? lightsText : nil].compactMap { $0 }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 6) {
            HPRoomHead(name: room.name, icon: "lucide.\(look.iconName)", status: nil, climate: nil, tone: look.tone.map(\.cardTone),
                       label: l.t("home.hero.goToRoomAria", ["name": .text(room.name)])) { nav.openRoom(room.id) }
                .hpZoomSource(zoomRoom(room.id))
                .roomMenu(room) { nav.openRoom(room.id) }
                .accessibilityIdentifier("hp.hero.head")
            VStack(alignment: .leading, spacing: wide ? 20 : 16) {
                headline(room, about, l)
                if wide, !lights.isEmpty { circles(lights, room: room, l) }
                if !lights.isEmpty || climate != nil || music != nil {
                    controls(room, lights: lights, on: on, climate: climate, music: music, l)
                }
            }
            .padding(wide ? EdgeInsets(top: 18, leading: 20, bottom: 20, trailing: 20) : EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16))
            .frame(maxWidth: .infinity, alignment: .leading)
            .hpCapped()
            .background(.glas(.card), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .cardWidth($width)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.hero")
    }

    /// "Hauptraum · 21 Geräte" with the room's temperature and humidity; the measures below where both do not fit.
    private func headline(_ room: Room, _ about: String, _ l: Localizer) -> some View {
        let text = Text(verbatim: about).hpText(.subhead).foregroundStyle(.glas(.label2))
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                text.lineLimit(1)
                Spacer(minLength: 8)
                glances(room, l)
            }
            VStack(alignment: .leading, spacing: 8) {
                text
                glances(room, l)
            }
        }
    }

    private func glances(_ room: Room, _ l: Localizer) -> some View {
        let list = RoomGlance.list(room, temperatureSource: session.settings.customization["roomTemperatureSource"]?[room.id]?.string) { session.entities[$0] }
        return HStack(spacing: 6) {
            ForEach(list) { g in
                let warm = g.kind == .temperature
                let text = warm ? l.number(g.value, maxDecimals: 1, minDecimals: 1) + "°" : l.number(g.value, maxDecimals: 0) + "\u{00A0}%"
                let source = "hero.glance.\(g.entityId)"
                Button { nav.showDetail(g.entityId, from: source) } label: {
                    HStack(spacing: 5) {
                        HPIcon(warm ? "lucide.thermometer" : "lucide.droplets", size: 15, strokeWidth: 2).foregroundStyle(.glas(.label2))
                        Text(verbatim: text).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label)).monospacedDigit().hpCounting(text)
                    }
                    .fixedSize()
                    .padding(.horizontal, 11)
                    .frame(minHeight: 32)
                    .background(.glas(.fill), in: Capsule())
                    // the finger gets its 44 points
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(HPPressButtonStyle(scale: 0.95, pointer: .capsule))
                .padding(.vertical, -6)
                .accessibilityLabel(l.t(warm ? "glas.hero.temperatureAria" : "glas.hero.humidityAria", ["value": .text(text)]))
                .hpZoomSource(source)
            }
        }
    }

    /// The lights one by one: the circle switches, the name opens the detail.
    private func circles(_ lights: [HAEntity], room: Room, _ l: Localizer) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 8, alignment: .top)], alignment: .leading, spacing: 16) {
            ForEach(lights, id: \.entityId) { e in
                LightCircle(entity: e, room: room, onAct: { keep(room) })
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(l.t("glas.hero.lightsAria", ["name": .text(room.name)]))
    }

    private func controls(_ room: Room, lights: [HAEntity], on: Int, climate: HAEntity?, music: HAEntity?, _ l: Localizer) -> some View {
        let lamp = lights.isEmpty ? nil : lightsButton(lights.map(\.entityId), on: on, room: room, l)
        let stepper = climate.flatMap { e in
            SetpointStepper(climate: e, session, l).map { s in
                var s = s
                s.onStep = { keep(room) }
                return s
            }
        }
        let pause = music.map { m in pauseButton(m.entityId, room: room, l) }
        return Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) { lamp; stepper; pause }
            } else if wide {
                HStack(spacing: 10) { lamp; stepper; pause; Spacer(minLength: 0) }
            } else {
                HStack(spacing: 8) { lamp; stepper; Spacer(minLength: 0); pause }
            }
        }
        // one thermostat's pending value is not another's
        .id("\(room.id) \(climate?.entityId ?? "")")
    }

    private func lightsButton(_ ids: [String], on: Int, room: Room, _ l: Localizer) -> some View {
        let lit = on > 0
        let words = lit ? l.t("home.hero.lightsLabel") + " " + l.t("home.hero.onCount", ["count": .number(Double(on))]) : l.t("glas.hero.lightsOff")
        return Button {
            keep(room)
            session.run(ids, "light", lit ? "turn_off" : "turn_on", feel: .tap)
        } label: {
            HStack(spacing: 8) {
                HPIcon("lucide.lightbulb", size: 19, strokeWidth: 2)
                Text(verbatim: words).hpText(.subhead, weight: .semibold).lineLimit(1).hpCounting(words)
            }
            .foregroundStyle(lit ? HPTone.yellow.glyph : AnyShapeStyle(.glas(.label)))
            .padding(.horizontal, 16)
            .frame(minHeight: wide ? 48 : 44)
            .background(lit ? HPTone.yellow.fill : AnyShapeStyle(.glas(.fill)), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(HPPressButtonStyle(scale: 0.95, pointer: .capsule))
        .fixedSize(horizontal: true, vertical: false)
        .hpAnimation(HPMotion.snappy, value: lit)
        .accessibilityLabel(l.t(lit ? "home.hero.lightsOffAria" : "home.hero.lightsOnAria"))
        .accessibilityValue(words)
        .accessibilityIdentifier("hp.hero.lights")
    }

    private func pauseButton(_ id: String, room: Room, _ l: Localizer) -> some View {
        Button {
            keep(room)
            session.run(id, "media_player", "media_play_pause", feel: .tap)
        } label: {
            Group {
                if wide {
                    HStack(spacing: 8) {
                        Image(systemName: "pause.fill").imageScale(.medium)
                        Text(l.t("home.hero.playing")).lineLimit(1)
                    }
                    .hpText(.subhead, weight: .semibold)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 48)
                    .background(HPTone.blue.soft, in: Capsule())
                } else {
                    Image(systemName: "pause.fill").hpText(.headline)
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge) // stays in its circle
                        .frame(minWidth: 44, minHeight: 44)
                        .background(.glas(.fill), in: Circle())
                }
            }
            .foregroundStyle(HPTone.blue.ink)
            .contentShape(Capsule())
        }
        .buttonStyle(HPPressButtonStyle(scale: 0.92, pointer: .capsule))
        .fixedSize()
        .accessibilityLabel(l.t("home.hero.toggleMediaAria"))
        .accessibilityIdentifier("hp.hero.pause")
    }

    private func keep(_ room: Room) {
        held = room.id
        hold?.cancel()
        hold = Task {
            try? await Task.sleep(for: .seconds(MainRoom.hold))
            if !Task.isCancelled { held = nil }
        }
    }
}

/// A light of the main room as a circle, with its name and state below.
private struct LightCircle: View {
    let entity: HAEntity
    let room: Room
    let onAct: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav

    var body: some View {
        let l = model.localizer
        let d = ShellDevice.make(entity, room: nil, ownName: session.settings.ownName(entity.entityId))
        let name = d.named ? d.name : RoomSections.stripRoomName(d.name, room.name)
        let state = d.reachable ? d.stateText(l, session) : l.t("energy.battery.unavailable")
        let zoomID = "hero.\(d.id)"
        VStack(spacing: 6) {
            Button {
                onAct()
                session.toggle(d.id)
            } label: {
                HPIcon(d.icon, size: 23, strokeWidth: 2)
                    .foregroundStyle(d.isOn ? HPTone.yellow.glyph : AnyShapeStyle(.glas(.label2)))
                    .frame(width: 52, height: 52)
                    .background(d.isOn ? HPTone.yellow.fill : AnyShapeStyle(.glas(.fill)), in: Circle())
                    .background { if d.isOn { Circle().fill(HPTone.yellow.fill).opacity(0.35).blur(radius: 8) } }
                    .contentShape(Circle())
            }
            .buttonStyle(HPPressButtonStyle(scale: 0.88, pointer: .circle))
            .hpAnimation(HPMotion.snappy, value: d.isOn)
            .disabled(!d.reachable)
            .accessibilityLabel(l.t("home.favorites.toggleAria", ["name": .text(name)]))
            .accessibilityAddTraits(d.isOn ? .isSelected : [])
            Button { nav.showDetail(d.id, from: zoomID) } label: {
                VStack(spacing: 0) {
                    Text(verbatim: name).hpText(.footnote, weight: .semibold).foregroundStyle(.glas(.label)).lineLimit(2)
                    Text(verbatim: state).hpText(.footnote).foregroundStyle(.glas(.label2)).lineLimit(2).hpCounting(state)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .top)
                .contentShape(Rectangle())
            }
            .buttonStyle(HPSteadyButtonStyle())
            .hpPointer(.text)
            .accessibilityLabel(l.t("glas.home.detailAria", ["name": .text(name), "state": .text(state)]))
        }
        .opacity(d.reachable ? 1 : 0.5)
        .hpZoomSource(zoomID)
        .entityMenu(d.id, source: zoomID, hides: true)
    }
}
