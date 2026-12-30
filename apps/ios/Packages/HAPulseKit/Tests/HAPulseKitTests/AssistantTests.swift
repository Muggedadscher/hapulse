import Foundation
import Testing
@testable import HAPulseKit

/// The assistant (web `assistant/*.ts`, `stores/assistantStore.ts`) against golden cases of the web code.
@Suite struct AssistantTests {
    let g: JSONValue
    init() throws { g = try Golden.load("assistant", as: JSONValue.self) }

    @Test func streamLikeTheWeb() {
        for c in g["sse"]?.array ?? [] {
            var parser = AssistantSSE()
            var got: [JSONValue] = []
            for chunk in c["chunks"]?.array ?? [] {
                got += parser.push(chunk.string ?? "").map { .object(["event": .string($0.event), "data": .string($0.data)]) }
            }
            got += parser.end().map { .object(["event": .string($0.event), "data": .string($0.data)]) }
            #expect(.array(got) == c["events"], "\(c["chunks"] ?? .null)")
        }
    }

    static func json(_ parts: [AssistantMarkdown.Inline]) -> JSONValue {
        .array(parts.map {
            switch $0 {
            case .text(let t): .object(["kind": "text", "text": .string(t)])
            case .strong(let t): .object(["kind": "strong", "text": .string(t)])
            case .em(let t): .object(["kind": "em", "text": .string(t)])
            case .code(let t): .object(["kind": "code", "text": .string(t)])
            }
        })
    }

    static func json(_ b: AssistantMarkdown.Block) -> JSONValue {
        switch b {
        case .p(let lines): .object(["kind": "p", "lines": .array(lines.map(json))])
        case .h(let inline): .object(["kind": "h", "inline": json(inline)])
        case .ul(let items): .object(["kind": "ul", "items": .array(items.map(json))])
        case .ol(let items, let start): .object(["kind": "ol", "items": .array(items.map(json)), "start": .number(Double(start))])
        case .quote(let blocks): .object(["kind": "quote", "blocks": .array(blocks.map(json))])
        }
    }

    @Test func markdownLikeTheWeb() {
        for c in g["md"]?.array ?? [] {
            let src = c["src"]?.string ?? ""
            #expect(.array(AssistantMarkdown.parse(src).map(Self.json)) == c["blocks"], "\(src)")
        }
    }

    static func json(_ p: Assistant.Proposal?) -> JSONValue {
        guard let p else { return .null }
        var o: JSONObject = ["id": .string(p.id), "title": .string(p.title), "kind": .string(p.kind.rawValue), "tool": .string(p.tool),
                             "call": .object(p.call), "before": p.before, "status": .string(p.status.rawValue), "expiresAt": .string(p.expiresAt)]
        if let e = p.error { o["error"] = .string(e) }
        return .object(o)
    }

    @Test func proposalsLikeTheWeb() {
        for c in g["proposals"]?.array ?? [] {
            #expect(Self.json(Assistant.Proposal.read(c["input"])) == c["out"], "\(c["input"] ?? .null)")
        }
        for c in g["merges"]?.array ?? [] {
            let local = (c["local"]?.object ?? [:]).compactMapValues { Assistant.Proposal.read($0) }
            let service = (c["service"]?.array ?? []).compactMap { Assistant.Proposal.read($0) }
            let out = Assistant.merge(local, service, complete: c["complete"] == .bool(true))
            #expect(.object(out.mapValues { Self.json($0) }) == c["out"])
        }
    }

    @Test func wordsOfAMessage() {
        let call: JSONObject = ["text": "Hallo Jannick"]
        #expect(Assistant.Proposal(id: "p", title: "x", kind: .message, call: call, status: .pending).messageText == "Hallo Jannick")
        #expect(Assistant.Proposal(id: "p", title: "x", kind: .service, call: call, status: .pending).messageText == nil)
    }

    @Test func problemsLikeTheWeb() {
        for c in g["subtypes"]?.array ?? [] {
            let key = Assistant.problem(subtype: c["subtype"]?.string ?? "").key
            #expect(key == "assistant.problem.\(c["problem"]?.string ?? "")", "\(c["subtype"] ?? .null)")
        }
        for c in g["http"]?.array ?? [] {
            let status = Int(c["status"]?.number ?? 0), json = Assistant.isJSON(c["type"]?.string)
            if let want = c["status_"]?.string {
                #expect(Assistant.problem(status: status, isJSON: json).rawValue == want, "status \(status) \(c["type"] ?? .null)")
            } else {
                #expect((200..<300).contains(status) && json)
            }
            if let want = c["decide"]?.string {
                #expect(Assistant.decideProblem(status: status, isJSON: json).rawValue == want, "decide \(status) \(c["type"] ?? .null)")
            }
        }
        #expect(Assistant.isEventStream("text/event-stream; charset=utf-8") && !Assistant.isEventStream("text/event-streams"))
    }

