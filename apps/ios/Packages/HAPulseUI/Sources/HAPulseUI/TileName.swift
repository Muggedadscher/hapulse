import SwiftUI
import HAPulseKit

extension EnvironmentValues {
    /// The app's language (`AppLocale` code) for hyphenation; set once at the root.
    @Entry public var hpLanguage: String = "en"
}

/// The name on a tile: two lines, broken only between words, as Apple Home does; a word too long for the tile is set
/// a little smaller instead of being split ("Luftfeuchtigkeit", not "Luftfeuchtig-keit").
struct TileName: View {
    let name: String

    init(_ name: String) { self.name = name }

    var body: some View {
        HPWordText(name, style: .subhead, weight: .semibold, lineLimit: 2)
            .foregroundStyle(.glas(.label))
            .fixedSize(horizontal: false, vertical: true)
    }
}
