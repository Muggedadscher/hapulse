import Testing
@testable import HAPulseKit

@Suite struct HyphenationTests {
    @Test func shortWordsStay() {
        #expect(Hyphenation.soft("Deckenlicht", language: "xx") == "Deckenlicht")
        #expect(Hyphenation.soft("Licht Küche", language: "de") == "Licht Küche")
        #expect(Hyphenation.soft("Schreibtisch-Steckdose", language: "de") == "Schreibtisch-Steckdose")
        #expect(Hyphenation.soft("", language: "de") == "")
    }

    #if canImport(Darwin)
    @Test func longWordsBreakAtSyllables() {
        #expect(Hyphenation.soft("Luftfeuchtigkeit", language: "de") == "Luft\u{AD}feuch\u{AD}tig\u{AD}keit")
        #expect(Hyphenation.soft("Büro Schreibtischlampe", language: "de") == "Büro Schreib\u{AD}tisch\u{AD}lampe"
                || Hyphenation.soft("Büro Schreibtischlampe", language: "de") == "Büro Schreib\u{AD}tischlampe")
        for word in ["Luftfeuchtigkeit", "Überwachungskamera", "🏠🏠🏠🏠🏠🏠🏠", "e\u{301}e\u{301}e\u{301}e\u{301}e\u{301}e\u{301}e\u{301}"] {
            #expect(Hyphenation.soft(word, language: "de").replacingOccurrences(of: "\u{AD}", with: "") == word)
        }
    }
    #endif
}
