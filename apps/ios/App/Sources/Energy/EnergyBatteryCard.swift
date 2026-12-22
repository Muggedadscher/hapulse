import SwiftUI
import HAPulseKit
import HAPulseUI

/// The battery on the energy page (web `EnergyBatteryCard`): the charge in its ring, what it does now (charging with
/// the power, full at about, lasts until about), its charge since midnight; "Details" opens its window. Read only: the
/// web's note that the battery has not taken the plan's time belongs to the steering, which the app does not have yet.
struct EnergyBatteryCard: View {
    let prefs: EnergyPrefs
    let now: Date
    let onOpen: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @State private var history = BatteryHistoryStore()

    var body: some View {
        let l = model.localizer
        if let detail = EnergyBattery.detail(prefs, session.entities.entities, session.registries, now: now) {
            let hasDetails = detail.modeRaw != nil || detail.chargeLimit != nil || detail.reserve != nil
            VStack(alignment: .leading, spacing: 10) {
                HPCardHead(l.t("energy.battery.title"), icon: "lucide.battery", link: hasDetails ? l.t("energy.battery.details") : nil,
                           action: hasDetails ? onOpen : nil)
                    .padding(.leading, 4)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("hp.energyPage.battery.head")
                HPCard {
                    VStack(alignment: .leading, spacing: 0) {
                        head(detail, l)
                        Text(l.t("energy.battery.today")).hpText(.footnote).foregroundStyle(.glas(.label2))
                            .padding(.top, 14)
                        today(detail).padding(.top, 6)
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hp.energyPage.battery")
            .task(id: Request(ids: detail.socIds, connected: connected)) {
                guard connected else { return }
                await history.run(session, ids: detail.socIds, capacities: detail.capacities)
            }
        }
    }

    private var connected: Bool {
        if case .connected = session.status { true } else { false }
    }

    private struct Request: Equatable {
        let ids: [String]
        let connected: Bool
    }

    private func head(_ detail: EnergyBattery.Detail, _ l: Localizer) -> some View {
        let words = BatteryText(l)
        let nowMs = Int64((now.timeIntervalSince1970 * 1000).rounded(.down))
        return HStack(spacing: 14) {
            ZStack {
                Circle().stroke(.glas(.fill), lineWidth: 7)
                Circle().trim(from: 0, to: max(0, min(100, detail.now.soc ?? 0)) / 100)
                    .stroke(.glas(.chartBattery), style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                HPIcon("lucide.zap", size: 24, strokeWidth: 2).foregroundStyle(.glas(.greenInk))
            }
            .padding(3.5)
            .frame(width: 64, height: 64)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                if let soc = detail.now.soc {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(verbatim: l.number(soc, maxDecimals: 0)).hpText(.figure).foregroundStyle(.glas(.label))
                        Text(verbatim: "%").font(.system(size: 17, weight: .semibold)).foregroundStyle(.glas(.label2))
                    }
                    .monospacedDigit()
                    if let state = detail.now.state {
                        let moving = (state == .charging || state == .discharging) && detail.power != nil
                        let rest = [moving ? detail.power.map(words.power) : nil, words.fullAt(detail.fullAt, now: nowMs),
                                    words.lastsUntil(detail.until, now: nowMs)].compactMap { $0 }
                        (Text(l.t("energy.battery.\(state.rawValue)"))
                            .fontWeight(state == .charging || state == .full || state == .reserve ? .semibold : .regular)
                            .foregroundStyle(.glas(state == .reserve ? .warnInk : state == .charging || state == .full ? .greenInk : .label2))
                         + Text(verbatim: rest.isEmpty ? "" : " · " + rest.joined(separator: " · ")).foregroundStyle(.glas(.label2)))
                            .hpText(.footnote)
                    }
                } else {
                    Text(l.t("energy.battery.unavailable")).hpText(.footnote).foregroundStyle(.glas(.label2))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hp.energyPage.battery.now")
    }

    /// The charge from midnight to now, a point every 5 minutes, the charge now at its end; the day to midnight.
    @ViewBuilder
    private func today(_ detail: EnergyBattery.Detail) -> some View {
        if let points = history.points {
            let cal = Calendar.current
            let nowMs = Int64((now.timeIntervalSince1970 * 1000).rounded(.down))
            let midnight = cal.startOfDay(for: now)
            let start = Int64((midnight.timeIntervalSince1970 * 1000).rounded(.down))
            let end = Int64(((cal.date(byAdding: .day, value: 1, to: midnight) ?? now).timeIntervalSince1970 * 1000).rounded(.down))
            let shown = points.enumerated().filter { $0.element.t >= start && $0.element.t < nowMs && $0.offset % 5 == 0 }.map(\.element)
                + (detail.now.soc.map { [BatteryHistory.Point(t: nowMs, v: $0)] } ?? [])
            SocChart(points: shown, start: start, end: end, reserve: detail.reserve, span: .day, wholeDay: true)
                // the axis' labels stay readable beside a chart 96 high; larger they run into each other
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .accessibilityLabel(model.localizer.t("energy.battery.chartAria",
                                                      ["value": .text(EnergyPageWords(model.localizer).percent(Int((shown.last?.v ?? 0).rounded())))]))
        } else {
            Color.clear.frame(height: 96 + 22)
        }
    }
}
