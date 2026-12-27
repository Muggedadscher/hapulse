import Foundation
import Observation

/// The person's choices as the settings show them: a switch moves at once and goes back when the service did not take it.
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
    /// what the service has, as far as known
    @ObservationIgnored private var saved = Push.Prefs()
    @ObservationIgnored private var saving = 0
    @ObservationIgnored private var tail: Task<Void, Never>?

    public init() {}

    /// Asks the service. What is on screen stays until the answer is there, and when it does not come.
    public func load(_ service: (any PushService)?) async {
        guard let service else {
            phase = .absent
            return
        }
        do {
            let mine = try await service.mine()
            guard saving == 0 else { return } // the change on its way is newer
            saved = mine.prefs
            prefs = mine.prefs
            phase = .ready
        } catch Push.Problem.absent {
            phase = .absent
        } catch is CancellationError {
        } catch {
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

    /// Another person, another home.
    public func reset() {
        phase = .unknown
        prefs = .init()
        saved = .init()
        saveFailed = false
    }
}
