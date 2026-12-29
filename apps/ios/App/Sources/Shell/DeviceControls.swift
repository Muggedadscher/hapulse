import SwiftUI
import HAPulseKit
import HAPulseUI

/// What a device's detail offers to set, by its kind: the web's cards (`ClimateCard`, `HumidifierCard`, `CoverCard`,
/// `LockCard`, `MediaCard`, `VacuumCard`, the colours of `LightCard`) in the form of iOS. The switch stands in the head.
struct DeviceControls: View {
    let device: ShellDevice
    let entity: HAEntity

    var body: some View {
        Group {
            switch entity.domain {
            case "light": LightControls(device: device, entity: entity)
            case "climate": ClimateControls(entity: entity)
            case "humidifier": HumidifierControls(entity: entity)
            case "cover": CoverControls(entity: entity)
            case "lock": LockControls(entity: entity)
            case "media_player": MediaControls(entity: entity)
            case "vacuum": VacuumControls(entity: entity)
            case "scene", "script", "button", "input_button": RunControl(entity: entity)
            default: EmptyView()
            }
        }
        // a call to a device Home Assistant does not reach would fail
        .disabled(entity.state == "unavailable")
    }

    /// Whether there is anything to set (the detail leaves no gap otherwise).
    static func has(_ d: ShellDevice, _ e: HAEntity) -> Bool {
        if e.domain == "light" {
            let c = LightColors(e)
            return d.dimmable || (d.isOn && (c.kelvin != nil || c.color))
        }
        return ["climate", "humidifier", "cover", "lock", "media_player", "vacuum", "scene", "script", "button", "input_button"].contains(e.domain)
    }
}

/// The slider of iOS with its title and value above. Under the finger the value follows at once; it is sent when the
/// finger leaves, or once it rests after a change without a finger (VoiceOver, the thumb settling), and stays until
/// Home Assistant reports it, at most 4 s.
struct SettledSlider: View {
    let title: String
    /// What Home Assistant reports.
    let reported: Double
    let range: ClosedRange<Double>
    let tint: AnyShapeStyle
    let id: String
    let text: (Double) -> String
    let send: (Double) -> Void
    /// Moves in steps of this many.
    var step: Double = 1
    /// As a row of a list instead of a card's control: `icon` before the title, and a symbol at each end of the track.
    var row: Row?
    struct Row {
        let icon: String
        let low: String
        let high: String
    }
    /// The value while the finger is on the slider; committed on release.
    @State private var dragged: Double?
    /// Gives the slider back to the device's state if Home Assistant does not answer.
    @State private var holdTask: Task<Void, Never>?
    /// The finger is on the slider: a report from Home Assistant does not move it then.
    @State private var dragging = false
    /// A change without a finger is sent once it rests.
    @State private var settleTask: Task<Void, Never>?
    /// The value sent last: the same is not sent twice (web: sent only when it changed).
    @State private var sent: Double?

