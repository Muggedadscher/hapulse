import SwiftUI
import HAPulseKit
import HAPulseUI

/// The house assistant (web `pages/Assistant.tsx`): questions about the house, answered by the assistant service next
/// to HAPulse as a stream. Changes come only as proposals with a card, which the service runs after "Freigeben". The
/// conversation lives on the session (`HomeSession.assistantChat`), so it keeps streaming on another page.
struct AssistantPage: View {
    @Environment(AppModel.self) private var model
    @Environment(AppController.self) private var app
    @Environment(HomeSession.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// An address entered on this device (settings); empty = the one from the admin settings.
    @AppStorage(AssistantAddress.key) private var override = ""
    @State private var page: PageState = .loading
    /// The service still writes the answer whose stream broke off.
    @State private var stillWriting = false
    @FocusState private var inputFocused: Bool
    /// The intro badge and the send button grow with the text size, like the text beside them.
    @ScaledMetric(relativeTo: .title) private var introBadge: CGFloat = 56
    @ScaledMetric(relativeTo: .body) private var sendSize: CGFloat = 34
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Answer: Equatable {
        let id: String
        let done: Bool
    }

    enum PageState: Equatable {
        case loading
        case ready(Assistant.Status)
        case problem(Assistant.Problem)
    }

    private static let examples = ["assistant.example.battery", "assistant.example.pool", "assistant.example.windows"]

    /// Where the service answers; nil without an address.
    private var base: URL? {
        AssistantAddress.base(override, session, app)
    }

    /// The service this page talks to; nil when there is none (demo home, no address).
    private var service: (any AssistantService)? { AssistantAddress.service(override, session, app, model) }

    private var connected: Bool { if case .connected = session.status { true } else { false } }
    private var chat: AssistantChat { session.assistantChat }

    var body: some View {
        let l = model.localizer
        Group {
            if case .problem(.unavailable) = page, chat.messages.isEmpty {
                unavailable(l)
            } else {
                thread(l)
            }
        }
        .containerBackground(.glas(.bg), for: .navigation)
        .toolbar {
            if !chat.messages.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    let chat = chat
                    Button(l.t("assistant.newChat"), systemImage: "square.and.pencil") { chat.reset() }
                        .accessibilityIdentifier("hp.assistant.new")
                }
            }
        }
        // who is asking and whether the service is there; again after a reconnect or a new address
        .task(id: "\(connected)|\(app.isDemo)|\(override)|\(session.settings.hapulseURL)") { await load() }
        .task(id: lostKey) { await followLostAnswer() }
        // the answer is there: a light tick, nothing for a failed or stopped one
        .onChange(of: chat.messages.last { $0.role == .assistant }.map { Answer(id: $0.id, done: $0.status == .done) }) { old, new in
            if let new, new.done, old == Answer(id: new.id, done: false), scenePhase == .active { session.feel(.tap) }
        }
    }

    // MARK: states

    private func load() async {
        guard let service else {
            page = .problem(.unavailable)
            return
        }
        guard app.isDemo || connected else { return }
        do {
            let status = try await service.status()
            guard !Task.isCancelled else { return }
            page = .ready(status)
            stillWriting = chat.recover(status)
            chat.syncProposals(status)
        } catch is CancellationError {
        } catch {
            guard !Task.isCancelled else { return }
            page = .problem(error as? Assistant.Problem ?? .server)
        }
    }

    private var isReady: Bool { if case .ready = page { true } else { false } }
    private var lostKey: Bool { isReady && !chat.running && chat.lostAnswer != nil && scenePhase == .active }

    /// An answer whose stream broke off (app in the background) keeps being written by the service: ask for it every
    /// few seconds while the page is in front, for at most ten minutes.
    private func followLostAnswer() async {
        guard lostKey, let service else { return }
        let until = Date().addingTimeInterval(10 * 60)
        while !Task.isCancelled, Date() < until {
            if let status = try? await service.status() {
                stillWriting = chat.recover(status)
                if !stillWriting { return }
            }
            try? await Task.sleep(for: .seconds(4))
        }
    }

    private func submit(_ text: String? = nil) {
        let q = text ?? chat.draft
        guard isReady, !chat.running, let service, !q.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        chat.send(q, via: service)
        if text == nil { chat.draft = "" }
        // the keyboard goes down so the answer has the room
        inputFocused = false
    }

    // MARK: views

    private func unavailable(_ l: Localizer) -> some View {
        let noAddress = !app.isDemo && base == nil
        return ContentUnavailableView {
            Label(l.t("assistant.unavailable.title"), systemImage: "bubble.left.and.text.bubble.right")
        } description: {
            Text(noAddress ? l.t("assistant.unavailable.noAddress") : l.t("assistant.unavailable.body"))
        }
        .accessibilityIdentifier("hp.assistant.unavailable")
    }

    private func thread(_ l: Localizer) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if chat.messages.isEmpty { intro(l) }
                    ForEach(chat.messages) { m in
                        AssistantMessageView(message: m, waiting: stillWriting && m.id == chat.lostAnswer?.answer.id,
                                             service: service)
                            .id(m.id)
                            // a question and its answer come up from the field, as in Messages
                            .transition(.asymmetric(insertion: .offset(y: 32).combined(with: .opacity), removal: .opacity))
                    }
                }
                .hpAnimation(HPMotion.smooth, value: chat.messages.map(\.id))
                .padding(.horizontal, sizeClass == .compact ? 16 : 20)
                .padding(.top, 8)
                .padding(.bottom, 16)
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
            // the intro from the top, a conversation from its newest message
            .defaultScrollAnchor(chat.messages.isEmpty ? .top : .bottom)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: chat.messages.last) { old, last in
                guard let last else { return }
                // to a new message in one move, along with an answer that grows in small steps
                let motion = old?.id == last.id ? Animation.easeOut(duration: 0.2) : HPMotion.smooth
                withAnimation(reduceMotion ? nil : motion) { proxy.scrollTo(last.id, anchor: .bottom) }
            }
            .safeAreaInset(edge: .bottom) { dock(l) }
        }
    }

    private func intro(_ l: Localizer) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "bubble.left.and.text.bubble.right")
                .font(.system(.title, weight: .light))
                .foregroundStyle(.accentPart(.accent))
                .frame(width: min(introBadge, 84), height: min(introBadge, 84))
                .background(.accentPart(.accentSoft), in: Circle())
                .accessibilityHidden(true)
            Text(page.greeting(l)).hpText(.title2).foregroundStyle(.glas(.label)).hpCounting(page.greeting(l))
            Text(l.t("assistant.intro")).hpText(.body).foregroundStyle(.glas(.label2))
            Text(l.t("assistant.examples")).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label2))
                .padding(.top, 4)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Self.examples, id: \.self) { key in
                    Button { submit(l.t(key)) } label: {
                        Text(l.t(key)).hpText(.subhead).foregroundStyle(.accentPart(.accentInk))
                            .multilineTextAlignment(.leading)
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .background(.glas(.card), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(!isReady)
                    .hpPointer(.row)
                }
            }
        }
        .padding(.top, 12)
        .accessibilityIdentifier("hp.assistant.intro")
    }

    private func dock(_ l: Localizer) -> some View {
        VStack(spacing: 6) {
            switch page {
            case .loading: Text(l.t("assistant.loading")).hpText(.footnote).foregroundStyle(.glas(.label2))
            case .problem(let p): Text(l.t("assistant.problem.\(p.rawValue)")).hpText(.footnote).foregroundStyle(.glas(.redInk))
                .accessibilityIdentifier("hp.assistant.problem")
            case .ready: EmptyView()
            }
            HStack(alignment: .center, spacing: 8) {
                TextField(l.t("assistant.placeholder"), text: Bindable(chat).draft, axis: .vertical)
                    .lineLimit(1...6)
                    .hpText(.body)
                    .focused($inputFocused)
                    .disabled(!isReady)
                    .onChange(of: chat.draft) { _, v in if v.count > 4000 { chat.draft = String(v.prefix(4000)) } }
                    .accessibilityLabel(l.t("assistant.inputLabel"))
                    .accessibilityIdentifier("hp.assistant.input")
                    .padding(.leading, 16).padding(.vertical, 10)
                Button {
                    submit()
                } label: {
                    Image(systemName: "arrow.up").font(.system(.body, weight: .bold))
                        .frame(width: min(sendSize, 50), height: min(sendSize, 50))
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.circle)
                .disabled(!isReady || chat.running || chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel(l.t("assistant.send"))
                .accessibilityIdentifier("hp.assistant.send")
                .padding(4)
            }
            .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            Text(l.t(page.writes ? "assistant.noteWrites" : "assistant.note"))
                .hpText(.caption1).foregroundStyle(.glas(.label3))
                .multilineTextAlignment(.center)
        }
        .hpRowsMove(page)
        .padding(.horizontal, sizeClass == .compact ? 12 : 20)
        .padding(.bottom, 8)
        .frame(maxWidth: 700)
        .frame(maxWidth: .infinity)
    }
}

