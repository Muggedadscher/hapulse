import SwiftUI
import HAPulseKit
import HAPulseUI

/// What the filter time goes by (web `PoolDetailsModal`): from which charge and which sun the pump runs, and the
/// schedule, whose times open as a page of the same window.
struct PoolDetailsWindow: View {
    let onClose: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    /// the times as they were when the page opened
    @State private var draft: Pool.ScheduleDraft?
    @State private var editing = false
    /// the open page holds something that is not saved, or saves right now
    @State private var held = false

    var body: some View {
        let l = model.localizer
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let pool = session.pool {
                        if pool.battery != nil || pool.sun != nil { PoolBatteryCard(pool: pool) }
                        if let schedule = pool.schedule { PoolScheduleCard(schedule: schedule) {
                            draft = Pool.ScheduleDraft(schedule)
                            editing = draft != nil
                        } }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .navigationTitle(l.t("pool.target.title"))
            .navigationBarTitleDisplayMode(.inline)
            .background(.glas(.sheetSolid))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close, action: onClose)
                        .tint(.primary)
                        .accessibilityLabel(l.t("common.close"))
                }
            }
            .navigationDestination(isPresented: $editing) {
                if let draft { PoolTimesPage(start: draft, held: $held) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hp.pool.window")
        }
        .environment(\.poolInWindow, true)
        .presentationDetents([.large])
        .hpSheetSurface()
        // a swipe down would drop the times that were set
        .interactiveDismissDisabled(held)
    }
}

/// The charge from which the battery runs the pump and the sun from which it runs anyway (web `PoolBatteryCard`).
private struct PoolBatteryCard: View {
    let pool: PoolState
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let l = model.localizer
        let text = PoolText(l)
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(spacing: 18))
        VStack(alignment: .leading, spacing: 6) {
            HPCardHead(l.t("pool.battery.title"), icon: "lucide.sun")
            PoolCard {
                if let battery = pool.battery {
                    layout {
                        PoolGauge(fraction: (battery.soc ?? 0) / 100, size: 96, tone: .green) {
                            Text(text.percent(battery.soc)).hpText(.title2, weight: .semibold)
                                .monospacedDigit()
                                .foregroundStyle(.glas(.label))
                                .hpCounting(text.percent(battery.soc))
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            PoolChipLabel(text: text.battery(battery.status), ok: battery.status == .surplus)
                            Text(l.t("pool.battery.soc")).hpText(.footnote).foregroundStyle(.glas(.label2))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(16)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(l.t("pool.battery.soc"))
                    .accessibilityValue("\(text.percent(battery.soc)), \(text.battery(battery.status))")
                    .accessibilityIdentifier("hp.pool.battery")
                    PoolHairline()
                    PoolLine(title: l.t("pool.battery.on")) { surplus(.on, battery.limits, l, text) }
                    PoolHairline()
                    PoolLine(title: l.t("pool.battery.off")) { surplus(.off, battery.limits, l, text) }
                }
                if let sun = pool.sun {
                    if pool.battery != nil { PoolHairline() }
                    PoolLine(title: l.t("pool.battery.sun"),
                             detail: sun.power.map { l.t("pool.battery.sunNow", ["power": .text(text.power($0, unit: sun.unit))]) }) {
                        PoolStepper(value: sun.threshold, range: PoolStepper.range(sun.range.min, sun.range.max), label: l.t("pool.battery.sun"),
                                    text: { text.power($0, unit: sun.unit) }, next: { sun.range.next($0, up: $1) }) { session.setPoolSunThreshold($0) }
                            .accessibilityIdentifier("hp.pool.sun")
                    }
                }
            }
            if let battery = pool.battery {
                if !battery.meter { PoolNote(l.t("pool.battery.noMeter")) }
                if battery.overLimit { PoolNote(l.t("pool.battery.overLimit", ["limit": .text(text.percent(battery.chargeLimit))])) }
            }
        }
    }

    private func surplus(_ edge: Pool.SurplusEdge, _ limits: Pool.Surplus, _ l: Localizer, _ text: PoolText) -> some View {
        let on = edge == .on
        // up to the other edge and its gap
        let range = on
            ? PoolStepper.range(max(limits.onRange.min, (limits.off ?? 0) + Pool.surplusGap), limits.onRange.max)
            : PoolStepper.range(limits.offRange.min, min(limits.offRange.max, (limits.on ?? 100) - Pool.surplusGap))
        return PoolStepper(value: on ? limits.on : limits.off, range: range, label: l.t(on ? "pool.battery.on" : "pool.battery.off"),
                           text: { text.percent($0) }, next: { value, up in
                               var from = limits
                               if on { from.on = value } else { from.off = value }
                               return from.next(edge, up: up)
                           }) { session.setPoolSurplus(edge, $0) }
            .accessibilityIdentifier(on ? "hp.pool.surplusOn" : "hp.pool.surplusOff")
    }
}