    var body: some View {
        let value = min(max(dragged ?? reported, range.lowerBound), range.upperBound)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: row == nil ? .firstTextBaseline : .center, spacing: row == nil ? nil : 12) {
                if let row { HPIcon(row.icon, size: 22, strokeWidth: 1.75).foregroundStyle(.glas(.label2)) }
                Text(title).hpText(row == nil ? .title3 : .body).foregroundStyle(.glas(.label))
                Spacer(minLength: 8)
                Text(text(value))
                    .hpText(row == nil ? .title3 : .body).monospacedDigit().foregroundStyle(.glas(.label2))
                    // under the finger the number follows at once, else it counts
                    .hpCounting(text(value), animates: dragged == nil)
                    .accessibilityHidden(true)
            }
            HStack(spacing: 12) {
                if let row { HPIcon(row.low, size: 18, strokeWidth: 1.75).foregroundStyle(.glas(.label2)) }
                slider(value)
                if let row { HPIcon(row.high, size: 18, strokeWidth: 1.75).foregroundStyle(.glas(.label2)) }
            }
        }
        .onChange(of: reported) {
            sent = nil
            guard !dragging else { return }
            holdTask?.cancel()
            dragged = nil
        }
    }

    private func slider(_ value: Double) -> some View {
        Slider(value: Binding(get: { value }, set: { v in
                   dragged = min(range.upperBound, max(range.lowerBound, (v / step).rounded() * step))
                   // without a finger: send when the value rests, not on every frame (iOS 27.2 called this ~15×)
                   if !dragging { settle() }
               }),
               // no `step`: with one, iOS 27 draws a tick for every step under the track
               in: range) {
            Text(title)
        } onEditingChanged: { editing in
            dragging = editing
            if !editing { settle(after: .zero) }
        }
        .tint(tint)
        .accessibilityValue(text(value))
        .accessibilityIdentifier(id)
    }

    private func settle(after delay: Duration = .milliseconds(400)) {
        settleTask?.cancel()
        settleTask = Task {
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled, !dragging, let dragged else { return }
            commit(dragged)
        }
    }

    private func commit(_ value: Double) {
        guard value != sent, value != reported.rounded() else { return }
        sent = value
        send(value)
        holdTask?.cancel()
        holdTask = Task {
            try? await Task.sleep(for: .seconds(4))
            // no answer: the slider goes back and the same value may be sent again
            if !Task.isCancelled { dragged = nil; sent = nil }
        }
    }
}

/// − value + for a setpoint. A tap builds on the value just sent, so quick taps add up; after 4 s without an answer
/// Home Assistant's value counts again. At the end of the range nothing is sent.
struct SetpointStepper: View {
    let reported: Double
    let range: ClosedRange<Double>
    let label: String
    let lower: String
    let raise: String
    let text: (Double) -> String
    let next: (Double, Bool) -> Double
    let send: (Double) async throws -> Void
    @Environment(HomeSession.self) private var session
    /// After each step sent (the overview's main room stays while someone acts in it).
    var onStep: () -> Void = {}
    @State private var pending = PendingSetpoint()
    @State private var hold: Task<Void, Never>?

    var body: some View {
        let shown = pending.shown(reported) ?? reported
        HPCapsuleStepper(value: Binding(get: { shown }, set: { if $0 != shown { step(from: shown, up: $0 > shown) } }),
                         range: min(range.lowerBound, shown)...max(range.upperBound, shown),
                         label: label, decreaseLabel: lower, increaseLabel: raise, valueText: text)
    }

    private func step(from: Double, up: Bool) {
        let value = next(from, up)
        guard value != from else { return }
        pending.sent(value)
        onStep()
        session.feel(.tap)
        hold?.cancel()
        hold = Task {
            try? await Task.sleep(for: .seconds(PendingSetpoint.hold))
            if !Task.isCancelled { pending.clear() }
        }
        Task {
            // a refusal shows its notice; the value goes back unless a newer one is on its way
            do { try await send(value) } catch { if pending.shown(nil) == value { pending.clear() } }
        }
    }
}

extension SetpointStepper {
    /// A thermostat's target; nil without a single one (off, or a range of two).
    @MainActor
    init?(climate e: HAEntity, _ session: HomeSession, _ l: Localizer) {
        let sp = ClimateSetpoint(e.attributes, unit: session.temperatureUnit)
        guard let value = sp.value, sp.min < sp.max, e.state != "off", e.state != "unavailable" else { return nil }
        self.init(reported: value, range: sp.min...sp.max, label: l.t("cards.climate.target"),
                  lower: l.t("cards.climate.decreaseAria"), raise: l.t("cards.climate.increaseAria"),
                  text: { l.number($0, maxDecimals: 1, minDecimals: sp.decimals) + "°" },
                  next: { sp.stepped(from: $0, up: $1) }) {
            try await session.call("climate", "set_temperature", data: ["temperature": .number($0)], target: ["entity_id": .string(e.entityId)])
        }
    }

