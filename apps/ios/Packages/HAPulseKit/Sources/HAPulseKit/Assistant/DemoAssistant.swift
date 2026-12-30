import Foundation

/// A scripted assistant for screenshots and UI tests (`-hp-assistant on`): the web's demo has none and shows
/// "unavailable", so the demo home only gets this one on request. It answers the page's three example questions, and
/// one about the living-room light with a proposal, and one about Jannick with a quote and a message to send; anything
/// else gets a short note. Nothing it says comes from Home
/// Assistant, and approving the proposal changes nothing.
public actor DemoAssistant: AssistantService {
    private let locale: AppLocale
    private let delay: Duration
    private var proposal: Assistant.Proposal?

    public init(locale: AppLocale, delay: Duration = .milliseconds(250)) {
        self.locale = locale
        self.delay = delay
    }

    public func status() async throws -> Assistant.Status {
        Assistant.Status(userName: "Demo", writes: true, proposals: proposal.map { [$0] } ?? [])
    }

    public func ask(_ question: String, sessionId: String?,
                    onEvent: @escaping @Sendable (Assistant.Event) async -> Void) async throws -> Assistant.Done {
        let l = Localizer(locale: locale)
        let q = question.lowercased()
        let de = locale == .de
        var made: Assistant.Proposal?
        let answer: String
        if q == l.t("assistant.example.battery").lowercased() {
            answer = de ? "Der Hausakku ist zu **82 %** geladen und lädt gerade mit 1,4 kW.\n\n- Reicht bis morgen ca. 8:00 Uhr\n- Heute aus dem Netz: 2,1 kWh"
                : "The house battery is at **82 %** and charging at 1.4 kW.\n\n- Lasts until about 8:00 tomorrow\n- From the grid today: 2.1 kWh"
        } else if q == l.t("assistant.example.pool").lowercased() {
            answer = de ? "Die Poolpumpe lief heute **3 Std. 40 Min.**, in zwei Abschnitten:\n\n1. 08:00 bis 10:10 Uhr\n2. 13:30 bis 15:00 Uhr"
                : "The pool pump ran **3 h 40 min** today, in two runs:\n\n1. 08:00 to 10:10\n2. 13:30 to 15:00"
        } else if q == l.t("assistant.example.windows").lowercased() {
            answer = de ? "Ja, ein Fenster ist offen: **Küche** (seit 14:12 Uhr). Alle anderen sind zu."
                : "Yes, one window is open: **Kitchen** (since 14:12). All others are closed."
        } else if q.contains("licht") || q.contains("light") {
            answer = de ? "Im Wohnzimmer brennt das Deckenlicht. Soll ich es ausschalten? Dafür brauche ich deine Freigabe."
                : "The ceiling light in the living room is on. Shall I turn it off? I need your approval for that."
            made = Assistant.Proposal(id: "demo-1", title: de ? "Wohnzimmer Deckenlicht ausschalten" : "Turn off living room ceiling light",
                                      tool: "call_service", call: ["domain": "light", "service": "turn_off", "entity_id": "light.living_room_ceiling"],
                                      before: .object(["state": "on", "brightness": 180]), status: .pending,
                                      expiresAt: ISO8601DateFormatter().string(from: Date().addingTimeInterval(30 * 60)))
        } else if q.contains("jannick") {
            answer = de ? "Der Hausakku meldet seit 11:41 Uhr nichts mehr. Im Protokoll steht:\n\n> Keine Antwort vom Akku.\n> Neuer Versuch in 30 Sekunden.\n\nDie Nachricht an Jannick liegt bereit."
                : "The house battery has reported nothing since 11:41. The log says:\n\n> No answer from the battery.\n> Next try in 30 seconds.\n\nThe message to Jannick is ready."
            let words = de ? "Hallo Jannick,\nder Hausakku meldet seit 11:41 Uhr nichts mehr. Kannst du bitte nachsehen?"
                : "Hi Jannick,\nthe house battery has reported nothing since 11:41. Could you have a look, please?"
            made = Assistant.Proposal(id: "demo-2", title: de ? "Nachricht an Jannick" : "Message to Jannick", kind: .message,
                                      tool: "nachricht_an_jannick", call: ["text": .string(words)], status: .pending,
                                      expiresAt: ISO8601DateFormatter().string(from: Date().addingTimeInterval(30 * 60)))
        } else {
            answer = de ? "Das ist eine Demo: Ich beantworte hier nur die Beispielfragen." : "This is a demo: I only answer the example questions here."
        }
        try await Task.sleep(for: delay)
        await onEvent(.tool("get_states"))
        try await Task.sleep(for: delay)
        // the answer in pieces, as the service streams it
        var rest = Substring(answer)
        while !rest.isEmpty {
            let piece = rest.prefix(24)
            rest = rest.dropFirst(piece.count)
            await onEvent(.text(String(piece)))
            try await Task.sleep(for: delay / 5)
        }
        if let made {
            proposal = made
            await onEvent(.proposal(made))
        }
        let done = Assistant.Done(ok: true, subtype: "success", answer: answer, turns: 2, sessionId: "demo",
                                  proposals: made.map { [$0] } ?? [])
        await onEvent(.done(done))
        return done
    }

    public func decide(_ id: String, approve: Bool) async throws -> Assistant.Proposal {
        guard var p = proposal, p.id == id else { throw Assistant.Problem.proposalExpired }
        guard p.status == .pending else { throw Assistant.Problem.decided }
        try await Task.sleep(for: delay)
        p.status = approve ? .done : .rejected
        proposal = p
        return p
    }
}
