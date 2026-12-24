import Foundation

/// What the music page and the window "Media" show and say, apart from their looks.
extension Music {
    /// The web's cards (`SectionId` in `pages/Music.tsx`), in the page's order.
    public enum Section: String, CaseIterable, Sendable {
        case nowPlaying = "now_playing", zones, otherPlayers = "other_players", queue, library
    }

    /// The cards that are not hidden in the settings, on the phone also those hidden there only; all of them while editing.
    public static func sections(hidden: [String], mobileHidden: [String], compact: Bool, editing: Bool = false) -> Set<Section> {
        editing ? Set(Section.allCases) : Set(Section.allCases.filter { !hidden.contains($0.rawValue) && !(compact && mobileHidden.contains($0.rawValue)) })
    }

    // MARK: words

    static func joined(_ parts: [String?]) -> String { parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ") }

    /// The state in one word ("Bereit"); what plays only says so when it has no title.
    public static func state(_ s: Speaker, _ l: Localizer) -> String {
        switch s.lead.entity.state {
        case "playing": s.isTV ? "TV" : l.t("music.state.playing")
        case "paused": l.t("music.state.paused")
        case "buffering": l.t("music.state.loading")
        case "off", "standby": l.t("music.state.off")
        case "unavailable": l.t("music.state.unreachable")
        default: l.t("music.state.ready")
        }
    }

    /// The line under a speaker's name: what plays ("Champagne Poetry · Drake", "TV"), else its state, paused with the
    /// title. A speaker without a room says so, so that two of one name can be told apart.
    public static func line(_ s: Speaker, _ l: Localizer) -> String {
        let what: String
        if s.isPlaying, !s.isTV, let title = s.title {
            what = joined([title, s.artist])
        } else if s.isPaused, !s.isTV {
            what = joined([state(s, l), s.title, s.artist])
        } else {
            what = state(s, l)
        }
        return joined([s.roomId == nil ? l.t("music.noRoom") : nil, what])
    }

    /// The line under a room's name: the title, how many play when they play different things, else the state of the
    /// speaker that comes first.
    public static func line(_ z: Zone, _ l: Localizer) -> String {
        guard let first = z.speakers.first else { return "" }
        guard !z.playing.isEmpty else { return state(first, l) }
        if let title = z.title, !z.playing.contains(where: \.isTV) { return title }
        return z.playing.count == 1 ? state(first, l) : l.t("music.zones.playingCount", ["count": .number(Double(z.playing.count))])
    }

    // MARK: the window behind the overview's chip

    /// In use, as the web's `MediaModal` counts: also paused, loading or switched on.
    public static func isActive(_ s: Speaker) -> Bool { ["playing", "paused", "buffering", "on"].contains(s.lead.entity.state) }

    // MARK: the head's colours

    /// How strongly the blurred cover may shine through the head's card, so that its text stays readable on every
    /// cover: at most the design's strength (34 % light, 50 % dark), less on covers that are very dark in light mode or
    /// very light in dark mode. `darkest`, `lightest`: the extremes of the blurred cover, 0…1.
    public static func backdropOpacity(darkest: Double, lightest: Double, dark: Bool) -> Double {
        // the card's grey, and the grey it may reach at most: secondary text keeps 4.5:1 there
        let (card, limit, full) = dark ? (0.11, 0.33, 0.5) : (1.0, 0.75, 0.34)
        let far = dark ? lightest : darkest
        let distance = abs(far - card)
        guard distance.isFinite, distance > 0, dark ? far > card : far < card else { return full }
        return min(full, abs(limit - card) / distance)
    }
}
