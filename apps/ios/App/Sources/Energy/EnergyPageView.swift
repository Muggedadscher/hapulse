import SwiftUI
import HAPulseKit
import HAPulseUI

/// The energy page (web `pages/Energy.tsx`, Glas): the tafel with the period, then the cards in the user's order
/// (`energySectionOrder`, hidden ones left out) on the overview's grid: battery, consumption by origin, solar by
/// destination, devices, water, gas. An admin edits the page like the web: "Bearbeiten" shows every card with a bar
/// (`Shell/PageEditing.swift`). The web's "Now" card and the
/// battery's controls come later. While another period loads, the last one stays dimmed; not set up in Home
/// Assistant, the page says so.
/// The cards stand there from the first moment, without their values until the statistics are in; whoever comes back finds
/// the last figures (`HomeSession.energyPage`). The statistics come again every hour.
struct EnergyPageView: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(AppController.self) private var app
    @Environment(WindowNav.self) private var nav
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    /// like the web, not kept: "Heute" when the page opens
    @State private var period: EnergyPagePeriod = .today
    /// The battery's window, opened by the battery card: the page keeps it, so it stays when the card goes.
    @State private var openBattery: OpenBattery?
    /// Edit mode (web `uiStore.editMode`).
    @State private var editing = false

    var body: some View {
        let l = model.localizer
        TimelineView(.everyMinute) { context in
            let now = max(context.date, Date.now)
            PageScroll {
                switch phase(now) {
                case .loading:
                    note(l.t("energy.loading"))
                case .failed:
                    note(l.t("energy.error"))
                case .notConfigured:
                    EnergyNotConfiguredCard(address: app.address)
                case .ready(let data, let stale):
                    cards(data, stale: stale, now: now)
                }
            }
            .hpArrives(ready)
        }
        .sheet(item: $openBattery) { open in
            // the window steers the battery: a refused command shows its notice over the sheet
            BatteryWindow(prefs: open.prefs) { openBattery = nil }.hpFeedback()
        }
        .pageEditButton($editing, available: filled, scope: "hp.energyPage")
        // a keyboard shortcut can change the page under the open sheet
        .onChange(of: nav.selection) {
            openBattery = nil
        }
        .task(id: Request(period: period, connected: connected)) {
            guard connected else { return }
            await session.energyPage.run(session, period)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.energyPage")
    }

    private func phase(_ now: Date) -> EnergyPageStore.Phase {
        session.energyPage.phase(period, start: session.energyStart, entities: session.entities.entities, now: now)
    }

    private var ready: Bool {
        if case .ready = phase(.now) { true } else { false }
    }

    /// With its figures.
    private var filled: Bool {
        if case .ready(let data, _) = phase(.now) { !data.blank } else { false }
    }

    private var connected: Bool {
        if case .connected = session.status { true } else { false }
    }

    private struct Request: Equatable {
        let period: EnergyPagePeriod
        let connected: Bool
    }

    private func note(_ text: String) -> some View {
        Text(text).hpText(.subhead).foregroundStyle(.glas(.label2))
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("hp.energyPage.note")
    }

    private func cards(_ data: EnergyPageStore.Loaded, stale: Bool, now: Date) -> some View {
        let c = session.settings
        let battery = data.setup.hasBattery && EnergyBattery.now(data.prefs, session.entities.entities, session.registries) != nil
        let order = c.strings("energySectionOrder")
        // in edit mode the hidden cards, too
        let ids = EnergyPage.sections(data.dashboard, now: false, battery: battery, order: order,
                                      hidden: editing ? [] : c.strings("hiddenEnergySections"),
                                      mobileHidden: editing ? [] : c.strings("mobileHiddenEnergySections"),
                                      compact: sizeClass == .compact)
        let level = !editing && sizeClass == .regular && !typeSize.isAccessibilitySize
        let flex = ids.map { id -> CardFlex in
            switch id {
            case "usage", "solar": data.blank || data.bars.contains(where: \.hasData) ? .stretch(Double(EnergyCard.give)) : .fixed
            case "battery": .stretch(Double(EnergyCard.give))
            case "devices": .stretch(CardFlex.spread * Double(max(0, data.dashboard.devices.count - 1)))
            default: .fixed
            }
        }
        // while editing in their order, so that a card moved with an arrow is seen to move
        return OverviewGrid(singleColumn: typeSize.isAccessibilitySize, maxColumns: 2, spans: ids.map { _ in 1 }, flex: level ? flex : nil,
                            halves: ids.map(EnergyPage.isHalf)) {
            ForEach(ids, id: \.self) { id in
                PageEditCard(.energy, id, shown: ids, editing: editing, scope: "hp.energyPage") {
                    switch id {
                    case "hero": EnergyTafelCard(data: data, stale: stale, period: $period, currency: session.currency)
                    case "battery": EnergyBatteryCard(prefs: data.prefs, now: now) { openBattery = OpenBattery(prefs: data.prefs) }
                    case "usage": EnergyUsageCard(data: data)
                    case "solar": EnergySolarCard(data: data)
                    case "devices": EnergyDevicesCard(dashboard: data.dashboard, blank: data.blank)
                    case "water": EnergyMeterCard(kind: .water, dashboard: data.dashboard, blank: data.blank)
                    case "gas": EnergyMeterCard(kind: .gas, dashboard: data.dashboard, blank: data.blank)
                    default: EmptyView()
                    }
                }
                // every card at .5 while another period loads; the tafel dims its figures, its segment stays
                .opacity(stale && id != "hero" ? 0.5 : 1)
                .animation(.easeOut(duration: 0.2), value: stale)
            }
            .reorderable()
        }
        .environment(\.hpLevel, level)
        .pageReorder(.energy, shown: ids, editing: editing, session: session)
    }
}
