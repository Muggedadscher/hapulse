import SwiftUI
import HAPulseKit
import HAPulseUI

// The parts the pool page, its windows and the pool chip's window share.

/// The surface of a pool card. Unlike `HPCard` it leaves the inner margins to its parts: lines with a hairline between
/// them run to the right edge.
struct PoolCard<Content: View>: View {
    /// Its views are rows: they share the height the page's grid gives the card.
    var rows = false
    @ViewBuilder let content: Content
    @Environment(\.poolInWindow) private var inWindow
    @Environment(\.hpLevel) private var level

    var body: some View {
        (level && rows ? AnyLayout(HPSpreadRows()) : AnyLayout(VStackLayout(alignment: .leading, spacing: 0))) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            // in the dark the groups of a window are a shade lighter than the cards of a page
            .background(.glas(inWindow ? .group : .card), in: shape)
            .clipShape(shape)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: inWindow ? 22 : 26, style: .continuous) }
}

extension EnvironmentValues {
    /// The cards (pool, thermostats, alarm) stand in a window, not on a page.
    @Entry var poolInWindow = false
}

struct PoolHairline: View {
    var inset: CGFloat = 16

    var body: some View {
        HPSeparator(leading: inset)
    }
}

/// A line of a card: what is set, a word about it, the control at the end; with the accessibility text sizes below it.
struct PoolLine<Trailing: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder let trailing: Trailing
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).hpText(.body).foregroundStyle(.glas(.label))
                if let detail { Text(detail).hpText(.footnote).foregroundStyle(.glas(.label2)).hpCounting(detail) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 60)
    }
}

/// A row of a list: symbol, name, value; a chevron where it leads somewhere.
struct PoolRow: View {
    let icon: String
    let title: String
    var value: String?
    var valueTone: HPTone?
    var chevron = false

    var body: some View {
        HStack(spacing: 12) {
            HPIcon(icon, size: 22, strokeWidth: 1.75).foregroundStyle(.glas(.label2))
            Text(title).hpText(.body).foregroundStyle(.glas(.label))
                .frame(maxWidth: .infinity, alignment: .leading)
            if let value {
                Text(value).hpText(.body)
                    .monospacedDigit()
                    .foregroundStyle(valueTone?.ink ?? AnyShapeStyle(.glas(.label2)))
                    .hpCounting(value)
            }
            if chevron { HPIcon("lucide.chevron-right", size: 17, strokeWidth: 2).foregroundStyle(.glas(.label3)) }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// What stands below a card, as the footnote of an iOS list.
struct PoolNote: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).hpText(.footnote).foregroundStyle(.glas(.label2))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 2)
    }
}

/// A short state in a capsule, without a dot: `ok` in green, else quiet.
struct PoolChipLabel: View {
    let text: String
    var ok = false

    var body: some View {
        Text(text).hpText(.footnote, weight: .semibold)
            .foregroundStyle(.glas(ok ? .greenInk : .label2))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(.glas(ok ? .greenSoft : .fill), in: Capsule())
            .hpCounting(text)
    }
}

/// A ring that fills up to `fraction`, with something in its middle. It fills once when it appears, then follows.
struct PoolGauge<Middle: View>: View {
    let fraction: Double
    let size: CGFloat
    var tone: HPTone = .teal
    /// how it follows a new value; the countdown moves evenly from second to second
    var follow: Animation = HPMotion.smooth
    @ViewBuilder let middle: Middle
    @State private var filled = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shown = filled || reduceMotion ? min(1, max(0, fraction)) : 0
        ZStack {
            Circle().stroke(.glas(.fill), lineWidth: 11)
            Circle().trim(from: 0, to: shown)
                .stroke(tone.fill, style: StrokeStyle(lineWidth: 11, lineCap: .round))
                .rotationEffect(.degrees(-90))
                // the round cap of an empty ring would leave a dot
                .opacity(shown > 0 ? 1 : 0)
                .hpAnimation(follow, value: shown)
        }
        .padding(6)
        .frame(width: size, height: size)
        .overlay {
            VStack(spacing: 0) { middle }
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(20)
                // the ring keeps its size, so its figures grow only a little; the lines beside it say them too
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
        .onAppear { filled = true }
    }
}

