import SwiftUI
import HAPulseKit
import HAPulseUI

/// The steering in the battery's window (web `BatteryControlSection`), shown with the manual mode when the integration
/// has a power setpoint: "Dauerhaft | Zeitplan". Dauerhaft is rest, charge or discharge with a power (a slider like
/// "Laden bis": 50-W stops up to the integration's bound, a new command starts at 200 W); Zeitplan is the row "Zeiten"
/// with what it does now and a bar of the day, opening the times page (`BatteryTimesPage`). Under them the notes and
/// checks of the web. Switching Dauerhaft ⇄ Zeitplan keeps what was set each way (`kept`). Only a draft until ✓.
struct BatterySteeringView: View {
    let steer: BatteryControl.Steer
    /// what the window shows: its draft, else what Home Assistant does now
    let control: BatteryControl.Steering
    let kept: BatteryKept
    /// while ✓ runs, or while the battery cannot be reached
    let disabled: Bool
    let mismatch: Bool
    let rivalNames: [String]
    let quickBusy: Bool
    let now: Date
    let onControl: (BatteryControl.Steering) -> Void
    let onOpenTimes: () -> Void
    let onSendAgain: () -> Void
    let onPlanOff: () -> Void
    @Environment(AppModel.self) private var model

    private enum How: String, Hashable { case command, plan }

    var body: some View {
        let l = model.localizer
        let words = BatteryText(l)
        VStack(alignment: .leading, spacing: 0) {
            Picker(l.t("energy.battery.controlTitle"), selection: Binding(get: { control.periods == nil ? How.command : .plan }, set: choose)) {
                Text(l.t("energy.battery.controlCommand")).tag(How.command)
                Text(l.t("energy.battery.controlPlan")).tag(How.plan)
            }
            .pickerStyle(.segmented)
            .disabled(disabled)
            .padding(.bottom, 10)
            .accessibilityIdentifier("hp.battery.how")
            switch control {
            case .command(let c): command(c, l, words)
            case .plan(let periods): plan(periods, l, words)
            }
            if mismatch {
                BatteryAlert(text: l.t("energy.battery.mismatch"), action: l.t("energy.battery.sendAgain"), busy: quickBusy,
                             id: "hp.battery.mismatch", onAction: onSendAgain)
            }
            if !rivalNames.isEmpty {
                BatteryNote(text: l.t("energy.battery.rivals", ["count": .number(Double(rivalNames.count)),
                                                                 "names": .text(rivalNames.joined(separator: ", "))]), warn: true)
            }
            if steer.setpoint.value == nil {
                BatteryAlert(text: l.t("energy.battery.setpointUnavailable"), action: steer.plan?.on == true ? l.t("energy.battery.planOff") : nil,
                             busy: quickBusy, id: "hp.battery.unreachable", onAction: onPlanOff)
            }
        }
    }

    private var nowCommand: BatteryControl.Command { BatteryControl.command(of: steer.setpoint.value ?? 0) }

    private func most(_ kind: BatteryControl.CommandKind) -> Double {
        kind == .charge ? steer.setpoint.maxCharge : kind == .discharge ? steer.setpoint.maxDischarge : 0
    }

    /// A command of a way: Home Assistant's power when it goes that way, else the start power.
    private func commandOf(_ kind: BatteryControl.CommandKind) -> BatteryControl.Command {
        kind == .idle ? .init(kind: .idle, watts: 0)
            : .init(kind: kind, watts: nowCommand.kind == kind ? nowCommand.watts : BatteryControl.startPower(most(kind)))
    }

    private func choose(_ how: How) {
        guard how != (control.periods == nil ? .command : .plan) else { return }
        onControl(how == .plan ? .plan(kept.plan ?? steer.plan?.periods ?? []) : .command(kept.command ?? commandOf(nowCommand.kind)))
    }

