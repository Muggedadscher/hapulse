import HAPulseKit
import HAPulseUI
import SentinelKit
import SwiftUI

/// The page "Verbindungen" in the settings, for admins (rules in `Home/Connections.swift`): what HAPulse is connected to,
/// drawn as lines that find their way from HAPulse to the home, the cameras, the music and the assistant, and as a list.
/// Only what does not connect by itself has something to set up. Whether everybody in the house uses it stands below.
struct ConnectionsPage: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @State private var store: ConnectionsStore
    /// false where the settings give the page its title (`SettingsDetail`)
    private let titled: Bool
    @State private var part: Connections.Part?
    @State private var sheet: ConnectionSheet?
    /// the switch while its change is being saved
    @State private var sharing: Bool?
    /// whose token this device does not have, so that nothing can be shared
    @State private var unshared: Connections.Part?

    init(store: ConnectionsStore = ConnectionsStore(), titled: Bool = true) {
        _store = State(initialValue: store)
        self.titled = titled
    }

    var body: some View {
        if titled {
            page.pageTitle(model.localizer.t("settings.page.connections"), pushed: true).hpPageToolbar()
        } else {
            page
        }
    }

    private var page: some View {
        let l = model.localizer
        let states = session.connectionStates(store)
        return PageScroll(readableWidth: 700) {
            ConnectionsHead(states: states, shared: session.sharesTokens)
            HPListGroup(separatorInset: 52, surface: .card) {
                ForEach(Connections.shown(states)) { row($0, states[$0] ?? .checking, l) }
            }
            share(l)
        }
        .followsConnections(store)
        .navigationDestination(item: $part) { part in
            ConnectionDetail(part: part, store: store).pageTitle(part.title(l), pushed: true).hpPageToolbar()
        }
        .connectionSheet($sheet)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.connections")
    }

    @ViewBuilder
    private func row(_ part: Connections.Part, _ state: Connections.State, _ l: Localizer) -> some View {
        let note = Connections.note(state, l)
        if state == .missing, let window = ConnectionSheet(part) {
            SettingsRow(icon: part.icon, title: part.title(l), note: note, stacks: true) {
                Button { sheet = window } label: {
                    HPWordText(l.t("glas.nvr.setup.start"), style: .subhead, weight: .semibold, lineLimit: 1, smallest: 0.5)
                        .foregroundStyle(.accentPart(.onProminent))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 34)
                        .background(.accentPart(.prominent), in: Capsule())
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(HPPressButtonStyle())
                .accessibilityLabel("\(part.title(l)), \(l.t("glas.nvr.setup.start"))")
                .accessibilityIdentifier("hp.connections.\(part.rawValue).setup")
            }
        } else {
            Button { self.part = part } label: {
                SettingsRow(icon: part.icon, title: part.title(l), note: note, warns: state == .failed) { RowChevron() }
            }
            .buttonStyle(.plain)
            .hpPointer(.row)
            .accessibilityIdentifier("hp.connections.\(part.rawValue)")
        }
    }

    @ViewBuilder
    private func share(_ l: Localizer) -> some View {
        let on = sharing ?? session.sharesTokens
        VStack(alignment: .leading, spacing: 8) {
            if session.canShareTokens {
                HPListGroup(surface: .card) {
                    HStack(spacing: 14) {
                        HPIcon("lucide.users", size: 22, strokeWidth: 1.75).foregroundStyle(.glas(.label2)).accessibilityHidden(true)
                        Toggle(l.t("connections.share"), isOn: Binding(get: { on }, set: { share($0) }))
                            .hpSwitch()
                            .hpText(.body)
                            .foregroundStyle(.glas(.label))
                            .disabled(sharing != nil)
                            .accessibilityIdentifier("hp.connections.share")
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 52)
                }
            }
            if let unshared {
                Text(l.t("connections.shareMissing.\(unshared.rawValue)"))
                    .hpText(.footnote).foregroundStyle(.glas(.redInk)).padding(.horizontal, 16)
                    .accessibilityIdentifier("hp.connections.share.problem")
            } else if session.canSaveSettings {
                Text(l.t(session.managed ? "connections.shareFoot" : "connections.onlyYou"))
                    .hpText(.footnote).foregroundStyle(.glas(.label2)).padding(.horizontal, 16)
            }
        }
    }

    private func share(_ on: Bool) {
        guard sharing == nil else { return }
        sharing = on
        unshared = nil
        Task {
            let outcome = await session.setSharesTokens(on)
            session.feel(outcome == .saved ? .success : .failure)
            if case .missing(let part) = outcome { unshared = part }
            sharing = nil
        }
    }
}

/// The windows that set a connection up.
enum ConnectionSheet: Identifiable {
    case cameras, music
    var id: Self { self }

    init?(_ part: Connections.Part) {
        switch part {
        case .cameras: self = .cameras
        case .music: self = .music
        case .home, .assistant, .push: return nil
        }
    }
}

