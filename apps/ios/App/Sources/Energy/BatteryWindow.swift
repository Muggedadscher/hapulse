import Charts
import SwiftUI
import HAPulseKit
import HAPulseUI

/// The battery window the page holds open.
struct OpenBattery: Identifiable {
    let prefs: EnergyPrefs
    var id: String { "battery" }
}

/// The home battery's window (web `EnergyBatteryWindow` with `EnergyBatteryHistory`): the charge now with what it does
/// ("Entlädt · 1,2 kW · reicht bis ca. 8:00 Uhr"), what it did over 24 hours or 7 days with its phases, its mode and its
/// range. Opened from the battery card of the energy page. Everyone may set the mode, the charge limit and the reserve,
/// as in the web; ✓ sends only what differs (`BatteryControl.saveCalls`), a new mode asks first. A call can take half a
/// minute, so the window says that it saves and stays; a failed save keeps it open and says whether a part was saved.
/// With the manual mode and the integration's power setpoint also the steering: permanent or by a daily plan.
struct BatteryWindow: View {
    let prefs: EnergyPrefs
    let onClose: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @State private var history = BatteryHistoryStore()
    @State private var span: Span = .day
    @State private var draft = BatteryControl.Draft()
    @State private var busy = false
    @State private var failed: Failed?
    @State private var asking = false
    @State private var quickBusy = false
    @State private var kept = BatteryKept()
    /// bumped when the 45 s of a mismatch are over (the minute clock alone would show it up to a minute late)
    @State private var tick = 0
    /// the times page while it is open: the times it starts with and the setpoint's bounds when it opened (the page
    /// stays whole should the setpoint go away meanwhile)
    @State private var times: TimesPage?

    private struct TimesPage {
        let start: [BatteryControl.PlanPeriod]
        let setpoint: BatteryControl.Setpoint
    }
    /// false once the window is gone: a save that ends later must not close a window opened anew
    @State private var shown = true

    enum Span: Hashable { case day, week }
    /// A failed ✓: nothing saved, or the first calls went through and a later one failed.
    enum Failed { case none, part }

    /// What the window sets, as Home Assistant has it now (web `useBatteryNow`).
    private struct Now {
        let ids: BatteryControl.Ids?
        let controls: BatteryControl.Controls
        let steer: BatteryControl.Steer?
        let window: BatteryControl.Window
    }

    private var now: Now {
        let list = prefs.batteries.filter { $0.soc != nil }
        let power = list.compactMap(\.power)
        let ids = BatteryControl.ids(session.registries, soc: list.compactMap(\.soc), power: power.count == list.count ? power : [])
        let all = session.entities.entities
        let controls = BatteryControl.controls(ids, all)
        let steer = BatteryControl.steer(ids?.setpoint, all)
        return Now(ids: ids, controls: controls, steer: steer, window: BatteryControl.window(controls, steer, draft, quickBusy: quickBusy))
    }