    @ViewBuilder private func command(_ c: BatteryControl.Command, _ l: Localizer, _ words: BatteryText) -> some View {
        let kinds: [(BatteryControl.CommandKind, String)] = [(.idle, l.t("energy.battery.cmdIdle"))]
            + (steer.setpoint.maxCharge > 0 ? [(.charge, l.t("energy.battery.cmdCharge"))] : [])
            + (steer.setpoint.maxDischarge > 0 ? [(.discharge, l.t("energy.battery.cmdDischarge"))] : [])
        VStack(alignment: .leading, spacing: 0) {
            Picker(l.t("energy.battery.commandLabel"), selection: Binding(get: { c.kind }, set: { onControl(.command(commandOf($0))) })) {
                ForEach(kinds, id: \.0) { Text($0.1).tag($0.0) }
            }
            .pickerStyle(.segmented)
            .disabled(disabled)
            .padding(16)
            .accessibilityIdentifier("hp.battery.command")
            if c.kind != .idle {
                BatteryPowerSlider(kind: c.kind, watts: c.watts, most: most(c.kind), keep: nowCommand.kind == c.kind ? nowCommand.watts : nil,
                                   disabled: disabled, label: l.t("energy.battery.power"), id: "hp.battery.power", words: words) {
                    onControl(.command(.init(kind: c.kind, watts: $0)))
                }
            }
        }
        .background(.glas(.group), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        if c.kind == .discharge { BatteryNote(text: l.t("energy.battery.dischargeNote"), warn: true) }
        if c.kind == .charge { BatteryNote(text: l.t("energy.battery.chargeNote")) }
    }

    @ViewBuilder private func plan(_ periods: [BatteryControl.PlanPeriod], _ l: Localizer, _ words: BatteryText) -> some View {
        let summary = Self.planSummary(periods, now: now, l, words)
        let minute = Self.minute(now)
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onOpenTimes) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l.t("energy.battery.times")).hpText(.body).foregroundStyle(.glas(.label))
                        Text(verbatim: summary).hpText(.footnote).foregroundStyle(.glas(.label2))
                    }
                    Spacer(minLength: 8)
                    HPIcon("lucide.chevron-right", size: 17, strokeWidth: 2).foregroundStyle(.glas(.label3))
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 16).padding(.vertical, 11)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hpPointer(.row)
            .disabled(disabled)
            .accessibilityIdentifier("hp.battery.times")
            if !periods.isEmpty {
                BatteryDayBar(periods: periods, nowMinute: minute, label: summary)
                    .padding(.horizontal, 16).padding(.bottom, 12)
            }
        }
        .background(.glas(.group), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        BatteryNote(text: l.t("energy.battery.planNote"))
        switch BatteryControl.planProblem(periods) {
        case .empty?: BatteryNote(text: l.t("energy.battery.planEmpty"))
        case .allDay?: BatteryNote(text: l.t("energy.battery.planAllDay"), warn: true)
        case nil: EmptyView()
        }
        if steer.plan?.foreign == true { BatteryNote(text: l.t("energy.battery.planForeign"), warn: true) }
        if BatteryControl.outOfRange(periods, steer.setpoint) { BatteryNote(text: l.t("energy.battery.planOutOfRange"), warn: true) }
        if periods.contains(where: { $0.setpoint < 0 }) { BatteryNote(text: l.t("energy.battery.dischargeNote"), warn: true) }
        if periods.contains(where: { $0.setpoint > 0 }) { BatteryNote(text: l.t("energy.battery.chargeNote")) }
    }

    static func minute(_ d: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// "2 Zeiten · jetzt Ruhen bis 18:00", "Keine Zeiten".
    static func planSummary(_ periods: [BatteryControl.PlanPeriod], now: Date, _ l: Localizer, _ words: BatteryText) -> String {
        guard !periods.isEmpty else { return l.t("energy.battery.timesNone") }
        let count = l.t("energy.battery.timesCount", ["count": .number(Double(periods.count))])
        let at = BatteryControl.planAt(periods, minute(now))
        let until = HeatingText(l).time(at.until)
        let text = at.setpoint == 0 ? l.t("energy.battery.planNowIdle", ["time": .text(until)])
            : l.t(at.setpoint > 0 ? "energy.battery.planNowCharge" : "energy.battery.planNowDischarge",
                  ["power": .text(words.power(abs(at.setpoint))), "time": .text(until)])
        return "\(count) · \(text)"
    }

    /// "Entladen 200 W", "Laden 1,2 kW", "Ruhen" (web `batteryCommandText`).
    static func commandText(_ c: BatteryControl.Command, _ l: Localizer, _ words: BatteryText) -> String {
        guard c.kind != .idle else { return l.t("energy.battery.cmdIdle") }
        let command = l.t(c.kind == .charge ? "energy.battery.cmdCharge" : "energy.battery.cmdDischarge")
        return l.t("energy.battery.commandPower", ["command": .text(command), "power": .text(words.power(c.watts))])
    }
}

/// The steering each way as last set in the window (nil: not set there): switching Dauerhaft ⇄ Zeitplan keeps it.
struct BatteryKept: Equatable {
    var command: BatteryControl.Command?
    var plan: [BatteryControl.PlanPeriod]?
}

