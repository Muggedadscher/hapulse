import HAPulseKit
import HAPulseUI
import SwiftUI

/// One connection: who answers and which way it goes. What connects by itself says so; an address of one's own is behind
/// a row of its own, for homes where that is needed.
struct ConnectionDetail: View {
    let part: Connections.Part
    let store: ConnectionsStore
    @Environment(AppModel.self) private var model
    @Environment(AppController.self) private var app
    @Environment(HomeSession.self) private var session
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(AssistantAddress.key) private var assistantAddress = ""
    @State private var sheet: ConnectionSheet?
    /// what is being typed: used once it is complete, else the sign-in would go to every address on the way there
    @State private var typed = ""
    @FocusState private var typing: Bool

    var body: some View {
        let l = model.localizer
        let state = session.connectionStates(store)[part] ?? .checking
        PageScroll(readableWidth: 700) {
            if part != .push {
                VStack(alignment: .leading, spacing: 8) {
                    tafel(state, l)
                    if let foot = foot(state) { footnote(l.t(foot)) }
                }
            }
            switch part {
            case .home: EmptyView()
            // lists instead of a tafel: a device that gets nothing is what one looks for here
            case .push: PushConnection()
            case .cameras: change("lucide.pencil", l.t("connections.change"), foot: nil, .cameras)
            case .music: change("lucide.server", l.t("connections.ownServer"), foot: l.t("connections.ownFoot"), .music)
            case .assistant: if !app.isDemo { address(l) }
            }
        }
        // its own look: the list's ends once this page covers it
        .followsConnections(store)
        .connectionSheet($sheet)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.connections.detail.\(part.rawValue)")
    }

    private func tafel(_ state: Connections.State, _ l: Localizer) -> some View {
        let on = Connections.isOn(state)
        let word = switch state {
        case .on: l.t("connections.connected")
        case .checking: l.t("connections.checking")
        case .missing: l.t("connections.notSetUp")
        case .failed, .absent: l.t("connections.unreachable")
        }
        return HPCard {
            HStack(spacing: 14) {
                HPIcon(part.icon, size: 26, strokeWidth: 1.8).foregroundStyle(.glas(.label))
                    .frame(width: 56, height: 56)
                    .background(.glas(.fill), in: Circle())
                VStack(alignment: .leading, spacing: 0) {
                    Text(name(state, l)).hpText(.footnote).foregroundStyle(.glas(.label2))
                    Text(word).hpText(.title2).foregroundStyle(.glas(.label))
                    HStack(spacing: 6) {
                        Circle().fill(.glas(on ? .green : state == .checking ? .gray : .yellow)).frame(width: 8, height: 8)
                        Text(way(state, l)).hpText(.subhead).foregroundStyle(.glas(.label2))
                            .lineLimit(2).truncationMode(.middle)
                    }
                    .opacity(way(state, l).isEmpty ? 0 : 1)
                }
                Spacer(minLength: 0)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hp.connections.tafel")
    }

    private func name(_ state: Connections.State, _ l: Localizer) -> String {
        switch (part, state) {
        case (.music, .on(.music(let version?, _))): "Music Assistant " + version
        case (.music, _): "Music Assistant"
        case (.home, .on): Connections.note(state, l)
        case (.home, _): "Home Assistant"
        case (.cameras, _): "Sentinel"
        case (.assistant, _), (.push, _): part.title(l)
        }
    }

    private func way(_ state: Connections.State, _ l: Localizer) -> String {
        switch state {
        case .on(.home): app.isDemo ? l.t("settings.connection.demoHome") : app.address?.host() ?? ""
        case .on(.cameras(let count)): l.t("glas.nvr.setup.cameras", ["count": .number(Double(count))])
        case .on(.music(_, let own)): l.t(own ? "connections.ownServer" : "connections.viaHome")
        case .on(.assistant), .on(.push): Connections.note(state, l)
        default: ""
        }
    }

    private func foot(_ state: Connections.State) -> String? {
        switch state {
        case .on(.music(_, own: false)): "connections.musicFoot"
        case .on(.assistant(ownAddress: false)): "connections.assistantFoot"
        default: nil
        }
    }

    private func change(_ icon: String, _ title: String, foot: String?, _ window: ConnectionSheet) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HPListGroup(surface: .card) {
                Button { sheet = window } label: { SettingsRow(icon: icon, title: title) { RowChevron() } }
                    .buttonStyle(.plain)
                    .hpPointer(.row)
                    .accessibilityIdentifier("hp.connections.change")
            }
            if let foot { footnote(foot) }
        }
    }

    /// The assistant's address on this device (it was a section of the settings before).
    private func address(_ l: Localizer) -> some View {
        let noted = session.settings.hapulseURL
        return VStack(alignment: .leading, spacing: 8) {
            HPListGroup(surface: .card) {
                SettingsRow(icon: "lucide.hash", title: l.t("assistant.address.label"), stacks: true) {
                    TextField(l.t("assistant.address.label"), text: $typed, prompt: Text(verbatim: noted.isEmpty ? "https://" : noted))
                        .hpText(.subhead)
                        .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .focused($typing)
                        .onSubmit { assistantAddress = typed }
                        .onChange(of: typing) { if !typing { assistantAddress = typed } }
                        .onAppear { typed = assistantAddress }
                        .onDisappear { assistantAddress = typed }
                        .accessibilityIdentifier("hp.connections.assistantAddress")
                }
            }
            footnote(noted.isEmpty ? l.t("assistant.address.none") : l.t("assistant.address.fromAdmin", ["address": .text(noted)]))
        }
    }

    private func footnote(_ text: String) -> some View {
        Text(text).hpText(.footnote).foregroundStyle(.glas(.label2)).padding(.horizontal, 16)
    }
}
