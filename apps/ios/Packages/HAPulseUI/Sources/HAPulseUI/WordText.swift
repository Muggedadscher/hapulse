import SwiftUI

/// A name or title that breaks only between words. SwiftUI's `Text` breaks a word that is wider than the line at any
/// letter ("Luftfeuchtigkei|t", "Energi|e"); Apple's own apps never do. Here the longest word decides: it is measured
/// at the full size, then at 90 % and 80 %, and the text takes the first size at which that word fits the width.
/// Only if it does not fit even at 80 % does the text fall back to the system's break. Where names of any length stand
/// at the largest text sizes, `smallest` lets it go on to 65 % and 50 %.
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
            // with the default these repeat the 80 %
            candidate(word, scale: max(0.65, smallest))
            candidate(word, scale: max(0.5, smallest))
        }
    }

    private func candidate(_ word: String, scale: CGFloat) -> some View {
        WordFloor {
            Text(verbatim: word)
                .modifier(HPTextModifier(style, weight: weight, scale: scale))
                .lineLimit(1)
                .fixedSize()
                .hidden()
            Text(verbatim: text)
                .modifier(HPTextModifier(style, weight: weight, scale: scale))
                .lineLimit(lineLimit)
        }
    }

    /// The word that needs the most room; names are short, so its letter count stands in for its width.
    static func longestWord(_ text: String) -> String {
        let words: [Substring] = text.split(whereSeparator: { (c: Character) in c.isWhitespace })
        return words.max(by: { $0.count < $1.count }).map(String.init) ?? text
    }
}

/// Two children: a hidden probe (the longest word on one line) and the text. Asked for its ideal width it answers with
/// the probe's, which is the narrowest width at which no word must break; given a width it lays the text out in it.
/// So `ViewThatFits` takes the first size whose longest word fits.
private struct WordFloor: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        guard let width = proposal.width else { return subviews[0].sizeThatFits(.unspecified) }
        return subviews[1].sizeThatFits(ProposedViewSize(width: width, height: proposal.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        subviews[0].place(at: bounds.origin, anchor: .topLeading, proposal: .zero)
        subviews[1].place(at: bounds.origin, anchor: .topLeading,
                          proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}