/// The power slider of one way (web `BatteryPowerSlider`): the stops up to the bound, Home Assistant's power kept
/// reachable.
struct BatteryPowerSlider: View {
    let kind: BatteryControl.CommandKind
    let watts: Double
    let most: Double
    let keep: Double?
    let disabled: Bool
    let label: String
    let id: String
    let words: BatteryText
    /// the line over it (not in a form, which draws its own)
    var separator = true
    let onChange: (Double) -> Void

    var body: some View {
        let stops = BatteryControl.powerStops(most, keep: keep ?? (watts <= most ? watts : nil))
        BatteryLimitSlider(id: id, label: label, value: watts,
                           slider: stops.isEmpty ? nil : BatteryControl.Slider(stops: stops, first: 0, last: stops.count - 1),
                           separator: separator, disabled: disabled, tint: kind == .discharge ? GlasStyle.glas(.orangeInk) : GlasStyle.glas(.greenInk),
                           format: words.power, onChange: onChange)
    }
}

/// The plan's day as a bar (web `BatteryDayBar`): charging green, discharging orange, now as a mark; 0 6 12 18 24 under it.
struct BatteryDayBar: View {
    let periods: [BatteryControl.PlanPeriod]
    let nowMinute: Int
    let label: String

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { g in
                let w = g.size.width
                let x = { (m: Int) in CGFloat(min(max(m, 0), 1440)) / 1440 * w }
                ZStack(alignment: .leading) {
                    ZStack(alignment: .leading) {
                        Capsule().fill(.glas(.fill))
                        ForEach(periods, id: \.self) { p in
                            let from = TimePeriods.minutes(p.from), to = TimePeriods.minutes(p.to)
                            Rectangle().fill(p.setpoint > 0 ? GlasStyle.glas(.chartBattery) : GlasStyle.glas(.orangeInk))
                                .frame(width: max(1, x(to) - x(from)))
                                .offset(x: x(from))
                        }
                    }
                    .frame(height: 10)
                    .clipShape(Capsule())
                    // now over the bar, not cut by its rounding
                    Capsule().fill(.glas(.label)).frame(width: 2, height: 16).offset(x: min(max(x(nowMinute) - 1, 0), w - 2))
                }
                .frame(height: 16)
            }
            .frame(height: 16)
            HStack {
                ForEach(["0", "6", "12", "18", "24"], id: \.self) { t in
                    Text(verbatim: t)
                    if t != "24" { Spacer() }
                }
            }
            .hpText(.caption2).foregroundStyle(.glas(.label2)).monospacedDigit()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityIdentifier("hp.battery.day")
    }
}

/// The times of the battery's plan (web `EnergyBatteryTimesPage`), a window on the battery's window as a form of iOS:
/// per time from when to when (the clock fields of the heating plan; the web's ring is left out as there), its way and
/// power, removing it; another time, none at all. Outside the times the battery rests. ✓ only takes the times into
/// the window's draft; the window's own ✓ saves them with the mode and the limits. × discards.
struct BatteryTimesPage: View {
    let start: [BatteryControl.PlanPeriod]
    let setpoint: BatteryControl.Setpoint
    let onDone: ([BatteryControl.PlanPeriod]) -> Void
    let onCancel: () -> Void
    @Environment(AppModel.self) private var model
    @State private var periods: [BatteryControl.PlanPeriod]
    @State private var unsettled = false

    init(start: [BatteryControl.PlanPeriod], setpoint: BatteryControl.Setpoint,
         onDone: @escaping ([BatteryControl.PlanPeriod]) -> Void, onCancel: @escaping () -> Void) {
        self.start = start
        self.setpoint = setpoint
        self.onDone = onDone
        self.onCancel = onCancel
        _periods = State(initialValue: start)
    }

    private enum Way: Hashable { case charge, discharge }

    private func most(_ w: Way) -> Double { w == .charge ? setpoint.maxCharge : setpoint.maxDischarge }
    private func signed(_ w: Way, _ watts: Double) -> Double { w == .charge ? watts : -watts }
    private func way(_ setpoint: Double) -> Way { setpoint > 0 ? .charge : .discharge }
    /// the way of a first time: discharging in the evening, when the battery may
    private var firstWay: Way { most(.discharge) > 0 ? .discharge : .charge }

