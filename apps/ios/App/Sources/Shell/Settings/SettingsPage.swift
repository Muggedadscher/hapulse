import SwiftUI
import HAPulseKit
import HAPulseUI

/// Settings as a short list with pages (draft "Einstellungen" version 2, web `pages/Settings.tsx` + `SettingsList`):
/// on top the head card (who, which home, the figures), below the groups "Für dich", "Zuhause" and "Verwaltung", each
/// row a page of its own. iPhone: the row pushes its page; iPad (regular width): the list on the left and the chosen
/// page beside it, like the iOS Settings app. The search reads page titles and the words on the pages.
struct SettingsPage: View {
    @Environment(AppModel.self) private var model
    @Environment(AppController.self) private var app
    @Environment(HomeSession.self) private var session
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(WindowNav.self) private var nav
    @Environment(DoorbellModel.self) private var doorbell
    @Environment(DeviceMode.self) private var device
    /// at the accessibility text sizes a row's value stands below its name, not in what is left beside it
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var query = ""
    /// the assistant's address entered on this device, for the row's value
    @AppStorage(AssistantAddress.key) private var assistantAddress = ""
    /// the assistant's row stays while its field is empty for a moment
    @State private var hadAddress = UserDefaults.standard.string(forKey: AssistantAddress.key)?.isEmpty == false

    var body: some View {
        let l = model.localizer
        Group {
            if sizeClass == .regular {
                HStack(alignment: .top, spacing: 0) {
                    list(l).frame(width: 400)
                    SettingsDetail(page: nav.settingsPage ?? .account, title: true)
                        .frame(maxWidth: .infinity)
                        .id(nav.settingsPage ?? .account)
                }
            } else {
                list(l)
            }
        }
        .searchable(text: $query, placement: sizeClass == .compact ? .navigationBarDrawer(displayMode: .automatic) : .toolbar,
                    prompt: Text(l.t("settings.search.placeholder")))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.scene.settings")
    }

    /// An admin has the address with the connections; everybody else can enter one where none was found.
    private var assistantOffered: Bool {
        !app.isDemo && !session.isAdmin && (session.settings.hapulseURL.isEmpty || hadAddress || !assistantAddress.isEmpty)
    }

    /// only an iPad hangs on a wall
    private var pad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    /// a home without the notification service does not show its page
    private var push: Bool { [.ready, .failed].contains(PushCenter.shared.store.phase) }

    private func open(_ page: SettingsPageID) {
        if sizeClass == .regular { nav.settingsPage = page } else { nav.pushSettings(page) }
    }

    private func isChosen(_ page: SettingsPageID) -> Bool {
        sizeClass == .regular && (nav.settingsPage ?? .account) == page
    }

    // MARK: the list

