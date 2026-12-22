import SwiftUI
import HAPulseKit
import HAPulseUI

/// The parts of the battery's window that set it (web `EnergyBatteryWindow` `ModePicker`, `EnergyBatteryRange`
/// `BatteryLimitSlider`, `EnergyBatteryControl` `BatteryControlSection`).

/// The mode's rows: one with a check per option, each saying what it does (only a draft until ✓).
struct BatteryModeRows: View {
    let rows: [BatteryControl.ModeOption]
    let selected: String
    let settable: Bool
    let disabled: Bool
    /// HAPulse steers in the manual mode (the integration has a power setpoint)
    let steers: Bool
    let onSelect: (String) -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        let l = model.localizer
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.raw) { i, r in
                let on = r.raw == selected
                Button {
                    if settable, !disabled, !on { onSelect(r.raw) }
                } label: {
                    HStack(spacing: 12) {
                        HPIcon(r.key == "manual" ? "lucide.sliders-horizontal" : "lucide.sparkles", size: 17, strokeWidth: 2)
                            .foregroundStyle(.glas(.label2))
                            .frame(width: 24)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: Self.name(r, l)).hpText(.body).foregroundStyle(.glas(.label))
                            if let hint = Self.hint(r.key, steers: steers, l) {
                                Text(verbatim: hint).hpText(.footnote).foregroundStyle(.glas(.label2))
                            }
                        }
                        Spacer(minLength: 8)
                        HPIcon("lucide.check", size: 18, strokeWidth: 2.5)
                            .foregroundStyle(.accentPart(.accentInk))
                            .opacity(on ? 1 : 0)
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 11)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                    .overlay(alignment: .top) {
                        if i > 0 { Rectangle().fill(.glas(.sep)).frame(height: 0.5).padding(.leading, 52) }
                    }
                }
                .buttonStyle(.plain)
                .hpPointer(.row)
                .disabled(!settable || disabled)
                .accessibilityAddTraits(on ? [.isSelected] : [])
                .accessibilityIdentifier("hp.battery.mode.\(r.key ?? "other")")
            }
        }
        .background(.glas(.group), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(l.t("energy.battery.modeTitle"))
        .accessibilityIdentifier("hp.battery.mode")
    }

    static func name(_ o: BatteryControl.ModeOption, _ l: Localizer) -> String {
        o.key == "auto" ? l.t("energy.battery.modeAuto") : o.key == "manual" ? l.t("energy.battery.modeManual") : o.raw
    }

    static func hint(_ key: String?, steers: Bool, _ l: Localizer) -> String? {
        key == "auto" ? l.t("energy.battery.hintModeAuto")
            : key == "manual" ? l.t(steers ? "energy.battery.hintModeSteer" : "energy.battery.hintModeManual") : nil
    }
}

/// "Laden bis 98 %" with a slider over the stops of `BatteryControl.slider`: only the stops from `first` to `last` can
/// be taken (the reserve stays below the charge limit). Without a range only the line.
struct BatteryLimitSlider: View {
    let id: String
    let label: String
    let value: Double
    let slider: BatteryControl.Slider?
    let disabled: Bool
    let format: (Double) -> String
    let onChange: (Double) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label).foregroundStyle(.glas(.label))
                Spacer()
                Text(verbatim: format(value)).foregroundStyle(.glas(.label2)).monospacedDigit()
            }
            .hpText(.body)
            .accessibilityHidden(slider != nil)
            if let slider, slider.stops.count >= 2 {
                let index = Self.index(of: value, in: slider.stops)
                Slider(value: Binding(get: { Double(index) }, set: { v in
                           let i = min(slider.last, max(slider.first, Int(v.rounded())))
                           let next = slider.stops[i]
                           if abs(next - value) > 1e-9 { onChange(next) }
                       }),
                       // no `step`: with one, iOS draws a tick for every stop under the track
                       in: 0...Double(slider.stops.count - 1)) {
                    Text(label)
                }
                .tint(GlasStyle.glas(.greenInk))
                .disabled(disabled)
                .accessibilityValue(format(slider.stops[index]))
                .accessibilityIdentifier(id)
                HStack {
                    Text(verbatim: format(slider.stops[0]))
                    Spacer()
                    Text(verbatim: format(slider.stops[slider.stops.count - 1]))
                }
                .hpText(.caption1).foregroundStyle(.glas(.label2)).monospacedDigit()
                .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .overlay(alignment: .top) { Rectangle().fill(.glas(.sep)).frame(height: 0.5).padding(.leading, 16) }
    }

    /// The value's stop; should Home Assistant have changed under the draft, the nearest one.
    static func index(of value: Double, in stops: [Double]) -> Int {
        if let i = stops.firstIndex(where: { abs($0 - value) < 1e-6 }) { return i }
        var best = 0
        for (i, s) in stops.enumerated() where abs(s - value) < abs(stops[best] - value) { best = i }
        return best
    }
}