extension View {
    func connectionSheet(_ sheet: Binding<ConnectionSheet?>) -> some View { modifier(ConnectionSheets(sheet: sheet)) }

    /// Asks the connections how they are while the page shows, and again when something about them changes.
    func followsConnections(_ store: ConnectionsStore, active: Bool = true) -> some View { modifier(FollowsConnections(store: store, active: active)) }
}

private struct ConnectionSheets: ViewModifier {
    @Binding var sheet: ConnectionSheet?
    @Environment(HomeSession.self) private var session

    func body(content: Content) -> some View {
        content.sheet(item: $sheet) { which in
            switch which {
            case .cameras: NvrSetupSheet(address: session.settings.sentinelURL, token: session.settings.sentinelToken)
            case .music: MusicSetupSheet()
            }
        }
    }
}

private struct FollowsConnections: ViewModifier {
    let store: ConnectionsStore
    let active: Bool
    @Environment(AppModel.self) private var model
    @Environment(AppController.self) private var app
    @Environment(HomeSession.self) private var session
    @AppStorage(AssistantAddress.key) private var address = ""

    /// Everything the answers depend on.
    private struct Key: Equatable {
        let ready, registries: Bool
        let sentinel, music: [String]
        let assistant: String
        let players: Bool
        let push: String
    }

    private var key: Key {
        let c = session.settings.customization
        let connected = if case .connected = session.status { true } else { false }
        return Key(ready: active && connected && session.canSaveSettings, registries: session.registries != nil,
                   sentinel: [session.settings.sentinelURL, session.settings.sentinelToken],
                   music: [c["maServerUrl"]?.string ?? "", c["maToken"]?.string ?? ""],
                   assistant: AssistantAddress.base(address, session, app)?.absoluteString ?? "",
                   players: MusicAssistant.find(session.registries) != nil,
                   push: app.isDemo ? "demo" : PushCenter.shared.origin(session) ?? "")
    }

    func body(content: Content) -> some View {
        content
            .task(id: key) { if key.ready { await check() } }
            .refreshable { [session] in
                await Task {
                    await session.refresh()
                    if key.ready { await check() }
                }.value
            }
    }

    private func check() async {
        let session = session, players = key.players, listed = key.registries
        let client = NvrAccess.client(session)
        let assistant = AssistantAddress.service(address, session, app, model), own = !address.isEmpty
        let push = PushCenter.shared.service(session)
        await store.check([
            .cameras: {
                guard let client else { return .missing }
                return (try? await client.cameras()).map { .on(.cameras($0.count)) } ?? .failed
            },
            .music: {
                guard listed || session.hasOwnMusicServer else { return .checking }
                // a home without its players has no Music Assistant to look for, unless a server of its own is saved
                guard players || session.hasOwnMusicServer else { return .absent }
                return Connections.music(await session.musicLink(), players: players)
            },
            .assistant: {
                guard let assistant else { return own ? .failed : .absent }
                do { _ = try await assistant.status() } catch {
                    return Connections.assistant(error as? Assistant.Problem ?? .server, ownAddress: own)
                }
                return Connections.assistant(nil, ownAddress: own)
            },
            .push: {
                guard let push else { return .absent }
                do { return Connections.push(.success(try await push.overview())) } catch { return Connections.push(.failure(error)) }
            },
        ])
    }
}

extension HomeSession {
    /// The answers with the home's own state, which is known without asking; what nobody has answered yet is open.
    func connectionStates(_ store: ConnectionsStore) -> [Connections.Part: Connections.State] {
        var out = store.states
        for part in Connections.Part.allCases where out[part] == nil { out[part] = .checking }
        out[.home] = switch status {
        case .connected(let version): .on(.home(version: version))
        case .idle, .connecting: .checking
        case .disconnected, .authFailed: .failed
        }
        return out
    }
}

/// A row of a settings list: symbol without a surface, name, a line below it, and what stands at its end.
struct SettingsRow<Trailing: View>: View {
    let icon: String
    let title: String
    var note: String?
    /// something is wrong: the note says so in colour
    var warns = false
    /// what stands at the end is wide (a button, a field): at the accessibility text sizes it moves below the name
    var stacks = false
    @ViewBuilder let trailing: () -> Trailing
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let below = stacks && typeSize.isAccessibilitySize
        HStack(spacing: 14) {
            HPIcon(icon, size: 22, strokeWidth: 1.75).foregroundStyle(.glas(.label2)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    // never broken inside a word
                    HPWordText(title, style: .body, lineLimit: 10, smallest: typeSize.isAccessibilitySize ? 0.5 : 0.8)
                        .foregroundStyle(.glas(.label))
                    if let note {
                        Text(note).hpText(.footnote).foregroundStyle(.glas(warns ? .warnInk : .label2))
                    }
                }
                .multilineTextAlignment(.leading)
                .accessibilityElement(children: .combine)
                if below { trailing() }
            }
            Spacer(minLength: 8)
            if !below { trailing() }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: note == nil ? 52 : 62)
        .contentShape(Rectangle())
    }
}
