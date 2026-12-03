import SwiftUI
import HAPulseKit
import HAPulseUI

/// Settings, stage 2 part: appearance (auto/light/dark), accent, language and the connection (who is connected,
/// sign out). Further sections follow with their stages.
struct SettingsPage: View {
    @Environment(AppModel.self) private var model
    @Environment(AppController.self) private var app
    @Environment(HomeSession.self) private var session

    var body: some View {
        @Bindable var model = model
        let l = model.localizer
        PageScroll {
            PageChips()
            VStack(alignment: .leading, spacing: 8) {
                Text(l.t("settings.appearance.mode.label")).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label2))
                    .padding(.horizontal, 16)
                    .accessibilityAddTraits(.isHeader)
                HPSegment([HPSegmentOption(AppearanceMode.auto, title: l.t("settings.appearance.mode.auto")),
                           HPSegmentOption(AppearanceMode.light, title: l.t("settings.appearance.mode.light")),
                           HPSegmentOption(AppearanceMode.dark, title: l.t("settings.appearance.mode.dark"))],
                          selection: $model.appearance, size: .large)
                    .accessibilityLabel(l.t("settings.appearance.mode.groupAria"))
            }
            .accessibilityIdentifier("hp.scene.settings")

            glassSection(l)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(l.t("settings.appearance.accent.label")).hpText(.body).foregroundStyle(.glas(.label))
                    Circle().fill(.accentPart(.accent)).frame(width: 12, height: 12).accessibilityHidden(true)
                    Spacer()
                    if model.accentHue != nil, session.canChangeAccent {
                        Button(l.t("settings.appearance.accent.reset")) { model.accentHue = nil }
                            .hpText(.subhead)
                            .foregroundStyle(.accentPart(.accentInk))
                            .frame(minHeight: 44)
                    }
                }
                HPHueSlider(hue: Binding(get: { model.accentHue ?? 35 }, set: { model.accentHue = $0 }),
                            label: l.t("settings.appearance.accent.hueAria"))
                    .disabled(!session.canChangeAccent)
                    .opacity(session.canChangeAccent ? 1 : 0.5)
                if session.managed {
                    // the accent is the admin's while the settings are managed for everybody
                    Text(l.t("globalSettings.managedHint")).hpText(.footnote).foregroundStyle(.glas(.label2))
                        .padding(.bottom, 4)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.glas(.group), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            // the slider moves freely; the accent is saved once it rests (the web waits 750 ms too)
            .task(id: model.accentHue) {
                // an accent from a start option (tests) is never saved
                guard session.canChangeAccent, !model.fixedAccent, model.accentHue != session.settings.accentHue else { return }
                try? await Task.sleep(for: .milliseconds(750))
                if !Task.isCancelled { session.updateUser(.init(accentHue: .some(model.accentHue))) }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(l.t("settings.language.label")).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label2))
                    .padding(.horizontal, 16)
                    .accessibilityAddTraits(.isHeader)
                HPListGroup {
                    languageRow("auto", title: l.t("settings.language.auto"))
                    ForEach(AppLocale.allCases, id: \.self) { locale in
                        languageRow(locale.rawValue, title: locale.label)
                    }
                }
            }

            connectionSection(l)

            aboutSection(l)
        }
    }

    // MARK: glass

    /// Strength of the glass and "reduce transparency": the admin's for everybody. Everybody sees them; an admin
    /// changes them here while the settings are not managed for all (then the web does, until the app writes
    /// `hapulse:global`).
    @ViewBuilder
    private func glassSection(_ l: Localizer) -> some View {
        let can = session.canChangeGlass
        VStack(alignment: .leading, spacing: 8) {
            header(l.t("glas.strength.label"))
            HPSegment(GlasStrength.allCases.map { HPSegmentOption($0, title: l.t("glas.strength.\($0.rawValue)")) },
                      selection: Binding(get: { session.settings.glassStrength },
                                         set: { session.updateUser(.init(glassStrength: $0)) }),
                      size: .large)
                .accessibilityLabel(l.t("glas.strength.groupAria"))
                .accessibilityIdentifier("hp.settings.strength")
            HPListGroup {
                HPListRow(l.t("glas.reduceTransparency.label"), subtitle: l.t("glas.reduceTransparency.hint"),
                          icon: "lucide.contrast", tone: .blue) {
                    Toggle(l.t("glas.reduceTransparency.label"),
                           isOn: Binding(get: { session.settings.reduceTransparency },
                                         set: { session.updateUser(.init(reduceTransparency: $0)) }))
                        .labelsHidden()
                        .tint(GlasStyle(.switchOn))
                        .accessibilityIdentifier("hp.settings.reduce")
                }
            }
            if session.managed {
                footnote(l.t("globalSettings.mode.hintGlobal"))
            } else if !session.isAdmin {
                footnote(l.t("glas.style.adminOnly"))
            }
        }
        .disabled(!can)
        .opacity(can ? 1 : 0.6)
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

                HPListRow(l.t("settings.connection.row.status"), icon: "lucide.wifi", tone: .blue) {
                    HStack(spacing: 6) {
                        Circle().fill(statusColor).frame(width: 8, height: 8).accessibilityHidden(true)
                        Text(statusText(l)).hpText(.subhead).foregroundStyle(statusInk)
                    }
                }
                .accessibilityIdentifier("hp.session.status")

                if !demo, let address = app.address {
                    HPListRow(l.t("settings.connection.row.url"), icon: "lucide.hash") {
                        Text(address.absoluteString).hpText(.subhead).foregroundStyle(.glas(.label2))
                            .lineLimit(1).truncationMode(.middle)
                    }
                }
                if !demo, app.connection == .token {
                    HPListRow(l.t("settings.connection.row.token"), icon: "lucide.hash") {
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
                        HPListRow("github.com/Muggedadscher/hapulse", icon: "lucide.folder-git-2") {
                            HPIcon("lucide.external-link", size: 16, strokeWidth: 1.75).foregroundStyle(.glas(.label3))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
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

    private func languageRow(_ value: String, title: String) -> some View {
        let chosen = model.languagePref == value
        return Button {
            model.languagePref = value
            session.updateUser(.init(language: value))
        } label: {
            HPListRow(title) {
                if chosen {
                    HPIcon("lucide.check", size: 18, strokeWidth: 2.25).foregroundStyle(.accentPart(.accentInk))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // the language is the user's setting in Home Assistant: no change before its documents are read
        .disabled(!session.canSaveSettings)
        .opacity(session.canSaveSettings ? 1 : 0.5)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