/// A note under a group; `warn` in the warning colour.
struct BatteryNote: View {
    let text: String
    var warn = false
    var body: some View {
        Text(verbatim: text).hpText(.footnote).foregroundStyle(.glas(warn ? .warnInk : .label2))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.top, 7)
    }
}

/// A check that needs a hand: the text with an action ("Erneut senden", "Zeitplan aus").
struct BatteryAlert: View {
    let text: String
    var action: String?
    var busy = false
    var id = "hp.battery.alert"
    var onAction: () -> Void = {}

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            HPIcon("lucide.circle-alert", size: 16, strokeWidth: 1.75).foregroundStyle(.glas(.warnInk))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: text).hpText(.footnote).foregroundStyle(.glas(.label))
                if let action {
                    Button(action: onAction) { Text(verbatim: action).hpText(.footnote, weight: .semibold) }
                        .buttonStyle(.plain)
                        .foregroundStyle(.accentPart(.accentInk))
                        .disabled(busy)
                        .accessibilityIdentifier(id + ".action")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(.glas(.warnSoft), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.top, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(id)
    }
}

/// The steering as Home Assistant has it (web `BatteryControlSection`), shown with the manual mode: "Dauerhaft: Laden
/// 200 W" or "Zeitplan: 2 Zeiten · jetzt Ruhen bis 18:00", with the section's notes and checks. Changing it is the next
/// step of the app; until then it is shown, not set.
struct BatterySteeringView: View {
    let steer: BatteryControl.Steer
    let control: BatteryControl.Steering
    let mismatch: Bool
    let rivalNames: [String]
    let quickBusy: Bool
    let now: Date
    let onSendAgain: () -> Void
    let onPlanOff: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        let l = model.localizer
        let words = BatteryText(l)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(l.t(control.periods == nil ? "energy.battery.controlCommand" : "energy.battery.controlPlan"))
                    .foregroundStyle(.glas(.label))
                Spacer(minLength: 8)
                Text(verbatim: summary(l, words)).foregroundStyle(.glas(.label2)).multilineTextAlignment(.trailing)
            }
            .hpText(.body)
            .padding(.horizontal, 16).padding(.vertical, 11)
            .frame(minHeight: 44)
            .background(.glas(.group), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("hp.battery.control")
            notes(l)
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

    private func summary(_ l: Localizer, _ words: BatteryText) -> String {
        switch control {
        case .command(let c): return Self.commandText(c, l, words)
        case .plan(let periods):
            let count = periods.isEmpty ? l.t("energy.battery.timesNone")
                : l.t("energy.battery.timesCount", ["count": .number(Double(periods.count))])
            guard !periods.isEmpty else { return count }
            let c = Calendar.current.dateComponents([.hour, .minute], from: now)
            let at = BatteryControl.planAt(periods, (c.hour ?? 0) * 60 + (c.minute ?? 0))
            let until = HeatingText(l).time(at.until)
            let text = at.setpoint == 0 ? l.t("energy.battery.planNowIdle", ["time": .text(until)])
                : l.t(at.setpoint > 0 ? "energy.battery.planNowCharge" : "energy.battery.planNowDischarge",
                      ["power": .text(words.power(abs(at.setpoint))), "time": .text(until)])
            return "\(count) · \(text)"
        }
    }

    /// "Entladen 200 W", "Laden 1,2 kW", "Ruhen" (web `batteryCommandText`).
    static func commandText(_ c: BatteryControl.Command, _ l: Localizer, _ words: BatteryText) -> String {
        guard c.kind != .idle else { return l.t("energy.battery.cmdIdle") }
        let command = l.t(c.kind == .charge ? "energy.battery.cmdCharge" : "energy.battery.cmdDischarge")
        return l.t("energy.battery.commandPower", ["command": .text(command), "power": .text(words.power(c.watts))])
    }

    @ViewBuilder private func notes(_ l: Localizer) -> some View {
        switch control {
        case .command(let c):
            if c.kind == .discharge { BatteryNote(text: l.t("energy.battery.dischargeNote"), warn: true) }
            if c.kind == .charge { BatteryNote(text: l.t("energy.battery.chargeNote")) }
        case .plan(let periods):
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
    }
}
