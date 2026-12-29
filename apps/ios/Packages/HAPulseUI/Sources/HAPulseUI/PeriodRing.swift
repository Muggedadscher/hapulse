import HAPulseKit
import SwiftUI

/// The periods of a day on a 24-hour ring (web `ScheduleRing`; Apple Health sets its sleep times the same way): midnight
/// at the top, clockwise. The chosen period carries a knob at each end; a knob is dragged in steps of 5 minutes, the
/// arc between them moves the period as a whole (only in the app), a tap on another arc chooses that one. The middle
/// says how long the chosen period is.
///
/// Used by every plan with times (pool, heating, battery): colours, symbols and words are the owner's, and so is what
/// stands around the ring (days, clock fields, adding and removing). The rules are `TimePeriods` and `PeriodRing`.
public struct HPPeriodRing: View {
    /// What the ring says; `index` counts from 0.
    public struct Words {
        let from: (_ index: Int) -> String
        let to: (_ index: Int) -> String
        let time: (_ time: String) -> String
        let range: (TimePeriod) -> String
        let length: (TimePeriod) -> [String]
        let caption: String
        let empty: String

        /// - Parameters:
        ///   - from: what the knob at the start of a period sets, for VoiceOver ("An ab", with several "An ab, 2. …")
        ///   - time: a time (`HH:MM`) as VoiceOver reads it
        ///   - length: how long a period is, one or two lines
        ///   - caption: under the length ("Laufzeit")
        ///   - empty: in the middle of a day without periods
        public init(from: @escaping (Int) -> String, to: @escaping (Int) -> String, time: @escaping (String) -> String,
                    range: @escaping (TimePeriod) -> String, length: @escaping (TimePeriod) -> [String], caption: String, empty: String) {
            self.from = from
            self.to = to
            self.time = time
            self.range = range
            self.length = length
            self.caption = caption
            self.empty = empty
        }
    }

    @Binding var periods: [TimePeriod]
    @Binding var selected: Int
    let tone: (Int) -> HPTone
    let fromIcon: String
    let toIcon: String
    let words: Words
    let feel: (HomeSession.Feedback.Kind) -> Void

    @State private var drag: Drag?
    @GestureState private var touching = false
    /// 0…1: the arcs draw themselves once when the ring appears
    @State private var drawn = 0.0
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameters:
    ///   - periods: sorted, as `TimePeriods` keeps them
    ///   - selected: the index of the chosen period
    ///   - tone: the colour of a period, by its index
    ///   - feel: a haptic while dragging: each step a `tick`, a full hour a `tap`, the end of the way a `stop`
    public init(periods: Binding<[TimePeriod]>, selected: Binding<Int>, tone: @escaping (Int) -> HPTone, fromIcon: String, toIcon: String,
                words: Words, feel: @escaping (HomeSession.Feedback.Kind) -> Void) {
        _periods = periods
        _selected = selected
        self.tone = tone
        self.fromIcon = fromIcon
        self.toIcon = toIcon
        self.words = words
        self.feel = feel
    }