/// The pump's circle: teal with moving water while it runs, still and grey while it is off, crossed out while it cannot
/// be reached.
struct PoolPumpCircle: View {
    let pump: Pool.Power
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let on = pump == .on
        ZStack {
            Circle().fill(on ? HPTone.teal.fill : AnyShapeStyle(.glas(.fill)))
            Group {
                if pump == .unreachable {
                    HPIcon("lucide.wifi-off", size: 28)
                } else {
                    TimelineView(.animation(minimumInterval: 1 / 30, paused: !on || reduceMotion)) { context in
                        // one wave passes in three seconds
                        let phase = on && !reduceMotion ? context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3) / 3 : 0
                        PoolWaves(phase: phase).stroke(style: StrokeStyle(lineWidth: 28 / 12, lineCap: .round, lineJoin: .round))
                    }
                    .hpSymbolPart(28)
                }
            }
            .foregroundStyle(on ? HPTone.teal.glyph : AnyShapeStyle(.glas(.label2)))
        }
        .hpSymbolFrame(56)
        .hpAnimation(HPMotion.smooth, value: pump)
        .accessibilityHidden(true)
    }
}

/// The three lines of the symbol "waves", `phase` (0…1) of a wave further to the right.
private struct PoolWaves: Shape {
    let phase: Double

    func path(in rect: CGRect) -> Path {
        let unit = rect.width / 24
        return Path { p in
            for line in [6.0, 12, 18] {
                for step in 0...40 {
                    let x = 2 + Double(step) / 2
                    let y = line + cos(((x - 4.5) / 10 - phase) * 2 * .pi)
                    let point = CGPoint(x: rect.minX + x * unit, y: rect.minY + y * unit)
                    if step == 0 { p.move(to: point) } else { p.addLine(to: point) }
                }
            }
        }
    }
}

/// The wide button of a card or window: symbol and word, 50 high.
struct PoolWideButton: View {
    let title: String
    let icon: String
    var prominent = false
    var busy = false
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if busy { ProgressView().tint(AccentStyle(.onProminent)) } else { HPIcon(icon, size: 17, strokeWidth: 2.4) }
                Text(title).hpText(.headline)
            }
            .foregroundStyle(prominent ? AnyShapeStyle(.accentPart(.onProminent)) : AnyShapeStyle(.glas(.label)))
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(prominent ? AnyShapeStyle(.accentPart(.prominent)) : AnyShapeStyle(.glas(.fill)), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(HPPressButtonStyle())
        .opacity(enabled || busy ? 1 : 0.4)
    }
}

/// A value of Home Assistant that is set in steps; "—" while it is not known.
struct PoolStepper: View {
    let value: Double?
    let range: ClosedRange<Double>
    let label: String
    let text: (Double) -> String
    /// the value one step on; nil when it does not move
    let next: (Double, Bool) -> Double?
    let send: (Double) -> Void

    var body: some View {
        if let value {
            // the buttons are one adjustable element for VoiceOver, their own names are never read
            SetpointStepper(reported: value, range: range, label: label, lower: label, raise: label, text: text,
                            next: { next($0, $1) ?? $0 }) { send($0) }
        } else {
            Text(verbatim: "—").hpText(.headline).foregroundStyle(.glas(.label2))
        }
    }

    /// A range also from two ends that Home Assistant has the wrong way round.
    static func range(_ a: Double, _ b: Double) -> ClosedRange<Double> { min(a, b)...max(a, b) }
}

/// Off, automatic, manual (web `PoolModeSegment`). Manual only opens the choice of the length, which starts the run;
/// until Home Assistant tells the new mode, the chosen one stands.
struct PoolModePicker: View {
    let pool: PoolState
    /// the window with the length is open
    let choosing: Bool
    let onManual: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @State private var chosen: String?
    @State private var hold: Task<Void, Never>?

