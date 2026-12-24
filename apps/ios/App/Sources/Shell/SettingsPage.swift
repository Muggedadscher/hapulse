import SwiftUI
import HAPulseKit
import HAPulseUI

/// Settings, stage 2 part: the language (a row into the app's iOS settings) and the connection (who is connected,
/// sign out), for admins the way to the connections (`ConnectionsPage`). Light/dark, glass and transparency follow iOS, the accent is set in the web; further sections follow
/// with their stages.
struct SettingsPage: View {
    @Environment(AppModel.self) private var model
    @Environment(AppController.self) private var app
    @Environment(HomeSession.self) private var session
    /// The assistant's address entered on this device (empty: the one from the admin settings).
    @AppStorage(AssistantAddress.key) private var assistantAddress = ""
    @State private var connections = ConnectionsStore()
    /// the section stays while its field is empty for a moment
    @State private var hadAddress = UserDefaults.standard.string(forKey: AssistantAddress.key)?.isEmpty == false

    var body: some View {
        let l = model.localizer
        PageScroll(readableWidth: 700) {
            // Apple-like: no chips here, and what iOS already settles (light/dark, transparency, language) is not
            // asked again. The app follows the system; the language is chosen in the iOS settings of the app.
            VStack(alignment: .leading, spacing: 8) {
                HPListGroup {
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    } label: {
                        HPListRow(l.t("settings.language.label"), icon: "lucide.languages", tone: .accent) {
                            HStack(spacing: 6) {
                                Text(l.locale.label).hpText(.subhead).foregroundStyle(.glas(.label2))
                                HPIcon("lucide.external-link", size: 16, strokeWidth: 1.75).foregroundStyle(.glas(.label3))
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .hpPointer(.row)
                    .accessibilityIdentifier("hp.settings.language")
                }
                footnote(l.t("settings.language.systemHint"))
            }
            .accessibilityIdentifier("hp.scene.settings")

            connectionSection(l)

            if session.isAdmin {
                adminSection(l)
            } else if !app.isDemo, session.settings.hapulseURL.isEmpty || hadAddress || !assistantAddress.isEmpty {
                // an admin has the address with the connections; for everybody else only where none was found
                assistantSection(l)
            }

            aboutSection(l)
        }
        .followsConnections(connections, active: session.isAdmin)
    }

    // MARK: administration

    private func adminSection(_ l: Localizer) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            header(l.t("settings.group.admin"))
            HPListGroup(separatorInset: 52, surface: .card) {
                NavigationLink(value: PageStep.connections) {
                    SettingsRow(icon: "lucide.cable", title: l.t("settings.page.connections")) {
                        Text(Connections.summary(session.connectionStates(connections), l)).hpText(.body).foregroundStyle(.glas(.label2))
                        RowChevron()
                    }
                }
                .buttonStyle(.plain)
                .hpPointer(.row)
                .accessibilityIdentifier("hp.settings.connections")
            }
            footnote(l.t("settings.group.adminFoot"))
        }
    }

    // MARK: assistant

    /// Where the app asks the house assistant: an admin's browser notes HAPulse's address in the admin settings; a
    /// device can enter another one (from outside, or without global management).
    private func assistantSection(_ l: Localizer) -> some View {
        let noted = session.settings.hapulseURL
        return VStack(alignment: .leading, spacing: 8) {
            header(l.t("nav.assistant"))
            HPListGroup {
                HPListRow(l.t("assistant.address.label"), icon: "lucide.hash", tone: .accent) {
                    TextField(noted.isEmpty ? "https://" : noted, text: $assistantAddress)
                        .hpText(.subhead)
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .accessibilityLabel(l.t("assistant.address.label"))
                        .accessibilityIdentifier("hp.settings.assistantAddress")
                }
            }
            footnote(noted.isEmpty ? l.t("assistant.address.none") : l.t("assistant.address.fromAdmin", ["address": .text(noted)]))
        }
    }

    // MARK: connection

