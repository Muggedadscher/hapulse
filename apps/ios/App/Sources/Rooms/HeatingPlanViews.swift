import SwiftUI
import HAPulseKit
import HAPulseUI

extension HeatingPlans.Phase {
    /// Heating to comfort orange, else no colour; an open window warns.
    fileprivate var ink: AnyShapeStyle {
        switch self {
        case .comfort: HPTone.orange.ink
        case .window: AnyShapeStyle(.glas(.warnInk))
        default: AnyShapeStyle(.glas(.label))
        }
    }
}

extension HeatingText {
    /// The status line with its phase in bold and colour ("**Komfort** bis 20:00").
    fileprivate func line(_ s: HeatingPlans.Status, deviates: Bool) -> Text {
        let whole = status(s, deviates: deviates), phase = phase(s.phase)
        guard let r = whole.range(of: phase) else { return Text(whole) }
        return Text("\(String(whole[..<r.lowerBound]))\(Text(phase).fontWeight(.semibold).foregroundStyle(s.phase.ink))\(String(whole[r.upperBound...]))")
    }
}

extension TimePeriod {
    fileprivate var minutes: ClosedRange<Int> {
        let a = TimePeriods.minutes(from)
        return a...max(a, TimePeriods.minutes(to))
    }
}

/// The heating plan of a room (web `HeatingPlanCard`), after its thermostats: what holds now and the switch of the
/// room's automation, today as a bar with a mark for now, the two temperatures (the one that holds framed), and the
/// way to its window. On applies at once; off asks first, because it switches window and frost protection off too.
struct HeatingPlanCard: View {
    let room: Room
    let plan: HeatingPlanEntities
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(AppController.self) private var app
    @State private var store = HeatingWeekStore()
    @State private var asking = false
    @State private var busy = false
    @State private var editing = false

    /// What makes the periods worth reading again: the schedule changed, the connection is back, a save wants its
    /// confirmation.
    private struct Reload: Hashable {
        var schedule: String?
        var updated: Int?
        var connected: Bool
        var adopted: Int
    }

    private var reload: Reload {
        let connected = if case .connected = session.status { true } else { false }
        return Reload(schedule: plan.schedule, updated: plan.schedule.flatMap { session.entities[$0] }.map { Int($0.lastUpdatedMs) },
                      connected: connected, adopted: store.adopted)
    }

    var body: some View {
        TimelineView(.everyMinute) { context in
            let now = max(context.date, Date.now)
            if let state = HeatingPlanState(plan, roomEntityIds: room.entityIds, week: store.week, weekFailed: store.failed,
                                            followsPlan: !app.isDemo, now: now, { session.entities[$0] }) {
                card(state, now)
                    .sheet(isPresented: $editing) {
                        HeatingPlanWindow(room: room, plan: plan, state: state, store: store)
                    }
            }
        }
        .task(id: reload) {
            if let id = plan.schedule, reload.connected { await store.load(id, session) }
        }
    }