    static func json(_ e: Assistant.Event) -> JSONValue {
        switch e {
        case .text(let t): return .object(["type": "text", "text": .string(t)])
        case .tool(let n): return .object(["type": "tool", "name": .string(n)])
        case .denied(let n): return .object(["type": "denied", "name": .string(n)])
        case .proposal(let p): return .object(["type": "proposal", "proposal": json(p)])
        case .done(let d):
            var o: JSONObject = ["type": "done", "ok": .bool(d.ok), "subtype": .string(d.subtype), "answer": .string(d.answer),
                                 "costUsd": .number(d.costUsd), "turns": .number(Double(d.turns)), "sessionId": .string(d.sessionId)]
            if let e = d.error { o["error"] = .string(e) }
            if let ps = d.proposals { o["proposals"] = .array(ps.map { json($0) }) }
            return .object(o)
        }
    }

    @Test func eventsLikeTheWeb() {
        for c in g["events"]?.array ?? [] {
            let input = AssistantSSE.Event(event: c["input"]?["event"]?.string ?? "", data: c["input"]?["data"]?.string ?? "")
            let got: JSONValue = .array(Assistant.Event.read(input).map { [Self.json($0)] } ?? [])
            #expect(got == c["out"], "\(input)")
        }
    }

    static func message(_ v: JSONValue) -> AssistantChat.Message {
        let problem: Assistant.ChatProblem? = v["problem"]?.string.map { p in
            Assistant.Problem(rawValue: p).map(Assistant.ChatProblem.call) ?? Assistant.problem(subtype: p)
        }
        return AssistantChat.Message(id: v["id"]?.string ?? "", role: v["role"]?.string == "user" ? .user : .assistant,
                                     text: v["text"]?.string ?? "", status: v["status"]?.string == "error" ? .error : .done, problem: problem)
    }

    @MainActor @Test func lostAnswerLikeTheWeb() {
        for c in g["lost"]?.array ?? [] {
            let messages = (c["messages"]?.array ?? []).map(Self.message)
            #expect(AssistantChat.lostAnswer(messages)?.question == c["question"]?.string)
        }
    }

    @Test func statusOfTheService() throws {
        let v = try JSONDecoder().decode(JSONValue.self, from: Data("""
        {"user":{"name":"Jana","isAdmin":true},"busy":false,"writes":true,
         "last":{"ok":true,"answer":"A","sessionId":"s","question":"Q?","at":"t","proposals":[{"id":"p","title":"T","status":"done"}]},
         "proposals":[{"id":"p","title":"T","status":"done"},{"id":1}]}
        """.utf8))
        let s = try #require(Assistant.Status.read(v))
        #expect(s.userName == "Jana" && s.isAdmin && !s.busy && s.writes == true)
        #expect(s.last?.question == "Q?" && s.last?.done.answer == "A" && s.last?.done.proposals?.map(\.id) == ["p"])
        #expect(s.proposals.map(\.id) == ["p"])
        let old = try #require(Assistant.Status.read(.object(["user": .object(["name": "X"])])))
        #expect(old.writes == nil && old.proposals.isEmpty && old.last == nil)
        #expect(Assistant.Status.read(.array([])) == nil)
    }

    @Test func addressOfTheService() {
        #expect(Assistant.base(override: nil, fromSettings: "https://hapulse.example.org")?.absoluteString == "https://hapulse.example.org/assistant/api/")
        #expect(Assistant.base(override: " http://10.0.0.5:8080/ ", fromSettings: "https://h.example")?.absoluteString == "http://10.0.0.5:8080/assistant/api/")
        #expect(Assistant.base(override: "", fromSettings: "HTTPS://H.Example:443/x?y")?.absoluteString == "https://h.example/assistant/api/")
        #expect(Assistant.base(override: "hapulse.local", fromSettings: nil)?.absoluteString == "https://hapulse.local/assistant/api/")
        #expect(Assistant.base(override: nil, fromSettings: "") == nil)
        #expect(Assistant.base(override: "ftp://x", fromSettings: nil) == nil)
        // http from the admin settings only next to an http sign-in; typed on the device always
        #expect(Assistant.base(override: nil, fromSettings: "http://10.0.0.5", httpAllowed: false) == nil)
        #expect(Assistant.base(override: nil, fromSettings: "https://h.example", httpAllowed: false)?.absoluteString == "https://h.example/assistant/api/")
        #expect(Assistant.base(override: "http://10.0.0.5", fromSettings: nil, httpAllowed: false)?.absoluteString == "http://10.0.0.5/assistant/api/")
    }
}