    @ViewBuilder
    private func connectionSection(_ l: Localizer) -> some View {
        let demo = app.isDemo
        let avatar = session.user.map { UserAvatar.make(user: $0, entities: session.entities.entities, base: app.address) }
        let name = session.user != nil
            ? (demo ? l.t("settings.connection.demoUser") : (avatar?.name ?? "Home Assistant"))
            : (demo ? l.t("settings.connection.demoHome") : "Home Assistant")
        let locale = l.locale.rawValue
        VStack(alignment: .leading, spacing: 8) {
            header(l.t("settings.section.connection"))
            HPListGroup {
                HStack(spacing: 12) {
                    HPAvatar(initial: demo ? UserAvatar.initial(of: name) : (avatar?.initial ?? UserAvatar.initial(of: name)),
                             picture: demo ? nil : avatar?.picture, size: 44)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(name).hpText(.headline).foregroundStyle(.glas(.label))
                        HStack(spacing: 6) {
                            badge(kindText(l), strong: !demo)
                            if !demo, let user = session.user {
                                badge(user.isOwner ? l.t("settings.connection.role.owner") : l.t("settings.connection.role.user"), strong: false)
                            }
                        }
                    }
                    Spacer(minLength: 8)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .accessibilityElement(children: .combine)

                HPListRow(l.t("settings.connection.row.status"), icon: "lucide.wifi", tone: .accent) {
                    HStack(spacing: 6) {
                        Circle().fill(statusColor).frame(width: 8, height: 8).accessibilityHidden(true)
                        Text(statusText(l)).hpText(.subhead).foregroundStyle(statusInk)
                    }
                }
                .accessibilityIdentifier("hp.session.status")

                if !demo, let address = app.address {
                    HPListRow(l.t("settings.connection.row.url"), icon: "lucide.hash", tone: .accent) {
                        Text(address.absoluteString).hpText(.subhead).foregroundStyle(.glas(.label2))
                            .lineLimit(1).truncationMode(.middle)
                    }
                }
                if !demo, app.connection == .token {
                    HPListRow(l.t("settings.connection.row.token"), icon: "lucide.hash", tone: .accent) {
                        Text("••••••••" + (app.tokenTail ?? "")).hpText(.subhead).foregroundStyle(.glas(.label2))
                    }
                }
                HPListRow(l.t("settings.connection.row.data"), icon: "lucide.layout-grid", tone: .accent) {
                    Text("\(NumberFormat.format(Double(session.rooms.count), locale: locale, maxDecimals: 0)) \(l.t("settings.connection.rooms")) · \(NumberFormat.format(Double(session.entities.entities.count), locale: locale, maxDecimals: 0)) \(l.t("settings.connection.entities"))")
                        .hpText(.subhead).foregroundStyle(.glas(.label2))
                }
                if demo {
                    Text(l.t("settings.connection.demoHint")).hpText(.footnote).foregroundStyle(.glas(.label2))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                }
                Button(role: app.connection == .account ? .destructive : nil) {
                    Task { await app.signOut() }
                } label: {
                    Text(leaveText(l))
                        .hpText(.body)
                        .foregroundStyle(app.connection == .account ? AnyShapeStyle(.glas(.redInk)) : AnyShapeStyle(.accentPart(.accentInk)))
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.horizontal, 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hpPointer(.row)
                .accessibilityIdentifier("hp.session.signout")
            }
        }
    }

    /// How the session is connected (web: the badge of the connection card).
    private func kindText(_ l: Localizer) -> String {
        switch app.connection {
        case .account: l.t("settings.connection.badge.oauth")
        case .token: l.t("settings.connection.badge.token")
        case .demo, nil: l.t("settings.connection.badge.demo")
        }
    }

    /// The word on the button that ends the session: sign out (account), connect your own home (demo), disconnect
    /// (token), as in the web.
    private func leaveText(_ l: Localizer) -> String {
        switch app.connection {
        case .account: l.t("settings.connection.signOut")
        case .token: l.t("settings.connection.disconnect")
        case .demo, nil: l.t("settings.connection.connectHA")
        }
    }

    private func badge(_ text: String, strong: Bool) -> some View {
        Text(text)
            .hpText(.caption1, weight: .semibold)
            .foregroundStyle(strong ? AnyShapeStyle(.accentPart(.accentInk)) : AnyShapeStyle(.glas(.label2)))
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(strong ? AnyShapeStyle(.accentPart(.accentSoft)) : AnyShapeStyle(.glas(.fill)), in: Capsule())
    }

    private var statusColor: AnyShapeStyle {
        switch session.status {
        case .connected: AnyShapeStyle(.glas(.green))
        case .disconnected: AnyShapeStyle(.glas(.yellow))
        default: AnyShapeStyle(.glas(.gray))
        }
    }

    private var statusInk: AnyShapeStyle {
        switch session.status {
        case .connected: AnyShapeStyle(.glas(.greenInk))
        case .disconnected: AnyShapeStyle(.glas(.warnInk))
        default: AnyShapeStyle(.glas(.label2))
        }
    }

    // MARK: about

    private func aboutSection(_ l: Localizer) -> some View {
        let info = Bundle.main.infoDictionary
        let version = (info?["CFBundleShortVersionString"] as? String) ?? "–"
        let build = (info?["CFBundleVersion"] as? String).map { " (\($0))" } ?? ""
        return VStack(alignment: .leading, spacing: 8) {
            header(l.t("settings.section.about"))
            HPListGroup {
                HStack(spacing: 12) {
                    HPLogo(size: 36)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("HAPulse").hpText(.headline).foregroundStyle(.glas(.label))
                        Text(l.t("settings.about.version", ["version": .text(version + build)]))
                            .hpText(.footnote).foregroundStyle(.glas(.label2))
                    }
                    Spacer(minLength: 8)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("hp.settings.about")
                Text(l.t("settings.about.tagline")).hpText(.footnote).foregroundStyle(.glas(.label2))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                if let link = URL(string: "https://github.com/Muggedadscher/hapulse") {
                    Link(destination: link) {
                        HPListRow("github.com/Muggedadscher/hapulse", icon: "lucide.folder-git-2", tone: .accent) {
                            HPIcon("lucide.external-link", size: 16, strokeWidth: 1.75).foregroundStyle(.glas(.label3))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .hpPointer(.row)
                }
            }
        }
    }

    private func header(_ text: String) -> some View {
        Text(text).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label2))
            .padding(.horizontal, 16)
            .accessibilityAddTraits(.isHeader)
    }

    private func footnote(_ text: String) -> some View {
        Text(text).hpText(.footnote).foregroundStyle(.glas(.label2)).padding(.horizontal, 16)
    }

    private func statusText(_ l: Localizer) -> String {
        switch session.status {
        case .idle: l.t("settings.status.idle")
        case .connecting: l.t("onboarding.connecting")
        // the app also names Home Assistant's version (the web says only "connected")
        case .connected(let version): app.isDemo ? l.t("settings.status.demo") : "\(l.t("settings.status.connected")) · \(version)"
        case .disconnected: l.t("settings.status.reconnecting")
        case .authFailed: l.t("settings.status.error")
        }
    }
}
