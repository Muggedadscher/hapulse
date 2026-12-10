import Foundation

/// Soft hyphens for long words, from the system's hyphenation of the language. Words that fit a tile's line anyway
/// stay untouched, and so does everything on a platform without the function. (iOS 27.2 fills the line as far as it
/// can, also up to a short last syllable: "Nachttischlam-pe".)
public enum Hyphenation {
    /// Shorter words never get one.
    static let minWord = 11

    public static func soft(_ text: String, language: String) -> String {
        #if canImport(Darwin)
        let words = text.split(separator: " ", omittingEmptySubsequences: false)
        guard words.contains(where: { $0.utf16.count >= minWord }) else { return text }
        let locale = Locale(identifier: language) as CFLocale
        guard CFStringIsHyphenationAvailableForLocale(locale) else { return text }
        return words.map { word in
            let count = word.utf16.count
            // a word with its own hyphen breaks there
            guard count >= minWord, !word.contains("-"), !word.contains("\u{AD}") else { return String(word) }
            let source = String(word) as CFString, out = NSMutableString(string: String(word))
            var at = count
            while at > 0 {
                let cut = CFStringGetHyphenationLocationBeforeIndex(source, at, CFRange(location: 0, length: count), 0, locale, nil)
                guard cut != kCFNotFound, cut > 0, cut < at else { break }
                out.insert("\u{AD}", at: cut)
                at = cut
            }
            return out as String
        }.joined(separator: " ")
        #else
        return text
        #endif
    }
}