    private func list(_ l: Localizer) -> some View {
        PageScroll(readableWidth: sizeClass == .regular ? nil : 700) {
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                SettingsTafelCard(chosen: isChosen(.account), versionChosen: isChosen(.about), open: open)
                ForEach(SettingsNav.groups(assistant: assistantOffered, admin: session.isAdmin, pad: pad, push: push)) { group in
                    section(group.id, group.pages, l)
                }
            } else {
                results(l)
            }
        }
        // beside the list the page asks by itself
        .followsConnections(nav.connections, active: session.isAdmin && !isChosen(.connections))
    }

    @ViewBuilder
    private func section(_ group: SettingsGroupID, _ pages: [SettingsPageID], _ l: Localizer) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HPCardHead(l.t(group.titleKey), icon: groupIcon(group))
                .accessibilityAddTraits(.isHeader)
            HPListGroup {
                if group == .you { languageRow(l) }
                ForEach(pages) { page in pageRow(page, l) }
            }
            if group == .you {
                footnote(l.t("settings.language.systemHint"))
            } else if group == .admin {
                footnote(l.t("settings.group.adminFoot"))
            }
        }
    }

    private func groupIcon(_ group: SettingsGroupID) -> String {
        switch group {
        case .you: "lucide.user"
        case .home: "lucide.house"
        case .admin: "lucide.shield-check"
        }
    }

    /// The language is chosen in the app's iOS settings (all seven languages are registered there).
    private func languageRow(_ l: Localizer) -> some View {
        Button {
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        } label: {
            let below = typeSize.isAccessibilitySize
            HPListRow(l.t("settings.language.label"), subtitle: below ? l.locale.label : nil, icon: "lucide.languages", bare: true) {
                HStack(spacing: 6) {
                    if !below { Text(l.locale.label).hpText(.subhead).foregroundStyle(.glas(.label2)) }
                    Image(systemName: "arrow.up.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(.glas(.label3))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hpPointer(.row)
        .accessibilityIdentifier("hp.settings.language")
    }

    private func pageRow(_ page: SettingsPageID, _ l: Localizer) -> some View {
        let chosen = isChosen(page), state = value(page, l) ?? "", below = typeSize.isAccessibilitySize
        return Button { open(page) } label: {
            HPListRow(l.t(page.titleKey), subtitle: below && !state.isEmpty ? state : nil,
                      icon: pageIcon(page), symbol: pageSymbol(page), tone: chosen ? .accent : nil, bare: true) {
                HStack(spacing: 6) {
                    if !below, !state.isEmpty {
                        Text(verbatim: state).hpText(.subhead).foregroundStyle(.glas(.label2)).hpCounting(state)
                    }
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(.glas(.label3))
                }
            }
            .background(chosen ? AnyShapeStyle(.accentPart(.accentSoft)) : AnyShapeStyle(.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hpPointer(.row)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("hp.settings.row.\(page.rawValue)")
    }

    /// Lucide where the web has the symbol, an SF Symbol where icons.json has none (the assistant, as in the menu).
    private func pageIcon(_ page: SettingsPageID) -> String? {
        switch page {
        case .account: "lucide.user-round"
        case .notifications: "lucide.bell-ring"
        case .device: "lucide.monitor-smartphone"
        case .doorbell: "lucide.bell"
        case .assistant: nil
        case .rooms: "lucide.layout-grid"
        case .devices: "lucide.cpu"
        case .pages: "lucide.panel-bottom"
        case .everyone: "lucide.users"
        case .look: "lucide.palette"
        case .connections: "lucide.cable"
        case .about: "lucide.info"
        }
    }

    private func pageSymbol(_ page: SettingsPageID) -> String? {
        page == .assistant ? "bubble.left.and.text.bubble.right" : nil
    }

    /// The value a row shows on its right (Apple: every row says its state).
    private func value(_ page: SettingsPageID, _ l: Localizer) -> String? {
        switch page {
        case .assistant:
            let url = assistantAddress.isEmpty ? session.settings.hapulseURL : assistantAddress
            return url.isEmpty ? nil : (URL(string: url)?.host() ?? url)
        case .notifications: return PushCenter.shared.permission == .denied ? l.t("notify.off") : nil
        case .device: return l.t(device.wallDisplay ? "device.settings.wallDisplay" : "settings.device.normal")
        case .doorbell: return l.number(Double(doorbell.found(session, locale: Locale(identifier: l.locale.rawValue)).count), maxDecimals: 0)
        case .rooms: return l.number(Double(session.rooms.count))
        case .devices: return l.number(Double(session.deviceCount))
        case .pages: return l.number(Double(session.nav.visible.count))
        case .everyone: return session.canSaveSettings ? l.t(session.managed ? "manage.on" : "manage.off") : nil
        case .look: return AppBrand.name(session.settings.appName)
        case .connections: return Connections.summary(session.connectionStates(nav.connections), l)
        default: return nil
        }
    }

    // MARK: search

    @ViewBuilder
    private func results(_ l: Localizer) -> some View {
        let pages = SettingsNav.pages(assistant: assistantOffered, admin: session.isAdmin, pad: pad, push: push)
        let hits = SettingsNav.search(query, pages: pages) { l.t($0) }
        if hits.isEmpty {
            Text(l.t("settings.search.none")).hpText(.body).foregroundStyle(.glas(.label2))
                .frame(maxWidth: .infinity, minHeight: 120)
                .accessibilityIdentifier("hp.settings.search.none")
        } else {
            HPListGroup {
                ForEach(hits, id: \.self) { hit in
                    Button { open(hit.page) } label: {
                        HPListRow(l.t(hit.page.titleKey), subtitle: hit.key == hit.page.titleKey ? nil : l.t(hit.key),
                                  icon: pageIcon(hit.page), symbol: pageSymbol(hit.page), bare: true) {
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(.glas(.label3))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .hpPointer(.row)
                    .accessibilityIdentifier("hp.settings.hit.\(hit.page.rawValue)")
                }
            }
        }
    }

    private func footnote(_ text: String) -> some View {
        Text(text).hpText(.footnote).foregroundStyle(.glas(.label2)).padding(.horizontal, 16)
    }
}

/// A settings page the phone pushed (`PageStep.settings`).
struct PushedSettingsPage: View {
    let page: SettingsPageID
    @Environment(AppModel.self) private var model

    var body: some View {
        SettingsDetail(page: page, title: false)
            .pageTitle(model.localizer.t(page.titleKey), pushed: true)
            .hpPageToolbar()
    }
}

/// One settings page, pushed on the iPhone or beside the list on the iPad (there with its title on top, as the iOS
/// Settings app shows it in the right column).
struct SettingsDetail: View {
    let page: SettingsPageID
    let title: Bool
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav

    var body: some View {
        VStack(spacing: 0) {
            if title { head }
            switch page {
            case .account: SettingsAccountPage()
            case .notifications: PushSettingsPage()
            case .device: SettingsDevicePage()
            case .doorbell: SettingsDoorbellPage()
            case .assistant: SettingsAssistantPage()
            case .rooms: SettingsRoomsPage()
            case .devices: SettingsDevicesPage()
            case .pages: SettingsPagesPage()
            case .everyone: SettingsEveryonePage()
            case .look: SettingsLookPage()
            case .connections: ConnectionsPage(store: nav.connections, titled: false)
            case .about: SettingsAboutPage()
            }
        }
    }

    /// The title in the column; a page further in ("Geräte" → a room) has its way back beside it.
    private var head: some View {
        let l = model.localizer, scope = page == .devices ? nav.deviceScope : nil
        return Text(scope?.title(session, l) ?? l.t(page.titleKey)).hpText(.headline).foregroundStyle(.glas(.label))
            .multilineTextAlignment(.center)
            .padding(.horizontal, scope == nil ? 0 : 64)
            .frame(maxWidth: .infinity, minHeight: 44)
            .accessibilityAddTraits(.isHeader)
            .overlay(alignment: .leading) {
                if scope != nil {
                    Button { withAnimation(.snappy) { nav.deviceScope = nil } } label: {
                        HPHeadSymbol("lucide.chevron-left")
                    }
                    .buttonStyle(HPPressButtonStyle(scale: 0.94, pointer: .circle))
                    .padding(.leading, 20)
                    .accessibilityLabel(l.t("common.back"))
                    .accessibilityIdentifier("hp.settings.back")
                }
            }
    }
}
