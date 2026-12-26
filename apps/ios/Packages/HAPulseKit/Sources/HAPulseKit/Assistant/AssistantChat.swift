import Foundation
import Observation

/// What the chat needs of the assistant service: the HTTP client (`AssistantHTTP`) or the demo's.
public protocol AssistantService: Sendable {
    func status() async throws -> Assistant.Status
    /// Asks one question; `onEvent` gets every event of the answer, the last one `done`. Throws `Assistant.Problem`
    /// (or `CancellationError`).
    func ask(_ question: String, sessionId: String?, onEvent: @escaping @Sendable (Assistant.Event) async -> Void) async throws -> Assistant.Done
    /// Approves or rejects a proposal; the proposal as the service reports it afterwards.
    func decide(_ id: String, approve: Bool) async throws -> Assistant.Proposal
}

/// The chat of this app (web `stores/assistantStore.ts`): lives outside the page so a running answer keeps streaming
/// while the person looks at another page. Kept in memory only, as the web keeps it per tab.
@MainActor @Observable
public final class AssistantChat {
    public struct Message: Equatable, Sendable, Identifiable {
        public enum Role: Sendable { case user, assistant }
        public enum State: Sendable { case running, done, error }

        public let id: String
        public let role: Role
        /// the question, or the answer (while running: the text so far)
        public var text: String
        /// Home Assistant lookups so far
        public var lookups: Int
        public var status: State
        public var problem: Assistant.ChatProblem?
        /// ids of the changes proposed in this answer, in `proposals`
        public var proposals: [String]

        public init(id: String, role: Role, text: String, lookups: Int = 0, status: State, problem: Assistant.ChatProblem? = nil,
                    proposals: [String] = []) {
            self.id = id
            self.role = role
            self.text = text
            self.lookups = lookups
            self.status = status
            self.problem = problem
            self.proposals = proposals
        }
    }

    public private(set) var messages: [Message] = []
    /// the question being typed: here, as turning the iPad builds the page anew
    public var draft = ""
    public private(set) var sessionId: String?
    public private(set) var running = false
    /// proposals by id, as the service last reported them
    public private(set) var proposals: [String: Assistant.Proposal] = [:]
    /// why the last decision about a proposal failed, by id
    public private(set) var decisionProblems: [String: Assistant.Problem] = [:]

    private var task: Task<Void, Never>?
    private var seq = 0
    /// a new conversation (`reset`): what an older answer still sends goes nowhere
    private var generation = 0

    public init() {}

    private func newId() -> String {
        seq += 1
        return "\(Int(Date().timeIntervalSince1970 * 1000))-\(seq)"
    }

    /// Problems after which the service may still be answering.
    static let lost: Set<Assistant.ChatProblem> = [.call(.interrupted), .call(.offline)]

    /// The newest answer, if it broke off, with its question (web `lostAnswer`).
    public static func lostAnswer(_ messages: [Message]) -> (answer: Message, question: String)? {
        guard messages.count >= 2 else { return nil }
        let answer = messages[messages.count - 1], asked = messages[messages.count - 2]
        guard answer.role == .assistant, asked.role == .user, answer.status == .error, let p = answer.problem, lost.contains(p) else { return nil }
        return (answer, asked.text)
    }

    public var lostAnswer: (answer: Message, question: String)? { Self.lostAnswer(messages) }

    private func patch(_ id: String, _ change: (inout Message) -> Void) {
        guard let i = messages.firstIndex(where: { $0.id == id }) else { return }
        change(&messages[i])
    }

    private func addProposals(_ messageId: String, _ list: [Assistant.Proposal]?) {
        guard let list, !list.isEmpty else { return }
        for p in list { proposals[p.id] = p }
        patch(messageId) { m in
            for p in list where !m.proposals.contains(p.id) { m.proposals.append(p.id) }
        }
    }