    private func card(_ s: HeatingPlanState, _ now: Date) -> some View {
        let l = model.localizer
        let text = HeatingText(l)
        let today = HeatingWeekday(now)
        let blocks = s.week?[today] ?? []
        let summary = text.today(s, now: now) ?? ""
        let idle = s.status.phase == .off || s.status.phase == .window
        let minute = Calendar.current.dateComponents([.hour, .minute], from: now)
        return HPCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    HPIcon(s.status.phase == .window ? "lucide.grid-2x2" : "lucide.calendar-clock", size: 20, strokeWidth: 1.75)
                        .foregroundStyle(chip(s).1)
                        .frame(width: 36, height: 36)
                        .background(chip(s).0, in: Circle())
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(l.t("heatingPlan.title")).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label))
                        text.line(s.status, deviates: s.deviates).hpText(.footnote)
                            .foregroundStyle(s.deviates ? AnyShapeStyle(.glas(.warnInk)) : AnyShapeStyle(.glas(.label2)))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    Toggle(l.t("heatingPlan.switchLabel", ["room": .text(room.name)]),
                           isOn: Binding(get: { s.on }, set: { $0 ? run(true) : (asking = true) }))
                        .hpSwitch(showsLabel: false)
                        .disabled(!s.switchable || busy)
                        .accessibilityIdentifier("hp.heating.switch")
                }
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(l.t("heatingPlan.today", ["day": .text(text.day(today, .long))])).hpText(.footnote).foregroundStyle(.glas(.label2))
                        Text(summary).hpText(.footnote, weight: .semibold).foregroundStyle(.glas(.label))
                    }
                    .accessibilityElement(children: .combine)
                    HPDayBar(periods: blocks.map(\.minutes), now: (minute.hour ?? 0) * 60 + (minute.minute ?? 0), muted: idle,
                             lastTick: l.t("heatingPlan.bar.lastTick"), label: summary.isEmpty ? l.t("heatingPlan.title") : summary)
                        .accessibilityHidden(true) // its words stand above
                }
                HStack(spacing: 10) {
                    temperature(l.t("heatingPlan.phase.comfort"), "lucide.sun", s.comfort, text, active: s.status.phase == .comfort)
                    temperature(l.t("heatingPlan.phase.eco"), "lucide.leaf", s.eco, text, active: s.status.phase == .eco)
                }
                Button { editing = true } label: {
                    HStack {
                        Text(l.t("heatingPlan.open")).hpText(.subhead, weight: .semibold)
                        Spacer(minLength: 8)
                        HPIcon("lucide.chevron-right", size: 16, strokeWidth: 2).foregroundStyle(.glas(.label3))
                    }
                    .foregroundStyle(.glas(.label))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hpPointer(.row)
                .accessibilityIdentifier("hp.heating.open")
            }
        }
        .alert(l.t("heatingPlan.offConfirm.title"), isPresented: $asking) {
            Button(l.t("heatingPlan.cancel"), role: .cancel) {}
            Button(l.t("heatingPlan.offConfirm.action"), role: .destructive) { run(false) }
        } message: {
            Text(l.t("heatingPlan.offConfirm.text", ["room": .text(room.name)]))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.heating.card")
    }

    private func chip(_ s: HeatingPlanState) -> (AnyShapeStyle, AnyShapeStyle) {
        switch s.status.phase {
        case .comfort: (HPTone.orange.fill, HPTone.orange.glyph)
        case .window: (AnyShapeStyle(.glas(.warnSoft)), AnyShapeStyle(.glas(.warnInk)))
        default: (AnyShapeStyle(.glas(.fill)), AnyShapeStyle(.glas(.label2)))
        }
    }

    private func temperature(_ title: String, _ icon: String, _ h: HeatingPlans.Helper?, _ text: HeatingText, active: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                HPIcon(icon, size: 14, strokeWidth: 1.75)
                Text(title).hpText(.footnote)
            }
            .foregroundStyle(.glas(.label2))
            let value = text.temperature(h?.value) + (h?.value == nil ? "" : " \(h?.unit ?? "")")
            Text(value).hpText(.title3).foregroundStyle(.glas(.label)).hpCounting(value)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.glas(.fill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            if active { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(HPTone.orange.fill, lineWidth: 1.5) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    /// The switch shows Home Assistant's state; a refusal shows its notice.
    private func run(_ on: Bool) {
        session.feel(.tap)
        busy = true
        Task {
            try? await session.setHeatingPlan(plan.automation, on: on)
            busy = false
        }
    }
}

/// The plan's window (web `HeatingPlanSheet`) as a form of iOS: switch, the two temperatures, the comfort times by
/// groups of equal days. × discards, ✓ saves switch and temperatures; a refused save keeps the window open and says
/// so. The times are a page of their own that saves by itself.
private struct HeatingPlanWindow: View {
    let room: Room
    let plan: HeatingPlanEntities
    let state: HeatingPlanState
    let store: HeatingWeekStore
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var draft = HomeSession.HeatingDraft()
    @State private var busy = false
    @State private var failed = false
    /// the times page has something to lose, or saves
    @State private var held = false

    var body: some View {
        let l = model.localizer
        let text = HeatingText(l)
        let s = state
        let changed = !draft.changes(s).isEmpty
        NavigationStack {
            Form {
                if failed { SaveFailed { save() } }
                Section {
                    Toggle(l.t("heatingPlan.title"), isOn: Binding(get: { draft.on ?? s.on }, set: { draft.on = $0 }))
                        .hpSwitch()
                        .disabled(!s.switchable)
                        .accessibilityLabel(l.t("heatingPlan.switchLabel", ["room": .text(room.name)]))
                } footer: {
                    Text(l.t("heatingPlan.sheet.switchHint"))
                }
                if s.comfort != nil || s.eco != nil {
                    Section {
                        if let h = s.comfort { temperature(.comfort, h, $draft.comfort, text) }
                        if let h = s.eco { temperature(.eco, h, $draft.eco, text) }
                    } header: {
                        Text(l.t("heatingPlan.sheet.temperatures"))
                    } footer: {
                        if [s.comfort, s.eco].compactMap({ $0 }).allSatisfy({ $0.step >= 1 }) { Text(l.t("heatingPlan.sheet.wholeDegrees")) }
                    }
                }
                Section {
                    times(s, l, text)
                } header: {
                    Text(l.t("heatingPlan.sheet.schedule"))
                } footer: {
                    Text(l.t("heatingPlan.sheet.scheduleHint"))
                }
            }
            .disabled(busy)
            .navigationTitle(l.t("heatingPlan.title"))
            .navigationSubtitle(room.name)
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: HeatingPlans.Draft.self) { start in
                HeatingTimesPage(scheduleId: plan.schedule ?? "", start: start, store: store, held: $held)
            }
            // a change made elsewhere does not always announce itself
            .task {
                // the card's own read is enough when it is still under way
                if let id = plan.schedule, !store.loading, case .connected = session.status { await store.load(id, session) }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }.disabled(busy)
                        .tint(.primary)
                        .accessibilityLabel(l.t("common.close"))
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) { save() }.disabled(busy)
                        .accessibilityLabel(l.t("heatingPlan.save"))
                        .accessibilityIdentifier("hp.heating.save")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hp.heating.window")
        }
        // a swipe down would drop what was set, and while ✓ runs it would not take back what is sent
        .interactiveDismissDisabled(changed || busy || held)
        .hpFeedback()
    }

    private func temperature(_ phase: HeatingPlans.Phase, _ h: HeatingPlans.Helper, _ value: Binding<Double?>, _ text: HeatingText) -> some View {
        let l = model.localizer
        let name = text.phase(phase)
        let shown = value.wrappedValue ?? h.value
        let words = text.temperature(shown) + " " + h.unit
        return LabeledContent {
            HPCapsuleStepper(value: Binding(get: { shown ?? h.min }, set: { new in
                                 // without a value the first tap starts from the lowest one, as in the web
                                 let from = shown ?? h.min
                                 guard new != from else { return }
                                 value.wrappedValue = h.stepped(from, new > from ? 1 : -1)
                                 session.feel(.tap)
                             }), range: h.min...max(h.max, h.min), label: name,
                             decreaseLabel: l.t("heatingPlan.sheet.lower", ["name": .text(name)]),
                             increaseLabel: l.t("heatingPlan.sheet.raise", ["name": .text(name)]), valueText: { _ in words })
        } label: {
            Text(name)
            Text(l.t(phase == .comfort ? "heatingPlan.sheet.comfortHint" : "heatingPlan.sheet.ecoHint"))
        }
        .accessibilityIdentifier("hp.heating.\(phase.rawValue)")
    }

    @ViewBuilder
    private func times(_ s: HeatingPlanState, _ l: Localizer, _ text: HeatingText) -> some View {
        if s.weekFailed {
            Text(l.t("heatingPlan.noSchedule")).foregroundStyle(.secondary)
        } else if let week = s.week {
            let groups = HeatingPlans.dayGroups(week)
            let none = groups.allSatisfy { $0.blocks.isEmpty }
            if none {
                Text(l.t("heatingPlan.sheet.noTimes")).foregroundStyle(.secondary)
            } else {
                ForEach(groups, id: \.days) { g in
                    NavigationLink(value: HeatingPlans.draft(week, g)) { group(g, l, text) }
                        .accessibilityHint(l.t("heatingPlan.times.edit", ["group": .text(text.days(g.days))]))
                }
            }
            // the other days open from their group
            if groups.contains(where: { $0.blocks.isEmpty }) {
                NavigationLink(value: HeatingPlans.draft(week, nil)) {
                    Label(l.t(none ? "heatingPlan.times.addFirst" : "heatingPlan.times.addDays"), systemImage: "plus")
                }
            }
        } else {
            Text(l.t("heatingPlan.sheet.loading")).foregroundStyle(.secondary)
        }
    }

    private func group(_ g: HeatingPlans.DayGroup, _ l: Localizer, _ text: HeatingText) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(text.days(g.days)).fontWeight(.semibold)
            if g.blocks.isEmpty {
                Text(l.t("heatingPlan.sheet.ecoAllDay")).foregroundStyle(.secondary)
            }
            ForEach(g.blocks, id: \.self) { b in
                HStack {
                    Text(l.t("heatingPlan.sheet.range", ["from": .text(text.time(b.from)), "to": .text(text.time(b.to))]))
                    Spacer(minLength: 8)
                    Text(text.duration(b)).foregroundStyle(.secondary)
                }
                .font(.subheadline)
            }
            if !g.blocks.isEmpty { HPDayBar(periods: g.blocks.map(\.minutes), thin: true, label: text.ranges(g.blocks)).accessibilityHidden(true) }
        }
        .padding(.vertical, 4)
    }

    private func save() {
        guard !busy else { return }
        guard !draft.changes(state).isEmpty else { return dismiss() }
        busy = true
        failed = false
        Task {
            do {
                try await session.saveHeatingDraft(state, draft)
                session.feel(.success)
                dismiss()
            } catch {
                if error is HomeSession.HeatingPlanNotApplied { draft.apply = true }
                failed = true // the refusal shows its notice as well
            }
            busy = false
        }
    }
}

