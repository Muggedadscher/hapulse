import Foundation

/// Soft hyphens for long words, from the system's hyphenation of the language. Words that fit a tile's line anyway
/// stay untouched, and so does everything on a platform without the function.
public enum Hyphenation {
    /// Shorter words never get one.
    static let minWord = 11
    /// Letters that stay together at a word's start and end ("Schreibtischlam-pe" reads badly).
    static let minPart = 4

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
            var at = count - minPart + 1
            while at > minPart {
                let cut = CFStringGetHyphenationLocationBeforeIndex(source, at, CFRange(location: 0, length: count), 0, locale, nil)
                guard cut != kCFNotFound, cut >= minPart, cut < at else { break }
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