    /// A humidifier's target; nil while it is off.
    @MainActor
    init?(humidifier e: HAEntity, _ session: HomeSession, _ l: Localizer) {
        let sp = HumiditySetpoint(e.attributes)
        guard let value = sp.value, sp.min < sp.max, e.state == "on" else { return nil }
        self.init(reported: value, range: sp.min...sp.max, label: l.t("cards.climate.target"),
                  lower: l.t("cards.humidifier.decreaseAria"), raise: l.t("cards.humidifier.increaseAria"),
                  text: { l.number($0) + "\u{00A0}%" }, next: { sp.stepped(from: $0, up: $1) }) {
            try await session.call("humidifier", "set_humidity", data: ["humidity": .number($0)], target: ["entity_id": .string(e.entityId)])
        }
    }
}

/// What a thermostat or humidifier does now in words ("Heizt", "Entfeuchtung"), else its mode, and what it measures.
struct ClimateLook {
    let action: String
    /// "21,4 °C", "70 %"; nil when it measures nothing
    let current: String?
    let tone: HPTone?

    @MainActor
    init(_ e: HAEntity, _ session: HomeSession, _ l: Localizer) {
        let res = session.stateTranslations
        let dc = e.attributes["device_class"]?.string
        let attribute = e.domain == "climate" ? "hvac_action" : "action"
        if e.state != "unavailable", let action = e.attributes[attribute]?.string {
            self.action = EntityDisplay.label(l, res, domain: e.domain, state: action, deviceClass: dc, attribute: attribute)
        } else {
            action = EntityDisplay.label(l, res, domain: e.domain, state: e.state, deviceClass: dc)
        }
        if e.domain == "climate" {
            current = e.attributes["current_temperature"]?.number.map { l.number($0, maxDecimals: 1, minDecimals: 1) + " " + (session.temperatureUnit?.rawValue ?? "°") }
            tone = switch ClimateTone(climate: e) { case .heat: .orange; case .cool: .blue; default: nil }
        } else {
            current = e.attributes["current_humidity"]?.number.map { l.number($0) + "\u{00A0}%" }
            tone = HumidifierTone(e) == .active ? .blue : nil
        }
    }
}

/// A line of the detail: a title and what is set at the end.
private struct ControlRow<Trailing: View>: View {
    let title: String
    @ViewBuilder let trailing: Trailing
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Text(title).hpText(.body).foregroundStyle(.glas(.label))
            if !stacked { Spacer(minLength: 8) }
            trailing
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(minHeight: 48)
    }
}

/// The modes of a device as pills, the current one marked.
private struct ModePills: View {
    let modes: [String]
    let current: String?
    let word: (String) -> String
    let choose: (String) -> Void

    var body: some View {
        HPFlow {
            ForEach(modes, id: \.self) { mode in
                HPChoicePill(word(mode), isSelected: mode == current) { if mode != current { choose(mode) } }
            }
        }
        .accessibilityElement(children: .contain)
    }
}

