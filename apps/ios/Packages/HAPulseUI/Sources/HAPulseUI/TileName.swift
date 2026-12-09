import SwiftUI
import HAPulseKit

extension EnvironmentValues {
    /// The app's language (`AppLocale` code) for hyphenation; set once at the root.
    @Entry public var hpLanguage: String = "en"
}

/// The name on a tile: two lines before it is cut, and a long word breaks at a syllable with a hyphen. SwiftUI's
/// `Text` breaks a word that is too long at any letter ("Luftfeuchtigkei|t"); it does honour soft hyphens, so the
/// places come from the system's hyphenation.
struct TileName: View {
    let name: String
    @Environment(\.hpLanguage) private var language

    init(_ name: String) { self.name = name }

    var body: some View {
        Text(Hyphenation.soft(name, language: language))
            .hpText(.subhead, weight: .semibold)
            .foregroundStyle(.glas(.label))
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(name) // without the invisible hyphens
    }
}