    var body: some View {
        let l = model.localizer
        let words = BatteryText(l)
        let heating = HeatingText(l)
        NavigationStack {
            Form {
                if periods.isEmpty {
                    Section { Text(l.t("energy.battery.timesEmpty")).foregroundStyle(.secondary) }
                }
                ForEach(periods.indices, id: \.self) { i in
                    Section {
                        clock(i, .from, l.t("energy.battery.timesFrom"), l)
                        clock(i, .to, l.t("energy.battery.timesTo"), l)
                        let w = way(periods[i].setpoint)
                        if most(.charge) > 0, most(.discharge) > 0 {
                            Picker(nth(l.t("energy.battery.directionLabel"), i, l), selection: Binding(get: { w }, set: { next in
                                set(i, signed(next, BatteryControl.startPower(most(next))))
                            })) {
                                Text(l.t("energy.battery.cmdCharge")).tag(Way.charge)
                                Text(l.t("energy.battery.cmdDischarge")).tag(Way.discharge)
                            }
                            .pickerStyle(.segmented)
                            .accessibilityIdentifier("hp.battery.times.way.\(i)")
                        }
                        BatteryPowerSlider(kind: w == .charge ? .charge : .discharge, watts: abs(periods[i].setpoint), most: most(w), keep: nil,
                                           disabled: false, label: l.t("energy.battery.power"), id: "hp.battery.times.power.\(i)", words: words,
                                           separator: false) {
                            set(i, signed(w, $0))
                        }
                        .listRowInsets(EdgeInsets())
                        Button(l.t("energy.battery.timesRemove", ["range": .text(heating.range(TimePeriod(from: periods[i].from, to: periods[i].to)))]),
                               role: .destructive) { edit(periods.enumerated().filter { $0.offset != i }.map(\.element)) }
                    } footer: {
                        Text(l.t(periods[i].setpoint < 0 ? "energy.battery.dischargeNote" : "energy.battery.chargeNote"))
                    }
                }
                Section {
                    // the way of the latest time, when the battery may still go that way
                    let w = periods.last.map { way($0.setpoint) }.flatMap { most($0) > 0 ? $0 : nil } ?? firstWay
                    if let more = BatteryControl.addPeriod(periods, setpoint: signed(w, BatteryControl.startPower(most(w)))) {
                        Button(l.t(periods.isEmpty ? "energy.battery.timesAddFirst" : periods.count == 1 ? "energy.battery.timesAddSecond"
                                    : "energy.battery.timesAddMore"), systemImage: "plus") { edit(more) }
                            .accessibilityIdentifier("hp.battery.times.add")
                    }
                    if !periods.isEmpty {
                        Button(l.t("energy.battery.timesClear"), role: .destructive) { edit([]) }
                    }
                } footer: {
                    if BatteryControl.outOfRange(periods, setpoint) { Text(l.t("energy.battery.planOutOfRange")) }
                }
            }
            .navigationTitle(l.t("energy.battery.timesTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { onCancel() }
                        .accessibilityIdentifier("hp.battery.times.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) { onDone(periods) }
                        .disabled(unsettled)
                        .accessibilityLabel(l.t("energy.battery.timesDone"))
                        .accessibilityIdentifier("hp.battery.times.done")
                }
            }
        }
        .interactiveDismissDisabled(periods != start)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.battery.timesPage")
    }

    private func nth(_ label: String, _ i: Int, _ l: Localizer) -> String {
        periods.count > 1 ? l.t("energy.battery.timesNth", ["label": .text(label), "n": .number(Double(i + 1))]) : label
    }

    private func set(_ i: Int, _ value: Double) {
        guard periods.indices.contains(i) else { return }
        periods[i].setpoint = value
    }

    private func edit(_ next: [BatteryControl.PlanPeriod]) {
        periods = next
        unsettled = false
    }

    /// One end of a time as the clock field of iOS, in steps of 5 minutes and never over its neighbours.
    private func clock(_ i: Int, _ edge: TimePeriods.Edge, _ title: String, _ l: Localizer) -> some View {
        let time = TimePeriods.minutes(edge == .from ? periods[i].from : periods[i].to)
        func moved(_ m: Int) -> [BatteryControl.PlanPeriod]? {
            periods.indices.contains(i) ? BatteryControl.movePeriod(periods, i, edge, to: Double(TimePeriods.field(m, edge))) : nil
        }
        return LabeledContent(title) {
            HPTimeField(minutes: time, label: nth(title, i, l), locale: Locale(identifier: l.locale.rawValue), unsettled: $unsettled) { m in
                moved(m).map { TimePeriods.minutes(edge == .from ? $0[i].from : $0[i].to) } ?? m
            } commit: { m in
                if let next = moved(m), next != periods { edit(next) }
            }
        }
        .accessibilityIdentifier("hp.battery.times.\(edge.rawValue).\(i)")
    }
}