/// A service whose answers the test sets.
private actor FakeService: AssistantService {
    var events: [Assistant.Event] = []
    var askError: Assistant.Problem?
    var decideResult: Result<Assistant.Proposal, Assistant.Problem> = .failure(.server)
    var statusResult = Assistant.Status(userName: "X", writes: true)
    private(set) var asked: [(String, String?)] = []

    func set(events: [Assistant.Event] = [], askError: Assistant.Problem? = nil) {
        self.events = events
        self.askError = askError
    }

    func set(decide: Result<Assistant.Proposal, Assistant.Problem>, status: Assistant.Status? = nil) {
        decideResult = decide
        if let status { statusResult = status }
    }

    func status() async throws -> Assistant.Status { statusResult }

    func ask(_ question: String, sessionId: String?, onEvent: @escaping @Sendable (Assistant.Event) async -> Void) async throws -> Assistant.Done {
        asked.append((question, sessionId))
        if let askError { throw askError }
        var done: Assistant.Done?
        for e in events {
            if case .done(let d) = e { done = d }
            await onEvent(e)
        }
        guard let done else { throw Assistant.Problem.interrupted }
        return done
    }

    func decide(_ id: String, approve: Bool) async throws -> Assistant.Proposal { try decideResult.get() }
}

@MainActor @Suite struct AssistantChatTests {
    func settle(_ chat: AssistantChat) async {
        for _ in 0..<200 where chat.running { try? await Task.sleep(for: .milliseconds(5)) }
    }

    @Test func answerStreamsAndKeepsTheConversation() async {
        let svc = FakeService()
        let p = Assistant.Proposal(id: "p1", title: "Licht aus", status: .pending)
        await svc.set(events: [.text("Ich schaue "), .tool("get_states"), .text("Das Licht "), .text("ist an."), .proposal(p),
                               .done(Assistant.Done(ok: true, answer: "", sessionId: "s1"))])
        let chat = AssistantChat()
        chat.send("  Ist das Licht an?  ", via: svc)
        #expect(chat.running && chat.messages.count == 2 && chat.messages[0].text == "Ist das Licht an?")
        await settle(chat)
        let a = chat.messages[1]
        #expect(a.status == .done && a.text == "Das Licht ist an." && a.lookups == 1 && a.proposals == ["p1"])
        #expect(chat.sessionId == "s1" && chat.proposals["p1"]?.status == .pending)
        chat.send("Und jetzt?", via: svc)
        await settle(chat)
        #expect(await svc.asked.last?.1 == "s1")
    }

    @Test func failuresGiveTheirProblem() async {
        let svc = FakeService()
        await svc.set(events: [.done(Assistant.Done(ok: false, subtype: "daily_budget", answer: "Teil"))])
        let chat = AssistantChat()
        chat.send("Frage", via: svc)
        await settle(chat)
        #expect(chat.messages[1].status == .error && chat.messages[1].problem == .dailyBudget && chat.messages[1].text == "Teil")
        await svc.set(askError: .expired)
        chat.send("Noch eine", via: svc)
        await settle(chat)
        #expect(chat.messages[3].problem == .call(.expired) && chat.sessionId == nil)
        await svc.set(askError: .interrupted)
        chat.send("Weg?", via: svc)
        await settle(chat)
        #expect(chat.lostAnswer?.question == "Weg?")
        // the service answered on: the page takes it from the status
        var status = Assistant.Status(userName: "X", busy: true)
        #expect(chat.recover(status))
        status.busy = false
        status.last = .init(done: Assistant.Done(ok: true, answer: "Doch da", sessionId: "s9"), question: "Weg?", at: "")
        #expect(!chat.recover(status))
        #expect(chat.messages[5].status == .done && chat.messages[5].text == "Doch da" && chat.sessionId == "s9" && chat.lostAnswer == nil)
    }