/// "Not saved …" with a way to try again, on top of the form.
private struct SaveFailed: View {
    let retry: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        let l = model.localizer
        Section {
            Label(l.t("heatingPlan.sheet.notSaved"), systemImage: "exclamationmark.triangle")
                .foregroundStyle(.glas(.redInk))
            Button(l.t("heatingPlan.sheet.retry"), action: retry)
        }
    }
}

/// The comfort times of some days (web `HeatingTimesPage`, its ring as the clock fields of iOS): which days, from when
/// to when, another period, none at all. The chosen days get these times, the others keep theirs. ✓ saves at once
/// through the save automation, which is read back; not taken over → the page stays and says so. Back discards.
private struct HeatingTimesPage: View {
    let scheduleId: String
    let start: HeatingPlans.Draft
    let store: HeatingWeekStore
    /// the window must not be swiped away
    @Binding var held: Bool
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var days: [HeatingWeekday]
    @State private var blocks: [TimePeriod]
    /// a clock field shows a time that is not possible yet
    @State private var unsettled = false
    @State private var busy = false
    @State private var failed = false

    init(scheduleId: String, start: HeatingPlans.Draft, store: HeatingWeekStore, held: Binding<Bool>) {
        self.scheduleId = scheduleId
        self.start = start
        self.store = store
        _held = held
        _days = State(initialValue: start.days)
        _blocks = State(initialValue: start.blocks)
    }