    var body: some View {
        let l = model.localizer
        let state = now
        NavigationStack {
            TimelineView(.everyMinute) { context in
                let date = max(context.date, .now)
                let detail = EnergyBattery.detail(prefs, session.entities.entities, session.registries, now: date)
                ScrollView {
                    VStack(spacing: 0) {
                        if let detail {
                            VStack(alignment: .leading, spacing: 0) {
                                BatteryHero(detail: detail, now: date)
                                title(l.t("energy.battery.historyTitle"))
                                BatteryHistoryGroup(store: history, span: $span, nowSoc: detail.now.soc, reserve: detail.reserve,
                                                    chargeLimit: detail.chargeLimit)
                                if state.controls.mode != nil { mode(state, l) }
                                if state.window.steering, let steer = state.steer, let shown = state.window.shownControl {
                                    title(l.t("energy.battery.controlTitle"))
                                    BatterySteeringView(steer: steer, control: shown, kept: kept, disabled: busy || !state.window.reachable,
                                                        mismatch: mismatch(state, date), rivalNames: rivalNames(steer), quickBusy: quickBusy,
                                                        now: date, onControl: setControl,
                                                        onOpenTimes: { if !busy, let p = shown.periods { times = TimesPage(start: p, setpoint: steer.setpoint) } },
                                                        onSendAgain: { if let p = steer.plan { quick(BatteryControl.planRunCall(p.entityId)) } },
                                                        onPlanOff: { if let p = steer.plan { quick(BatteryControl.planOffCall(p.entityId)) } })
                                }
                                range(state, detail, l)
                                status(l)
                            }
                            .padding(.horizontal, 16)
                            .padding(.top, 8)
                            .padding(.bottom, 24)
                            // anew for other batteries or a new connection, like the energy card's statistics
                            .task(id: HistoryRequest(ids: detail.socIds, connected: connected)) {
                                guard connected else { return }
                                await history.run(session, ids: detail.socIds, capacities: detail.capacities,
                                                  charged: detail.chargedIds, discharged: detail.dischargedIds)
                            }
                        }
                    }
                }
                .toolbar {
                    // as the heating plan and every iOS 27 sheet: × left, the title in the middle, ✓ right
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) { close() }.disabled(busy)
                            .tint(.primary)
                            .accessibilityLabel(l.t("common.close"))
                    }
                    // without the battery's charge the window shows nothing to set (in the web it is gone)
                    if state.window.canSet, detail != nil {
                        ToolbarItem(placement: .topBarTrailing) { saveButton(state.window, l) }
                            .sharedBackgroundVisibility(.hidden)
                    }
                }
            }
            .navigationTitle(l.t("energy.battery.title"))
            .navigationBarTitleDisplayMode(.inline)
            .background(.glas(.sheetSolid))
        }
        .presentationDetents([.large])
        .hpSheetSurface()
        // a swipe down would drop what was set, and while ✓ runs it would not take back what is sent
        .interactiveDismissDisabled(state.window.changed || busy)
        .sheet(isPresented: Binding(get: { times != nil }, set: { if !$0 { times = nil } })) {
            if let page = times {
                BatteryTimesPage(start: page.start, setpoint: page.setpoint) { periods in
                    setControl(.plan(periods))
                    failed = nil
                    times = nil
                } onCancel: {
                    times = nil
                }
            }
        }
        .alert(l.t("energy.battery.modeConfirmTitle"), isPresented: $asking) {
            Button(l.t("glas.sheet.cancel"), role: .cancel) {}
            // changing the mode is not destructive: the accent, not red (red only for deleting and the like)
            Button(l.t("energy.battery.modeConfirmAction")) { run() }
        } message: {
            Text(l.t("energy.battery.modeConfirmText", ["mode": .text(state.window.newMode.map { BatteryModeRows.name($0, l) } ?? "")]))
        }
        .onDisappear { shown = false }
        .task(id: mismatchDue(state)) {
            guard let due = mismatchDue(state), due > .now else { return }
            try? await Task.sleep(for: .seconds(due.timeIntervalSinceNow))
            if !Task.isCancelled { tick += 1 }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.battery.window")
    }

    private var connected: Bool {
        if case .connected = session.status { true } else { false }
    }

    private struct HistoryRequest: Equatable {
        let ids: [String]
        let connected: Bool
    }

    private func close() {
        if !busy, times == nil { onClose() }
    }

    /// The steering chosen here; each way keeps what was last set (web `setControl`).
    private func setControl(_ c: BatteryControl.Steering) {
        switch c {
        case .plan(let p): kept.plan = p
        case .command(let cmd): kept.command = cmd
        }
        draft.control = c
        failed = nil
    }

    /// ✓ in the bar (web `.g-sched-done`); it waits while the save would not do what the window shows.
    private func saveButton(_ w: BatteryControl.Window, _ l: Localizer) -> some View {
        SheetConfirmButton { save() }
        .disabled(busy || w.blocked)
        .accessibilityLabel(l.t("energy.battery.save"))
        .accessibilityIdentifier("hp.battery.save")
    }

    private func save() {
        let w = now.window
        guard !busy, !w.blocked else { return }
        // only a new mode asks: a Manual save writes the mode each time
        if w.newMode != nil { asking = true } else { run() }
    }

    private func run() {
        let state = now
        // the question may have stood open while Home Assistant changed
        guard !busy, !state.window.blocked else { return }
        let calls = state.window.calls
        guard !calls.isEmpty else { onClose(); return }
        busy = true
        failed = nil
        Task {
            defer { busy = false }
            do {
                try await session.runBattery(calls, setpointId: state.steer?.setpoint.entityId)
                // a command of the plan already on its way can land after the save: one more look a moment later
                if state.steer != nil {
                    session.recheckBattery(state.ids, BatteryControl.saved(state.controls, state.steer, state.window.saveDraft))
                }
                session.feel(.success)
                if shown { onClose() }
            } catch let e as HomeSession.BatterySaveError {
                failed = e.kept > 0 ? .part : Failed.none
            } catch {
                failed = Failed.none
            }
        }
    }

    /// "Erneut senden", "Zeitplan aus": a call of its own, outside ✓.
    private func quick(_ c: BatteryControl.Call) {
        guard !quickBusy, !busy else { return }
        quickBusy = true
        Task {
            defer { quickBusy = false }
            try? await session.sendBatteryCall(c)
        }
    }

    /// The plan's running time did not reach the battery, 45 s after the later change of setpoint and plan (web
    /// `useLastingSince`).
    private func mismatch(_ state: Now, _ date: Date) -> Bool {
        guard let due = mismatchDue(state) else { return false }
        _ = tick // read, so the window is drawn again when the 45 s are over
        return max(date, .now) >= due
    }

    /// When the battery counts as not having taken the plan's running time: 45 s after the later change of setpoint
    /// and plan; nil while it has.
    private func mismatchDue(_ state: Now) -> Date? {
        guard BatteryControl.mismatch(state.steer, modeKey: BatteryControl.modeKey(state.controls)), let steer = state.steer else { return nil }
        let all = session.entities.entities
        let since = max(all[steer.setpoint.entityId]?.lastUpdatedMs ?? 0, steer.plan.flatMap { all[$0.entityId]?.lastUpdatedMs } ?? 0)
        return Date(timeIntervalSince1970: Double(since + 45_000) / 1000)
    }

    private func rivalNames(_ steer: BatteryControl.Steer) -> [String] {
        steer.rivals.map { id in session.entities[id]?.friendlyName.flatMap { $0.isEmpty ? nil : $0 } ?? id }
    }

    private func title(_ text: String) -> some View {
        Text(text).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label2))
            .padding(.leading, 16).padding(.trailing, 4).padding(.top, 20).padding(.bottom, 7)
            .accessibilityAddTraits(.isHeader)
    }

    /// The mode: its rows, what a new one does, and the plans that would switch it back.
    @ViewBuilder private func mode(_ state: Now, _ l: Localizer) -> some View {
        let w = state.window
        title(l.t("energy.battery.modeTitle"))
        BatteryModeRows(rows: w.modeRows, selected: w.shownMode, settable: w.modeSettable, disabled: busy, steers: state.steer != nil) {
            draft.mode = $0
            failed = nil
            session.feel(.tap)
        }
        if w.newMode != nil { BatteryNote(text: l.t("energy.battery.modeChangeNote"), warn: true) }
        if w.planStillOn, let plan = state.steer?.plan {
            BatteryAlert(text: l.t("energy.battery.planStillOn"), action: l.t("energy.battery.planOff"), busy: quickBusy || busy,
                         id: "hp.battery.planStillOn") { quick(BatteryControl.planOffCall(plan.entityId)) }
        }
        if w.rivalsAuto, let steer = state.steer {
            let names = rivalNames(steer)
            BatteryNote(text: l.t("energy.battery.rivalsAuto", ["count": .number(Double(names.count)), "names": .text(names.joined(separator: ", "))]),
                        warn: true)
        }
    }

    /// "Nutzbar 8,8 kWh", the bar from the reserve to the charge limit, a slider each, and what they mean.
    @ViewBuilder private func range(_ state: Now, _ d: EnergyBattery.Detail, _ l: Localizer) -> some View {
        let c = state.controls
        let limitValue = draft.chargeLimit ?? c.chargeLimit?.value
        let reserveValue = draft.reserve ?? c.reserve?.value
        if limitValue != nil || reserveValue != nil {
            let words = BatteryText(l)
            let pct = { (v: Double) in l.number(v, maxDecimals: 1) + "\u{00A0}%" }
            let usable = d.capacity.map { ((limitValue ?? 100) - (reserveValue ?? 0)) / 100 * $0 }
            title(l.t("energy.battery.rangeTitle"))
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(l.t("energy.battery.usable")).foregroundStyle(.glas(.label))
                        Spacer()
                        if let usable { Text(verbatim: words.kwh(usable) + " kWh").foregroundStyle(.glas(.label2)).monospacedDigit() }
                    }
                    .hpText(.body)
                    BatteryRangeBar(reserve: reserveValue, chargeLimit: limitValue)
                }
                .padding(16)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("hp.battery.range")
                if let limit = c.chargeLimit, let v = limitValue {
                    BatteryLimitSlider(id: "hp.battery.limit", label: l.t("energy.battery.limitLabel"), value: v,
                                       slider: limit.range.flatMap { BatteryControl.slider(.chargeLimit, $0, keep: limit.value, other: reserveValue) },
                                       disabled: busy, format: pct) { draft.chargeLimit = $0; failed = nil }
                }
                if let reserve = c.reserve, let v = reserveValue {
                    BatteryLimitSlider(id: "hp.battery.reserve", label: l.t("energy.battery.reserveLabel"), value: v,
                                       slider: reserve.range.flatMap { BatteryControl.slider(.reserve, $0, keep: reserve.value, other: limitValue) },
                                       disabled: busy, format: pct) { draft.reserve = $0; failed = nil }
                }
            }
            .background(.glas(.group), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            Text(l.t("energy.battery.rangeNote")).hpText(.footnote).foregroundStyle(.glas(.label2))
                .padding(.horizontal, 16).padding(.top, 7)
                .accessibilityIdentifier("hp.battery.rangeNote")
        }
    }

    /// "Wird gespeichert…", or what failed with the integration's hint and "Erneut versuchen".
    @ViewBuilder private func status(_ l: Localizer) -> some View {
        if busy {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(l.t("energy.battery.saving")).hpText(.footnote).foregroundStyle(.glas(.label2))
            }
            .padding(.horizontal, 16).padding(.top, 14)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("hp.battery.saving")
        } else if let failed {
            BatteryAlert(text: l.t(failed == .part ? "energy.battery.savedPart" : "energy.battery.notSaved") + " " + l.t("energy.battery.appHint"),
                         action: l.t("energy.battery.retry"), id: "hp.battery.failed") { save() }
                .padding(.top, 6)
        }
    }
}

