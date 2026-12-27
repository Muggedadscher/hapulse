import HAPulseKit
import HAPulsePush
import HAPulseUI
import SwiftUI

/// "Verbindungen" → "Mitteilungen", for admins: is the service there, when did it last send something, does it have
/// Apple's key; below it everybody's devices, so one sees who gets nothing; and a try on this device. The demo home shows
/// its samples there instead.
struct PushConnection: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(DoorbellModel.self) private var doorbell
    @State private var overview: Push.Overview?
    @State private var failed = false
    @State private var device: Push.Device?
    @State private var testing = false
    /// what came of the try, and whether it went well
    @State private var result: (text: String, ok: Bool)?
    private let center = PushCenter.shared

    var body: some View {
        let l = model.localizer
        VStack(alignment: .leading, spacing: 20) {
            service(l)
            if let devices = overview?.devices { list(devices, l) }
            test(l)
        }
        .task(id: center.told) { await load() }
        .navigationDestination(item: $device) { d in
            PushDevicePage(device: d) { await load() }.pageTitle(d.name, pushed: true).hpPageToolbar()
        }
    }

    private func load() async {
        guard let service = center.service(session) else {
            failed = true
            return
        }
        do {
            overview = try await service.overview()
            failed = false
        } catch is CancellationError {
        } catch {
            overview = nil
            failed = true
        }
    }

    // MARK: the service

    private func service(_ l: Localizer) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HPListGroup(separatorInset: SettingLine.inset, surface: .card) {
                PushValueRow(icon: "lucide.circle-check", title: l.t("notify.admin.service"),
                             value: l.t(failed ? "connections.unreachable" : overview == nil ? "connections.checking" : "connections.connected"), warns: failed)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("hp.notify.admin.service")
                if let o = overview {
                    PushValueRow(icon: "lucide.send", title: l.t("notify.admin.last"), value: last(o, l))
                        .accessibilityElement(children: .combine)
                    PushValueRow(icon: "lucide.key-round", title: l.t("notify.admin.key"),
                                 value: l.t(o.hasKey ? "notify.admin.key.there" : "notify.admin.key.missing"), warns: !o.hasKey)
                        .accessibilityElement(children: .combine)
                }
            }
            if let o = overview, !o.homeConnected { problem(l.t("notify.admin.homeLost")) }
            if overview?.problem == true { problem(l.t("notify.admin.problem")) }
            SettingFoot(l.t("notify.admin.foot"))
        }
    }

    private func problem(_ text: String) -> some View {
        Text(text).hpText(.footnote).foregroundStyle(.glas(.redInk)).padding(.horizontal, 16)
    }

    /// Today the time, before that how long ago.
    private func last(_ o: Push.Overview, _ l: Localizer) -> String {
        guard let ms = o.lastAt else { return l.t("notify.admin.none") }
        let at = Date(timeIntervalSince1970: ms / 1000)
        return Calendar.current.isDateInToday(at) ? PoolText(l).time(at) : ChipWindows.relativeTime(l, since: at, now: .now)
    }

    // MARK: the devices

    private func list(_ devices: [Push.Device], _ l: Localizer) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HPCardHead(l.t("notify.devices"), icon: "lucide.smartphone")
                .accessibilityAddTraits(.isHeader)
            if !devices.isEmpty {
                HPListGroup(separatorInset: 52, surface: .card) {
                    ForEach(devices) { d in
                        Button { device = d } label: {
                            SettingsRow(icon: d.pad ? "lucide.tablet" : "lucide.smartphone", title: d.name,
                                        note: "\(d.user) · \(PushText.device(d.state, l))") { RowChevron() }
                        }
                        .buttonStyle(.plain)
                        .hpPointer(.row)
                        .accessibilityIdentifier("hp.notify.device.\(d.id == center.deviceID ? "this" : d.id)")
                    }
                }
            }
            SettingFoot(l.t("notify.devices.foot"))
        }
    }

    // MARK: a try

    @ViewBuilder
    private func test(_ l: Localizer) -> some View {
        let demo = center.isDemo
        VStack(alignment: .leading, spacing: 8) {
            HPListGroup(surface: .card) {
                HStack(spacing: 12) {
                    SettingIcon("lucide.bell")
                    SettingWords(title: demo ? l.t("notify.demo.title") : l.t("notify.test", ["device": .text(PushCenter.pad ? "iPad" : "iPhone")]))
                    Spacer(minLength: 8)
                    if demo {
                        Menu {
                            ForEach(PushSample.kinds, id: \.self) { kind in
                                Button(name(kind, l)) { show(kind, l) }
                            }
                            Section(l.t("notify.live")) {
                                Button(l.t("live.demo.oven")) { show(.oven, l) }
                                if let door = session.inventorySorted.first(where: { Garage.isGarageDoor($0) }) {
                                    Button(session.name(of: door)) { show(.garage, l) }
                                }
                            }
                        } label: { send(l) }
                            .accessibilityIdentifier("hp.notify.demo.send")
                    } else {
                        Button { sendTest(l) } label: { send(l) }
                            .buttonStyle(.plain)
                            .hpPointer(.text)
                            .disabled(testing || failed)
                            .accessibilityIdentifier("hp.notify.test.send")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .frame(minHeight: 52)
            }
            if let result {
                Text(result.text).hpText(.footnote).foregroundStyle(.glas(result.ok ? .label2 : .redInk)).padding(.horizontal, 16)
                    .accessibilityIdentifier("hp.notify.test.result")
            } else if demo {
                SettingFoot(l.t("notify.demo.foot"))
            }
        }
    }

    private func send(_ l: Localizer) -> some View {
        Text(l.t("notify.test.send")).hpText(.headline).foregroundStyle(.accentPart(.accentInk))
            .opacity(testing ? 0.4 : 1)
            .frame(minHeight: 44).contentShape(Rectangle())
    }

    private func name(_ kind: PushNote.Kind, _ l: Localizer) -> String {
        switch kind {
        case .smoke, .gas, .leak, .alarm: l.t("notify.danger.\(kind.rawValue)")
        case .fault: l.t("notify.faults")
        default: l.t("notify.\(kind.rawValue)")
        }
    }

    private func show(_ kind: PushNote.Kind, _ l: Localizer) {
        session.feel(.tap)
        result = nil
        Task {
            if await !center.show(kind, .of(session, doorbell, l), after: 5) { tell(l.t("notify.test.denied"), ok: false) }
        }
    }

    private func show(_ card: HouseActivity.Kind, _ l: Localizer) {
        session.feel(.tap)
        result = nil
        Task {
            if await !center.show(card, session) { tell(l.t("notify.live.denied"), ok: false) }
        }
    }

    private func sendTest(_ l: Localizer) {
        guard !testing, let service = center.service(session) else { return }
        testing = true
        result = nil
        Task {
            let r = (try? await service.test(device: center.deviceID)) ?? .failed
            let key = switch r {
            case .ok: "notify.test.sent"
            case .denied, .unasked: "notify.test.denied"
            default: "notify.test.\(r.rawValue)"
            }
            session.feel(r == .ok ? .success : .failure)
            tell(l.t(key), ok: r == .ok)
            testing = false
            await load()
        }
    }

    private func tell(_ text: String, ok: Bool) {
        result = (text, ok)
        AccessibilityNotification.Announcement(text).post()
    }
}

/// One device: whose it is, whether it gets anything, when HAPulse was last opened there, and taking it off the list.
private struct PushDevicePage: View {
    let device: Push.Device
    let changed: () async -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var asking = false
    @State private var removing = false
    @State private var failed = false

    var body: some View {
        let l = model.localizer
        PageScroll(readableWidth: 700) {
            HPListGroup(separatorInset: SettingLine.inset, surface: .card) {
                PushValueRow(icon: "lucide.user", title: l.t("notify.device.person"), value: device.user)
                    .accessibilityElement(children: .combine)
                PushValueRow(icon: "lucide.bell", title: l.t("notify.device.state"), value: PushText.device(device.state, l), warns: device.state != .active)
                    .accessibilityElement(children: .combine)
                PushValueRow(icon: "lucide.clock", title: l.t("notify.device.seen"),
                             value: ChipWindows.relativeTime(l, since: Date(timeIntervalSince1970: device.seenAt / 1000), now: .now))
                    .accessibilityElement(children: .combine)
            }
            VStack(alignment: .leading, spacing: 8) {
                HPListGroup(surface: .card) {
                    Button(role: .destructive) { asking = true } label: {
                        Text(l.t("notify.device.remove")).hpText(.body).foregroundStyle(.glas(.redInk))
                            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                            .padding(.horizontal, 16)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .hpPointer(.row)
                    .disabled(removing)
                    .accessibilityIdentifier("hp.notify.device.remove")
                    .confirmationDialog(l.t("notify.device.remove"), isPresented: $asking, titleVisibility: .visible) {
                        Button(l.t("notify.device.remove"), role: .destructive) { remove() }
                    } message: {
                        Text(l.t("notify.device.remove.foot"))
                    }
                }
                if failed {
                    Text(l.t("notify.test.failed")).hpText(.footnote).foregroundStyle(.glas(.redInk)).padding(.horizontal, 16)
                } else {
                    SettingFoot(l.t("notify.device.remove.foot"))
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.notify.device.page")
    }

    private func remove() {
        guard !removing, let service = PushCenter.shared.service(session) else { return }
        removing = true
        failed = false
        Task {
            do {
                try await service.forget(device: device.id)
                PushCenter.shared.removed(device.id)
                session.feel(.success)
                await changed()
                dismiss()
            } catch {
                session.feel(.failure)
                failed = true
            }
            removing = false
        }
    }
}