    private var edited: Bool { start.edited(days, blocks) }

    var body: some View {
        let l = model.localizer
        let text = HeatingText(l)
        Form {
            if failed { SaveFailed { save() } }
            Section {
                HStack(spacing: 4) {
                    ForEach(HeatingWeekday.allCases, id: \.self) { d in
                        DayChip(short: text.chip(d), long: text.day(d, .long), on: days.contains(d)) {
                            days = HeatingWeekday.allCases.filter { $0 == d ? !days.contains(d) : days.contains($0) }
                            failed = false
                        }
                    }
                }
            } header: {
                Text(l.t("heatingPlan.times.days"))
            } footer: {
                if days.isEmpty { Text(l.t("heatingPlan.times.pickDays")) }
            }
            if blocks.isEmpty {
                Section { Text(l.t("heatingPlan.sheet.ecoAllDay")).foregroundStyle(.secondary) }
            }
            ForEach(blocks.indices, id: \.self) { i in
                Section {
                    clock(i, .from, l.t("heatingPlan.times.comfortFrom"), l)
                    clock(i, .to, l.t("heatingPlan.times.ecoFrom"), l)
                    if blocks.count > 1 {
                        Button(l.t("heatingPlan.times.remove", ["range": .text(text.range(blocks[i]))]), role: .destructive) {
                            edit(TimePeriods.remove(blocks, i))
                        }
                    }
                } footer: {
                    Text(text.duration(blocks[i]))
                }
            }
            Section {
                if let more = HeatingPlans.addBlock(blocks) {
                    Button(l.t(blocks.isEmpty ? "heatingPlan.times.addFirst" : blocks.count == 1 ? "heatingPlan.times.addSecond" : "heatingPlan.times.addMore"),
                           systemImage: "plus") { edit(more) }
                }
                if !blocks.isEmpty {
                    Button(days.isEmpty ? l.t("heatingPlan.times.clearAll") : l.t("heatingPlan.times.clear", ["days": .text(text.span(days))]),
                           role: .destructive) { edit([]) }
                }
            }
        }
        .disabled(busy)
        .navigationTitle(days.isEmpty ? l.t("heatingPlan.times.title") : text.days(days))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(busy)
        .onChange(of: edited || busy, initial: true) { _, now in held = now }
        .onDisappear { held = false }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(role: .confirm) { save() }.disabled(busy || unsettled || store.week == nil || days.isEmpty)
                    .accessibilityLabel(l.t("heatingPlan.save"))
                    .accessibilityIdentifier("hp.heating.times.save")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.heating.times")
    }