    var body: some View {
        let l = model.localizer
        let text = PoolText(l)
        let shown = Binding(get: { chosen ?? pool.mode.current ?? "" }, set: choose)
        Group {
            // more options than the web's segment takes stand as pills there too
            if pool.mode.options.count <= 5 {
                HPSegment(pool.mode.options.map { HPSegmentOption($0, title: text.mode($0), isEnabled: !locked($0)) }, selection: shown, label: l.t("pool.mode.title"))
            } else {
                HPFlow {
                    ForEach(pool.mode.options, id: \.self) { option in
                        HPChoicePill(text.mode(option), isSelected: shown.wrappedValue == option) { shown.wrappedValue = option }
                            .disabled(locked(option))
                            .opacity(locked(option) ? 0.4 : 1)
                    }
                }
            }
        }
        .onChange(of: pool.mode.current) { _, now in if now == chosen { release() } }
        // closed without a start: back to the mode that holds. A started run may still be on its way, so not at once
        .onChange(of: choosing) { _, now in if !now, chosen != nil { release(after: .milliseconds(600)) } }
        .accessibilityIdentifier("hp.pool.mode")
    }

    /// Without the pump no manual run can start; the note below the card says why.
    private func locked(_ option: String) -> Bool { Pool.ModeTone(option) == .manual && !pool.canStartManual }

    private func choose(_ option: String) {
        guard option != (chosen ?? pool.mode.current), !locked(option) else { return }
        chosen = option
        hold?.cancel()
        if Pool.ModeTone(option) == .manual {
            onManual()
        } else {
            session.setPoolMode(option)
            release(after: .seconds(PendingSetpoint.hold))
        }
    }

    private func release(after time: Duration? = nil) {
        hold?.cancel()
        guard let time else { return chosen = nil }
        hold = Task {
            try? await Task.sleep(for: time)
            if !Task.isCancelled { chosen = nil }
        }
    }
}

/// The pump at the top of the page and of the chip's window: state, why it runs, how long today, the mode.
struct PoolTafel: View {
    let pool: PoolState
    let choosing: Bool
    let onManual: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let l = model.localizer
        let text = PoolText(l)
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 14))
        VStack(alignment: .leading, spacing: 6) {
            HPCard {
                VStack(alignment: .leading, spacing: 16) {
                    layout {
                        PoolPumpCircle(pump: pool.pump)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(l.t("pool.pump.title")).hpText(.footnote).foregroundStyle(.glas(.label2))
                            Text(text.pump(pool.pump)).hpText(.title2)
                                .foregroundStyle(pool.pump == .on ? HPTone.teal.ink : AnyShapeStyle(.glas(.label)))
                                .hpCounting(text.pump(pool.pump))
                            if let reason = pool.reason {
                                Text(text.reason(reason))
                                    .hpText(.footnote).foregroundStyle(.glas(.label2))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("hp.pool.state")
                        if let runtime {
                            VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 0) {
                                Text(l.t("pool.chart.today")).hpText(.footnote).foregroundStyle(.glas(.label2))
                                Text(text.hours(runtime)).hpText(.title2, weight: .semibold)
                                    .monospacedDigit()
                                    .foregroundStyle(.glas(.label))
                                    .hpCounting(text.hours(runtime))
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(l.t("pool.data.runtimeToday"))
                            .accessibilityValue(text.hours(runtime))
                        }
                    }
                    PoolModePicker(pool: pool, choosing: choosing, onManual: onManual)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hp.pool.tafel")
            if !pool.reachable { PoolNote(l.t("pool.pump.unreachable")).accessibilityIdentifier("hp.pool.unreachable") }
        }
    }

    /// Only a known one: "—" beside a pump that is off says nothing.
    private var runtime: Double? { pool.runtimeToday }
}