/// The ring with the charge, "71 %", "Entlädt · 1,2 kW · reicht bis ca. 8:00 Uhr", "7,3 von 10 kWh geladen".
private struct BatteryHero: View {
    let detail: EnergyBattery.Detail
    let now: Date
    @Environment(AppModel.self) private var model
    /// false until the window is up: the number counts up with the ring
    @State private var filled = false

    var body: some View {
        let l = model.localizer
        let words = BatteryText(l)
        let nowMs = Int64((now.timeIntervalSince1970 * 1000).rounded(.down))
        HStack(spacing: 16) {
            HPChargeRing(charge: detail.now.soc ?? 0, charging: detail.now.state == .charging, size: 76, lineWidth: 8, symbol: 28)
            VStack(alignment: .leading, spacing: 0) {
                if let soc = detail.now.soc {
                    let shown = filled ? soc : 0
                    (Text(verbatim: l.number(shown, maxDecimals: 0)).font(.hp(.figure))
                        .foregroundStyle(.glas(.label))
                     + Text(verbatim: "\u{00A0}%").font(.hp(.headline)).foregroundStyle(.glas(.label2)))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: shown))
                        .hpAnimation(.easeOut(duration: 1.1), value: shown)
                        .onAppear { filled = true }
                    if let state = detail.now.state {
                        let moving = (state == .charging || state == .discharging) && detail.power != nil
                        let rest = [moving ? detail.power.map(words.power) : nil, words.fullAt(detail.fullAt, now: nowMs),
                                    words.lastsUntil(detail.until, now: nowMs)].compactMap { $0 }
                        // in the window the state word is always semibold, black where the line has it grey
                        (Text(l.t("energy.battery.\(state.rawValue)")).fontWeight(.semibold)
                            .foregroundStyle(.glas(state == .reserve ? .warnInk : state == .charging || state == .full ? .greenInk : .label))
                         + Text(verbatim: rest.isEmpty ? "" : " · " + rest.joined(separator: " · ")).foregroundStyle(.glas(.label2)))
                            .hpText(.subhead)
                            .accessibilityIdentifier("hp.battery.state")
                    }
                    if let capacity = detail.capacity {
                        Text(verbatim: words.stored(soc: soc, capacity: capacity)).hpText(.footnote).foregroundStyle(.glas(.label2))
                            .padding(.top, 2)
                    }
                } else {
                    Text(l.t("energy.battery.unavailable")).hpText(.subhead).foregroundStyle(.glas(.label2))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background(.glas(.group), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hp.battery.now")
    }
}

/// The range bar: the reserve in grey, what can be used in the battery's green.
private struct BatteryRangeBar: View {
    let reserve: Double?
    let chargeLimit: Double?

    var body: some View {
        let low = max(0, min(100, reserve ?? 0)), high = max(low, min(100, chargeLimit ?? 100))
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(.glas(.fill))
                if reserve != nil { Rectangle().fill(.glas(.label3)).frame(width: g.size.width * low / 100) }
                Rectangle().fill(.glas(.chartBattery))
                    .overlay { Rectangle().strokeBorder(.glas(.chartBatteryEdge), lineWidth: 1) }
                    .frame(width: g.size.width * (high - low) / 100)
                    .offset(x: g.size.width * low / 100)
            }
        }
        .frame(height: 10)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// "24 Std. | 7 Tage", the charge as a line with the reserve, the phases below, newest first.
private struct BatteryHistoryGroup: View {
    let store: BatteryHistoryStore
    @Binding var span: BatteryWindow.Span
    let nowSoc: Double?
    let reserve: Double?
    let chargeLimit: Double?
    @Environment(AppModel.self) private var model

    var body: some View {
        let l = model.localizer
        let now = store.at
        let start = span == .day ? now - BatteryHistory.day : BatteryText(l).midnight(now - 6 * BatteryHistory.day)
        let phases = Array(BatteryHistory.phases(store.points ?? [], now: now, energy: store.energy).filter { $0.to == nil || $0.to! > start }.reversed())
        group(l, start: start, now: now, phases: phases)
        // only while a corrected charge is among the rows
        if let note = BatteryText(l).correctedNote(phases) {
            Text(note).hpText(.footnote).foregroundStyle(.glas(.label2))
                .padding(.horizontal, 16).padding(.top, 7)
                .accessibilityIdentifier("hp.battery.correctedNote")
        }
    }

    private func group(_ l: Localizer, start: Int64, now: Int64, phases: [BatteryHistory.Phase]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HPSegment([HPSegmentOption(BatteryWindow.Span.day, title: l.t("energy.battery.history24h")),
                       HPSegmentOption(BatteryWindow.Span.week, title: l.t("energy.battery.history7d"))],
                      selection: $span, label: l.t("energy.battery.historySpan"))
                .accessibilityIdentifier("hp.battery.span")
                .padding(.bottom, 12)
            content(l, start: start, now: now, phases: phases)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .background(.glas(.group), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.battery.history")
    }

    @ViewBuilder private func content(_ l: Localizer, start: Int64, now: Int64, phases: [BatteryHistory.Phase]) -> some View {
        if let points = store.points {
            let step = span == .day ? 5 : 20
            let chart = points.enumerated().filter { $0.element.t >= start && ($0.offset % step == 0 || $0.offset == points.count - 1) }
                .map(\.element)
            if chart.isEmpty {
                note(l.t("energy.battery.historyEmpty"))
            } else {
                let shown = chart.filter { $0.t < now } + (nowSoc.map { [BatteryHistory.Point(t: now, v: $0)] } ?? [])
                SocChart(points: shown, start: start, end: now, reserve: reserve, span: span)
                    .accessibilityLabel(l.t(span == .day ? "energy.battery.historyAriaDay" : "energy.battery.historyAriaWeek"))
                    .padding(.bottom, 8)
                if !phases.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(phases) { p in PhaseRow(phase: p, start: start, now: now, reserve: reserve, chargeLimit: chargeLimit) }
                    }
                    .padding(.horizontal, -16)
                }
            }
        } else if store.failed {
            note(l.t("energy.battery.historyFailed"))
        } else {
            SocPlace().frame(height: SocChart.height).padding(.bottom, 8)
            // as its phases
            VStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { i in
                    HStack(spacing: 12) {
                        HPGrey(RoundedRectangle(cornerRadius: 9, style: .continuous)).hpSymbolFrame(30)
                        VStack(alignment: .leading, spacing: 9) {
                            GreyLine(GreyRows.names[i] + 30, 12)
                            GreyLine(104, 9)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 60)
                    .overlay(alignment: .top) { HPSeparator(leading: 42) }
                }
            }
            .accessibilityHidden(true)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).hpText(.subhead).foregroundStyle(.glas(.label2))
            .frame(maxWidth: .infinity, minHeight: 96)
            .padding(.bottom, 12)
    }
}

/// One phase: the symbol in its colour, "Entladen von 88 % auf 20 %" with the tag, "Heute 08:10 – 13:05".
private struct PhaseRow: View {
    let phase: BatteryHistory.Phase
    let start: Int64
    let now: Int64
    let reserve: Double?
    let chargeLimit: Double?
    @Environment(AppModel.self) private var model