private struct ClimateControls: View {
    let entity: HAEntity
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer
        let look = ClimateLook(entity, session, l)
        let modes = entity.attributes["hvac_modes"]?.array?.compactMap(\.string) ?? []
        VStack(alignment: .leading, spacing: 12) {
            VStack(spacing: 4) {
                if let current = look.current {
                    ControlRow(title: l.t("cards.climate.current")) {
                        Text(current).hpText(.body).foregroundStyle(.glas(.label2)).hpCounting(current)
                    }
                    .accessibilityElement(children: .combine)
                }
                if let stepper = SetpointStepper(climate: entity, session, l) {
                    ControlRow(title: l.t("cards.climate.target")) { stepper }
                } else if let low = entity.attributes["target_temp_low"]?.number, let high = entity.attributes["target_temp_high"]?.number {
                    // two setpoints (heat and cool): shown, not set, as in the web
                    ControlRow(title: l.t("cards.climate.target")) {
                        Text("\(l.number(low))–\(l.number(high))°").hpText(.body).foregroundStyle(.glas(.label2))
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            ModePills(modes: modes, current: entity.state,
                      word: { EntityDisplay.label(l, session.stateTranslations, domain: "climate", state: $0) }) {
                session.send("climate", "set_hvac_mode", data: ["hvac_mode": .string($0)], target: ["entity_id": .string(entity.entityId)], feel: .tap)
            }
        }
    }
}

private struct HumidifierControls: View {
    let entity: HAEntity
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer
        let look = ClimateLook(entity, session, l)
        let dc = entity.attributes["device_class"]?.string
        let modes = entity.state == "on" ? entity.attributes["available_modes"]?.array?.compactMap(\.string) ?? [] : []
        VStack(alignment: .leading, spacing: 12) {
            VStack(spacing: 4) {
                if let current = look.current {
                    ControlRow(title: l.t("cards.climate.current")) {
                        Text(current).hpText(.body).foregroundStyle(.glas(.label2)).hpCounting(current)
                    }
                    .accessibilityElement(children: .combine)
                }
                if let stepper = SetpointStepper(humidifier: entity, session, l) {
                    ControlRow(title: l.t("cards.climate.target")) { stepper }
                }
            }
            if !modes.isEmpty {
                ModePills(modes: modes, current: entity.attributes["mode"]?.string,
                          word: { EntityDisplay.label(l, session.stateTranslations, domain: "humidifier", state: $0, deviceClass: dc, attribute: "mode") }) {
                    session.send("humidifier", "set_mode", data: ["mode": .string($0)], target: ["entity_id": .string(entity.entityId)], feel: .tap)
                }
            }
        }
    }
}

private struct LightControls: View {
    let device: ShellDevice
    let entity: HAEntity
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @State private var hue: Double?

    var body: some View {
        let l = model.localizer
        let look = LightColors(entity)
        let target: [String: JSONValue] = ["entity_id": .string(entity.entityId)]
        VStack(alignment: .leading, spacing: 24) {
            if device.dimmable {
                SettledSlider(title: l.t("cards.light.brightness"), reported: device.level ?? 0, range: 0...100,
                              tint: HPTone.yellow.fill, id: "hp.detail.brightness",
                              text: { l.number($0, maxDecimals: 0) + "\u{00A0}%" }) { session.setLevel(entity.entityId, $0) }
            }
            // colours only while it is on, as in the web: setting them would switch it on
            if device.isOn, let range = look.kelvin {
                SettledSlider(title: l.t("cards.light.colorTemperatureAria"), reported: look.temperature ?? (range.lowerBound + range.upperBound) / 2,
                              range: range, tint: HPTone.yellow.fill, id: "hp.detail.kelvin",
                              text: { "\(Int($0)) K" }) {
                    session.send("light", "turn_on", data: ["color_temp_kelvin": .number($0)], target: target)
                }
            }
            if device.isOn, look.color {
                VStack(alignment: .leading, spacing: 8) {
                    Text(l.t("cards.light.color")).hpText(.title3).foregroundStyle(.glas(.label))
                    HPHueSlider(hue: Binding(get: { hue ?? look.hue ?? 0 }, set: { hue = $0 }), spectrum: .light, label: l.t("cards.light.color")) {
                        // only the hue is set here; the light keeps its saturation
                        session.send("light", "turn_on", data: ["hs_color": .array([.number($0), .number(look.saturation ?? 100)])], target: target)
                    }
                    .onChange(of: look.hue) { hue = nil }
                }
            }
        }
    }
}

struct CoverControls: View {
    let entity: HAEntity
    /// where several blinds stand on a page: VoiceOver says which one the button moves
    var name: String?
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @State private var request: DoorRequest?

    var body: some View {
        let l = model.localizer
        if Garage.isGarageDoor(entity) {
            DoorButtons(door: entity, request: $request).doorRequests($request)
        } else {
            HPActionRow {
                HPActionButton(l.t("cards.cover.open"), icon: "lucide.chevron-up", label: label(l.t("cards.cover.open"))) { run("open_cover") }
                HPActionButton(l.t("cards.cover.stop"), icon: "lucide.square", iconSize: 13, label: label(l.t("cards.cover.stop"))) { run("stop_cover") }
                HPActionButton(l.t("cards.cover.close"), icon: "lucide.chevron-down", label: label(l.t("cards.cover.close"))) { run("close_cover") }
            }
        }
    }