    @Test func decisionsLikeTheWeb() async {
        let svc = FakeService()
        let p = Assistant.Proposal(id: "p1", title: "Licht aus", status: .pending)
        await svc.set(events: [.proposal(p), .done(Assistant.Done(ok: true, answer: "Soll ich?"))])
        let chat = AssistantChat()
        chat.send("Licht aus?", via: svc)
        await settle(chat)
        // refused: back to pending with the problem
        await svc.set(decide: .failure(.haDown))
        await chat.decide("p1", approve: true, via: svc)
        #expect(chat.proposals["p1"]?.status == .pending && chat.decisionProblems["p1"] == .haDown)
        // lost on the way, the service still lists it open: pending with the problem
        await svc.set(decide: .failure(.offline), status: Assistant.Status(userName: "X", writes: true, proposals: [p]))
        await chat.decide("p1", approve: true, via: svc)
        #expect(chat.proposals["p1"]?.status == .pending && chat.decisionProblems["p1"] == .offline)
        // a 5xx or an unreadable answer: the change may have run, so the service's state counts
        var running = p
        running.status = .running
        await svc.set(decide: .failure(.server), status: Assistant.Status(userName: "X", writes: true, proposals: [running]))
        await chat.decide("p1", approve: true, via: svc)
        #expect(chat.proposals["p1"]?.status == .running && chat.decisionProblems["p1"] == nil)
        await svc.set(decide: .failure(.server), status: Assistant.Status(userName: "X", writes: true, proposals: [p]))
        chat.syncProposals(Assistant.Status(userName: "X", writes: true, proposals: [p]))
        await chat.decide("p1", approve: true, via: svc)
        #expect(chat.proposals["p1"]?.status == .pending && chat.decisionProblems["p1"] == .server)
        // decided elsewhere: the service's state, no problem
        var done = p
        done.status = .done
        await svc.set(decide: .failure(.decided), status: Assistant.Status(userName: "X", writes: true, proposals: [done]))
        await chat.decide("p1", approve: true, via: svc)
        #expect(chat.proposals["p1"]?.status == .done && chat.decisionProblems["p1"] == nil)
        // only a pending one is decided
        await svc.set(decide: .success(p))
        await chat.decide("p1", approve: false, via: svc)
        #expect(chat.proposals["p1"]?.status == .done)
    }

    @Test func expiredAndApprovedProposals() async {
        let svc = FakeService()
        let p = Assistant.Proposal(id: "p1", title: "A", status: .pending), q = Assistant.Proposal(id: "p2", title: "B", status: .pending)
        await svc.set(events: [.proposal(p), .proposal(q), .done(Assistant.Done(ok: true))])
        let chat = AssistantChat()
        chat.send("Zwei?", via: svc)
        await settle(chat)
        await svc.set(decide: .failure(.proposalExpired))
        await chat.decide("p1", approve: true, via: svc)
        #expect(chat.proposals["p1"]?.status == .expired)
        var ran = q
        ran.status = .done
        await svc.set(decide: .success(ran))
        await chat.decide("p2", approve: true, via: svc)
        #expect(chat.proposals["p2"]?.status == .done)
        // an older service says nothing about proposals; a newer one that forgot them expires the open ones
        let r = Assistant.Proposal(id: "p3", title: "C", status: .pending)
        await svc.set(events: [.proposal(r), .done(Assistant.Done(ok: true))])
        chat.send("Drei?", via: svc)
        await settle(chat)
        chat.syncProposals(Assistant.Status(userName: "X"))
        #expect(chat.proposals["p3"]?.status == .pending)
        chat.syncProposals(Assistant.Status(userName: "X", writes: true))
        #expect(chat.proposals["p3"]?.status == .expired && chat.proposals["p2"]?.status == .done)
    }

    @Test func newConversationDropsTheOldAnswer() async {
        let chat = AssistantChat()
        chat.send("Batterie?", via: DemoAssistant(locale: .de, delay: .milliseconds(30)))
        chat.reset()
        try? await Task.sleep(for: .milliseconds(400))
        #expect(chat.messages.isEmpty && !chat.running && chat.sessionId == nil)
    }

    @Test func demoAnswersTheExamples() async throws {
        let demo = DemoAssistant(locale: .de, delay: .milliseconds(1))
        let chat = AssistantChat()
        chat.send(Localizer(locale: .de).t("assistant.example.battery"), via: demo)
        await settle(chat)
        #expect(chat.messages[1].text.contains("82 %"))
        chat.send("Mach das Licht aus", via: demo)
        await settle(chat)
        let id = try #require(chat.messages[3].proposals.first)
        await chat.decide(id, approve: true, via: demo)
        #expect(chat.proposals[id]?.status == .done)
    }
}
