import SwiftUI
import HAPulseKit
import HAPulseUI

/// What one music page remembers while it is open: the speaker in its head, the search and the library's lists. What
/// plays comes from the session; every change goes through a `MusicCall`.
@MainActor
@Observable
final class MusicModel {
    /// The speaker the user brought into the head (`Music.Speaker.id`).
    var chosen: String?
    var favorites = false
    var query = ""

    /// The confirmation at the page's lower edge ("Als Nächstes auf Küche").
    struct Toast: Equatable, Identifiable {
        let id = UUID()
        let text: String
        let cover: String?
    }

    private(set) var toast: Toast?

    /// The queue of the player `queueOf`, with the titles after the one that plays.
    private(set) var queue: MusicAssistant.Queue?
    private(set) var upNext: [MusicAssistant.QueueItem] = []
    private(set) var queueOf: String?
    /// Counts what this page put into a queue: it is read again then.
    private(set) var queueChanges = 0
    /// Counts the pulls that ask for everything anew.
    private(set) var refreshes = 0

    enum Phase: Equatable { case loading, ready, failed }

    private(set) var shelves: [MusicAssistant.Kind: [MusicAssistant.Item]] = [:]
    private(set) var library: Phase = .loading
    private(set) var found: [MusicAssistant.Kind: [MusicAssistant.Item]] = [:]
    private(set) var foundFor = ""
    private(set) var search: Phase = .ready

    static let kinds = MusicAssistant.Kind.allCases
    /// Titles read ahead of the one that plays, for the tallest layout.
    static let ahead = 10
    /// A shelf's first entries; the rest stands behind "Alle".
    static let shelf = 20

    // MARK: speakers

    /// Brings a speaker into the head; it is also where the library plays from now on, on all of the user's devices.
    func choose(_ speaker: Music.Speaker, _ session: HomeSession) {
        chosen = speaker.id
        guard let player = speaker.assistant?.id, player != session.settings.libraryPlayerId else { return }
        session.updateUser(.init(libraryPlayerId: player))
    }

    /// One tap, one or more calls, one after the other; what fails shows its notice.
    func send(_ calls: [MusicCall], _ session: HomeSession, feel: Bool = true) {
        guard !calls.isEmpty else { return }
        if feel { session.feel(.tap) }
        Task { for call in calls { try? await session.music(call) } }
    }

    func send(_ call: MusicCall, _ session: HomeSession) { send([call], session) }

    /// The music goes on at another speaker, which comes into the head once Home Assistant has moved it.
    func move(from: Music.Speaker, to: Music.Speaker, _ session: HomeSession, _ l: Localizer) {
        guard let call = MusicCall.move(from, to: to) else { return }
        session.feel(.tap)
        let cover = MusicLook.picture(from)
        Task {
            guard (try? await session.music(call)) != nil else { return }
            choose(to, session)
            queueChanges += 1
            say(l.t("music.toast.play", ["player": .text(to.name)]), cover)
        }
    }

    func play(_ item: MusicAssistant.Item, _ how: MusicAssistant.Enqueue = .play, on target: Music.Speaker?, _ session: HomeSession, _ l: Localizer) {
        guard let target, let call = MusicCall.play(item, on: target, how) else { return }
        session.feel(.tap)
        Task {
            guard (try? await session.music(call)) != nil else { return }
            session.feel(.success)
            if how == .play || how == .replace { choose(target, session) }
            queueChanges += 1
            say(l.t("music.toast.\(how.rawValue)", ["player": .text(target.name)]), item.image)
        }
    }

