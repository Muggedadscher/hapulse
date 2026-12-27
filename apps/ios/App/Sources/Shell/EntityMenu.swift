import SwiftUI
import HAPulseKit
import HAPulseUI

extension EnvironmentValues {
    /// The room whose page shows this view (its entities' menus leave out "open room").
    @Entry var hpRoomOnPage: String?
}

extension View {
    /// The menu on a long press (or a right click) for an entity: what the web offers there, in its order
    /// (`ContextAction`), the same on tiles, rows and hints.
    /// - Parameters:
    ///   - source: the `hpZoomSource` the detail grows out of
    ///   - hides: also "Ausblenden" for an admin. Only on a device's own tile or card, as on the web: hidden from a hint, a
    ///     smoke or leak warning would be gone for the whole house.
    func entityMenu(_ id: String, source: String? = nil, hides: Bool = false) -> some View {
        modifier(EntityMenu(id: id, source: source, hides: hides))
    }

    /// The menu for a room's card, row or heading: open it, and its lights off while one is on.
    func roomMenu(_ room: Room, open: @escaping () -> Void) -> some View { modifier(RoomMenu(room: room, open: open)) }

    /// A row of a list group as iOS lifts it with its menu: on the group's surface with round corners (the row itself
    /// has none). `surface`: the group's, where it is not `group`.
    func hpMenuRow(on surface: GlasColor = .group) -> some View {
        contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 14, style: .continuous))
            .background(.glas(surface))
    }
}

/// One entry of a menu, with an SF Symbol in the text's colour: colour stands for a state only.
struct MenuEntry: View {
    let title: String
    let symbol: String
    let action: () -> Void

    init(_ title: String, _ symbol: String, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
        }
        .tint(GlasStyle.glas(.label))
    }
}

private struct EntityMenu: ViewModifier {
    let id: String
    let source: String?
    let hides: Bool
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(\.hpRoomOnPage) private var roomOnPage
    /// a page in edit mode: its cards are moved, not used; without entries there is no menu
    @Environment(\.hpCardLinksOff) private var editing

    func body(content: Content) -> some View {
        if let entity = session.entities[id] {
            let room = session.visibleRoom(of: id)
            content.contextMenu {
                ForEach(editing ? [] : actions(entity, room), id: \.self) { action in
                    if action == .hide {
                        // apart and red, as on the web
                        Divider()
                        Button(role: .destructive) { run(action, room) } label: {
                            Label(model.localizer.t(action.titleKey), systemImage: action.symbol)
                        }
                    } else {
                        MenuEntry(model.localizer.t(action.titleKey), action.symbol) { run(action, room) }
                    }
                }
            }
        } else {
            content
        }
    }

    private func actions(_ e: HAEntity, _ room: String?) -> [ContextAction] {
        let s = session.settings
        // only what the overview's favourites can show (devices, scenes); the web offers it for every entity
        let pinnable = ShellDevice.favorable.contains(e.domain) || e.domain == "scene"
        return ContextAction.list(entityId: id, state: e.state, favorite: s.favorites.contains(id),
                                  canFavorite: pinnable && session.canFavorite,
                                  // a hidden one still stands among the favourites
                                  canHide: hides && session.canEditLayout && !s.hiddenEntities.contains(id), roomId: room, currentRoomId: roomOnPage)
    }

    private func run(_ action: ContextAction, _ room: String?) {
        switch action {
        case .details: nav.leaveChipWindow { nav.showDetail(id, from: source) }
        case .favoriteAdd, .favoriteRemove: session.toggleFavorite(id)
        case .room: if let room { nav.leaveChipWindow { nav.openRoom(room) } }
        case .turnOn, .turnOff: if let s = action.service(id) { session.run(id, s.domain, s.service, feel: .tap) }
        case .activate, .run, .press: if let s = action.service(id) { session.run(id, s.domain, s.service, feel: .success) }
        case .hide: withAnimation(.snappy) { _ = session.setHidden([id], true) }
        }
    }
}

private struct RoomMenu: ViewModifier {
    let room: Room
    let open: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    /// as in `EntityMenu`: nothing to open or switch in edit mode
    @Environment(\.hpCardLinksOff) private var editing

    func body(content: Content) -> some View {
        let l = model.localizer
        let hidden = Set(session.settings.hiddenEntities)
        let on = (room.domains["light"] ?? []).filter { !hidden.contains($0) && session.entities[$0]?.state == "on" }
        content.contextMenu {
            if !editing {
                MenuEntry(l.t("glas.context.room"), ContextAction.room.symbol, action: open)
                if !on.isEmpty {
                    MenuEntry(l.t("home.hero.lightsOffAria"), "lightbulb.slash") { session.run(on, "light", "turn_off", feel: .success) }
                }
            }
        }
    }
}

extension HomeSession {
    /// Whether this user may change favourites here (web `contextRights`).
    var canFavorite: Bool {
        canSaveSettings && ContextAction.canFavorite(managed: managed, isAdmin: isAdmin)
    }

    /// The room of an entity, unless the user hid the room.
    func visibleRoom(of id: String) -> String? {
        let hidden = settings.strings("hiddenRooms")
        return rooms.first { !hidden.contains($0.id) && $0.entityIds.contains(id) }?.id
    }
}
