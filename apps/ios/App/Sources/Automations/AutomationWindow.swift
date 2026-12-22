import SwiftUI
import HAPulseKit
import HAPulseUI

/// An automation's window (only the app has one): its switch, today's runs by hour, what started them and when it ran. In
/// the inspector on the iPad, a sheet on the phone. No "run now": Home Assistant would skip the automation's conditions.
struct AutomationWindow: View {
    let item: AutomationItem
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @State private var hour: Int?
    @State private var showsAll = false

    /// Runs in the window; the rest is behind "Alle".
    private static let few = 5

    var body: some View {
        let words = AutomationWords(model.localizer, session), l = words.l
        let store = nav.automations.runs
        let runs = (store.runs ?? []).filter { $0.id == item.id }
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    HPDetailHeader(icon: "lucide.workflow", title: item.name,
                                   subtitle: [nav.automations.room(item), words.group(item.category)].compactMap { $0 }.joined(separator: " · "),
                                   tone: nil, closeLabel: l.t("common.close")) { nav.automationWindow = nil }
                        .accessibilityIdentifier("hp.automation.head")
                    VStack(alignment: .leading, spacing: 20) {
                        HPListGroup {
                            HStack(spacing: 8) {
                                Text(l.t(item.state == .unavailable ? "entityState.unavailable" : "automations.window.active")).hpText(.body)
                                    .foregroundStyle(.glas(item.state == .unavailable ? .label2 : .label))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .accessibilityHidden(true)
                                AutomationSwitch(item: item).padding(.trailing, -6)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 2)
                        }
                        if !runs.isEmpty {
                            day(runs, words)
                            triggers(runs, words)
                        }
                        ran(runs, words, failed: store.failed && store.runs == nil)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
            .background(.glas(.bg))
            .toolbarVisibility(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $showsAll) { all(runs, words) }
        }
    }

    private func day(_ runs: [AutomationRun], _ words: AutomationWords) -> some View {
        let hours = AutomationRuns.hours(runs, calendar: words.calendar)
        let title = hour.map(words.hours) ?? words.l.t("entityDetail.today"), count = words.times(hour.map { hours[$0] } ?? runs.count)
        return VStack(alignment: .leading, spacing: 4) {
            DevicesHead(title: title, note: count)
            HPHourBars(hours, selection: $hour, height: 72, marks: words.marks.at, end: words.marks.end,
                       label: words.l.t("automations.day.chartAria"), valueText: "\(title), \(count)")
                .padding(EdgeInsets(top: 14, leading: 16, bottom: 12, trailing: 16))
                .background(.glas(.group), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .accessibilityIdentifier("hp.automation.day")
        }
    }

    /// What started today's runs, with bars relative to the most frequent.
    @ViewBuilder
    private func triggers(_ runs: [AutomationRun], _ words: AutomationWords) -> some View {
        let found = AutomationRuns.triggers(runs)
        if let most = found.first?.count {
            VStack(alignment: .leading, spacing: 4) {
                DevicesHead(title: words.l.t("automations.window.triggers"), note: "")
                HPListGroup(separatorInset: 60) {
                    ForEach(found, id: \.trigger) { t in
                        HStack(spacing: 12) {
                            HPIcon(words.icon(t.trigger), size: 18, strokeWidth: 2)
                                .foregroundStyle(.glas(.label2))
                                .frame(width: 32, height: 32)
                                .background(.glas(.fill), in: Circle())
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 6) {
                                Text(verbatim: words.trigger(t.trigger) ?? "").hpText(.body).foregroundStyle(.glas(.label))
                                Capsule().fill(.glas(.fill)).frame(height: 6)
                                    .overlay(alignment: .leading) {
                                        GeometryReader { g in
                                            Capsule().fill(.glas(.chartNetz)).frame(width: g.size.width * CGFloat(t.count) / CGFloat(most))
                                        }
                                    }
                                    .accessibilityHidden(true)
                            }
                            Text(verbatim: words.times(t.count)).hpText(.subhead).monospacedDigit().foregroundStyle(.glas(.label2))
                                .hpCounting(words.times(t.count))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .frame(minHeight: 60)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hp.automation.triggers")
        }
    }

    /// The last runs of today; without one the time of the last run Home Assistant remembers.
    private func ran(_ runs: [AutomationRun], _ words: AutomationWords, failed: Bool) -> some View {
        let l = words.l
        return VStack(alignment: .leading, spacing: 4) {
            if runs.count > Self.few {
                HPCardHead(l.t("automations.window.runs"), link: l.t("automations.activity.all")) { showsAll = true }
                    .padding(.horizontal, 4)
            } else {
                DevicesHead(title: l.t("automations.window.runs"), note: "")
            }
            HPListGroup {
                if runs.isEmpty {
                    HPListRow(words.when(item.lastRun))
                } else {
                    ForEach(Array(runs.prefix(Self.few).enumerated()), id: \.offset) { row($0.element, words) }
                }
            }
            if failed {
                Text(l.t("entityDetail.historyFailed")).hpText(.footnote).foregroundStyle(.glas(.label2)).padding(.horizontal, 16)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.automation.runs")
    }

    private func row(_ r: AutomationRun, _ words: AutomationWords) -> some View {
        HPListRow(words.trigger(r.trigger) ?? words.l.t("automations.window.runs")) {
            Text(verbatim: words.seconds(r.when)).hpText(.subhead).monospacedDigit().foregroundStyle(.glas(.label2))
        }
    }

    /// All runs of the day.
    private func all(_ runs: [AutomationRun], _ words: AutomationWords) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(runs.enumerated()), id: \.offset) { i, r in
                    row(r, words).overlay(alignment: .top) {
                        if i > 0 { Rectangle().fill(.glas(.sep)).frame(height: 0.5).padding(.leading, 16).accessibilityHidden(true) }
                    }
                }
            }
            .background(.glas(.group), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(16)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hp.automation.allRuns")
        }
        .background(.glas(.bg))
        .navigationTitle(words.l.t("automations.window.runs"))
        .toolbarTitleDisplayMode(.inline)
        .toolbarVisibility(.visible, for: .navigationBar)
    }
}
