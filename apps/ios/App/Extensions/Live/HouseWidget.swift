import ActivityKit
import HAPulseKit
import HAPulsePush
import HAPulseUI
import SwiftUI
import WidgetKit

@main
struct HouseWidgets: WidgetBundle {
    var body: some Widget { HouseWidget() }
}

/// The cards of `HouseActivity`: on the Lock Screen, in the Dynamic Island, on the watch and in the car.
struct HouseWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: HouseActivity.self) { context in
            HouseCard(Shown(context)).widgetURL(context.attributes.url)
                // iOS 27 draws the cards dark in light mode too; its own black is opaque, so the house's dark glass instead
                .environment(\.colorScheme, .dark)
                .activityBackgroundTint(Color(red: 20 / 255, green: 21 / 255, blue: 26 / 255).opacity(0.74))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let s = Shown(context)
            return DynamicIsland {
                // the same row as on the Lock Screen, below the camera
                DynamicIslandExpandedRegion(.bottom) { HouseRow(s).environment(\.colorScheme, .dark) }
            } compactLeading: {
                HouseIcon(s, size: 21)
            } compactTrailing: {
                HouseValue(s).font(.system(size: 15, weight: .semibold)).foregroundStyle(s.tint)
            } minimal: {
                HouseIcon(s, size: 20)
            }
            .keylineTint(s.keyline)
            .widgetURL(context.attributes.url)
        }
        .supplementalActivityFamilies([.small])
    }
}

/// What a card shows at this moment.
struct Shown {
    let card: HouseActivity
    let state: HouseActivity.ContentState
    /// no news for a while: the value may be an old one
    let old: Bool
    let l: Localizer

    init(_ context: ActivityViewContext<HouseActivity>) {
        card = context.attributes
        state = HouseWords.shown(context.state, old: context.isStale)
        old = context.isStale
        l = HouseWords.localizer(context.attributes)
    }

    var good: Bool { state.phase == .ready || state.phase == .closed }
    var icon: String { good ? "lucide.check" : card.kind == .oven ? "lucide.flame" : "lucide.warehouse" }
    var tint: AnyShapeStyle { good ? AnyShapeStyle(.glas(.green)) : card.kind == .oven ? AnyShapeStyle(.glas(.orange)) : AnyShapeStyle(.glas(.red)) }
    /// The Dynamic Island's edge takes a colour, not a style.
    var keyline: Color { good ? .green : card.kind == .oven ? .orange : .red }

    /// iOS counts by itself, without a push for every second.
    var running: Text { Text(timerInterval: card.start...card.start.addingTimeInterval(HouseWords.longest), countsDown: false) }
}

// MARK: - The card

struct HouseCard: View {
    let s: Shown
    init(_ s: Shown) { self.s = s }
    @Environment(\.activityFamily) private var family

    var body: some View {
        if family == .small {
            HouseSmall(s).padding(10)
        } else {
            HouseRow(s).padding(14)
                // iOS cuts a card off at 160 pt
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
    }
}

struct HouseRow: View {
    let s: Shown
    init(_ s: Shown) { self.s = s }

    var body: some View {
        switch s.card.kind {
        case .oven: OvenRow(s: s)
        case .garage: GarageRow(s: s)
        }
    }
}

private struct OvenRow: View {
    let s: Shown
    @ScaledMetric(relativeTo: .largeTitle) private var figure = 36.0

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 13) {
                HouseBadge(s, size: 46, icon: 25)
                VStack(alignment: .leading, spacing: 0) {
                    Text(HouseWords.title(s.state.phase, s.l)).hpText(.title3, weight: .bold).foregroundStyle(.primary)
                    subtitle.hpText(.subhead).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
                if let t = HouseWords.temperature(s.state, s.l) {
                    Text(t).font(.system(size: figure, weight: .semibold)).tracking(-1).monospacedDigit()
                        .contentTransition(.numericText(value: s.state.temp ?? 0))
                        .foregroundStyle(.primary)
                        .opacity(s.old ? 0.45 : 1)
                        .fixedSize()
                }
            }
            .accessibilityElement(children: .combine)
            OvenCurve(s: s).frame(height: 46).accessibilityHidden(true)
        }
    }

    /// While heating up for how long already, then the program; without one the time goes on.
    private var subtitle: Text {
        let name = Text(verbatim: s.card.name + " · ")
        if s.state.phase == .heating {
            let parts = s.l.t("live.oven.time", ["time": "\u{1}"]).components(separatedBy: "\u{1}")
            return Text("\(name)\(Text(verbatim: parts[0]))\(s.running)\(Text(verbatim: parts.last ?? ""))")
        }
        if let program = HouseWords.program(s.state, s.l) { return Text("\(name)\(Text(verbatim: program))") }
        return Text("\(name)\(s.running)")
    }
}

