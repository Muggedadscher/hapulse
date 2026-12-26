import SwiftUI
import HAPulseKit
import HAPulseUI

/// The pump's fixed times (web `PoolTimesPage`): the days, the times of a day on the ring, the chosen time's ends as
/// clock fields below it. All chosen days have the same times. ✓ saves at once; refused → the page stays and says so.
/// Back discards.
struct PoolTimesPage: View {
    /// the window must not be swiped away
    @Binding var held: Bool
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var draft: Pool.ScheduleDraft
    @State private var selected = 0
    /// a clock field shows a time that is not possible yet
    @State private var unsettled = false
    @State private var busy = false
    @State private var failed = false

    init(start: Pool.ScheduleDraft, held: Binding<Bool>) {
        _held = held
        _draft = State(initialValue: start)
    }

    var body: some View {
        let l = model.localizer
        let text = PoolText(l), plan = HeatingText(l)
        let periods = draft.periods
        ScrollView {
            VStack(spacing: 16) {
                if failed { notSaved(l) }
                VStack(spacing: 10) {
                    PlanDayChips(days: draft.days, text: plan) { day in
                        draft.toggle(day)
                        failed = false
                        session.feel(.tick)
                    }
                    Text(l.t(draft.days.isEmpty ? "pool.schedule.editor.noWeekdays" : "pool.times.daysNote"))
                        .hpText(.footnote)
                        .foregroundStyle(.glas(draft.days.isEmpty ? .redInk : .label2))
                        .multilineTextAlignment(.center)
                }
                HPPeriodRing(periods: Binding(get: { draft.periods }, set: { draft.periods = $0; failed = false }), selected: $selected,
                             tone: { _ in .teal }, fromIcon: "lucide.power", toIcon: "lucide.power-off", words: words(l, text, plan)) { session.feel($0) }
                    .accessibilityLabel(l.t("pool.times.ring"))
                    .accessibilityIdentifier("hp.pool.times.ring")
                    // the open clock of the time before goes with its field
                    .onChange(of: selected) { unsettled = false }
                    .padding(.vertical, 4)
                if periods.count > 1 {
                    Text(text.perDay(periods)).hpText(.subhead).foregroundStyle(.glas(.label2)).hpCounting(text.perDay(periods))
                }
                VStack(alignment: .leading, spacing: 6) {
                    if periods.indices.contains(selected) {
                        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
                        PoolCard {
                            layout {
                                clock(.from, "lucide.power", l.t("pool.times.from"), plan, l)
                                clock(.to, "lucide.power-off", l.t("pool.times.to"), plan, l)
                            }
                            .padding(16)
                            .overlay {
                                if !typeSize.isAccessibilitySize { Rectangle().fill(.glas(.sep)).frame(width: 0.5).padding(.vertical, 6) }
                            }
                        }
                        PoolNote(l.t("pool.times.hint"))
                    }
                }
                changes(l, text)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .disabled(busy)
        .background(.glas(.sheetSolid))
        .navigationTitle(l.t("pool.schedule.editor.title"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(busy)
        .onChange(of: draft.changed || busy, initial: true) { _, now in held = now }
        .onDisappear { held = false }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                SheetConfirmButton { save() }
                    .disabled(busy || unsettled || !draft.valid)
                    .accessibilityLabel(l.t("pool.schedule.editor.save"))
                    .accessibilityIdentifier("hp.pool.times.save")
            }
            .sharedBackgroundVisibility(.hidden)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.pool.times")
    }

    // MARK: words and parts

    private func words(_ l: Localizer, _ text: PoolText, _ plan: HeatingText) -> HPPeriodRing.Words {
        HPPeriodRing.Words(from: { name(l.t("pool.times.from"), $0, l) }, to: { name(l.t("pool.times.to"), $0, l) }, time: { plan.time($0) },
                           range: { text.range($0) }, length: { plan.durationParts($0) }, caption: l.t("pool.times.caption"), empty: l.t("pool.times.empty"))
    }

    /// With several times a day the names say which one is meant.
    private func name(_ label: String, _ i: Int, _ l: Localizer) -> String {
        draft.periods.count > 1 ? l.t("pool.times.nth", ["label": .text(label), "n": .number(Double(i + 1))]) : label
    }

    private func clock(_ edge: TimePeriods.Edge, _ icon: String, _ title: String, _ plan: HeatingText, _ l: Localizer) -> some View {
        let i = selected
        let time = TimePeriods.minutes(edge == .from ? draft.periods[i].from : draft.periods[i].to)
        func moved(_ m: Int) -> [TimePeriod]? {
            draft.periods.indices.contains(i) ? TimePeriods.move(draft.periods, i, edge, to: Double(TimePeriods.field(m, edge))) : nil
        }
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                HPIcon(icon, size: 15)
                Text(title).hpText(.footnote, weight: .semibold)
            }
            .foregroundStyle(.glas(.label2))
            .accessibilityHidden(true)
            HPTimeField(minutes: time, label: name(title, i, l), locale: Locale(identifier: l.locale.rawValue), unsettled: $unsettled) {
                plan.time(TimePeriods.time($0))
            } resolve: { m in
                moved(m).map { TimePeriods.minutes(edge == .from ? $0[i].from : $0[i].to) } ?? m
            } commit: { m in
                if let next = moved(m), next != draft.periods {
                    draft.periods = next
                    failed = false
                }
            }
            .accessibilityIdentifier("hp.pool.times.\(edge.rawValue)")
        }
        // another time chosen: a field of its own, an open wheel must not write into the new one
        .id("\(i) \(draft.periods.count)")
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func changes(_ l: Localizer, _ text: PoolText) -> some View {
        let periods = draft.periods
        let more = draft.added
        if more != nil || !periods.isEmpty {
            PoolCard {
                if let more {
                    row(l.t(periods.isEmpty ? "pool.times.addFirst" : periods.count == 1 ? "pool.times.addSecond" : "pool.times.addMore"), icon: "lucide.plus") {
                        edit(more, select: more.firstIndex { !periods.contains($0) } ?? 0)
                    }
                    .accessibilityIdentifier("hp.pool.times.add")
                }
                if periods.count > 1, periods.indices.contains(selected) {
                    if more != nil { PoolHairline() }
                    row(l.t("pool.times.remove", ["range": .text(text.range(periods[selected]))])) {
                        edit(TimePeriods.remove(periods, selected), select: max(0, selected - 1))
                    }
                    .accessibilityIdentifier("hp.pool.times.remove")
                }
                if !periods.isEmpty {
                    if more != nil || periods.count > 1 { PoolHairline() }
                    row(l.t("pool.times.clear")) { edit([], select: 0) }
                        .accessibilityIdentifier("hp.pool.times.clear")
                }
            }
        }
    }

    /// A line that changes the times: with a symbol one that adds, without one that takes away.
    private func row(_ title: String, icon: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let icon { HPIcon(icon, size: 22, strokeWidth: 1.75) }
                Text(title).hpText(.body).frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(icon == nil ? AnyShapeStyle(.glas(.redInk)) : AnyShapeStyle(.accentPart(.accentInk)))
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hpPointer(.row)
    }

    private func notSaved(_ l: Localizer) -> some View {
        PoolCard {
            VStack(alignment: .leading, spacing: 10) {
                Text(l.t("pool.times.notSaved")).hpText(.subhead).foregroundStyle(.glas(.redInk))
                HPActionButton(l.t("pool.times.retry"), icon: "lucide.rotate-ccw") { save() }
            }
            .padding(16)
        }
        .accessibilityIdentifier("hp.pool.times.notSaved")
    }

    // MARK: changing and saving

    private func edit(_ next: [TimePeriod], select index: Int) {
        draft.periods = next
        selected = index
        failed = false
        unsettled = false // also when the period with the open clock was removed
        session.feel(.tap)
    }

    private func save() {
        guard !busy, !unsettled, draft.valid else { return }
        busy = true
        failed = false
        Task {
            do {
                // sends nothing when nothing was touched: what stands in Home Assistant stays
                try await session.savePoolSchedule(draft)
                // stays busy while the page closes: a second tap must not send again
                if draft.changed { session.feel(.success) }
                dismiss()
            } catch {
                busy = false
                failed = true
            }
        }
    }
}

/// The days of a plan as round chips, the chosen ones in the accent or in the plan's own colour (heating).
struct PlanDayChips: View {
    let days: [HeatingWeekday]
    let text: HeatingText
    var tone: HPTone = .accent
    let toggle: (HeatingWeekday) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(HeatingWeekday.allCases, id: \.self) { day in
                let on = days.contains(day)
                Button { toggle(day) } label: {
                    Text(text.chip(day)).hpText(.footnote, weight: .semibold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .foregroundStyle(on ? tone.glyph : AnyShapeStyle(.glas(.label)))
                        .frame(width: 42, height: 42)
                        .background(on ? tone.fill : AnyShapeStyle(.glas(.fill)), in: Circle())
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(HPPressButtonStyle(scale: 0.9, pointer: .circle))
                .hpAnimation(HPMotion.snappy, value: on)
                .accessibilityLabel(text.day(day, .long))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}