    private func say(_ text: String, _ cover: String?) {
        let new = Toast(text: text, cover: cover)
        toast = new
        AccessibilityNotification.Announcement(text).post()
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            if toast?.id == new.id { toast = nil }
        }
    }

    func refresh() { refreshes += 1 }

    // MARK: queue

    /// Reads the queue of `player`; nil = it has none to show. A failure keeps what is shown for the same player.
    func readQueue(_ player: String?, _ session: HomeSession) async {
        guard let player else {
            (queue, upNext, queueOf) = (nil, [], nil)
            return
        }
        if queueOf != player { (queue, upNext, queueOf) = (nil, [], player) }
        guard let answer = try? await session.musicUpNext(player, count: Self.ahead), !Task.isCancelled, queueOf == player else {
            return
        }
        queue = answer.queue
        upNext = answer.titles
    }

    // MARK: library

    func readLibrary(_ info: MusicAssistant.Info?, _ session: HomeSession) async {
        guard let info else { return }
        if shelves.isEmpty { library = .loading }
        let favorites = favorites
        var lists: [MusicAssistant.Kind: [MusicAssistant.Item]] = [:]
        await withTaskGroup(of: (MusicAssistant.Kind, [MusicAssistant.Item]?).self) { group in
            for kind in Self.kinds {
                group.addTask { @MainActor in
                    (kind, try? await session.musicLibrary(info, kind, favorite: favorites, limit: Self.shelf).items)
                }
            }
            for await (kind, items) in group { lists[kind] = items }
        }
        guard !Task.isCancelled else { return }
        // one kind that fails (a provider that is offline) does not take the others away
        library = lists.isEmpty ? .failed : .ready
        shelves = lists
    }

    var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Searches once the typing rests.
    func readSearch(_ info: MusicAssistant.Info?, _ session: HomeSession) async {
        let name = trimmedQuery
        guard let info, !name.isEmpty else {
            (found, foundFor, search) = ([:], "", .ready)
            return
        }
        search = .loading
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        do {
            let answer = try await session.musicSearch(info, name)
            guard !Task.isCancelled else { return }
            (found, foundFor, search) = (answer, name, .ready)
        } catch {
            if !Task.isCancelled { (found, foundFor, search) = ([:], name, .failed) }
        }
    }
}

/// The session's speakers as the page shows them, worked out once per redraw.
@MainActor
struct MusicLook {
    /// all but the hidden ones
    let shown: [Music.Speaker]
    /// hidden ones too: groups and the library count them
    let all: [Music.Speaker]
    let head: Music.Speaker?
    /// where the library plays: the head's speaker when it is Music Assistant's
    let target: Music.Speaker?
    let rooms: [Room]
    let base: URL?

    init(_ session: HomeSession, chosen: String?, base: URL?) {
        let remembered = session.settings.libraryPlayerId
        all = session.musicSpeakers()
        shown = all.filter { !$0.hidden }
        head = Music.head(shown, chosen: chosen, remembered: remembered)
        target = head?.assistant?.available == true ? head : Music.target(all, remembered: remembered)
        rooms = session.rooms
        self.base = base
    }

    var zones: [Music.Zone] { Music.zones(shown, rooms: rooms) }
    /// the list "Player": all that answer but the one in the head
    var players: [Music.Speaker] { Music.ordered(shown.filter { $0.available && $0.id != head?.id }) }
    var unreachable: [Music.Speaker] { shown.filter { !$0.available } }

    func roomName(_ s: Music.Speaker) -> String? { room(s)?.name }
    func roomIcon(_ id: String) -> String {
        rooms.first { $0.id == id }.map { "lucide." + RoomLook.iconName(name: $0.name, icon: $0.icon) } ?? "lucide.speaker"
    }

    private func room(_ s: Music.Speaker) -> Room? { s.roomId.flatMap { id in rooms.first { $0.id == id } } }

    /// A television, else its room's symbol, else a speaker.
    func icon(_ s: Music.Speaker) -> String {
        if Self.isTelevision(s) { return "lucide.tv" }
        return s.roomId.map(roomIcon) ?? "lucide.speaker"
    }

    /// For the head's button, where the name stands beside it: what the device is, not where.
    static func deviceIcon(_ s: Music.Speaker) -> String { isTelevision(s) ? "lucide.tv" : "lucide.speaker" }

    private static func isTelevision(_ s: Music.Speaker) -> Bool {
        s.isTV || s.members.contains { $0.entity.attributes["device_class"]?.string == "tv" }
    }

    /// The cover while something plays or pauses; the television's sound has none.
    static func picture(_ s: Music.Speaker) -> String? {
        guard s.isPlaying || s.isPaused || s.lead.entity.state == "buffering", !s.isTV else { return nil }
        return s.lead.entity.attributes["entity_picture"]?.string.flatMap { $0.isEmpty ? nil : $0 }
    }
}
