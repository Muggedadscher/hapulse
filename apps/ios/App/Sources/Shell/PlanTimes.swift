import SwiftUI
import HAPulseKit
import HAPulseUI

/// A time's colour, and what its ends are called.
struct PlanTimesLook {
    let tone: HPTone
    let fromIcon: String
    let from: String
    let toIcon: String
    let to: String
}

/// What a plan calls its times.
struct PlanTimesWords {
    /// the ring as a whole, for VoiceOver
    let ring: String
    /// an end's name when the day has several times ("Komfort ab, Zeit 2")
    let nth: (_ label: String, _ n: Int) -> String
    /// in the ring, under the length of the chosen time
    let caption: String
    /// in the ring of a day without times
    let empty: String
    let hint: String
    let add: (_ count: Int) -> String
    let remove: (_ range: String) -> String
    let clear: String
}

/// The times of a day in a plan's window (web `ScheduleTimes`): the 24-hour ring, below it each time with its two ends
/// in large digits (the chosen one tinted), then what else belongs to the chosen time, and adding or removing times.
/// Used by the heating plan and the battery's plan; colours, symbols, words and rules are the owner's.
struct PlanTimes<Extra: View>: View {
    /// The same number of times in the same order: only ends move. Adding and removing go through the actions.
    @Binding var periods: [TimePeriod]
    @Binding var selected: Int
    /// a clock field shows a time that is not possible yet
    @Binding var unsettled: Bool
    let id: String
    let look: (_ index: Int) -> PlanTimesLook
    let words: PlanTimesWords
    /// the times with one more; nil when the day is full
    let added: [TimePeriod]?
    let onAdd: () -> Void
    let onRemove: (_ index: Int) -> Void
    let onClear: () -> Void
    @ViewBuilder let extra: Extra
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let l = model.localizer
        let text = HeatingText(l)
        VStack(spacing: 16) {
            let chosen = look(selected)
            HPPeriodRing(periods: $periods, selected: $selected, tone: { look($0).tone }, fromIcon: chosen.fromIcon, toIcon: chosen.toIcon,
                         words: .init(from: { name(look($0).from, $0) }, to: { name(look($0).to, $0) }, time: { text.time($0) },
                                      range: { text.range($0) }, length: { text.durationParts($0) }, caption: words.caption,
                                      empty: words.empty)) { session.feel($0) }
                .accessibilityLabel(words.ring)
                .accessibilityIdentifier("\(id).ring")
                .padding(.vertical, 4)
            if !periods.isEmpty {
                VStack(spacing: 6) {
                    PlanCard {
                        ForEach(periods.indices, id: \.self) { i in
                            if i > 0 { PoolHairline(inset: 0) }
                            row(i, l)
                        }
                    }
                    PoolNote(words.hint)
                }
                extra
            }
            changes(text)
        }
    }

    /// With several times a day the names say which one is meant.
    private func name(_ label: String, _ i: Int) -> String { periods.count > 1 ? words.nth(label, i + 1) : label }

    private func row(_ i: Int, _ l: Localizer) -> some View {
        let look = look(i), text = HeatingText(l)
        let on = periods.count > 1 && i == selected
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            clock(i, .from, look.fromIcon, look.from, look.tone.ink, text, l)
            if !stacked { Rectangle().fill(.glas(.sep)).frame(width: 0.5).padding(.vertical, -6).accessibilityHidden(true) }
            clock(i, .to, look.toIcon, look.to, AnyShapeStyle(.glas(.label2)), text, l)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        // behind the fields, so that a tap on a clock stays the clock's; VoiceOver chooses a time on the ring
        .background {
            Rectangle().fill(on ? look.tone.soft : AnyShapeStyle(.clear))
                .contentShape(Rectangle())
                .onTapGesture {
                    guard i != selected else { return }
                    selected = i
                    session.feel(.tick)
                }
                .accessibilityHidden(true)
        }
        .hpAnimation(HPMotion.snappy, value: on)
        // a field of its own for each number of times: an open wheel must not write into another one
        .id("\(i) \(periods.count)")
    }

    /// One end of a time in large digits, set in steps of 5 minutes and never over its neighbours (a time beyond
    /// them becomes the nearest possible one when the field closes).
    private func clock(_ i: Int, _ edge: TimePeriods.Edge, _ icon: String, _ title: String, _ ink: AnyShapeStyle, _ text: HeatingText, _ l: Localizer) -> some View {
        let time = TimePeriods.minutes(edge == .from ? periods[i].from : periods[i].to)
        func moved(_ m: Int) -> [TimePeriod]? {
            periods.indices.contains(i) ? TimePeriods.move(periods, i, edge, to: Double(TimePeriods.field(m, edge))) : nil
        }
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                HPIcon(icon, size: 15).foregroundStyle(ink)
                Text(title).hpText(.footnote, weight: .semibold).foregroundStyle(.glas(.label2))
            }
            .accessibilityHidden(true)
            .allowsHitTesting(false)
            HPTimeField(minutes: time, label: name(title, i), locale: Locale(identifier: l.locale.rawValue), unsettled: $unsettled) {
                text.time(TimePeriods.time($0))
            } resolve: { m in
                moved(m).map { TimePeriods.minutes(edge == .from ? $0[i].from : $0[i].to) } ?? m
            } commit: { m in
                if periods.indices.contains(i), i != selected { selected = i }
                if let next = moved(m), next != periods { periods = next }
            }
            .accessibilityIdentifier("\(id).\(edge.rawValue).\(i)")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func changes(_ text: HeatingText) -> some View {
        if added != nil || !periods.isEmpty {
            PlanCard {
                if added != nil {
                    line(words.add(periods.count), icon: "lucide.plus") { onAdd() }
                        .accessibilityIdentifier("\(id).add")
                }
                if periods.count > 1, periods.indices.contains(selected) {
                    if added != nil { PoolHairline() }
                    line(words.remove(text.range(periods[selected]))) { onRemove(selected) }
                        .accessibilityIdentifier("\(id).remove")
                }
                if !periods.isEmpty {
                    if added != nil || periods.count > 1 { PoolHairline() }
                    line(words.clear) { onClear() }
                        .accessibilityIdentifier("\(id).clear")
                }
            }
        }
    }

    /// A line that changes the times: with a symbol one that adds, without one that takes away.
    private func line(_ title: String, icon: String? = nil, action: @escaping () -> Void) -> some View {
        Button {
            session.feel(.tap)
            action()
        } label: {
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
}

/// A group in a plan's page, with the colours of the form the page is opened from.
struct PlanCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        VStack(alignment: .leading, spacing: 0) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: shape)
            .clipShape(shape)
    }
}

/// The page around the times: scrolls, as wide as a column at most, on the ground of the form it is opened from.
struct PlanPage<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(spacing: 16) { content }
                .frame(maxWidth: 520)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }
}
