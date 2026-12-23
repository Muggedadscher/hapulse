import SwiftUI
import HAPulseKit
import HAPulseUI

/// The energy page (web `pages/Energy.tsx`, Glas): the tafel with the period, then the cards in the user's order
/// (`energySectionOrder`, hidden ones left out) on the overview's grid: battery, consumption by origin, solar by
/// destination, devices, water, gas. An admin edits the page like the web: "Bearbeiten" shows every card with a bar
/// (size, order, hide, hide on phones), saved for everybody (`HomeSession.updateLayout`); besides the web's arrows a card
/// can be dragged to its place (iOS 27 `reorderable`). The web's "Now" card and the
/// battery's controls come later. While another period loads, the last one stays dimmed; not set up in Home
/// Assistant, the page says so.
/// The statistics come again every hour (the web loads them once a visit).
struct EnergyPageView: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(AppController.self) private var app
    @Environment(WindowNav.self) private var nav
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    /// like the web, not kept: "Heute" when the page opens
    @State private var period: EnergyPagePeriod = .today
    @State private var store = EnergyPageStore()
    /// The battery's window, opened by the battery card: the page keeps it, so it stays when the card goes.
    @State private var openBattery: OpenBattery?
    /// Edit mode (web `uiStore.editMode`); ends when the page changes or editing is no longer allowed.
    @State private var editing = false

    var body: some View {
        let l = model.localizer
        TimelineView(.everyMinute) { context in
            let now = max(context.date, Date.now)
            PageScroll {
                switch store.phase(period, now: now) {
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
        }
        .sheet(item: $openBattery) { open in
            // the window steers the battery: a refused command shows its notice over the sheet
            BatteryWindow(prefs: open.prefs) { openBattery = nil }.hpFeedback()
        }
        .toolbar {
            if session.canEditLayout, case .ready = store.phase(period, now: .now) {
                ToolbarItem(placement: .primaryAction) {
                    Button(editing ? l.t("glas.edit.done") : l.t("glas.edit.label")) {
                        withAnimation(.snappy) { editing.toggle() }
                    }
                    .accessibilityLabel(editing ? l.t("editToggle.doneTitle") : l.t("editToggle.editTitle"))
                    .accessibilityIdentifier("hp.energyPage.edit")
                }
            }
        }
        // a keyboard shortcut can change the page under the open sheet
        .onChange(of: nav.selection) {
            openBattery = nil
            editing = false
        }
        .onChange(of: session.canEditLayout) { _, allowed in
            if !allowed { editing = false }
        }
        .task(id: Request(period: period, connected: connected)) {
            guard connected else { return }
            await store.run(session, period)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.energyPage")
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
        let ids = editing
            ? EnergyLayout.editSections(data.dashboard, now: false, battery: battery, order: order)
            : EnergyPage.sections(data.dashboard, now: false, battery: battery, order: order,
                                  hidden: c.strings("hiddenEnergySections"), mobileHidden: c.strings("mobileHiddenEnergySections"),
                                  compact: sizeClass == .compact)
        return OverviewGrid(singleColumn: typeSize.isAccessibilitySize) {
            ForEach(ids, id: \.self) { id in
                editable(id, ids: ids) {
                    switch id {
                    case "hero": EnergyTafelCard(data: data, stale: stale, period: $period, currency: session.currency)
                    case "battery": EnergyBatteryCard(prefs: data.prefs, now: now) { openBattery = OpenBattery(prefs: data.prefs) }
                    case "usage": EnergyUsageCard(data: data)
                    case "solar": EnergySolarCard(data: data)
                    case "devices": EnergyDevicesCard(dashboard: data.dashboard)
                    case "water": EnergyMeterCard(kind: .water, dashboard: data.dashboard)
                    case "gas": EnergyMeterCard(kind: .gas, dashboard: data.dashboard)
                    default: EmptyView()
                    }
                }
                // every card at .5 while another period loads; the tafel dims its figures, its segment stays
                .opacity(stale && id != "hero" ? 0.5 : 1)
                .animation(.easeOut(duration: 0.2), value: stale)
                .layoutValue(key: OverviewGrid.Span.self, value: EnergyPage.span(id, stored: c.customization["energySectionSpans"]))
            }
            .reorderable()
        }
        // dragged to its place while editing, saved like the arrows (the arrows stay for VoiceOver and the keyboard)
        .reorderContainer(for: String.self, itemID: \.self, isEnabled: editing) { difference in
            guard let id = difference.sources.first else { return }
            let before: String? = switch difference.destination.position {
            case .before(let other): other
            case .end: nil
            }
            guard let next = EnergyLayout.dragged(id, before: before, shown: ids, stored: session.settings.strings("energySectionOrder")) else { return }
            withAnimation(.snappy) { _ = session.updateLayout(["energySectionOrder": .array(next.map(JSONValue.string))]) }
        }
    }

    /// In edit mode: the bar above the card, a hidden card faded (web `overview-grid__cell--hidden`).
    @ViewBuilder
    private func editable(_ id: String, ids: [String], @ViewBuilder card: () -> some View) -> some View {
        if editing {
            let c = session.settings.customization
            let hidden = session.settings.strings("hiddenEnergySections").contains(id)
            let index = ids.firstIndex(of: id) ?? 0
            VStack(alignment: .leading, spacing: 8) {
                EnergyEditBar(id: id, name: model.localizer.t(EnergyEditBar.nameKey(id)), size: EnergyLayout.size(id, in: c),
                              first: index == 0, last: index == ids.count - 1, hidden: hidden,
                              mobileHidden: session.settings.strings("mobileHiddenEnergySections").contains(id),
                              onPreset: { session.updateLayout(EnergyLayout.sizePatch(id, $0, in: session.settings.customization)) },
                              onMove: { dir in
                                  guard let next = EnergyLayout.moved(id, by: dir, shown: ids, stored: session.settings.strings("energySectionOrder")) else { return }
                                  withAnimation(.snappy) { _ = session.updateLayout(["energySectionOrder": .array(next.map(JSONValue.string))]) }
                              },
                              onToggleHidden: { session.updateLayout(EnergyLayout.toggled("hiddenEnergySections", id, in: session.settings.customization)) },
                              onToggleMobileHidden: { session.updateLayout(EnergyLayout.toggled("mobileHiddenEnergySections", id, in: session.settings.customization)) })
                // a card in edit mode is moved, not used (as on the Home Screen): its head's link is off, and a
                // clear layer over head and card takes every touch, so a press anywhere on it lifts it and nothing
                // opens (VoiceOver still reads the card; it moves cards with the bar's arrows)
                card()
                    .environment(\.hpCardLinksOff, true)
                    .overlay { Color.clear.contentShape(Rectangle()).accessibilityHidden(true) }
                    .opacity(hidden ? 0.4 : 1)
            }
        } else {
            card()
        }
    }
}