/// The way of the temperature since the start.
private struct OvenCurve: View {
    let s: Shown
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        let points = HouseCurve.points(s.state.curve ?? [], filled: HouseCurve.filled(s.state.phase, elapsed: Date.now.timeIntervalSince(s.card.start)))
        GeometryReader { g in
            // the dot has its place at every edge
            let inset = 6.0, w = g.size.width - 2 * inset, h = g.size.height - 2 * inset
            let at = points.map { CGPoint(x: inset + $0.x * w, y: inset + (1 - $0.y) * h) }
            if let first = at.first, let last = at.last {
                // on a display that stays on only the line
                if !dimmed {
                    Path { p in
                        p.move(to: CGPoint(x: first.x, y: g.size.height))
                        for q in at { p.addLine(to: q) }
                        p.addLine(to: CGPoint(x: last.x, y: g.size.height))
                        p.closeSubpath()
                    }
                    .fill(.glas(.orange))
                    .mask {
                        LinearGradient(colors: [.black.opacity(0.45), .clear], startPoint: UnitPoint(x: 0.5, y: last.y / g.size.height), endPoint: .bottom)
                    }
                }
                Path { p in
                    p.move(to: first)
                    for q in at.dropFirst() { p.addLine(to: q) }
                }
                .stroke(.glas(.orange), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                Circle().fill(.glas(.orange)).stroke(.white, lineWidth: 2).frame(width: 10, height: 10).position(last)
            }
        }
        .opacity(s.old ? 0.45 : 1)
    }
}

private struct GarageRow: View {
    let s: Shown

    var body: some View {
        HStack(spacing: 14) {
            HouseBadge(s, size: 54, icon: 27)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: s.card.name).hpText(.subhead).foregroundStyle(.secondary)
                state.hpText(.title3, weight: .bold).foregroundStyle(.primary)
                if s.state.nobody == true { Text(s.l.t("live.garage.nobody")).hpText(.subhead).foregroundStyle(.secondary) }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if s.state.phase == .open, s.state.canClose == true {
                Button(intent: CloseGarage(card: s.card.id)) {
                    Text(s.l.t("garage.close")).hpText(.callout, weight: .semibold).foregroundStyle(.primary)
                        .padding(.horizontal, 20)
                        .frame(minHeight: 44)
                        .background(.glas(.fill), in: Capsule())
                }
                .buttonStyle(.plain)
                .fixedSize()
            }
        }
    }

    private var state: Text {
        let title = HouseWords.title(s.state.phase, s.l)
        return s.state.phase == .open ? Text("\(Text(verbatim: title + ", "))\(s.running)") : Text(verbatim: title)
    }
}

// MARK: - Small

/// The watch's Smart Stack and the car: what it is and the one value.
private struct HouseSmall: View {
    let s: Shown
    init(_ s: Shown) { self.s = s }

    var body: some View {
        HStack(spacing: 10) {
            HouseBadge(s, size: 36, icon: 20)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: s.card.name).hpText(.footnote).foregroundStyle(.secondary)
                Text(HouseWords.title(s.state.phase, s.l)).hpText(.headline).foregroundStyle(.primary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, alignment: .leading)
            HouseValue(s).hpText(.title3).foregroundStyle(.primary)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Parts

/// The temperature, or how long the door has been open; nothing once it is closed.
private struct HouseValue: View {
    let s: Shown
    init(_ s: Shown) { self.s = s }

    var body: some View {
        switch s.state.phase {
        case .heating, .ready, .on:
            if let t = HouseWords.temperature(s.state, s.l) {
                Text(t).monospacedDigit().contentTransition(.numericText(value: s.state.temp ?? 0)).opacity(s.old ? 0.45 : 1)
            }
        case .open, .closing:
            // a running time takes all the width it is given
            s.running.monospacedDigit().multilineTextAlignment(.trailing).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: 56, alignment: .trailing)
        case .closed: EmptyView()
        }
    }
}

private struct HouseIcon: View {
    let s: Shown
    let size: CGFloat
    init(_ s: Shown, size: CGFloat) {
        self.s = s
        self.size = size
    }

    var body: some View {
        HPIcon(s.icon, size: size, strokeWidth: 2.2).hpSymbolsFixed().foregroundStyle(s.tint)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(s.card.name), \(HouseWords.title(s.state.phase, s.l))")
    }
}

private struct HouseBadge: View {
    let s: Shown
    let size: CGFloat
    let icon: CGFloat
    init(_ s: Shown, size: CGFloat, icon: CGFloat) {
        self.s = s
        self.size = size
        self.icon = icon
    }

    var body: some View {
        HPIcon(s.icon, size: icon, strokeWidth: 2).hpSymbolsFixed()
            // dark on orange as on the app's own orange tiles
            .foregroundStyle(s.card.kind == .oven && !s.good ? AnyShapeStyle(Color.black.opacity(0.85)) : AnyShapeStyle(Color.white))
            .frame(width: size, height: size)
            .background(s.tint, in: Circle())
            .contentTransition(.opacity)
            .accessibilityHidden(true)
    }
}
