import SwiftUI
import HAPulseKit
import HAPulseUI

// The parts of the frame around the pages (web Glas: components/glas/AvatarMenu.tsx, NotificationsSheet.tsx,
// app/glas/GlasNavGroups.tsx with PulseLogo, MoreValue.tsx's foot).

extension View {
    /// The avatar with its menu at the top right of a page (web: fixed on the phone, in the header row on the
    /// desktop; the app shows it on iPhone and iPad alike).
    func hpPageToolbar() -> some View { modifier(PageToolbar()) }
}

/// Hands the page's models on to the bar item by hand: under iOS 26 the bar item of a pushed page (a room) does not
/// inherit them and the app stops with "No Observable object found" (iOS 27 passes them on).
private struct PageToolbar: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(AppController.self) private var app
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    /// What the page in front of this bar offers to edit.
    @State private var bar = PageBar()
    /// This page is what is seen, not one of another tab or below it: only its avatar takes a window nobody tapped for.
    @State private var front = false

    func body(content: Content) -> some View {
        content.environment(bar).onAppear { front = true }.onDisappear { front = false }.toolbar {
            // pinned: the avatar keeps the corner on every page; a filter, "Bearbeiten"/"Fertig" and the iPad's search stand
            // to its left (as a plain trailing item it was pushed inwards by each of them)
            ToolbarItem(placement: .topBarPinnedTrailing) {
                AvatarMenuButton(edit: bar.edit, front: front)
                    .environment(model)
                    .environment(app)
                    .environment(session)
                    .environment(nav)
            }
            // Apple-like (App Store, Fitness): the avatar is the button, without the bar's glass capsule around it
            // (with it, the tinted avatar sat as a second circle inside the glass one)
            .sharedBackgroundVisibility(.hidden)
        }
    }
}

/// The signed-in user's avatar with the menu "Benachrichtigungen", "Einstellungen" (web `AvatarMenu`); a dot while
/// Home Assistant holds notifications or a message is unread. On the phone also "Bearbeiten" for an admin, on every page that can be edited (the web
/// has it there on the overview and the rooms): beside the avatar it would leave no room for the title. The host's account menu exists only in the web's SaaS build.
struct AvatarMenuButton: View {
    /// The page's edit mode, where it has one for this user.
    var edit: PageEdit?
    var front = true
    @Environment(AppModel.self) private var model
    @Environment(AppController.self) private var app
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// This avatar's mark for the notifications popover (iPad).
    @State private var anchorID = UUID()

    private var regular: Bool { sizeClass == .regular }

