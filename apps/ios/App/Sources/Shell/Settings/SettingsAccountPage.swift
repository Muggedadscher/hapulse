import SwiftUI
import HAPulseKit
import HAPulseUI

/// Settings → "Konto und Verbindung" (web `AccountPage`): who is connected, the connection, how much of the home the
/// app sees, and signing out (or, in the demo, connecting one's own home).
struct SettingsAccountPage: View {
    @Environment(AppModel.self) private var model
    @Environment(AppController.self) private var app
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    /// "Zwei-Faktor ausschalten?"
    @State private var asksOff = false
    /// "Abmelden?": signing in again takes the password and maybe a code
    @State private var asksLeave = false

    var body: some View {
        let l = model.localizer
        PageScroll(readableWidth: 700) {
            connectionSection(l)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.settings.page.account")
        // set up or switched off elsewhere meanwhile?
        .task { _ = try? await session.twoFactor.refresh() }
        .sheet(isPresented: $asksOff) {
            QuestionSheet(title: l.t("twoFactor.offTitle"), question: l.t("twoFactor.offBody"), confirm: l.t("twoFactor.turnOff")) { turnOff() }
                .hpFeedback()
        }
        .sheet(isPresented: $asksLeave) {
            QuestionSheet(title: l.t("settings.account.signOutTitle"), question: l.t("settings.account.signOutBody"), confirm: leaveText(l)) { leave() }
                .hpFeedback()
        }
    }

    // MARK: connection

    @ViewBuilder
    private func connectionSection(_ l: Localizer) -> some View {
        let demo = app.isDemo
        let avatar = session.user.map { UserAvatar.make(user: $0, entities: session.entities.domain("person"), base: app.address) }
        let name = session.user != nil
            ? (demo ? l.t("settings.connection.demoUser") : (avatar?.name ?? "Home Assistant"))
            : (demo ? l.t("settings.connection.demoHome") : "Home Assistant")
        let locale = l.locale.rawValue
        VStack(alignment: .leading, spacing: 8) {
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

                HPListRow(l.t("settings.connection.row.status"), icon: "lucide.wifi", bare: true) {
                    HStack(spacing: 6) {
                        Circle().fill(statusColor).frame(width: 8, height: 8).accessibilityHidden(true)
                        Text(statusText(l)).hpText(.subhead).foregroundStyle(statusInk)
                    }
                }
                .accessibilityIdentifier("hp.session.status")

                if !demo, let address = app.address {
                    HPListRow(l.t("settings.connection.row.url"), icon: "lucide.hash", bare: true) {
                        Text(address.absoluteString).hpText(.subhead).foregroundStyle(.glas(.label2))
                            .lineLimit(1).truncationMode(.middle)
                    }
                }
                if !demo, app.connection == .token {
                    HPListRow(l.t("settings.connection.row.token"), icon: "lucide.hash", bare: true) {
                        Text("••••••••" + (app.tokenTail ?? "")).hpText(.subhead).foregroundStyle(.glas(.label2))
                    }
                }
                if let state = session.user?.twoFactor, state != .unavailable {
                    Button {
                        if state == .on { asksOff = true } else { nav.twoFactor = .setup }
                    } label: {
                        HPListRow(l.t("twoFactor.row"), icon: "lucide.shield-check", bare: true) {
                            HStack(spacing: 6) {
                                Text(l.t(state == .on ? "twoFactor.on" : "twoFactor.off")).hpText(.subhead).foregroundStyle(.glas(.label2))
                                HPIcon("lucide.chevron-right", size: 16, strokeWidth: 2).foregroundStyle(.glas(.label3))
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .hpPointer(.row)
                    .accessibilityIdentifier("hp.settings.twofactor")
                }
                HPListRow(l.t("settings.connection.row.data"), icon: "lucide.layout-grid", bare: true) {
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
                    // nothing to lose in the demo
                    if app.isDemo { leave() } else { asksLeave = true }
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

    private func leave() { Task { await app.signOut() } }

    private func turnOff() {
        Task {
            do {
                try await session.twoFactor.turnOff()
                session.feel(.success)
            } catch {
                session.notify("twoFactor.unreachable")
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