    private func label(_ word: String) -> String? { name.map { "\(word): \($0)" } }
    private func run(_ service: String) { session.run(entity.entityId, "cover", service, feel: .tap) }
}

private struct LockControls: View {
    let entity: HAEntity
    @Environment(AppModel.self) private var model
    @State private var request: LockRequest?

    var body: some View {
        let l = model.localizer
        let locked = entity.state == "locked"
        HPActionButton(l.t(locked ? "security.locks.unlock" : "security.locks.lock"), icon: locked ? "lucide.lock-open" : "lucide.lock") {
            request = LockRequest(service: locked ? .unlock : .lock, entity: entity)
        }
        .disabled(Locks.busy(entity.state))
        .lockRequests($request)
    }
}

private struct MediaControls: View {
    let entity: HAEntity
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer
        let a = entity.attributes
        let playing = entity.state == "playing"
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 12) {
                if let title = a["media_title"]?.string {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).hpText(.title3).foregroundStyle(.glas(.label))
                        if let artist = a["media_artist"]?.string {
                            Text(artist).hpText(.subhead).foregroundStyle(.glas(.label2))
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                HPActionButton(l.t(playing ? "cards.media.pause" : "cards.media.play"), icon: playing ? "lucide.pause" : "lucide.play") {
                    session.run(entity.entityId, "media_player", "media_play_pause", feel: .tap)
                }
                .accessibilityIdentifier("hp.detail.playpause")
            }
            if let volume = a["volume_level"]?.number {
                SettledSlider(title: l.t("cards.media.volumeAria"), reported: (volume * 100).rounded(), range: 0...100, tint: HPTone.blue.fill,
                              id: "hp.detail.volume", text: { l.number($0, maxDecimals: 0) + "\u{00A0}%" }) {
                    session.send("media_player", "volume_set", data: ["volume_level": .number($0 / 100)],
                                 target: ["entity_id": .string(entity.entityId)])
                }
            }
        }
    }
}

private struct VacuumControls: View {
    let entity: HAEntity
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer
        let state = entity.state
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                // the robot's own words say more than its state ("Reinigt Küche")
                if let status = entity.attributes["status"]?.string {
                    Text(status).hpText(.subhead).foregroundStyle(.glas(.label2))
                }
                if let battery = entity.attributes["battery_level"]?.number {
                    HStack(spacing: 4) {
                        HPIcon("lucide.battery", size: 16, strokeWidth: 1.75)
                        Text(l.number(battery, maxDecimals: 0) + "\u{00A0}%").hpText(.subhead)
                    }
                    .foregroundStyle(.glas(.label2))
                    .accessibilityElement(children: .combine)
                }
            }
            HPActionRow {
                if ["docked", "idle", "paused"].contains(state) {
                    HPActionButton(l.t(state == "paused" ? "cards.vacuum.resume" : "cards.vacuum.start"), icon: "lucide.play",
                                   label: l.t("cards.vacuum.startCleaningAria")) { run("start") }
                }
                if state == "cleaning" {
                    HPActionButton(l.t("cards.vacuum.pause"), icon: "lucide.pause") { run("pause") }
                }
                if state != "docked", state != "returning" {
                    HPActionButton(l.t("cards.vacuum.dock"), icon: "lucide.house", label: l.t("cards.vacuum.returnToDockAria")) { run("return_to_base") }
                }
            }
            .hpRowsMove(state)
        }
    }

    private func run(_ service: String) { session.run(entity.entityId, "vacuum", service, feel: .tap) }
}

/// Activates a scene, runs a script, presses a button.
private struct RunControl: View {
    let entity: HAEntity
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let action: ContextAction = switch entity.domain { case "scene": .activate; case "script": .run; default: .press }
        HPActionButton(model.localizer.t(action.titleKey), icon: "lucide.play") {
            if let s = action.service(entity.entityId) { session.run(entity.entityId, s.domain, s.service, feel: .success) }
        }
    }
}
