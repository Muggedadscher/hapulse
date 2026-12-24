import Foundation

/// How a scene looks: its symbol by keywords in the name (German and English), its Glas colour by that symbol. A port of
/// core `sceneLook.ts` (golden cases `sceneLook.json`); the first rule that matches wins.
public enum SceneLook {
    private struct Rule {
        let icon: String
        /// anywhere in the name
        var has: [String] = []
        /// at the start of a word
        var starts: [String] = []
    }

    /// Replaced in the name first: a room says nothing about the scene, Christmas is no night, "Feierabend" no party.
    private static let noise = [("schlafzimmer", " "), ("bedroom", " "), ("arbeitszimmer", " "), ("weihnacht", " "), ("hello", " "),
                                ("feierabend", " abend ")]

    private static let rules = [
        Rule(icon: "coffee", has: ["coffee", "kaffee", "breakfast", "frühstück"]),
        Rule(icon: "tv", has: ["movie", "cinema", "kino", "film", "fernseh"], starts: ["tv"]),
        Rule(icon: "cooking-pot", has: ["kochen", "cooking", "abendessen", "mittagessen", "dinner"], starts: ["cook", "essen"]),
        Rule(icon: "log-out", has: ["abwesend", "verlassen", "leaving"], starts: ["away", "leave", "urlaub", "vacation"]),
        Rule(icon: "book-open", has: ["homeoffice", "study", "focus", "fokus", "lesen", "konzentr"], starts: ["read", "lern", "arbeit"]),
        Rule(icon: "house", has: ["heimkomm", "nachhause", "nach hause", "welcome", "willkommen"], starts: ["ankommen", "arriv", "zuhause", "home"]),
        Rule(icon: "users", has: ["besprechung", "meeting", "konferenz"]),
        Rule(icon: "party-popper", has: ["party", "music", "musik"], starts: ["feier"]),
        Rule(icon: "sun", has: ["morning", "sunrise", "wake", "aufwachen", "aufstehen", "morgen", "sonnenaufgang"], starts: ["hell", "bright", "tag"]),
        Rule(icon: "moon", has: ["night", "sleep", "schlaf", "nacht"], starts: ["bed", "bett"]),
        Rule(icon: "sunset", has: ["relax", "chill", "calm", "entspann", "gemütlich", "sunset", "sonnenuntergang", "abend"]),
        Rule(icon: "music-2", has: ["concert", "konzert", "audio", "sound"]),
    ]

    /// The lucide icon for a scene name (`sceneIconName`).
    public static func icon(_ name: String) -> String {
        var n = name.lowercased()
        for (word, by) in noise { n = n.replacingOccurrences(of: word, with: by) }
        let words = n.split { c in !c.unicodeScalars.contains { $0.properties.generalCategory.isLetter } }
        return rules.first { r in
            r.has.contains { n.contains($0) } || r.starts.contains { w in words.contains { $0.hasPrefix(w) } }
        }?.icon ?? "sparkles"
    }

    /// The Glas tone (`yellow`, `orange`, `teal`, `purple`, `indigo`, `blue`) of a scene at `index` in its list; the
    /// plain sparkles go by position, so that neighbours differ (`sceneTone`).
    public static func tone(_ name: String, index: Int) -> String {
        switch icon(name) {
        case "sun": "yellow"
        case "moon": "indigo"
        case "sunset", "coffee", "cooking-pot": "orange"
        case "tv", "party-popper": "purple"
        case "book-open", "users": "blue"
        case "music-2", "log-out", "house": "teal"
        default: ["yellow", "purple", "orange", "indigo"][((index % 4) + 4) % 4]
        }
    }

    /// The name a scene tile shows: the friendly name (else the object id) with `_` as spaces.
    public static func name(_ scene: HAEntity) -> String {
        (scene.friendlyName ?? String(scene.entityId.split(separator: ".", maxSplits: 1).last ?? "")).replacingOccurrences(of: "_", with: " ")
    }
}

private extension Unicode.GeneralCategory {
    /// `\p{L}`
    var isLetter: Bool {
        switch self {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: true
        default: false
        }
    }
}