/// The fixed times (web `ScheduleCard`): the switch, then days and times, which open the editor.
private struct PoolScheduleCard: View {
    let schedule: PoolState.Schedule
    let onEdit: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer
        let text = PoolText(l)
        VStack(alignment: .leading, spacing: 6) {
            HPCardHead(l.t("pool.schedule.title"), icon: "lucide.calendar-clock")
            PoolCard {
                Toggle(l.t("pool.schedule.on"), isOn: Binding(get: { schedule.power == .on }, set: { session.setPoolSchedule(on: $0) }))
                    .hpSwitch()
                    .hpText(.body)
                    .foregroundStyle(.glas(.label))
                    .disabled(schedule.power == .unreachable)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .accessibilityIdentifier("hp.pool.schedule.switch")
                PoolHairline()
                Button(action: onEdit) { times(l, text) }
                    .buttonStyle(.plain)
                    .hpPointer(.row)
                    // the scheduler does not tell its times: an edit would write over them
                    .disabled(!schedule.readable)
                    .accessibilityIdentifier("hp.pool.schedule.edit")
            }
            if schedule.power == .on, let next = schedule.next {
                PoolNote("\(l.t("pool.schedule.nextAction")): " + [Self.moment(next.at, l), text.action(next)].compactMap { $0 }.joined(separator: " · "))
            } else if schedule.power == .off {
                PoolNote(l.t("pool.schedule.off"))
            }
        }
    }

    private func times(_ l: Localizer, _ text: PoolText) -> some View {
        let periods = schedule.plan.periods
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text(HeatingText(l).days(schedule.plan.days)).hpText(.body).foregroundStyle(.glas(.label))
                if periods.isEmpty {
                    Text(l.t("pool.schedule.noWindows")).hpText(.footnote).foregroundStyle(.glas(.label2))
                } else {
                    Text(periods.map { span($0, l, text) }.joined(separator: "\n")).hpText(.footnote).foregroundStyle(.glas(.label2))
                    HPDayBar(periods: periods.map { TimePeriods.minutes($0.from)...TimePeriods.minutes($0.to) }, tone: .teal,
                             muted: schedule.power != .on, thin: true, label: text.perDay(periods))
                        .padding(.top, 10)
                        .padding(.bottom, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !periods.isEmpty {
                Text(text.length(periods.reduce(0) { $0 + TimePeriods.length($1) })).hpText(.body).foregroundStyle(.glas(.label2))
            }
            if schedule.readable { HPIcon("lucide.chevron-right", size: 17, strokeWidth: 2).foregroundStyle(.glas(.label3)) }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// "12:00 bis 13:15"
    private func span(_ p: TimePeriod, _ l: Localizer, _ text: PoolText) -> String {
        l.t("heatingPlan.sheet.range", ["from": .text(text.time(minutes: TimePeriods.minutes(p.from))), "to": .text(text.time(minutes: TimePeriods.minutes(p.to)))])
    }

    /// "morgen, 12:00" (the web says only the time, also for tomorrow).
    private static func moment(_ date: Date, _ l: Localizer) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: l.locale.rawValue)
        f.dateStyle = .short
        f.timeStyle = .short
        f.doesRelativeDateFormatting = true
        f.formattingContext = .middleOfSentence
        return f.string(from: date)
    }
}