    var body: some View {
        let l = model.localizer
        let count = session.notifications.count + PushCenter.shared.messages(session).filter { !$0.read }.count
        // the demo's user is "Demo-Benutzer" here as in the settings: one initial everywhere
        let demoName = l.t("settings.connection.demoUser")
        let avatar = session.user.map {
            app.isDemo ? UserAvatar(name: demoName, initial: UserAvatar.initial(of: demoName), picture: nil)
                : UserAvatar.make(user: $0, entities: session.entities.domain("person"), base: app.address)
        }
        let account = avatar.map { l.t("glas.avatar.account", ["name": .text($0.name)]) } ?? l.t("glas.avatar.accountNoName")
        let label = count > 0
            ? l.t("glas.avatar.labelUnread", ["account": .text(account), "count": .number(Double(count))])
            : l.t("glas.avatar.label", ["account": .text(account)])
        Menu {
            Button {
                nav.notificationsAnchor = regular ? anchorID : nil
                nav.notificationsSource = "avatar.\(anchorID)"
                nav.notificationsOpen = true
            } label: {
                // the count as the menu item's second line (iOS menus show no badges), not "(3)" in the title,
                // which wrapped. Icon and Texts straight in the button label: inside a `Label` title the second Text was dropped.
                Image(systemName: "bell")
                Text(l.t("glas.avatar.notifications"))
                if count > 0 { Text(l.t("glas.notifications.unread", ["count": .number(Double(count))])) }
            }
            .accessibilityIdentifier("hp.avatar.notifications")
            // the iPad has the button in the bar; while editing, "Fertig" stands there on the phone, too
            if !regular, let edit, !edit.running {
                Button { HPMotion.run(.snappy) { edit.editing.wrappedValue = true } } label: {
                    Label(l.t("glas.avatar.edit"), systemImage: "pencil")
                }
                .accessibilityHint(l.t("editToggle.editTitle"))
                .accessibilityIdentifier("hp.avatar.edit")
            }
            Button {
                nav.detailID = nil
                nav.open(.settings, compact: sizeClass == .compact, more: session.nav.more)
            } label: {
                Label(l.t("nav.settings"), systemImage: NavPage.settings.symbol)
            }
            .accessibilityIdentifier("hp.avatar.settings")
        } label: {
            ZStack(alignment: .topTrailing) {
                if let avatar {
                    HPAvatar(initial: avatar.initial, picture: avatar.picture, size: 36)
                } else {
                    HPIcon("lucide.user-round", size: 20, strokeWidth: 1.75).hpSymbolsFixed().foregroundStyle(.glas(.label))
                        .frame(width: 36, height: 36)
                        .background(.glas(.fill), in: Circle())
                }
                if count > 0 {
                    // web `g-avatar__dot`: 11, badge red, a ring in the page colour
                    Circle().fill(.glas(.badge))
                        .frame(width: 11, height: 11)
                        .overlay(Circle().stroke(.glas(.bg), lineWidth: 2))
                        .offset(x: 2, y: -2)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .hpAnimation(HPMotion.snappy, value: count > 0)
        }
        .tint(GlasStyle.glas(.label))
        .hpWindowSource("avatar.\(anchorID)")
        .accessibilityLabel(label)
        .accessibilityIdentifier("hp.avatar")
        // iPad: the notifications as a popover at the avatar (the iPhone's sheet is the shell's)
        .popover(isPresented: Binding(get: { regular && nav.notificationsOpen && nav.notificationsAnchor == anchorID },
                                      set: { if !$0 { nav.notificationsOpen = false } }),
                 arrowEdge: .top) {
            NotificationsSheet(popover: true)
                .environment(model)
                .environment(app)
                .environment(session)
                .environment(nav)
        }
        .onAppear(perform: claimPopover)
        .onChange(of: nav.notificationsOpen) { claimPopover() }
        .onChange(of: front) { claimPopover() }
    }

    /// Opened without a tap on an avatar (a tapped notification, start option): the avatar on screen presents.
    private func claimPopover() {
        if regular, front, nav.notificationsOpen, nav.notificationsAnchor == nil { nav.notificationsAnchor = anchorID }
    }
}

/// Home Assistant's notifications as a sheet on the iPhone, a popover at the avatar on the iPad (web `NotificationsSheet` in Glas): "N ungelesen" (Home Assistant has no
/// read state: a notification counts until it is dismissed), "N Benachrichtigungen" with "Alle verwerfen", the rows
/// newest first with title, text and time, × per row; a row swipes to the left to "Verwerfen". Better than the web:
/// the text's Markdown (Home Assistant writes links and bold) is shown formatted, links to Home Assistant's own pages
/// open there. Above them the messages the house assistant has passed on (`MessagesSection`), which stay until they are
/// deleted; "Alle verwerfen" does not touch them.
struct NotificationsSheet: View {
    /// Shown as the iPad's popover at the avatar: a fixed size instead of the sheet's heights.
    var popover = false
    @Environment(AppModel.self) private var model
    @Environment(AppController.self) private var app
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    /// All messages are shown, not only the newest.
    @State private var all = false
    /// The messages that have been in the list since it opened: they count as read when it closes.
    @State private var shown: Set<String> = []

    var body: some View {
        let l = model.localizer
        let rows = session.notifications
        let count = rows.count
        let messages = PushCenter.shared.messages(session)
        let visible = all ? messages : Array(messages.prefix(MessagesSection.newest))
        let unread = count + messages.filter { !$0.read }.count
        VStack(spacing: 0) {
            // stands still: a tapped notification scrolls the list to its message, × and title stay in sight
            HPDetailHeader(title: l.t("notifications.title"),
                           subtitle: unread > 0 ? l.t("glas.notifications.unread", ["count": .number(Double(unread))]) : l.t("glas.notifications.none"),
                           closeLabel: l.t("common.close")) { nav.notificationsOpen = false }
                .accessibilityIdentifier("hp.scene.notifications")
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 0) {
                        if !messages.isEmpty {
                            MessagesSection(messages: visible, total: messages.count) { all = true }
                                .padding(.horizontal, 16)
                                .padding(.bottom, count > 0 ? 20 : 24)
                                .transition(HPMotion.swap)
                        }
                        Group {
                            if count == 0, !messages.isEmpty {
                                EmptyView()
                            } else if count == 0 {
                                ChipWindowEmpty(icon: "lucide.bell-off", title: l.t("notifications.empty"), text: l.t("glas.notifications.emptyHint"))
                                    .accessibilityIdentifier("hp.notifications.empty")
                                    .transition(HPMotion.swap)
                            } else {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack(spacing: 8) {
                                        Text(l.t("glas.notifications.count", ["count": .number(Double(count))]))
                                            .hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label2))
                                        Spacer(minLength: 8)
                                        Button(l.t("glas.notifications.dismissAll")) { session.dismissAllNotifications() }
                                            .hpText(.subhead, weight: .semibold)
                                            .foregroundStyle(.accentPart(.accentInk))
                                            .frame(minHeight: 44)
                                            .accessibilityIdentifier("hp.notifications.dismissAll")
                                    }
                                    .padding(.horizontal, 4)
                                    // the times move on by themselves ("vor 3min" → "vor 4min")
                                    TimelineView(.everyMinute) { context in
                                        HPListGroup {
                                            ForEach(rows) { n in
                                                NotificationRow(notification: n, base: app.isDemo ? nil : app.address, now: max(context.date, .now))
                                                    // no full swipe: as in the web, pulling through never runs the action
                                                    // (dismissing cannot be undone), the action runs on a tap
                                                    .hpSwipeAction(l.t("glas.swipe.dismiss"), tone: .delete) {
                                                        session.dismissNotification(n.id)
                                                    }
                                                    .hpMenuRow()
                                                    .contextMenu {
                                                        Button(role: .destructive) {
                                                            session.dismissNotification(n.id)
                                                        } label: {
                                                            Label(l.t("glas.swipe.dismiss"), systemImage: "xmark")
                                                        }
                                                    }
                                            }
                                        }
                                    }
                                }
                                .transition(HPMotion.swap)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 24)
                    }
                    .id(Self.top)
                    .hpRowsMove(rows.map(\.id) + visible.map(\.id))
                }
                .swipeActionsContainer()
                // the message whose notification was tapped, as soon as it is there
                .task(id: Aim(message: nav.notificationsMessage, known: messages.map(\.id))) {
                    guard let id = nav.notificationsMessage, let place = messages.firstIndex(where: { $0.id == id }) else { return }
                    if place >= MessagesSection.newest { all = true }
                    try? await Task.sleep(for: .milliseconds(350)) // the window opens, the list grows
                    guard !Task.isCancelled else { return }
                    HPMotion.run(HPMotion.smooth) { reader.scrollTo(place > 0 ? MessagesSection.mark(id) : Self.top, anchor: .top) }
                    nav.notificationsMessage = nil
                }
            }
        }
        .onChange(of: visible.map(\.id), initial: true) { _, ids in shown.formUnion(ids) }
        .onDisappear { PushCenter.shared.markRead(shown, session) }
        .background(.glas(.sheetSolid))
        .frame(idealWidth: popover ? 420 : nil, idealHeight: popover ? 560 : nil)
        .presentationDetents([.medium, .large])
        .hpSheetSurface()
        .hpFeedback() // the sheet covers its window: a failed dismiss shows here
    }

    private static let top = "top"

    private struct Aim: Equatable {
        let message: String?
        let known: [String]
    }
}

