import SwiftUI
import HAPulseKit
import HAPulseUI

/// The head card of the settings (web `SettingsTafel`): who is signed in, which home and whether it is connected (a
/// tap opens "Konto und Verbindung"), below it the figures rooms, devices and the version (tap: "Über HAPulse", long
/// press: copy). The figures roll up as on the overview, the dot of a live connection breathes.
struct SettingsTafelCard: View {
    let chosen: Bool
    let versionChosen: Bool
    let open: (SettingsPageID) -> Void
    @Environment(AppModel.self) private var model
    @Environment(AppController.self) private var app
    @Environment(HomeSession.self) private var session
    @State private var copied = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let l = model.localizer
        HPCard {
            VStack(alignment: .leading, spacing: 12) {
                Button { open(.account) } label: { head(l) }
                    .buttonStyle(.plain)
                    .hpPointer(.row)
                    .accessibilityIdentifier("hp.settings.account")
                    .accessibilityHint(l.t("settings.page.account"))
                VStack(spacing: 0) {
                    // one below the other with the accessibility text sizes, else the words break inside
                    let stacked = typeSize.isAccessibilitySize
                    let layout = stacked ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
                    layout {
                        figure(l.t("nav.rooms"), icon: "lucide.layout-grid", value: session.rooms.count, l)
                        figure(l.t("nav.devices"), icon: "lucide.cpu", value: session.deviceCount, l)
                            .overlay(alignment: stacked ? .top : .leading) {
                                Rectangle().fill(.glas(.sep)).frame(width: stacked ? nil : 0.5, height: stacked ? 0.5 : nil)
                                    .padding(.leading, stacked ? 12 : 0)
                            }
                    }
                    versionCell(l)
                        .overlay(alignment: .top) { Rectangle().fill(.glas(.sep)).frame(height: 0.5).padding(.leading, 12) }
                }
                .padding(.leading, -12)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.settings.tafel")
        .sensoryFeedback(.success, trigger: copied) { _, now in now }
    }

    // MARK: head

    private func head(_ l: Localizer) -> some View {
        let demo = app.isDemo
        let avatar = session.user.map { UserAvatar.make(user: $0, entities: session.entities.domain("person"), base: app.address) }
        let name = demo ? l.t("settings.connection.demoUser") : (avatar?.name ?? "Home Assistant")
        // the texts below the picture with the accessibility text sizes, over the full width
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 14))
        return HStack(spacing: 14) {
            layout {
                HPAvatar(initial: demo ? UserAvatar.initial(of: name) : (avatar?.initial ?? UserAvatar.initial(of: name)),
                         picture: demo ? nil : avatar?.picture, size: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(l.t(session.isAdmin ? "settings.tafel.asAdmin" : "settings.tafel.asUser"))
                        .hpText(.footnote).foregroundStyle(.glas(.label2))
                    if stacked {
                        HPWordText(name, style: .title3, weight: .bold, lineLimit: 4, smallest: 0.5).foregroundStyle(.glas(.label))
                    } else {
                        Text(name).hpText(.title3, weight: .bold).foregroundStyle(.glas(.label))
                    }
                    HStack(spacing: 6) {
                        StatusDot(tone: dotTone, breathes: isConnected)
                        Text(verbatim: "\(homeName(l)) · \(stateWord(l))").hpText(.subhead).foregroundStyle(.glas(.label2))
                    }
                }
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right").hpSymbolFont(13, weight: .semibold).foregroundStyle(.glas(.label3))
        }
        .padding(8)
        .background(chosen ? AnyShapeStyle(.accentPart(.accentSoft)) : AnyShapeStyle(.clear),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(-8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    /// web `useHomeName`: Home Assistant's name of the home, the address' host until it has answered
    private func homeName(_ l: Localizer) -> String {
        if app.isDemo { return l.t("settings.connection.demoHome") }
        return session.homeName ?? app.address?.host() ?? "Home Assistant"
    }

    private var isConnected: Bool {
        if case .connected = session.status { return true }
        return false
    }

    /// The state after the home's name, lower case as in the web ("Schleer · verbunden").
    private func stateWord(_ l: Localizer) -> String {
        let word: String = switch session.status {
        case .idle: l.t("settings.status.idle")
        case .connecting: l.t("onboarding.connecting")
        case .connected: l.t("settings.status.connected")
        case .disconnected: l.t("settings.status.reconnecting")
        case .authFailed: l.t("settings.status.error")
        }
        guard let first = word.first else { return word }
        return first.lowercased() + word.dropFirst()
    }

    private var dotTone: GlasColor {
        switch session.status {
        case .connected: .green
        case .disconnected: .yellow
        case .authFailed: .red
        default: .gray
        }
    }

    // MARK: figures

    private func figure(_ label: String, icon: String, value: Int, _ l: Localizer) -> some View {
        let text = l.number(Double(value))
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                HPIcon(icon, size: 15, strokeWidth: 2)
                Text(label).hpText(.subhead, weight: .medium)
            }
            .foregroundStyle(.glas(.label2))
            Text(verbatim: text).hpText(.title1, weight: .bold).monospacedDigit().foregroundStyle(.glas(.label))
                .hpCounting(text)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 12)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    // MARK: version

    private var version: String {
        let info = Bundle.main.infoDictionary
        return (info?["CFBundleShortVersionString"] as? String) ?? "–"
    }

    private var build: String? { Bundle.main.infoDictionary?["CFBundleVersion"] as? String }

    private func versionCell(_ l: Localizer) -> some View {
        Button { open(.about) } label: {
            HStack(alignment: .lastTextBaseline, spacing: 6) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        HPIcon("lucide.info", size: 15, strokeWidth: 2)
                        Text(l.t("settings.tafel.version")).hpText(.subhead, weight: .medium)
                    }
                    .foregroundStyle(.glas(.label2))
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(verbatim: version).hpText(.title1, weight: .bold).monospacedDigit().foregroundStyle(.glas(.label))
                        if let build { Text(verbatim: "· \(build)").hpText(.headline).foregroundStyle(.glas(.label2)) }
                    }
                }
                Spacer(minLength: 8)
                if copied {
                    Text(l.t("settings.version.copied")).hpText(.subhead).foregroundStyle(.glas(.label2))
                        .transition(.opacity)
                }
                Image(systemName: "chevron.right").hpSymbolFont(13, weight: .semibold).foregroundStyle(.glas(.label3))
            }
            .padding(.leading, 12)
            .padding(.vertical, 10)
            .background(versionChosen ? AnyShapeStyle(.accentPart(.accentSoft)) : AnyShapeStyle(.clear),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hpPointer(.row)
        .contextMenu {
            MenuEntry(l.t("settings.version.copy"), "doc.on.doc") {
                UIPasteboard.general.string = build.map { "\(version) (\($0))" } ?? version
                withAnimation(.easeOut(duration: 0.2)) { copied = true }
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    withAnimation(.easeOut(duration: 0.2)) { copied = false }
                }
            }
        }
        .accessibilityIdentifier("hp.settings.version")
    }
}

/// The dot before the connection: green and breathing while connected; still under reduced motion.
private struct StatusDot: View {
    let tone: GlasColor
    let breathes: Bool

    var body: some View {
        Circle().fill(.glas(tone)).frame(width: 8, height: 8)
            .background { HPBreathing(dot: 8, color: tone, runs: breathes, spreads: true) }
            .accessibilityHidden(true)
    }
}
