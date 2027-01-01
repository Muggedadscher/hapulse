import Accessibility
import SwiftUI
import HAPulseKit
import HAPulseUI

/// What one music page remembers while it is open: the speaker in its head, the search and the library's lists. What
/// plays comes from the session; every change goes through a `MusicCall`.
@MainActor
@Observable
final class MusicModel {
    /// The speaker the user brought into the head (`Music.Speaker.id`).
    private(set) var chosen: String?
    /// The speaker in the head since the user used something there. Without it the head would go on to the next speaker
    /// that plays after a tap on pause, and the next tap would hit that one.
    private(set) var held: String?
    /// Counts choices and plays: an answer that comes late does not undo what was chosen after it.
    @ObservationIgnored private var choices = 0
    /// The latest change of volume or mute per player: what an older one still had to send is dropped.
    @ObservationIgnored private var latest: [String: Int] = [:]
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
    /// Its first answer is there, or has failed.
    private var queueRead = false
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
        choices += 1
        chosen = speaker.id
        held = speaker.id
        guard let player = speaker.assistant?.id, player != session.settings.libraryPlayerId else { return }
        session.updateUser(.init(libraryPlayerId: player))
    }

    /// Keeps `speaker` in the head. Only for this page: where the library plays stays as it was.
    func hold(_ speaker: Music.Speaker) { held = speaker.id }

    /// One tap, one or more calls: every player for itself, its calls one after the other up to the first that fails
    /// (that shows its notice).
    func send(_ calls: [MusicCall], _ session: HomeSession, feel: Bool = true) {
        guard !calls.isEmpty else { return }
        if feel { session.feel(.tap) }
        for row in MusicCall.rows(calls) {
            let id = row[0].entityId, sound = row[0].isSound
            let turn = (latest[id] ?? 0) + 1
            if sound { latest[id] = turn }
            Task {
                for call in row {
                    guard !sound || latest[id] == turn, (try? await session.music(call)) != nil else { return }
                }
            }
        }
    }

    func send(_ call: MusicCall, _ session: HomeSession) { send([call], session) }

    /// The music goes on at another speaker, which comes into the head once Home Assistant has moved it.
    func move(from: Music.Speaker, to: Music.Speaker, _ session: HomeSession, _ l: Localizer) {
        guard let call = MusicCall.move(from, to: to) else { return }
        session.feel(.tap)
        let cover = MusicLook.picture(from), plays = from.isPlaying
        choices += 1
        let mine = choices
        Task {
            guard (try? await session.music(call)) != nil else { return }
            if mine == choices { choose(to, session) }
            queueChanges += 1
            if plays { say(l.t("music.toast.play", ["player": .text(to.name)]), cover) }
        }
    }

    func play(_ item: MusicAssistant.Item, _ how: MusicAssistant.Enqueue = .play, on target: Music.Speaker?, _ session: HomeSession, _ l: Localizer) {
        guard let target, let call = MusicCall.play(item, on: target, how) else { return }
        session.feel(.tap)
        let starts = how == .play || how == .replace
        if starts { choices += 1 }
        let mine = choices
        Task {
            guard (try? await session.music(call)) != nil else { return }
            session.feel(.success)
            if starts, mine == choices { choose(target, session) }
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

    /// The window has changed the queue: page and window read it again.
    func queueChanged() { queueChanges += 1 }

    /// Reads the queue of `player`; nil = it has none to show. A failure keeps what is shown for the same player.
    func readQueue(_ player: String?, _ session: HomeSession) async {
        guard let player else {
            (queue, upNext, queueOf, queueRead) = (nil, [], nil, false)
            return
        }
        if queueOf != player { (queue, upNext, queueOf, queueRead) = (nil, [], player, false) }
        do {
            let answer = try await session.musicUpNext(player, count: Self.ahead)
            guard !Task.isCancelled, queueOf == player else { return }
            session.musicAhead[player] = answer?.titles.count ?? 0
            if let answer { (queue, upNext) = (answer.queue, answer.titles) }
            queueRead = true
        } catch {
            if !Task.isCancelled, queueOf == player { queueRead = true }
        }
    }

    /// Places for the titles of `player` while its queue is on the way: as many as the last time.
    func titlesToCome(_ player: String?, _ session: HomeSession) -> Int {
        guard let player, queueOf != player || !queueRead else { return 0 }
        return session.musicAhead[player] ?? Self.ahead
    }

    // MARK: library

    func readLibrary(_ info: MusicAssistant.Info?, _ session: HomeSession) async {
        guard let info else { return }
        if shelves.isEmpty { library = .loading }
        let favorites = favorites
        // all kinds at once, as tasks of their own: Xcode 27.2 does not take a task group on the main actor (189fad7)
        let reads = Self.kinds.map { kind in
            (kind, Task { @MainActor in try? await session.musicLibrary(info, kind, favorite: favorites, limit: Self.shelf).items })
        }
        var lists: [MusicAssistant.Kind: [MusicAssistant.Item]] = [:]
        for (kind, read) in reads { lists[kind] = await read.value }
        guard !Task.isCancelled else { return }
        // one kind that fails (a provider that is offline) does not take the others away
        library = lists.isEmpty ? .failed : .ready
        shelves = lists
        if !favorites { session.musicShelves = lists }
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
    /// Where the library plays: the speaker the user chose, else the one used last. Never one that is in the head only
    /// because it plays: a tap on an album would end what someone else is listening to.
    let target: Music.Speaker?
    let rooms: [Room]
    let base: URL?

    init(_ session: HomeSession, _ model: MusicModel, base: URL?) {
        let remembered = session.settings.libraryPlayerId
        all = session.musicSpeakers()
        shown = all.filter { !$0.hidden }
        head = Music.head(shown, chosen: model.held, remembered: remembered)
        let own = shown.first { $0.id == model.chosen && $0.assistant?.available == true }
        target = own ?? Music.target(all, remembered: remembered)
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
        if s.isTelevision { return "lucide.tv" }
        return s.roomId.map(roomIcon) ?? "lucide.speaker"
    }

    /// For the head's button, where the name stands beside it: what the device is, not where.
    static func deviceIcon(_ s: Music.Speaker) -> String { s.isTelevision ? "lucide.tv" : "lucide.speaker" }

    /// The cover while something plays or pauses; the television's sound has none.
    static func picture(_ s: Music.Speaker) -> String? {
        guard s.isPlaying || s.isPaused || s.isLoading, !s.isTV else { return nil }
        return s.lead.entity.attributes["entity_picture"]?.string.flatMap { $0.isEmpty ? nil : $0 }
    }
}