    private func edit(_ next: [TimePeriod]) {
        blocks = next
        failed = false
        unsettled = false // also when the period with the open clock was removed
    }

    /// One end of a period as the clock field of iOS, in steps of 5 minutes and never over its neighbours (a time
    /// beyond them becomes the nearest possible one when the field closes).
    private func clock(_ i: Int, _ edge: TimePeriods.Edge, _ title: String, _ l: Localizer) -> some View {
        let time = TimePeriods.minutes(edge == .from ? blocks[i].from : blocks[i].to)
        let name = blocks.count > 1 ? l.t("heatingPlan.times.nth", ["label": .text(title), "n": .number(Double(i + 1))]) : title
        func moved(_ m: Int) -> [TimePeriod]? {
            blocks.indices.contains(i) ? TimePeriods.move(blocks, i, edge, to: Double(TimePeriods.field(m, edge))) : nil
        }
        return LabeledContent(title) {
            HPTimeField(minutes: time, label: name, locale: Locale(identifier: l.locale.rawValue), unsettled: $unsettled) { m in
                moved(m).map { TimePeriods.minutes(edge == .from ? $0[i].from : $0[i].to) } ?? m
            } commit: { m in
                if let next = moved(m), next != blocks { edit(next) }
            }
        }
    }

    private func save() {
        guard !busy, store.week != nil, !days.isEmpty else { return }
        // nothing touched: what stands in Home Assistant stays, also if it was changed there meanwhile
        guard edited else { return dismiss() }
        busy = true
        failed = false
        Task {
            let r = await session.saveHeatingTimes(scheduleId, days: days, blocks: blocks)
            if let week = r.week { store.adopt(week) }
            busy = false
            if r.ok {
                session.feel(.success)
                dismiss()
            } else {
                failed = true
            }
        }
    }
}

private struct DayChip: View {
    let short: String
    let long: String
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(short).hpText(.footnote, weight: .semibold)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(on ? HPTone.orange.glyph : AnyShapeStyle(.glas(.label)))
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(on ? HPTone.orange.fill : AnyShapeStyle(.glas(.fill)), in: Capsule())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hpPointer(.tile)
        .accessibilityLabel(long)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
