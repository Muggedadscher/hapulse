import SwiftUI
import HAPulseKit

// Symbols grow with large text (`SymbolGrowth` in HAPulseKit has the numbers). `HPIcon` does it by itself; a circle, tile or
// column around a symbol takes `hpSymbolFrame` instead of `frame`, an SF Symbol with a size of its own `hpSymbolFont`
// instead of `font(.system(size:))`. What must keep its size (bars, buttons over a video, drawings) gets `hpSymbolsFixed`.

extension EnvironmentValues {
    /// The factor of the circle a symbol stands in; nil = the symbol stands on its own.
    @Entry var hpSymbolFactor: CGFloat?
    /// Symbols and their circles keep the size they are drawn in.
    @Entry var hpSymbolsFixed = false
}

private struct SymbolFrame: ViewModifier {
    let width: CGFloat?
    let height: CGFloat?
    let alignment: Alignment
    // over a base of 100: a scaled 1 would be rounded to whole points
    @ScaledMetric(relativeTo: .body) private var unit: CGFloat = 100
    @Environment(\.hpSymbolsFixed) private var fixed

    func body(content: Content) -> some View {
        let side = max(width ?? 0, height ?? 0)
        let factor = fixed || side <= 0 ? 1 : CGFloat(SymbolGrowth.frame(Double(side), unit: Double(unit / 100))) / side
        content
            .environment(\.hpSymbolFactor, factor)
            .frame(width: width.map { $0 * factor }, height: height.map { $0 * factor }, alignment: alignment)
    }
}

private struct SymbolPart: ViewModifier {
    let side: CGFloat
    @Environment(\.hpSymbolFactor) private var factor
    @Environment(\.hpSymbolsFixed) private var fixed

    func body(content: Content) -> some View {
        let size = fixed ? side : side * (factor ?? 1)
        content.frame(width: size, height: size)
    }
}

private struct SymbolFont: ViewModifier {
    let size: CGFloat
    let weight: Font.Weight
    @ScaledMetric(relativeTo: .body) private var unit: CGFloat = 100
    @Environment(\.hpSymbolFactor) private var factor
    @Environment(\.hpSymbolsFixed) private var fixed

    func body(content: Content) -> some View {
        content.font(.system(size: HPSymbolSize.of(size, unit: unit, factor: factor, fixed: fixed), weight: weight))
    }
}

enum HPSymbolSize {
    static func of(_ size: CGFloat, unit: CGFloat, factor: CGFloat?, fixed: Bool) -> CGFloat {
        if fixed { return size }
        if let factor { return size * factor }
        return CGFloat(SymbolGrowth.icon(Double(size), unit: Double(unit / 100)))
    }
}

extension View {
    /// The circle, tile or column of a symbol: grows with large text and takes the symbol inside with it.
    public func hpSymbolFrame(_ side: CGFloat) -> some View {
        modifier(SymbolFrame(width: side, height: side, alignment: .center))
    }

    public func hpSymbolFrame(width: CGFloat, height: CGFloat? = nil, alignment: Alignment = .center) -> some View {
        modifier(SymbolFrame(width: width, height: height, alignment: alignment))
    }

    /// A drawn symbol inside an `hpSymbolFrame`: grows by the same factor as its circle.
    public func hpSymbolPart(_ side: CGFloat) -> some View {
        modifier(SymbolPart(side: side))
    }

    /// The size of an SF Symbol as drawn; grows with large text like `HPIcon`.
    public func hpSymbolFont(_ size: CGFloat, weight: Font.Weight = .regular) -> some View {
        modifier(SymbolFont(size: size, weight: weight))
    }

    /// Symbols in here keep their size: in a bar, over a video, in a drawing.
    public func hpSymbolsFixed(_ on: Bool = true) -> some View {
        environment(\.hpSymbolsFixed, on)
    }
}
