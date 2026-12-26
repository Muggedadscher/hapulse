import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// A name or title that breaks only between words. SwiftUI's `Text` breaks a word that is wider than the line at any
/// letter ("Luftfeuchtigkei|t", "Energi|e"); Apple's own apps never do. Here the longest word decides: it is measured
/// at the full size, then at 90 % and 80 %, and the text takes the first size at which that word fits the width.
/// Only if it does not fit even at 80 % does the text fall back to the system's break. Where names of any length stand
/// at the largest text sizes, `smallest` lets it go on to 65 % and 50 %.
///
/// Every tile has one, the overview over a hundred: the longest word of a longer name is measured once and remembered
/// (`WordWidth`), not laid out as a hidden text beside each size; a name of one word needs no second measure at all.
public struct HPWordText: View {
    let text: String
    let style: HPText
    let weight: Font.Weight?
    let lineLimit: Int
    let smallest: CGFloat

    public init(_ text: String, style: HPText, weight: Font.Weight? = nil, lineLimit: Int = 2, smallest: CGFloat = 0.8) {
        self.text = text
        self.style = style
        self.weight = weight
        self.lineLimit = lineLimit
        self.smallest = smallest
    }

    public var body: some View {
        let word = Self.longestWord(text)
        ViewThatFits(in: .horizontal) {
            candidate(word, scale: 1)
            candidate(word, scale: 0.9)
            candidate(word, scale: 0.8)
            if smallest < 0.8 { candidate(word, scale: max(0.65, smallest)) }
            if smallest < 0.65 { candidate(word, scale: max(0.5, smallest)) }
        }
    }

    private func candidate(_ word: String, scale: CGFloat) -> some View {
        WordCandidate(text: text, word: word, style: style, weight: weight, lineLimit: lineLimit, scale: scale)
    }

    /// The word that needs the most room; names are short, so its letter count stands in for its width.
    static func longestWord(_ text: String) -> String {
        let words: [Substring] = text.split(whereSeparator: { (c: Character) in c.isWhitespace })
        return words.max(by: { $0.count < $1.count }).map(String.init) ?? text
    }
}

/// The text in one size.
private struct WordCandidate: View {
    let text: String
    let word: String
    let style: HPText
    let weight: Font.Weight?
    let lineLimit: Int
    let scale: CGFloat
    @ScaledMetric private var size: CGFloat
    @Environment(\.legibilityWeight) private var legibility

    init(text: String, word: String, style: HPText, weight: Font.Weight?, lineLimit: Int, scale: CGFloat) {
        self.text = text
        self.word = word
        self.style = style
        self.weight = weight
        self.lineLimit = lineLimit
        self.scale = scale
        _size = ScaledMetric(wrappedValue: style.spec.size, relativeTo: style.relativeTo)
    }

    var body: some View {
        WordFloor(word: word == text ? nil : WordWidth.of(word, size: size * scale, weight: weight ?? style.spec.weight,
                                                          tracking: style.spec.tracking, bold: legibility == .bold)) {
            Text(verbatim: text)
                .modifier(HPTextModifier(style, weight: weight, scale: scale))
                .lineLimit(lineLimit)
        }
    }
}

/// Asked for its ideal width it answers with the longest word's, which is the narrowest width at which no word must
/// break; given a width it lays the text out in it. So `ViewThatFits` takes the first size whose longest word fits.
///
/// Its answers must agree with each other: a container that hugs the text proposes the very width it was given as an answer
/// again, rounded to the screen's pixels. Where that is a hair less, `ViewThatFits` went one size smaller although there is
/// room. So the ideal width it names is `slack` less than what it needs, and a proposal that near counts as enough: the text
/// is then laid out in its full width, which stands over by less than half a point.
private struct WordFloor: Layout {
    /// The longest word of several; nil: the text is one word, then its own ideal size is the exact measure.
    let word: CGSize?

    private static let slack: CGFloat = 0.5

    /// The width the text gets for a proposed one.
    private static func room(_ width: CGFloat, for need: CGFloat) -> CGFloat {
        width >= need - slack ? max(width, need) : width
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let text = subviews.first else { return .zero }
        let need = word ?? text.sizeThatFits(.unspecified)
        guard let width = proposal.width else { return CGSize(width: max(0, need.width - Self.slack), height: need.height) }
        let room = Self.room(width, for: need.width)
        if word == nil, room >= need.width { return need }
        let size = text.sizeThatFits(ProposedViewSize(width: room, height: proposal.height))
        return word == nil ? size : CGSize(width: max(size.width, min(need.width, room)), height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let text = subviews.first else { return }
        // the size it was measured with, so the text is not laid out a second time
        let need = word ?? text.sizeThatFits(.unspecified)
        let room = Self.room(proposal.width ?? bounds.width, for: need.width)
        text.place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: room, height: proposal.height))
    }
}

/// How wide a word is on one line in the system font, each measured once.
@MainActor
private enum WordWidth {
    struct Key: Hashable {
        let word: String
        let size: CGFloat
        let weight: Font.Weight
        let tracking: CGFloat
        let bold: Bool
    }

    private static var known: [Key: CGSize] = [:]

    static func of(_ word: String, size: CGFloat, weight: Font.Weight, tracking: CGFloat, bold: Bool) -> CGSize {
        let key = Key(word: word, size: size, weight: weight, tracking: tracking, bold: bold)
        if let size = known[key] { return size }
        // names change rarely, the text size too; only so it can never grow without end
        if known.count > 4000 { known = [:] }
        let measured = measure(key)
        known[key] = measured
        return measured
    }

    private static func measure(_ k: Key) -> CGSize {
        #if canImport(UIKit)
        // "Bold Text" in the system settings: SwiftUI draws the next weights up
        let font = UIFont.monospacedDigitSystemFont(ofSize: k.size, weight: k.bold ? .heavy : uiWeight(k.weight))
        let size = (k.word as NSString).size(withAttributes: [.font: font, .kern: k.tracking])
        // a hair more than measured: a word taken for fitting that does not would break in its middle; in half points, which
        // containers add and subtract without a rounding error
        return CGSize(width: ((size.width + 0.25) * 2).rounded(.up) / 2, height: size.height.rounded(.up))
        #else
        return CGSize(width: CGFloat(k.word.count) * k.size * 0.6, height: k.size * 1.2)
        #endif
    }

    #if canImport(UIKit)
    private static func uiWeight(_ w: Font.Weight) -> UIFont.Weight {
        switch w {
        case .ultraLight: .ultraLight
        case .thin: .thin
        case .light: .light
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        case .heavy: .heavy
        case .black: .black
        default: .regular
        }
    }
    #endif
}
