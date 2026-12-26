import SwiftUI
import HAPulseKit

// The pictures of the weather window. Each stands beside the same facts in words, so VoiceOver reads the words and skips
// the drawing. They draw themselves once when they appear; with "Reduce Motion" and in a screenshot scene they are
// simply there.

/// Grows from 0 to 1 once, when the drawing appears.
private struct DrawIn<Content: View>: View {
    var duration = 0.9
    var delay = 0.0
    @ViewBuilder let content: (Double) -> Content
    @State private var drawn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hpScene) private var scene

    var body: some View {
        content(drawn || reduceMotion || scene ? 1 : 0)
            .onAppear {
                guard !drawn, !reduceMotion, !scene else { return drawn = true }
                withAnimation(.easeOut(duration: duration).delay(delay)) { drawn = true }
            }
    }
}

private func color(_ key: GlasColor, _ scheme: ColorScheme) -> Color { Color(key.value(dark: scheme == .dark)) }

// MARK: - Hours

/// One hour of the forecast.
public struct HPWeatherHour: Identifiable, Equatable, Sendable {
    public let id: Date
    let time: String
    let icon: String
    let amount: String?
    let temperature: Double
    let text: String
    let spoken: String

    /// - Parameters:
    ///   - time: "Jetzt", "21"
    ///   - amount: what falls, "0,2 mm"; nil = dry
    ///   - text: the temperature in words, "8°"
    ///   - spoken: what VoiceOver reads for the whole column
    public init(id: Date, time: String, icon: String, amount: String?, temperature: Double, text: String, spoken: String) {
        self.id = id
        self.time = time
        self.icon = icon
        self.amount = amount
        self.temperature = temperature
        self.text = text
        self.spoken = spoken
    }
}

/// The hours side by side, scrolling sideways: time, sky, amount, the temperature as one curve through all of them
/// (a dot marks the running hour) and in figures below.
public struct HPWeatherHours: View {
    let hours: [HPWeatherHour]
    @ScaledMetric(relativeTo: .subheadline) private var column: CGFloat = 52
    @ScaledMetric(relativeTo: .caption2) private var amountHeight: CGFloat = 16

    public init(_ hours: [HPWeatherHour]) { self.hours = hours }

    public var body: some View {
        ScrollView(.horizontal) {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(hours) { h in
                        VStack(spacing: 0) {
                            Text(h.time).hpText(.footnote, weight: h.id == hours.first?.id ? .semibold : nil)
                                .foregroundStyle(.glas(.label2)).lineLimit(1).minimumScaleFactor(0.7)
                            HPIcon(h.icon, size: 22, strokeWidth: 1.9)
                                .foregroundStyle(.glas(h.amount == nil ? .label2 : .blueInk))
                                .padding(.top, 8)
                            Text(h.amount ?? "").hpText(.caption2).foregroundStyle(.glas(.blueInk))
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .frame(height: amountHeight)
                        }
                        .frame(width: column)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(h.spoken)
                    }
                }
                curve.frame(width: column * CGFloat(hours.count), height: 46).accessibilityHidden(true)
                HStack(spacing: 0) {
                    ForEach(hours) { h in
                        Text(h.text).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label)).lineLimit(1).frame(width: column)
                    }
                }
                .accessibilityHidden(true)
            }
            .padding(.horizontal, 6)
        }
        .scrollIndicators(.hidden)
    }

    private var curve: some View {
        let line = Curve(values: hours.map(\.temperature))
        return DrawIn(duration: 1.1) { p in
            ZStack {
                line.trim(from: 0, to: p).stroke(.glas(.orange), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                GeometryReader { geo in
                    if let first = line.points(in: geo.size).first {
                        Circle().fill(.glas(.orange)).frame(width: 9, height: 9)
                            .overlay { Circle().stroke(.glas(.card), lineWidth: 2) }
                            .position(first)
                    }
                }
            }
        }
    }

    /// A soft line through the middle of each column, between 8 and 40 of the 46 points.
    private struct Curve: Shape {
        let values: [Double]

        func points(in size: CGSize) -> [CGPoint] {
            guard let lo = values.min(), let hi = values.max() else { return [] }
            let w = size.width / CGFloat(values.count)
            // at least three degrees high, so that half a degree does not look like a mountain
            let span = max(hi - lo, 3), top = (hi + lo + span) / 2
            return values.enumerated().map { i, v in
                CGPoint(x: (CGFloat(i) + 0.5) * w, y: 7 + (top - v) / span * (size.height - 14))
            }
        }

        func path(in rect: CGRect) -> Path {
            let p = points(in: rect.size)
            return Path { path in
                guard let first = p.first else { return }
                path.move(to: first)
                for (a, b) in zip(p, p.dropFirst()) {
                    let mid = (a.x + b.x) / 2
                    path.addCurve(to: b, control1: CGPoint(x: mid, y: a.y), control2: CGPoint(x: mid, y: b.y))
                }
            }
        }
    }
}

// MARK: - Days

/// A day's lowest to highest temperature on the span of all days, cool to warm; the dot is the temperature now.
public struct HPTemperatureBar: View {
    let from: Double
    let to: Double
    let now: Double?
    let delay: Double
    @Environment(\.colorScheme) private var scheme

    /// Places on the bar, 0…1. `delay`: seconds until it grows, for one after the other.
    public init(from: Double, to: Double, now: Double? = nil, delay: Double = 0) {
        self.from = from
        self.to = to
        self.now = now
        self.delay = delay
    }