    public func send(_ question: String, via service: any AssistantService) {
        let q = AssistantMarkdown.trim(question)
        guard !q.isEmpty, !running else { return }
        let answerId = newId()
        running = true
        messages.append(Message(id: newId(), role: .user, text: q, status: .done))
        messages.append(Message(id: answerId, role: .assistant, text: "", status: .running))
        let sessionId = sessionId
        let gen = generation
        task = Task { [weak self] in
            do {
                let done = try await service.ask(q, sessionId: sessionId) { ev in
                    await MainActor.run {
                        guard let self, self.generation == gen else { return }
                        switch ev {
                        case .text(let t): self.patch(answerId) { $0.text += t }
                        // text before a lookup is a work note, not the answer
                        case .tool: self.patch(answerId) { $0.text = ""; $0.lookups += 1 }
                        case .proposal(let p): self.addProposals(answerId, [p])
                        case .denied, .done: break
                        }
                    }
                }
                guard let self, self.generation == gen else { return }
                if !done.sessionId.isEmpty { self.sessionId = done.sessionId }
                self.addProposals(answerId, done.proposals)
                self.patch(answerId) { m in
                    if done.ok {
                        m.status = .done
                        if !done.answer.isEmpty { m.text = done.answer }
                    } else {
                        m.status = .error
                        m.text = done.answer
                        m.problem = Assistant.problem(subtype: done.subtype)
                    }
                }
            } catch {
                guard let self, self.generation == gen else { return }
                let problem: Assistant.ChatProblem = if let p = error as? Assistant.Problem { .call(p) }
                    else if error is CancellationError { .aborted } else { .failed }
                // an old or foreign conversation cannot be continued: the next question starts a new one
                if problem == .call(.expired) || problem == .call(.forbidden) { self.sessionId = nil }
                self.patch(answerId) { m in
                    m.status = .error
                    m.problem = problem
                    if problem != .aborted { m.text = "" }
                }
            }
            guard let self, self.generation == gen else { return }
            self.running = false
            self.task = nil
        }
    }

    /// The stream broke off (app in the background) but the service answers on: takes the answer from `status.last`
    /// once it is there. True while the newest answer is still missing (web `recover`).
    @discardableResult
    public func recover(_ status: Assistant.Status) -> Bool {
        guard let lost = lostAnswer, !running else { return false }
        if let last = status.last, last.question == lost.question {
            if !last.done.sessionId.isEmpty { sessionId = last.done.sessionId }
            addProposals(lost.answer.id, last.done.proposals)
            patch(lost.answer.id) { m in
                m.text = last.done.answer
                if last.done.ok {
                    m.status = .done
                    m.problem = nil
                } else {
                    m.status = .error
                    m.problem = Assistant.problem(subtype: last.done.subtype)
                }
            }
            return false
        }
        return status.busy
    }

    /// Takes the proposal states from `status`; open ones the service no longer knows count as expired. An older
    /// service (no `writes`) says nothing about them.
    public func syncProposals(_ status: Assistant.Status) {
        guard status.writes != nil else { return }
        proposals = Assistant.merge(proposals, status.proposals, complete: true)
    }

    /// Approves or rejects a proposal; the card shows `running` meanwhile (web `decide`). Only a pending one.
    public func decide(_ id: String, approve: Bool, via service: any AssistantService) async {
        guard let before = proposals[id], before.status == .pending else { return }
        decisionProblems[id] = nil
        var running = before
        running.status = .running
        proposals[id] = running
        do {
            proposals[id] = try await service.decide(id, approve: approve)
        } catch {
            let problem = error as? Assistant.Problem ?? .server
            switch problem {
            case .proposalExpired:
                var gone = before
                gone.status = .expired
                proposals[id] = gone
            case .decided, .offline, .interrupted, .server:
                // decided elsewhere, or the answer got lost on the way (also a 5xx of a proxy, or an answer that cannot
                // be read: the change may have run): the service knows how it ended. The web store asks only after
                // the first three.
                proposals[id] = before
                if let status = try? await service.status() { syncProposals(status) }
                if proposals[id]?.status == .pending, problem != .decided { decisionProblems[id] = problem }
            default:
                proposals[id] = before
                decisionProblems[id] = problem
            }
        }
    }

    /// A new conversation: a running answer stops.
    public func reset() {
        generation += 1
        task?.cancel()
        task = nil
        messages = []
        sessionId = nil
        running = false
        proposals = [:]
        decisionProblems = [:]
    }
}