    private var icon: String {
        switch phase.kind {
        case .charge: "lucide.arrow-up-right"
        case .discharge: "lucide.arrow-down-right"
        case .rest: "lucide.minus"
        case .correct: "lucide.gauge"
        }
    }

    var body: some View {
        let words = BatteryText(model.localizer)
        let tag = words.tag(phase, reserve: reserve, chargeLimit: chargeLimit)
        HStack(spacing: 12) {
            HPIcon(icon, size: 17, strokeWidth: 2)
                .foregroundStyle(.glas(phase.kind == .charge || phase.kind == .discharge ? .glyphDark : .label))
                .hpSymbolFrame(30)
                .background(.glas(phase.kind == .charge ? .green : phase.kind == .discharge ? .orange : .fill2),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                (Text(verbatim: words.what(phase)).foregroundStyle(.glas(.label))
                 + Text(verbatim: tag.map { "  " + $0 } ?? "").font(.footnote.weight(.semibold))
                    .foregroundStyle(.glas(phase.kind == .discharge ? .warnInk : .greenInk)))
                    .hpText(.body)
                Text(verbatim: words.when(phase, start: start, now: now)).hpText(.footnote).foregroundStyle(.glas(.label2))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 9)
        .frame(minHeight: 60)
        .overlay(alignment: .top) { HPSeparator(leading: 58) }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hp.battery.phase")
    }
}

/// The place of a `SocChart` while the history loads: its area, the words of its axis below.
struct SocPlace: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 8) {
            HPGrey(HPGreyArea())
            HStack {
                ForEach(0..<4, id: \.self) { _ in GreyLine(28, 9).frame(maxWidth: .infinity, alignment: .leading) }
            }
            .frame(height: 14)
        }
        .waits(model.localizer.t("energy.battery.historyLoading"))
    }
}