    public var body: some View {
        GeometryReader { geo in
            let k = min(geo.size.width, geo.size.height) / RingSize.box
            ZStack {
                Circle().stroke(.glas(.fill), lineWidth: RingSize.track * k)
                    .frame(width: 2 * RingSize.radius * k, height: 2 * RingSize.radius * k)
                    .accessibilityHidden(true)
                RingDial(k: k)
                // a period more or less: the arcs fade over instead of sliding into each other's place
                ZStack {
                    ForEach(periods.indices, id: \.self) { arc($0, k) }
                    if periods.indices.contains(selected) {
                        knob(.to, k)
                        knob(.from, k)
                    }
                }
                .id(periods.count)
                .transition(.opacity)
                middle(k)
            }
            .hpAnimation(HPMotion.smooth, value: periods.count)
            // only arcs and knobs take the finger; beside them the page scrolls
            .contentShape(RingTouch(periods: periods, selected: selected, k: k))
            .gesture(dragging(k), isEnabled: isEnabled)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: RingSize.box)
        .opacity(isEnabled ? 1 : 0.5)
        .onChange(of: touching) { _, now in if !now { drag = nil } }
        .onAppear {
            guard drawn == 0 else { return }
            if reduceMotion { drawn = 1 } else { withAnimation(HPMotion.smooth.delay(0.1)) { drawn = 1 } }
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: parts

    private func angles(_ p: TimePeriod) -> (from: Double, to: Double) {
        let from = PeriodRing.angle(minutes: Double(TimePeriods.minutes(p.from))), to = PeriodRing.angle(minutes: Double(TimePeriods.minutes(p.to)))
        return (from, from + (to - from) * drawn)
    }

    /// While a finger moves the ring it follows at once; a time from elsewhere (clock field, VoiceOver) runs there.
    private var follows: Animation? { drag == nil && !reduceMotion ? HPMotion.snappy : nil }

    private func arc(_ i: Int, _ k: CGFloat) -> some View {
        let a = angles(periods[i])
        return RingArc(from: a.from, to: a.to, radius: RingSize.radius * k)
            .stroke(tone(i).fill, style: StrokeStyle(lineWidth: RingSize.arc * k, lineCap: .round))
            .opacity(i == selected ? 1 : 0.4)
            .animation(follows, value: periods[i])
            .hpAnimation(HPMotion.snappy, value: selected)
            .accessibilityElement()
            .accessibilityLabel(words.range(periods[i]))
            .accessibilityAddTraits(i == selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { if isEnabled { selected = i } }
    }

    private func knob(_ edge: TimePeriods.Edge, _ k: CGFloat) -> some View {
        let p = periods[selected], a = angles(p)
        let angle = edge == .from ? a.from : a.to
        let held = drag.map { $0.index == selected && $0.holds(edge) } ?? false
        return HPIcon(edge == .from ? fromIcon : toIcon, size: 19 * k, strokeWidth: 2.2)
            .foregroundStyle(edge == .from ? tone(selected).ink : AnyShapeStyle(.glas(.label2)))
            .frame(width: RingSize.knob * k, height: RingSize.knob * k)
            .hpSymbolsFixed() // part of the drawing
            .background(.glas(.knob), in: Circle())
            // the knob is white in the dark too, so its symbol keeps the dark ink
            .environment(\.colorScheme, .light)
            .hpShadow(.knob)
            .scaleEffect(held ? 1.14 : 1)
            .hpAnimation(HPMotion.snappy, value: held)
            .hpPointer(.circle)
            // before the turning, so that VoiceOver's frame goes along with the knob
            .accessibilityElement()
            .accessibilityLabel(edge == .from ? words.from(selected) : words.to(selected))
            .accessibilityValue(words.time(edge == .from ? p.from : p.to))
            .accessibilityAdjustableAction { step(edge, $0 == .increment ? 1 : -1) }
            .accessibilityIdentifier("hp.ring.\(edge.rawValue)")
            // turned around the middle, so that it runs along the ring; the symbol stays upright
            .rotationEffect(.degrees(-angle))
            .offset(y: -RingSize.radius * k)
            .rotationEffect(.degrees(angle))
            .animation(follows, value: p)
    }

    @ViewBuilder
    private func middle(_ k: CGFloat) -> some View {
        VStack(spacing: 0) {
            if periods.indices.contains(selected) {
                let lines = words.length(periods[selected])
                ForEach(lines.indices, id: \.self) { i in
                    Text(lines[i]).hpText(.title2)
                        .monospacedDigit()
                        .hpCounting(lines[i])
                }
                Text(words.caption).hpText(.footnote).foregroundStyle(.glas(.label2))
            } else {
                Text(words.empty).hpText(.footnote).foregroundStyle(.glas(.label2))
                    .multilineTextAlignment(.center)
            }
        }
        .foregroundStyle(.glas(.label))
        .lineLimit(periods.isEmpty ? 4 : 1)
        .minimumScaleFactor(0.5)
        // the ring does not grow with the text; the fields below it do
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .frame(width: 104 * k)
        .accessibilityElement(children: .combine)
    }

    private func step(_ edge: TimePeriods.Edge, _ steps: Int) {
        guard isEnabled, periods.indices.contains(selected) else { return }
        let p = periods[selected]
        let next = TimePeriods.move(periods, selected, edge, to: Double(TimePeriods.minutes(edge == .from ? p.from : p.to) + steps * TimePeriods.step))
        if next != periods { periods = next }
    }

    // MARK: dragging

    private struct Drag {
        enum Part: Equatable {
            case edge(TimePeriods.Edge)
            /// started where both knobs lie: the direction decides
            case both
            /// started on the arc: it moves as a whole, or, without a move, it is chosen
            case whole
        }

        let index: Int
        var part: Part
        /// where the finger was last
        var angle: Double
        /// how far it has turned since the start, clockwise +
        var turned = 0.0
        /// the minutes the moved end had at the start
        var start: Int
        var moves = false
        var stopped = false

        func holds(_ edge: TimePeriods.Edge) -> Bool {
            switch part {
            case .edge(let e): e == edge
            case .both: true
            case .whole: moves
            }
        }
    }

    private func dragging(_ k: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($touching) { _, state, _ in state = true }
            .onChanged { v in
                if drag == nil { drag = begin(v.startLocation, k) }
                move(v.location, k)
            }
            .onEnded { _ in
                if let d = drag, d.part == .whole, !d.moves, d.index != selected, periods.indices.contains(d.index) {
                    selected = d.index
                    feel(.tick)
                }
                drag = nil
            }
    }

    private func angle(_ at: CGPoint, _ k: CGFloat) -> Double {
        let c = RingSize.box * k / 2
        return PeriodRing.angle(x: at.x, y: at.y, cx: c, cy: c)
    }

    private func begin(_ at: CGPoint, _ k: CGFloat) -> Drag? {
        let a = angle(at, k)
        if periods.indices.contains(selected) {
            let p = periods[selected]
            func distance(_ time: String) -> CGFloat {
                let q = RingSize.point(PeriodRing.angle(minutes: Double(TimePeriods.minutes(time))), k)
                return hypot(at.x - q.x, at.y - q.y) / k
            }
            let from = distance(p.from), to = distance(p.to)
            if from <= RingSize.knob / 2, to <= RingSize.knob / 2 { return Drag(index: selected, part: .both, angle: a, start: 0) }
            if min(from, to) <= RingSize.reach {
                let edge: TimePeriods.Edge = from <= to ? .from : .to
                return Drag(index: selected, part: .edge(edge), angle: a, start: TimePeriods.minutes(edge == .from ? p.from : p.to))
            }
        }
        // the round ends of an arc and the edge of the track count too
        guard let i = PeriodRing.period(periods, at: a, slack: 12) else { return nil }
        return Drag(index: i, part: .whole, angle: a, start: TimePeriods.minutes(periods[i].from))
    }

    private func move(_ at: CGPoint, _ k: CGFloat) {
        guard var d = drag, periods.indices.contains(d.index) else { return }
        let c = RingSize.box * k / 2
        // near the middle a small move would turn a lot
        guard hypot(at.x - c, at.y - c) > 30 * k else { return }
        let a = angle(at, k)
        d.turned += PeriodRing.turn(from: d.angle, to: a)
        d.angle = a
        defer { drag = d }
        // a tap changes nothing, also a time that does not lie on a step
        if !d.moves {
            guard abs(d.turned) >= PeriodRing.pickTurn else { return }
            d.moves = true
            if d.part == .both {
                let edge = PeriodRing.overlapEdge(periods, d.index, clockwise: d.turned > 0)
                d.part = .edge(edge)
                d.start = TimePeriods.minutes(edge == .from ? periods[d.index].from : periods[d.index].to)
            }
            if d.index != selected { selected = d.index }
        }

        let minutes = Double(d.start) + d.turned / 360 * 1440
        let before = periods[d.index]
        let next: [TimePeriod]
        let edge: TimePeriods.Edge
        let way: ClosedRange<Int>
        switch d.part {
        case .edge(let e):
            edge = e
            way = TimePeriods.edgeRange(periods, d.index, e)
            next = TimePeriods.move(periods, d.index, e, to: minutes)
        case .both, .whole:
            edge = .from
            let shift = TimePeriods.shiftRange(periods, d.index), now = TimePeriods.minutes(before.from)
            way = (now + shift.lowerBound)...(now + shift.upperBound)
            next = TimePeriods.shift(periods, d.index, from: minutes)
        }
        let beyond = TimePeriods.snap(minutes) < way.lowerBound || TimePeriods.snap(minutes) > way.upperBound
        if next != periods {
            periods = next
            let old = TimePeriods.minutes(edge == .from ? before.from : before.to)
            let new = TimePeriods.minutes(edge == .from ? next[d.index].from : next[d.index].to)
            if !beyond { feel(new % 60 == 0 || (max(old, new) - 1) / 60 > min(old, new) / 60 ? .tap : .tick) }
        }
        if beyond, !d.stopped { feel(.stop) }
        d.stopped = beyond
    }
}

/// The ring's measures at its full width (web `ScheduleRing`).
private enum RingSize {
    static let box: CGFloat = 290
    static let radius: CGFloat = 120
    static let track: CGFloat = 46
    static let arc: CGFloat = 38
    static let knob: CGFloat = 38
    /// how far from a knob's middle a finger still takes it
    static let reach: CGFloat = 26

    /// The point of an angle on the ring, in the ring's own box.
    static func point(_ angle: Double, _ k: CGFloat, radius: CGFloat = RingSize.radius) -> CGPoint {
        let a = angle * .pi / 180
        return CGPoint(x: (box / 2 + radius * sin(a)) * k, y: (box / 2 - radius * cos(a)) * k)
    }
}

/// A part of the circle, clockwise between two angles in degrees with 0 at the top.
private struct RingArc: Shape {
    var from: Double
    var to: Double
    let radius: CGFloat

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(from, to) }
        set { (from, to) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        Path { p in
            // `clockwise: false` runs clockwise on a screen, whose y axis points down
            p.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: radius, startAngle: .degrees(from - 90), endAngle: .degrees(to - 90), clockwise: false)
        }
    }
}

/// Where a finger moves the ring: its arcs and the knobs.
private struct RingTouch: Shape {
    let periods: [TimePeriod]
    let selected: Int
    let k: CGFloat

