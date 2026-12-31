import Foundation
import Observation

/// The person's choices as the settings show them, and their messages: a switch moves and a message goes at once, and comes
/// back when the service did not take it.
@MainActor
@Observable
public final class PushStore {
    public enum Phase: Equatable, Sendable {
        case unknown
        /// this home has no such service: the settings do not show the page
        case absent
        case failed
        case ready
    }

    public private(set) var phase = Phase.unknown
    public private(set) var prefs = Push.Prefs()
    /// The newest change did not reach the service; stands until the next one does.
    public private(set) var saveFailed = false
    /// newest first
    public private(set) var messages: [Push.Message] = []
    /// Whose choices and messages these are; another person never sees them (`load`).
    public private(set) var owner = ""
    /// what the service has, as far as known
    @ObservationIgnored private var saved = Push.Prefs()
    @ObservationIgnored private var saving = 0
    @ObservationIgnored private var tail: Task<Void, Never>?
    /// Deleted or read here: an answer that was on its way does not bring them back.
    @ObservationIgnored private var gone: Set<String> = []
    @ObservationIgnored private var seen: Set<String> = []
    /// counts people and homes: an answer for the last one is dropped
    @ObservationIgnored private var turn = 0

    public init() {}

    /// Asks the service. What is on screen stays until the answer is there, and when it does not come.
    public func load(_ service: (any PushService)?, owner: String = "") async {
        if owner != self.owner {
            reset()
            self.owner = owner
        }
        let turn = turn
        guard let service else {
            phase = .absent
            return
        }
        do {
            let mine = try await service.mine()
            guard turn == self.turn else { return }
            show(mine.messages)
            guard saving == 0 else { return } // the change on its way is newer
            saved = mine.prefs
            prefs = mine.prefs
            phase = .ready
        } catch Push.Problem.absent {
            guard turn == self.turn else { return }
            phase = .absent
        } catch is CancellationError {
        } catch {
            guard turn == self.turn else { return }
            if phase != .ready { phase = .failed }
        }
    }

    /// One change after the other, each with only what it changes.
    @discardableResult
    public func change(_ service: (any PushService)?, _ edit: (inout Push.Prefs) -> Void) -> Task<Void, Never>? {
        guard let service, phase == .ready else { return nil }
        var next = prefs
        edit(&next)
        let changes = next.changes(from: prefs)
        guard !changes.isEmpty else { return nil }
        prefs = next
        saving += 1
        let before = tail
        let task = Task {
            await before?.value
            do {
                saved = try await service.save(changes)
                saveFailed = false
            } catch {
                saveFailed = true
            }
            saving -= 1
            if saving == 0 { prefs = saved }
        }
        tail = task
        return task
    }

    private func show(_ list: [Push.Message]) {
        let next = list.filter { !gone.contains($0.id) }.map { m in
            var m = m
            if seen.contains(m.id) { m.read = true }
            return m
        }
        if next != messages { messages = next }
    }

    /// These messages have been on screen. Without an answer they count as unread again and are told the next time.
    @discardableResult
    public func markRead(_ service: (any PushService)?, _ shown: Set<String>) -> Task<Void, Never>? {
        let ids = messages.filter { !$0.read && shown.contains($0.id) }.map(\.id)
        guard let service, !ids.isEmpty else { return nil }
        seen.formUnion(ids)
        show(messages)
        let turn = turn
        return Task {
            do { try await service.read(messages: ids) } catch {
                guard turn == self.turn else { return }
                seen.subtract(ids)
                messages = messages.map { m in
                    var m = m
                    if ids.contains(m.id) { m.read = false }
                    return m
                }
            }
        }
    }

    /// false: the service did not take it, the message is back at its place.
    @discardableResult
    public func delete(_ service: (any PushService)?, _ id: String) async -> Bool {
        guard let service, let message = messages.first(where: { $0.id == id }) else { return false }
        gone.insert(id)
        show(messages)
        let turn = turn
        do {
            try await service.delete(message: id)
        } catch {
            guard turn == self.turn else { return true }
            gone.remove(id)
            if !messages.contains(where: { $0.id == id }) {
                messages.insert(message, at: messages.firstIndex { $0.at < message.at } ?? messages.endIndex)
            }
            return false
        }
        return true
    }

    /// Another person, another home.
    public func reset() {
        turn += 1
        owner = ""
        messages = []
        gone = []
        seen = []
        phase = .unknown
        prefs = .init()
        saved = .init()
        saveFailed = false
    }
}