    public var body: some View {
        DrawIn(duration: 0.5, delay: delay) { p in
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(.glas(.fill))
                    Capsule()
                        .fill(LinearGradient(colors: [color(.teal, scheme), color(.yellow, scheme)], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(6, w * (to - from) * p))
                        .offset(x: min(w * from, w - 6))
                    if let now {
                        Circle().fill(.glas(.label)).frame(width: 10, height: 10)
                            .overlay { Circle().stroke(.glas(.card), lineWidth: 2) }
                            .offset(x: w * now - 5)
                    }
                }
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}

// MARK: - Sun

/// The sun's way over the day: a wave, yellow while it is above the horizon, with the sun where it stands now.
public struct HPSunArc: View {
    let rise: Double
    let set: Double
    let now: Double

    /// Shares of the day, 0 = midnight … 1.
    public init(rise: Double, set: Double, now: Double) {
        self.rise = rise
        self.set = set
        self.now = now
    }

    public var body: some View {
        let wave = Wave(noon: (rise + set) / 2)
        DrawIn(duration: 1.2) { p in
            GeometryReader { geo in
                let size = geo.size
                let horizon = wave.point(rise, size).y
                let up = now >= rise && now <= set
                let sun = up ? rise + (now - rise) * p : now
                ZStack(alignment: .topLeading) {
                    wave.stroke(.glas(.fill2), lineWidth: 3)
                    wave.stroke(.glas(.yellow), lineWidth: 3)
                        .mask(alignment: .top) { Rectangle().frame(height: horizon) }
                    Rectangle().fill(.glas(.sep)).frame(height: 1).offset(y: horizon - 0.5)
                    Dot(at: sun, wave: wave).fill(.glas(up ? .yellow : .label3))
                        .background { if up { Dot(at: sun, wave: wave, radius: 13).fill(.glas(.yellow)).opacity(0.25) } }
                        .overlay { Dot(at: sun, wave: wave, radius: 8).stroke(.glas(.card), lineWidth: 2) }
                }
            }
        }
        .frame(height: 104)
        .accessibilityHidden(true)
    }

    private struct Wave: Shape {
        let noon: Double

        func point(_ t: Double, _ size: CGSize) -> CGPoint {
            CGPoint(x: t * size.width, y: size.height / 2 - (size.height / 2 - 10) * cos((t - noon) * 2 * .pi))
        }

        func path(in rect: CGRect) -> Path {
            Path { p in
                p.move(to: point(0, rect.size))
                for i in 1...96 { p.addLine(to: point(Double(i) / 96, rect.size)) }
            }
        }
    }

    /// Runs along the wave, not straight through it.
    private struct Dot: Shape {
        var at: Double
        let wave: Wave
        var radius: CGFloat = 7
        var animatableData: Double {
            get { at }
            set { at = newValue }
        }

        func path(in rect: CGRect) -> Path {
            let c = wave.point(at, rect.size)
            return Path(ellipseIn: CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2))
        }
    }
}

// MARK: - Wind

/// A compass with an arrow the way the wind blows, 66 wide.
public struct HPCompass: View {
    let bearing: Double
    let letters: [String]

    /// - Parameters:
    ///   - bearing: where the wind comes from, in degrees
    ///   - letters: north, east, south, west
    public init(bearing: Double, letters: [String]) {
        self.bearing = bearing
        self.letters = letters
    }

    public var body: some View {
        DrawIn(duration: 0.8) { p in
            ZStack {
                Circle().strokeBorder(.glas(.fill2), lineWidth: 3)
                ForEach(Array(letters.prefix(4).enumerated()), id: \.offset) { i, letter in
                    let a = Double(i) * .pi / 2
                    // fixed: the letters belong to the drawing, the direction stands beside it in words
                    Text(letter).font(.system(size: 10, weight: .semibold)).foregroundStyle(.glas(.label2))
                        .offset(x: sin(a) * 20, y: -cos(a) * 20)
                }
                Arrow().fill(.glas(.blueInk))
                    .rotationEffect(.degrees((bearing + 180) * p))
            }
        }
        .frame(width: 66, height: 66)
        .accessibilityHidden(true)
    }

    /// Head and tail at the rim, open in the middle where the letters stand.
    private struct Arrow: Shape {
        func path(in r: CGRect) -> Path {
            Path { p in
                p.move(to: CGPoint(x: r.midX, y: r.minY + 7))
                p.addLine(to: CGPoint(x: r.midX - 4.5, y: r.minY + 17))
                p.addLine(to: CGPoint(x: r.midX + 4.5, y: r.minY + 17))
                p.closeSubpath()
                p.addRect(CGRect(x: r.midX - 1.25, y: r.minY + 16, width: 2.5, height: 11))
                p.addRoundedRect(in: CGRect(x: r.midX - 1.25, y: r.maxY - 26, width: 2.5, height: 18), cornerSize: CGSize(width: 1.25, height: 1.25))
            }
        }
    }
}

// MARK: - UV

/// The UV index on its scale from green to purple, 0…11 and more.
public struct HPUVScale: View {
    let index: Double
    @Environment(\.colorScheme) private var scheme

    public init(_ index: Double) { self.index = index }

    public var body: some View {
        DrawIn(duration: 0.7) { p in
            GeometryReader { geo in
                Capsule()
                    .fill(LinearGradient(colors: [GlasColor.green, .yellow, .orange, .red, .purple].map { color($0, scheme) },
                                         startPoint: .leading, endPoint: .trailing))
                    .overlay(alignment: .leading) {
                        Circle().fill(.glas(.knob)).frame(width: 12, height: 12)
                            .overlay { Circle().stroke(.glas(.glyphDark), lineWidth: 2) }
                            .offset(x: (geo.size.width - 12) * min(1, max(0, index / 11)) * p)
                    }
            }
        }
        .frame(height: 6)
        .accessibilityHidden(true)
    }
}
