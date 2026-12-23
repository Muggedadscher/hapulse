import SwiftUI
import HAPulseKit
import HAPulseUI

/// A device with all its entities (web `DeviceDetailsModal`, `DeviceEntityRow`): what it is and where, then its controls,
/// sensors, settings and diagnoses, each to be used in its row; a tap on the name opens the entity's detail with its
/// history (the web has none here). In the inspector on the iPad, a sheet on the phone. Unlocking and opening a garage door
/// ask first, like everywhere (`GuardedActions`). Favourites and hiding (the web's stars and eyes) come with a later stage.
struct DeviceWindow: View {
    let device: DeviceModel
    /// As a sheet it presents the detail itself, on top; the inspector shows the detail in its own place (`DetailInspector`).
    var presentsDetail = false
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @State private var lock: LockRequest?
    @State private var door: DoorRequest?

    var body: some View {
        let l = model.localizer
        let face = DeviceFace(device, session)
        let place = [device.areaName, Devices.integrationLabel(device.integration, l)].compactMap { $0 }.joined(separator: " · ")
        let make = [device.manufacturer, device.model].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        ScrollView {
            VStack(spacing: 0) {
                HPDetailHeader(icon: face.icon, title: device.name, subtitle: place, caption: make.isEmpty ? nil : make, tone: face.tone,
                               subtitleLines: 2, closeLabel: l.t("common.close")) { nav.deviceWindow = nil }
                    .accessibilityIdentifier("hp.device.head")
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(Devices.groups(device), id: \.category) { group in
                        VStack(alignment: .leading, spacing: 4) {
                            DevicesHead(title: l.t(group.category.titleKey), count: group.entities.count, l: l)
                            HPListGroup {
                                ForEach(group.entities) { ref in
                                    if let e = session.entities[ref.entityId] {
                                        DeviceEntityRow(entity: e, name: name(ref), lock: $lock, door: $door)
                                    }
                                }
                            }
                        }
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("hp.device.group.\(group.category.rawValue)")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .background(.glas(.bg))
        .lockRequests($lock)
        .doorRequests($door)
        .sheet(item: Binding(get: { presentsDetail ? session.device(nav.detailID) : nil }, set: { if $0 == nil { nav.detailID = nil } })) { d in
            DeviceDetail(device: d)
                .hpFeedback()
                .presentationDetents([.medium, .large])
                .hpSheetSurface()
        }
    }

    /// The user's own name as it is, else Home Assistant's without the device's in front.
    private func name(_ ref: DeviceEntityRef) -> String {
        session.settings.ownName(ref.entityId) ?? Devices.rowName(ref.name, device: device.name)
    }
}

/// An entity's row: its name and, by its kind, what the web offers there. What only measures or does not answer shows its
/// state and leads to the detail.
private struct DeviceEntityRow: View {
    let entity: HAEntity
    let name: String
    @Binding var lock: LockRequest?
    @Binding var door: DoorRequest?
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The largest text is three times the usual: half of it is still large, and "Hintergrundbeleuchtung" stays whole.
    private var smallestName: CGFloat { typeSize.isAccessibilitySize ? 0.5 : 0.8 }

    var body: some View {
        let l = model.localizer
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 8))
        Group {
            if let control = control(l) {
                layout {
                    detailButton {
                        HPWordText(name, style: .body, lineLimit: 4, smallest: smallestName)
                            .foregroundStyle(.glas(.label)).multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    control
                }
            } else {
                let state = stateText(l)
                detailButton {
                    HStack(spacing: 8) {
                        layout {
                            HPWordText(name, style: .body, lineLimit: 4, smallest: smallestName).foregroundStyle(.glas(.label))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(verbatim: state).hpText(.body).foregroundStyle(.glas(.label2))
                                .multilineTextAlignment(stacked ? .leading : .trailing)
                                .lineLimit(3)
                                .hpCounting(state)
                        }
                        RowChevron()
                    }
                    .frame(minHeight: 44)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.device.row.\(entity.entityId)")
    }

    private func detailButton<Label: View>(@ViewBuilder _ label: () -> Label) -> some View {
        Button { nav.showDetail(entity.entityId) } label: { label().contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .hpPointer(.text)
    }

    private func stateText(_ l: Localizer) -> String { ShellDevice.make(entity, room: nil).stateText(l, session) }

    // MARK: Controls

    /// nil: only the state. An entity that does not answer has nothing to set.
    private func control(_ l: Localizer) -> AnyView? {
        guard entity.state != "unavailable" else { return nil }
        let id = entity.entityId, domain = entity.domain
        func row(_ key: String) -> String { l.t("devices.row.\(key)", ["name": .text(name)]) }
        func run(_ service: String, feel: HomeSession.Feedback.Kind = .tap) { session.run(id, domain, service, feel: feel) }
        switch DeviceRowControl(entity) {
        case .toggle(let on):
            // on or off, not "toggle": a second tap before the answer of a slow device must not undo the first
            return AnyView(Toggle(name, isOn: Binding(get: { on }, set: { run($0 ? "turn_on" : "turn_off") }))
                .hpSwitch(showsLabel: false)
                .padding(.trailing, -6)) // the track on the row's edge, inside its hit area of 64
        case .lock(let locked, let busy):
            return AnyView(RowAction(title: l.t(locked ? "security.locks.unlock" : "security.locks.lock"), name: name) {
                lock = LockRequest(service: locked ? .unlock : .lock, entity: entity)
            }
            .disabled(busy))
        case .climate:
            return SetpointStepper(climate: entity, session, l).map { AnyView($0) }
        case .number(let n):
            return AnyView(SetpointStepper(reported: n.value, range: n.min...max(n.min, n.max), label: name, lower: row("decreaseAria"),
                                           raise: row("increaseAria"), text: { n.text($0, l) }, next: { n.stepped(from: $0, up: $1) }) {
                try await session.call(domain, "set_value", data: ["value": .number($0)], target: ["entity_id": .string(id)])
            })
        case .garage(let canOpen, let canStop, let canClose):
            return AnyView(RowButtons {
                RowButton("lucide.chevron-up", row("openAria"), name) { door = DoorRequest(action: .open, entity: entity) }.disabled(!canOpen)
                if canStop { RowButton("lucide.square", row("stopAria"), name, size: 14) { door = DoorRequest(action: .stop, entity: entity) } }
                RowButton("lucide.chevron-down", row("closeAria"), name) { door = DoorRequest(action: .close, entity: entity) }.disabled(!canClose)
            })
        case .cover:
            return AnyView(RowButtons {
                RowButton("lucide.chevron-up", row("openAria"), name) { run("open_cover") }
                RowButton("lucide.square", row("stopAria"), name, size: 14) { run("stop_cover") }
                RowButton("lucide.chevron-down", row("closeAria"), name) { run("close_cover") }
            })
        case .media(let playing):
            return AnyView(RowButtons {
                RowButton("lucide.skip-back", row("previousAria"), name) { run("media_previous_track") }
                RowButton(playing ? "lucide.pause" : "lucide.play", row(playing ? "pauseAria" : "playAria"), name) {
                    run(playing ? "media_pause" : "media_play")
                }
                RowButton("lucide.skip-forward", row("nextAria"), name) { run("media_next_track") }
            })
        case .vacuum(let cleaning):
            return AnyView(RowButtons {
                RowButton(cleaning ? "lucide.pause" : "lucide.play", row(cleaning ? "pauseAria" : "startAria"), name) { run(cleaning ? "pause" : "start") }
                RowButton("lucide.house", row("returnToDockAria"), name) { run("return_to_base") }
            })
        case .choice(let current, let options):
            return AnyView(choice(current, options, l))
        case .press:
            return AnyView(RowAction(title: row("pressLabel"), name: name) { run("press", feel: .success) })
        case .activate:
            return AnyView(RowAction(title: row("activateLabel"), name: name) { run("turn_on", feel: .success) })
        case .run:
            return AnyView(RowAction(title: row("runLabel"), name: name) { run("turn_on", feel: .success) })
        case .state:
            return nil
        }
    }

    /// The options in the menu of iOS, the current one with its check mark. The words are the integration's own.
    private func choice(_ current: String, _ options: [String], _ l: Localizer) -> some View {
        func word(_ option: String) -> String { option == "unknown" ? stateText(l) : option }
        return Menu {
            Picker(name, selection: Binding(get: { current }, set: { option in
                guard option != current else { return }
                session.send(entity.domain, "select_option", data: ["option": .string(option)], target: ["entity_id": .string(entity.entityId)], feel: .tap)
            })) {
                ForEach(options, id: \.self) { Text(verbatim: word($0)).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            HStack(spacing: 4) {
                Text(verbatim: word(current)).hpText(.body).lineLimit(2).multilineTextAlignment(.trailing)
                HPIcon("lucide.chevrons-up-down", size: 14, strokeWidth: 2).accessibilityHidden(true)
            }
            .foregroundStyle(.glas(.label2))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hpPointer(.text)
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityValue(Text(verbatim: word(current)))
    }
}

/// A word to tap at the end of a row ("Entriegeln", "Drücken"), like the locks window's.
private struct RowAction: View {
    let title: String
    let name: String
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            Text(verbatim: title).hpText(.subhead, weight: .semibold)
                .foregroundStyle(.glas(.label))
                .padding(.horizontal, 14)
                .frame(minHeight: 36)
                .background(.glas(.fill), in: Capsule())
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(HPPressButtonStyle())
        .opacity(enabled ? 1 : 0.4)
        .accessibilityLabel(Text(verbatim: "\(title), \(name)"))
    }
}

/// Symbols side by side at the end of a row, the last one on the row's edge.
private struct RowButtons<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 0) { content }.padding(.trailing, -12)
    }
}

/// A symbol to tap in a row, 44 × 44.
private struct RowButton: View {
    let icon: String
    let title: String
    let name: String
    let size: CGFloat
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    init(_ icon: String, _ title: String, _ name: String, size: CGFloat = 18, action: @escaping () -> Void) {
        self.icon = icon
        self.title = title
        self.name = name
        self.size = size
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HPIcon(icon, size: size, strokeWidth: 2)
                .foregroundStyle(.glas(.label))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(HPPressButtonStyle(scale: 0.9, pointer: .circle))
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(Text(verbatim: "\(title): \(name)"))
    }
}