/// The messages from people in the house, sent by the house assistant: who, the whole text, when; a red dot while unread.
/// Deleted one by one, with × or by swiping, never all at once.
private struct MessagesSection: View {
    static let newest = 3
    static func mark(_ id: String) -> String { "message.\(id)" }
    /// The text begins here, the dot stands before it.
    private static let inset: CGFloat = 26

    let messages: [Push.Message]
    let total: Int
    let showAll: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer
        VStack(alignment: .leading, spacing: 8) {
            Text(l.t("glas.messages.title"))
                .hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label2))
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 4)
            TimelineView(.everyMinute) { context in
                HPListGroup(separatorInset: Self.inset, separatorGrows: false) {
                    ForEach(messages) { m in
                        row(m, l, now: max(context.date, .now))
                            .id(Self.mark(m.id))
                            .hpSwipeAction(l.t("glas.swipe.delete"), tone: .delete) { PushCenter.shared.delete(m, session) }
                            .hpMenuRow()
                            .contextMenu {
                                Button { UIPasteboard.general.string = m.text } label: { Label(l.t("settings.version.copy"), systemImage: "doc.on.doc") }
                                Button(role: .destructive) { PushCenter.shared.delete(m, session) } label: {
                                    Label(l.t("glas.swipe.delete"), systemImage: "trash")
                                }
                            }
                    }
                    if total > messages.count {
                        Button(action: showAll) {
                            Text(l.t("glas.messages.all", ["total": .number(Double(total))]))
                                .hpText(.subhead, weight: .semibold)
                                .foregroundStyle(.accentPart(.accentInk))
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .padding(.leading, Self.inset)
                                .padding(.trailing, 16)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("hp.messages.all")
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.messages")
    }

    private func row(_ m: Push.Message, _ l: Localizer, now: Date) -> some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(m.from).hpText(.headline).foregroundStyle(.glas(.label))
                    .overlay(alignment: .leading) {
                        if !m.read {
                            Circle().fill(.glas(.badge)).frame(width: 10, height: 10).offset(x: -16)
                                .accessibilityLabel(l.t("glas.messages.unread"))
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                Text(m.text).hpText(.subhead).foregroundStyle(.glas(.label))
                    .fixedSize(horizontal: false, vertical: true)
                Text(NotificationOrder.relativeText(l, ms: m.at, now: now)).hpText(.footnote).foregroundStyle(.glas(.label2))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("hp.message")
            Button { PushCenter.shared.delete(m, session) } label: {
                HPIcon("lucide.x", size: 16, strokeWidth: 2.5).foregroundStyle(.glas(.label2))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hpPointer(.circle)
            .accessibilityLabel(l.t("glas.messages.deleteOne", ["name": .text(m.from)]))
            .accessibilityIdentifier("hp.message.delete")
        }
        .padding(.leading, Self.inset)
        .padding(.vertical, 8)
    }
}

/// One notification: title, text, time, and × (the swipe's twin for keyboards and VoiceOver).
private struct NotificationRow: View {
    let notification: HANotification
    let base: URL?
    let now: Date
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer
        let n = notification
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(n.title).hpText(.headline).foregroundStyle(.glas(.label))
                if !n.message.isEmpty {
                    Text(Self.markdown(n.message, base: base)).hpText(.subhead).foregroundStyle(.glas(.label2))
                        .tint(AccentStyle(.accentInk))
                }
                if let time = NotificationOrder.relativeText(l, createdAt: n.createdAt, now: now) {
                    Text(time).hpText(.footnote).foregroundStyle(.glas(.label3))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                session.dismissNotification(n.id)
            } label: {
                HPIcon("lucide.x", size: 16, strokeWidth: 2.5).foregroundStyle(.glas(.label2))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hpPointer(.circle)
            .accessibilityLabel(l.t("glas.notifications.dismissOne", ["title": .text(n.title)]))
            .accessibilityIdentifier("hp.notification.dismiss")
        }
        .padding(.leading, 16)
        .padding(.vertical, 8)
    }

    /// Inline Markdown as Home Assistant writes it; a link to one of its own pages (`/config/updates`) is resolved
    /// against its address, without one (demo) it stays plain text. Unreadable Markdown stays the raw text.
    static func markdown(_ text: String, base: URL?) -> AttributedString {
        guard var s = try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else {
            return AttributedString(text)
        }
        for run in s.runs {
            guard let url = run.link else { continue }
            if url.scheme == nil {
                s[run.range].link = base.flatMap { URL(string: url.relativeString, relativeTo: $0)?.absoluteURL }
            } else if !["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                s[run.range].link = nil
            }
        }
        return s
    }
}

/// The app's mark at the top of the iPad sidebar (web `PulseLogo` with the wordmark): the chosen symbol (unless hidden)
/// and the app's name.
struct AppMark: View {
    @Environment(HomeSession.self) private var session

    var body: some View {
        let s = session.settings
        HStack(spacing: 8) {
            if !s.appIconHidden {
                HPLogo(size: 32, symbol: AppBrand.lucide(AppBrand.iconId(s.appIcon, hidden: false)))
            }
            Text(AppBrand.name(s.appName))
                .tracking(0.2)
                .hpText(.title3, weight: .bold)
                .minimumScaleFactor(0.7)
                .foregroundStyle(.glas(.label))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("hp.appmark")
    }
}

/// Below the "More" list: "Version 0.1.0 · F86" (web `GlasMoreFoot`). The version is the app's; the fork number is
/// the web state the app was last compared with (`HPWebFork`, set in project.yml with every comparison).
struct MoreFoot: View {
    @Environment(AppModel.self) private var model

    static var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = (info?["CFBundleShortVersionString"] as? String) ?? "–"
        guard let fork = (info?["HPWebFork"] as? String).flatMap(Int.init) else { return version }
        return "\(version) · F\(fork)"
    }

    var body: some View {
        Text(model.localizer.t("settings.about.version", ["version": .text(Self.versionText)]))
            .hpText(.footnote)
            .foregroundStyle(.glas(.label2))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, 14)
            .accessibilityIdentifier("hp.more.foot")
    }
}