/// The charge as a line over the span (web `SocChart`): rules at 0, 50 and 100 % with their values on the right, the
/// reserve dashed, the area under the line, a dot at the last reading; the hours (24 h) or weekdays (7 days) below.
struct SocChart: View {
    let points: [BatteryHistory.Point]
    let start: Int64
    let end: Int64
    let reserve: Double?
    let span: BatteryWindow.Span
    /// The energy page's card: the whole day to the next midnight, labels at 0, 6, 12 and 18 o'clock and the rest of the
    /// day as a track (web `EnergyBatterySocChart` without a range).
    var wholeDay = false
    @Environment(AppModel.self) private var model
    @Environment(\.hpLevel) private var level
    static let height: CGFloat = 96 + 22

    private func date(_ ms: Int64) -> Date { Date(timeIntervalSince1970: Double(ms) / 1000) }

    var body: some View {
        let l = model.localizer
        let locale = Locale(identifier: l.locale.rawValue)
        let pct = { (v: Double) in (v / 100).formatted(.percent.precision(.fractionLength(0)).locale(locale)) }
        let rules: [Double] = [0, 50, 100]
        Chart {
            ForEach(rules, id: \.self) { p in
                RuleMark(y: .value("soc", p))
                    .foregroundStyle(.glas(p == 0 ? .sepStrong : .sep))
                    .lineStyle(StrokeStyle(lineWidth: p == 0 ? 1 : 0.5))
            }
            if let reserve {
                RuleMark(y: .value("soc", reserve))
                    .foregroundStyle(.glas(.label2))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            ForEach(points, id: \.t) { p in
                AreaMark(x: .value("t", date(p.t)), y: .value("soc", max(0, min(100, p.v))))
                    .foregroundStyle(.glas(.greenSoft))
            }
            ForEach(points, id: \.t) { p in
                LineMark(x: .value("t", date(p.t)), y: .value("soc", max(0, min(100, p.v))))
                    .foregroundStyle(.glas(.greenInk))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineJoin: .round))
            }
            if wholeDay, let last = points.last, last.t < end {
                RuleMark(xStart: .value("t", date(last.t)), xEnd: .value("t", date(end)), y: .value("soc", 0))
                    .foregroundStyle(.glas(.fill))
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                    .offset(y: -1.5)
            }
            if let last = points.last {
                PointMark(x: .value("t", date(last.t)), y: .value("soc", max(0, min(100, last.v))))
                    .symbolSize(64)
                    .foregroundStyle(.glas(.greenInk))
            }
        }
        .chartXScale(domain: date(start)...date(end))
        .chartYScale(domain: 0...100)
        .chartXAxis {
            AxisMarks(values: ticks()) { v in
                AxisValueLabel {
                    if let d = v.as(Date.self) {
                        Text(verbatim: span == .day ? d.formatted(.dateTime.hour().locale(locale)) : d.formatted(.dateTime.weekday(.abbreviated).locale(locale)))
                    }
                }
                .font(.caption).foregroundStyle(.glas(.label2))
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: yLabels()) { v in
                AxisValueLabel {
                    if let p = v.as(Double.self) {
                        Text(verbatim: reserve.map { abs($0 - p) < 0.01 } == true ? l.t("energy.battery.reserveLine") : pct(p))
                    }
                }
                .font(.caption).foregroundStyle(.glas(.label2))
            }
        }
        .hpChartScrub(points.map { HPHistoryPoint(time: date($0.t), value: max(0, min(100, $0.v))) }, ink: AnyShapeStyle(.glas(.greenInk))) { p in
            let time = Date.FormatStyle.dateTime.hour().minute().locale(locale)
            return (when: p.time.formatted(span == .day ? time : time.weekday(.abbreviated)), value: pct(p.value.rounded()))
        }
        // the page's card may give the chart a little more, so that its column ends on a line with the other
        .frame(minHeight: Self.height, idealHeight: Self.height, maxHeight: Self.height + (level && wholeDay ? EnergyCard.give : 0))
        .accessibilityElement(children: .ignore)
    }

    /// 50 and 100 % unless the reserve stands near, and the reserve.
    private func yLabels() -> [Double] {
        var out = [50.0, 100].filter { p in reserve.map { abs(p - $0) >= 12 } ?? true }
        if let reserve { out.append(reserve) }
        return out
    }

    /// Every 6 hours on the clock (24 h) or each midnight (7 days), none in the last hours before now.
    private func ticks() -> [Date] {
        let cal = Calendar.current
        var out: [Date] = []
        if wholeDay {
            let day = date(start)
            return [0, 6, 12, 18].compactMap { cal.date(bySettingHour: $0, minute: 0, second: 0, of: day) }
        }
        if span == .day {
            let s = date(start)
            var d = cal.date(bySettingHour: (cal.component(.hour, from: s) / 6) * 6, minute: 0, second: 0, of: s) ?? s
            d = cal.date(byAdding: .hour, value: 6, to: d) ?? d
            while d.timeIntervalSince1970 * 1000 < Double(end - 2 * 3_600_000) {
                out.append(d)
                d = cal.date(byAdding: .hour, value: 6, to: d) ?? d.addingTimeInterval(21_600)
            }
        } else {
            var d = date(start)
            while d.timeIntervalSince1970 * 1000 < Double(end - 6 * 3_600_000) {
                out.append(d)
                d = cal.startOfDay(for: d.addingTimeInterval(30 * 3600))
            }
        }
        return out
    }
}
