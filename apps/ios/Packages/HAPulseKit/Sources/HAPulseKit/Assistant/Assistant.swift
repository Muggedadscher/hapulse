import Foundation

/// The house assistant (web `assistant/client.ts`, `stores/assistantStore.ts`): a service next to HAPulse under
/// `/assistant/api/` answers questions about the house as a stream; changes come only as proposals, which the service
/// runs after "Freigeben". Who asks is the Home Assistant user of the token sent along.
public enum Assistant {
    /// Why a call failed; the page has a text for each (`assistant.problem.*`).
    public enum Problem: String, Error, Sendable, Codable {
        /// no assistant service behind this address (or the demo home)
        case unavailable
        /// the token was not accepted
        case signedOut
        /// the service cannot reach Home Assistant
        case haDown
        /// the conversation is too old to continue
        case expired
        case forbidden
        /// a question is already running
        case busy
        case tooLong
        /// no network
        case offline
        /// the stream ended without an answer
        case interrupted
        /// the proposal was decided already (409)
        case decided
        /// the proposal is too old or gone (404, 410)
        case proposalExpired
        case server
    }

    /// Why an answer failed: a problem of the call or the service's result subtype.
    public enum ChatProblem: Hashable, Sendable, Codable {
        case call(Problem)
        case budget, dailyBudget, turns, aborted, failed

        /// The page's text key (`assistant.problem.*`).
        public var key: String {
            switch self {
            case .call(let p): "assistant.problem.\(p.rawValue)"
            case .budget: "assistant.problem.budget"
            case .dailyBudget: "assistant.problem.dailyBudget"
            case .turns: "assistant.problem.turns"
            case .aborted: "assistant.problem.aborted"
            case .failed: "assistant.problem.failed"
            }
        }
    }

    public enum ProposalStatus: String, Sendable, Codable, CaseIterable {
        case pending, running, done, failed, rejected, expired
    }

    public enum ProposalKind: String, Sendable, Codable {
        case service, automation, script, helper
        /// a message to the person who looks after the house: its words are `call.text`
        case message
    }

    /// A change the assistant proposed; the service runs it only after the person approves it.
    public struct Proposal: Equatable, Sendable, Codable, Identifiable {
        public var id: String
        /// short description written by the service (German)
        public var title: String
        public var kind: ProposalKind
        public var tool: String
        /// the call as it would run
        public var call: JSONObject
        /// the state when the proposal was made
        public var before: JSONValue
        public var status: ProposalStatus
        public var expiresAt: String
        public var error: String?

        public init(id: String, title: String, kind: ProposalKind = .service, tool: String = "", call: JSONObject = [:],
                    before: JSONValue = .null, status: ProposalStatus, expiresAt: String = "", error: String? = nil) {
            self.id = id
            self.title = title
            self.kind = kind
            self.tool = tool
            self.call = call
            self.before = before
            self.status = status
            self.expiresAt = expiresAt
            self.error = error
        }

        /// A proposal of the service; nil when it is not one (web `readProposal`).
        public static func read(_ v: JSONValue?) -> Proposal? {
            guard let p = v?.object, let id = p["id"]?.string, let title = p["title"]?.string,
                  let status = p["status"]?.string.flatMap(ProposalStatus.init(rawValue:)) else { return nil }
            return Proposal(id: id, title: title, kind: p["kind"]?.string.flatMap(ProposalKind.init(rawValue:)) ?? .service,
                            tool: p["tool"]?.string ?? "", call: p["call"]?.object ?? [:], before: p["before"] ?? .null,
                            status: status, expiresAt: p["expiresAt"]?.string ?? "", error: p["error"]?.string)
        }

        /// The words of a message; nil for a change in Home Assistant.
        public var messageText: String? { kind == .message ? call["text"]?.string : nil }

        static func list(_ v: JSONValue?) -> [Proposal] { (v?.array ?? []).compactMap(read) }
    }

    /// The end of an answer.
    public struct Done: Equatable, Sendable {
        public var ok: Bool
        public var subtype: String
        public var answer: String
        public var costUsd: Double
        public var turns: Int
        public var sessionId: String
        public var error: String?
        /// proposals made during this question; nil when the service sent none
        public var proposals: [Proposal]?

        public init(ok: Bool, subtype: String = "", answer: String = "", costUsd: Double = 0, turns: Int = 0, sessionId: String = "",
                    error: String? = nil, proposals: [Proposal]? = nil) {
            self.ok = ok
            self.subtype = subtype
            self.answer = answer
            self.costUsd = costUsd
            self.turns = turns
            self.sessionId = sessionId
            self.error = error
            self.proposals = proposals
        }

        static func read(_ p: JSONObject) -> Done {
            Done(ok: p["ok"] == .bool(true), subtype: jsString(p["subtype"]), answer: p["answer"]?.string ?? "",
                 costUsd: jsNumber(p["costUsd"]), turns: Int(exactly: jsNumber(p["turns"]).rounded(.towardZero)) ?? 0, sessionId: p["sessionId"]?.string ?? "",
                 error: p["error"]?.string, proposals: p["proposals"]?.array.map { Proposal.list(.array($0)) })
        }
    }

    /// Who asks and how the service stands.
    public struct Status: Equatable, Sendable {
        public struct Last: Equatable, Sendable {
            public var done: Done
            public var question: String
            public var at: String
        }