private extension AssistantPage.PageState {
    func greeting(_ l: Localizer) -> String {
        if case .ready(let s) = self, !s.userName.isEmpty { return l.t("assistant.greeting", ["name": .text(s.userName)]) }
        return l.t("assistant.title")
    }

    var writes: Bool { if case .ready(let s) = self { s.writes == true } else { false } }
}

/// The address entered on this device for the assistant service (settings), in `UserDefaults`.
@MainActor
enum AssistantAddress {
    static let key = "hp.assistantUrl"

    /// Where the service is: the address entered here, else the one from the admin settings.
    static func base(_ override: String, _ session: HomeSession, _ app: AppController) -> URL? {
        Assistant.base(override: override, fromSettings: session.settings.hapulseURL,
                       httpAllowed: app.address?.scheme?.lowercased() == "http")
    }

    static func service(_ override: String, _ session: HomeSession, _ app: AppController, _ model: AppModel) -> (any AssistantService)? {
        if app.isDemo { return model.demoAssistant ? model.demoService : nil }
        guard let base = base(override, session, app) else { return nil }
        return AssistantServices.shared.http(base: base, client: session.client)
    }
}

/// One message: the question as a bubble on the right, the answer on the left with its proposals.
struct AssistantMessageView: View {
    let message: AssistantChat.Message
    /// the stream broke off, the service still writes the answer
    let waiting: Bool
    let service: (any AssistantService)?
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer
        if message.role == .user {
            HStack {
                Spacer(minLength: 48)
                Text(message.text).hpText(.body).foregroundStyle(.accentPart(.onAccentInk))
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(.accentPart(.accentInk), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .textSelection(.enabled)
            }
            .accessibilityIdentifier("hp.assistant.question")
        } else {
            let working = (message.status == .running && message.text.isEmpty) || waiting
            let words = l.t("assistant.working") + (message.lookups > 0 ? " · " + l.t("assistant.lookups", ["count": .number(Double(message.lookups))]) : "")
            VStack(alignment: .leading, spacing: 10) {
                if working {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(words).hpText(.subhead).foregroundStyle(.glas(.label2)).hpCounting(words)
                    }
                    .accessibilityIdentifier("hp.assistant.working")
                } else if !message.text.isEmpty {
                    AssistantMarkdownView(text: message.text)
                }
                if message.status == .error, let p = message.problem, !waiting {
                    Text(l.t(p.key)).hpText(.footnote)
                        .foregroundStyle(p == .aborted ? .glas(.label2) : .glas(.redInk))
                        .accessibilityIdentifier("hp.assistant.answerProblem")
                }
                let chat = session.assistantChat
                ForEach(message.proposals, id: \.self) { id in
                    if let p = chat.proposals[id] {
                        ProposalCard(proposal: p, problem: chat.decisionProblems[id]) { approve in
                            guard let service else { return }
                            Task { await chat.decide(id, approve: approve, via: service) }
                        }
                    }
                }
            }
            .hpStateFade(working)
            // a proposal comes, is approved and carried out: its card and what is in it move along
            .hpRowsMove(message.proposals.map { session.assistantChat.proposals[$0]?.status })
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.glas(.card), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hp.assistant.answer")
        }
    }
}