    func path(in rect: CGRect) -> Path {
        var all = Path()
        for (i, p) in periods.enumerated() {
            let from = PeriodRing.angle(minutes: Double(TimePeriods.minutes(p.from))), to = PeriodRing.angle(minutes: Double(TimePeriods.minutes(p.to)))
            let arc = RingArc(from: from, to: to, radius: RingSize.radius * k).path(in: rect)
            all = all.union(arc.strokedPath(StrokeStyle(lineWidth: RingSize.track * k, lineCap: .round)))
            guard i == selected else { continue }
            for a in [from, to] {
                let c = RingSize.point(a, k), r = RingSize.reach * k
                all = all.union(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)))
            }
        }
        return all
    }
}

/// The marks of the half hours inside the ring, longer at the full hours, the longest at 0, 6, 12 and 18 with their
/// number.
private struct RingDial: View {
    let k: CGFloat

    var body: some View {
        Canvas { context, _ in
            for i in 0..<48 {
                let angle = Double(i) * 7.5
                let (inner, width, opacity): (CGFloat, CGFloat, Double) = i % 12 == 0 ? (81, 2, 1) : i % 2 == 0 ? (85, 1, 0.8) : (87, 1, 0.5)
                var line = Path()
                line.move(to: RingSize.point(angle, k, radius: 91))
                line.addLine(to: RingSize.point(angle, k, radius: inner))
                var faded = context
                faded.opacity = opacity
                faded.stroke(line, with: .style(GlasStyle(.label3)), lineWidth: width)
            }
        }
        .frame(width: RingSize.box * k, height: RingSize.box * k)
        .overlay {
            ForEach([0, 6, 12, 18], id: \.self) { h in
                Text(verbatim: "\(h)").hpText(.footnote, weight: .semibold)
                    .foregroundStyle(.glas(.label2))
                    .dynamicTypeSize(...DynamicTypeSize.large)
                    .position(RingSize.point(Double(h) * 15, k, radius: 68))
            }
        }
        .accessibilityHidden(true)
    }
}