        public var userName: String
        public var isAdmin: Bool
        /// a question of this person is running
        public var busy: Bool
        /// the person's last finished question (30 minutes), for an answer whose stream broke off
        public var last: Last?
        /// the service may propose changes; nil on an older service
        public var writes: Bool?
        /// the person's open proposals and those decided in the last 30 minutes (empty on an older service)
        public var proposals: [Proposal]

        public init(userName: String, isAdmin: Bool = false, busy: Bool = false, last: Last? = nil, writes: Bool? = nil,
                    proposals: [Proposal] = []) {
            self.userName = userName
            self.isAdmin = isAdmin
            self.busy = busy
            self.last = last
            self.writes = writes
            self.proposals = proposals
        }

        public static func read(_ v: JSONValue) -> Status? {
            guard let o = v.object else { return nil }
            let user = o["user"]?.object
            var last: Last?
            if let l = o["last"]?.object {
                last = Last(done: Done.read(l), question: l["question"]?.string ?? "", at: l["at"]?.string ?? "")
            }
            return Status(userName: user?["name"]?.string ?? "", isAdmin: user?["isAdmin"] == .bool(true), busy: o["busy"] == .bool(true),
                          last: last, writes: o["writes"]?.bool, proposals: Proposal.list(o["proposals"]))
        }
    }

    /// One event of an answer.
    public enum Event: Equatable, Sendable {
        case text(String)
        /// a lookup in Home Assistant
        case tool(String)
        case denied(String)
        case proposal(Proposal)
        case done(Done)

        /// The event of one server-sent event, nil for anything else.
        public static func read(_ e: AssistantSSE.Event) -> Event? {
            guard let data = e.data.data(using: .utf8), let v = try? JSONDecoder().decode(JSONValue.self, from: data),
                  let p = v.object else { return nil }
            switch e.event {
            case "text": return p["text"]?.string.map(Event.text)
            case "tool": return p["name"]?.string.map(Event.tool)
            case "denied": return p["name"]?.string.map(Event.denied)
            case "proposal": return Proposal.read(p["proposal"]).map(Event.proposal)
            case "done": return .done(Done.read(p))
            default: return nil
            }
        }
    }

    /// The problem behind an HTTP answer that is not the expected one (web `problemOf`). Without the service nginx
    /// answers with the web app's index.html: not JSON.
    public static func problem(status: Int, isJSON: Bool) -> Problem {
        guard isJSON else { return status >= 500 && status != 501 ? .server : .unavailable }
        switch status {
        case 401: return .signedOut
        case 403: return .forbidden
        case 404: return .expired
        case 429: return .busy
        case 400, 413: return .tooLong
        case 503: return .haDown
        default: return .server
        }
    }

    /// `Content-Type` of a JSON answer (web `isJson`).
    public static func isJSON(_ contentType: String?) -> Bool {
        (contentType ?? "").range(of: #"^application/json\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// `Content-Type` of the answer stream.
    public static func isEventStream(_ contentType: String?) -> Bool {
        (contentType ?? "").range(of: #"^text/event-stream\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// The problem behind an answer to approving or rejecting a proposal that is not the expected one.
    public static func decideProblem(status: Int, isJSON: Bool) -> Problem {
        if status == 409 { return .decided }
        if status == 404 || status == 410 { return .proposalExpired }
        return problem(status: status, isJSON: isJSON)
    }

    /// Result subtype of the service → the page's problem (web `problemOfSubtype`).
    public static func problem(subtype: String) -> ChatProblem {
        switch subtype {
        case "daily_budget": .dailyBudget
        case "error_max_budget_usd": .budget
        case "error_max_turns": .turns
        case "aborted": .aborted
        default: .failed
        }
    }

    /// Proposal states from the service (web `mergeProposals`): known ids take the service's state; an open one the
    /// service no longer lists (restarted, forgotten after half an hour) can no longer be approved.
    public static func merge(_ local: [String: Proposal], _ fromService: [Proposal], complete: Bool) -> [String: Proposal] {
        var next = local
        var listed: Set<String> = []
        for p in fromService {
            listed.insert(p.id)
            if next[p.id] != nil { next[p.id] = p }
        }
        if complete {
            for (id, p) in next where (p.status == .pending || p.status == .running) && !listed.contains(id) {
                next[id]?.status = .expired
            }
        }
        return next
    }

    /// JavaScript's `String(v ?? '')`, enough for the service's subtype.
    static func jsString(_ v: JSONValue?) -> String {
        switch v {
        case .string(let s)?: s
        case .number(let n)?: n == n.rounded() && abs(n) < 1e15 ? String(Int64(n)) : String(n)
        case .bool(let b)?: b ? "true" : "false"
        default: ""
        }
    }

    /// JavaScript's `Number(v) || 0` for numbers and numeric strings.
    static func jsNumber(_ v: JSONValue?) -> Double {
        let n: Double = switch v {
        case .number(let n)?: n
        case .string(let s)?: Double(s.trimmingCharacters(in: .whitespaces)) ?? (s.trimmingCharacters(in: .whitespaces).isEmpty ? 0 : .nan)
        case .bool(let b)?: b ? 1 : 0
        default: 0
        }
        return n.isFinite ? n : 0
    }
}