/// The answer's Markdown (`AssistantMarkdown`): built from text runs only, never from HTML.
struct AssistantMarkdownView: View {
    let text: String

    static func attributed(_ parts: [AssistantMarkdown.Inline]) -> AttributedString {
        var out = AttributedString()
        for p in parts {
            switch p {
            case .text(let t): out += AttributedString(t)
            case .strong(let t):
                var a = AttributedString(t)
                a.inlinePresentationIntent = .stronglyEmphasized
                out += a
            case .em(let t):
                var a = AttributedString(t)
                a.inlinePresentationIntent = .emphasized
                out += a
            case .code(let t):
                var a = AttributedString(t)
                a.inlinePresentationIntent = .code
                out += a
            }
        }
        return out
    }

    /// The lines of a paragraph, one under the other.
    static func paragraph(_ lines: [[AssistantMarkdown.Inline]]) -> AttributedString {
        var a = AttributedString()
        for (i, line) in lines.enumerated() {
            if i > 0 { a += AttributedString("\n") }
            a += attributed(line)
        }
        return a
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(AssistantMarkdown.parse(text).enumerated()), id: \.offset) { _, block in
                switch block {
                case .h(let inline):
                    Text(Self.attributed(inline)).hpText(.headline).foregroundStyle(.glas(.label))
                case .p(let lines):
                    Text(Self.paragraph(lines)).hpText(.body).foregroundStyle(.glas(.label))
                case .ul(let items):
                    list(items.map { ("•", $0) })
                case .ol(let items, let start):
                    list(items.enumerated().map { ("\(start + $0.offset).", $0.element) })
                }
            }
        }
        .textSelection(.enabled)
    }

    private func list(_ rows: [(String, [AssistantMarkdown.Inline])]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(row.0).hpText(.body).foregroundStyle(.glas(.label2)).monospacedDigit()
                    Text(Self.attributed(row.1)).hpText(.body).foregroundStyle(.glas(.label))
                }
            }
        }
    }
}
