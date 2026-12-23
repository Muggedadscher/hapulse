import SwiftUI
import HAPulseKit
import HAPulseUI

/// Everything that does not answer, sorted by what one can do about it (the web only counts it): devices in rooms that are
/// gone altogether, those that answer in part, and what belongs to no room, by integration. A tap opens the device.
struct UnavailablePage: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @State private var home = SystemHome()
    @State private var allPartly = false
    @State private var integration: Integration?

    private struct Integration: Hashable {
        /// nil: Home Assistant does not say which
        let platform: String?
    }

    var body: some View {
        let l = model.localizer
        let out = session.unavailable(l, home)
        PageScroll(readableWidth: 700) {
            if out.count == 0 {
                ChipWindowEmpty(icon: "lucide.circle-check", title: l.t("system.unavailable.none"), text: "")
                    .accessibilityIdentifier("hp.system.unavailable.none")
            }
            if !out.rooms.isEmpty { rooms(out, l) }
            if !out.partly.isEmpty { partly(out.partly, l) }
            if !out.elsewhere.isEmpty { elsewhere(out.elsewhere, l) }
        }
        .systemHome($home)
        .hpAnimation(HPMotion.smooth, value: allPartly)
        .navigationDestination(item: $integration) { i in
            IntegrationPage(platform: i.platform).pageTitle(Devices.integrationLabel(i.platform, l), pushed: true).hpPageToolbar()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.system.unavailablePage")
        .hpRefreshable()
    }

    private func devices(_ n: Int, _ l: Localizer) -> String { l.t("devices.hero.deviceCount", ["count": .number(Double(n))]) }

    private func rooms(_ out: SystemPage.Unavailable, _ l: Localizer) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            DevicesHead(title: l.t("system.unavailable.roomsOut"), count: out.devicesOut, l: l, text: devices(out.devicesOut, l))
            VStack(alignment: .leading, spacing: 16) {
                ForEach(out.rooms) { room in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: room.name).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label2))
                            .padding(.horizontal, 4)
                            .accessibilityAddTraits(.isHeader)
                        HPListGroup(separatorInset: 60, surface: .card) { ForEach(room.devices) { row($0, l) } }
                    }
                }
            }
        }
    }

    private func partly(_ items: [SystemPage.Unavailable.Item], _ l: Localizer) -> some View {
        // four stand for the rest, unless that would hide a single one
        let folded = !allPartly && items.count > 5
        return VStack(alignment: .leading, spacing: 4) {
            DevicesHead(title: l.t("system.unavailable.roomsPartly"), count: items.count, l: l, text: devices(items.count, l))
            SystemListGroup {
                ForEach(folded ? Array(items.prefix(4)) : items) { row($0, l) }
            } last: {
                if folded {
                    MoreRow(text: l.t("system.batteries.more", ["count": .number(Double(items.count - 4))]), id: "hp.system.unavailable.more") {
                        allPartly = true
                    }
                }
            }
        }
    }

    private func elsewhere(_ items: [SystemPage.Unavailable.Integration], _ l: Localizer) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            DevicesHead(title: l.t("system.unavailable.elsewhere"), count: items.reduce(0) { $0 + $1.entityIds.count }, l: l,
                        text: l.t("system.unavailable.entityCount", ["count": .number(Double(items.reduce(0) { $0 + $1.entityIds.count }))]))
            HPListGroup(surface: .card) {
                ForEach(items) { i in
                    Button { integration = Integration(platform: i.platform) } label: {
                        HPListRow(Devices.integrationLabel(i.platform, l), minHeight: 50) {
                            Text(verbatim: l.number(Double(i.entityIds.count))).hpText(.body).foregroundStyle(.glas(.label2))
                            RowChevron()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .hpPointer(.row)
                    .accessibilityIdentifier("hp.system.unavailable.integration.\(i.id)")
                }
            }
        }
    }

    private func row(_ item: SystemPage.Unavailable.Item, _ l: Localizer) -> some View { UnavailableRow(item: item, icon: home.icon(item.id, else: "cpu")) }
}

extension HomeSession {
    /// What does not answer; like the devices without what is hidden, with Sentinel also Home Assistant's cameras.
    func unavailable(_ l: Localizer, _ home: SystemHome) -> SystemPage.Unavailable {
        SystemPage.unavailable(entities.entities, registries ?? Registries(), devices: home.devices.isEmpty ? nil : home.devices,
                               hidden: hiddenEverywhere, locale: Locale(identifier: l.locale.rawValue))
    }
}

/// A device with how much of it does not answer ("5 von 5").
private struct UnavailableRow: View {
    let item: SystemPage.Unavailable.Item
    let icon: String
    @Environment(AppModel.self) private var model
    @Environment(WindowNav.self) private var nav

    var body: some View {
        let l = model.localizer
        let source = "unavailable.\(item.id)"
        let selected = !nav.compact && nav.deviceWindow?.id == item.id
        Button { nav.showDeviceWindow(item.device, from: source) } label: {
            HPListRow(item.device.name, subtitle: Devices.integrationLabel(item.device.integration, l), icon: icon, minHeight: 52) {
                Text(verbatim: l.t("system.unavailable.partOf", ["down": .number(Double(item.down)), "total": .number(Double(item.total))]))
                    .hpText(.subhead).monospacedDigit().foregroundStyle(.glas(.label2))
                RowChevron()
            }
            .background { if selected { Rectangle().fill(.accentPart(.accentSoft)) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hpPointer(.row)
        .hpZoomSource(source)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("hp.system.unavailable.device.\(item.id)")
    }
}

/// What of one integration does not answer and belongs to no room.
private struct IntegrationPage: View {
    let platform: String?
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @State private var home = SystemHome()

    var body: some View {
        let l = model.localizer
        let ids = session.unavailable(l, home).elsewhere.first { $0.platform == platform }?.entityIds ?? []
        PageScroll(readableWidth: 700) {
            if ids.isEmpty {
                ChipWindowEmpty(icon: "lucide.circle-check", title: l.t("system.unavailable.none"), text: "")
            }
            LazyVStack(spacing: 0) {
                ForEach(ids, id: \.self) { id in
                    let source = "unavailable.\(id)"
                    Button { nav.showDetail(id, from: source) } label: {
                        HPListRow(session.settings.ownName(id) ?? session.entities[id]?.friendlyName ?? id, minHeight: 50) { RowChevron() }
                            .lazyGroupRow(first: id == ids.first, last: id == ids.last)
                    }
                    .buttonStyle(.plain)
                    .hpPointer(.row)
                    .hpZoomSource(source)
                    .accessibilityIdentifier("hp.system.unavailable.entity.\(id)")
                }
            }
        }
        .systemHome($home)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.system.integrationPage")
        .hpRefreshable()
    }
}
