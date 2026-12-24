import HAPulseKit
import HAPulseUI
import SwiftUI

extension HomeSession {
    /// The entities as the settings list them (`DeviceList`).
    func deviceList(_ l: Localizer) -> DeviceList {
        DeviceList(rooms: rooms, entities: entities.entities, settings: settings, locale: Locale(identifier: l.locale.rawValue))
    }

    /// The devices as the devices page counts them (web `useDevices().summary.devices`), for the head card and the row.
    var deviceCount: Int {
        guard loaded, let registries else { return 0 }
        let all = entities.entities
        return Devices.summary(Devices.build(registries, hidden: hiddenEverywhere) { all[$0] }).devices
    }
}

extension DeviceList.Scope {
    /// The title of its page.
    @MainActor
    func title(_ session: HomeSession, _ l: Localizer) -> String {
        switch self {
        case .hidden: l.t("settings.roomsPage.hidden")
        case .favorites: l.t("manage.devices.favorites")
        case .noRoom: l.t("manage.devices.noRoom")
        case .room(let id): session.rooms.first { $0.id == id }?.name ?? ""
        }
    }
}

/// The device whose window is open.
private struct EditedDevice: Identifiable {
    let id: String
}

/// Settings → "Geräte" (admins, for everybody in the home; web `EntitiesPage`): first the room, then its devices on a page
/// of their own; what is hidden and the favourites on top, the search over everything. On the iPad the page opens in the
/// same column, beside the settings' list.
struct SettingsDevicesPage: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var query = ""
    @State private var edited: EditedDevice?
    @FocusState private var typing: Bool

    var body: some View {
        let l = model.localizer
        Group {
            if sizeClass == .regular, let scope = nav.deviceScope {
                DeviceScopePage(scope: scope).id(scope)
            } else {
                list(l)
            }
        }
        .navigationDestination(item: Binding(get: { sizeClass == .regular ? nil : nav.deviceScope }, set: { nav.deviceScope = $0 })) { scope in
            DeviceScopePage(scope: scope).pageTitle(scope.title(session, l), pushed: true).hpPageToolbar()
        }
        .sheet(item: $edited) { DeviceEditSheet(id: $0.id) }
    }

    private func list(_ l: Localizer) -> some View {
        let devices = session.deviceList(l)
        let searching = !query.trimmingCharacters(in: .whitespaces).isEmpty
        return PageScroll(readableWidth: 700) {
            search(l)
            if searching {
                results(devices.search(query), devices, l)
            } else {
                HPListGroup(separatorInset: 60) {
                    row(.hidden, icon: "lucide.eye-off", devices, l)
                    row(.favorites, icon: "lucide.star", devices, l)
                }
                ManageSection(l.t("nav.rooms"), icon: "lucide.layout-grid") {
                    HPListGroup(separatorInset: 60) {
                        ForEach(orderedRooms) { room in
                            row(.room(room.id), icon: "lucide.\(RoomLook.iconName(name: room.name, icon: room.icon))", devices, l)
                        }
                        row(.noRoom, icon: "lucide.shapes", note: l.t("manage.devices.noRoomSub"), devices, l)
                    }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.settings.page.devices")
    }

    /// The rooms as they stand in HAPulse, the hidden ones among them.
    private var orderedRooms: [Room] {
        let rooms = Dictionary(session.rooms.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return RoomSections.applyStoredOrder(session.rooms.map(\.id), session.settings.strings("roomOrder")).compactMap { rooms[$0] }
    }

    private func search(_ l: Localizer) -> some View {
        HStack(spacing: 9) {
            HPIcon("lucide.search", size: 19, strokeWidth: 2).foregroundStyle(.glas(.label2)).accessibilityHidden(true)
            TextField(l.t("manage.devices.search"), text: $query)
                .hpText(.body)
                .foregroundStyle(.glas(.label))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($typing)
                .accessibilityIdentifier("hp.manage.devices.search")
            if !query.isEmpty {
                ClearButton(label: l.t("settings.search.clear")) { query = "" }
            }
        }
        .padding(.leading, 15)
        .padding(.trailing, query.isEmpty ? 15 : 2)
        .frame(minHeight: 44)
        .background(.glas(.group), in: Capsule())
        .contentShape(Capsule())
        .onTapGesture { typing = true }
    }

    private func row(_ scope: DeviceList.Scope, icon: String, note: String? = nil, _ devices: DeviceList, _ l: Localizer) -> some View {
        let count = l.number(Double(devices.count(scope)))
        return Button { withAnimation(.snappy) { nav.deviceScope = scope } } label: {
            HPListRow(scope.title(session, l), subtitle: note, icon: icon, minHeight: note == nil ? 52 : 60, bare: true) {
                HStack(spacing: 6) {
                    Text(verbatim: count).hpText(.subhead).monospacedDigit().foregroundStyle(.glas(.label2)).hpCounting(count)
                    RowChevron()
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hpPointer(.row)
        .accessibilityIdentifier("hp.manage.devices.\(scope.id)")
    }

    @ViewBuilder
    private func results(_ hits: [DeviceList.Item], _ devices: DeviceList, _ l: Localizer) -> some View {
        if hits.isEmpty {
            EmptyList(icon: "lucide.search-x", title: l.t("settings.search.none"), note: l.t("manage.devices.noneHint"))
                .accessibilityIdentifier("hp.manage.devices.none")
        } else {
            DeviceRows(items: hits, room: { devices.room(of: $0)?.name ?? l.t("manage.devices.noRoom") }, open: { edited = EditedDevice(id: $0) })
        }
    }
}

/// The devices of one room, those without one, the hidden ones or the favourites: what is shown above, what is hidden
/// below it, faded. A tap opens the device's window, the eye works at once.
private struct DeviceScopePage: View {
    let scope: DeviceList.Scope
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @State private var edited: EditedDevice?

    var body: some View {
        let l = model.localizer
        let devices = session.deviceList(l)
        let items = devices.items(scope)
        let shown = items.filter { !$0.hidden }, hidden = items.filter(\.hidden)
        // across the rooms every row names its own
        let across = scope == .hidden || scope == .favorites
        let room: ((String) -> String?)? = across ? { devices.room(of: $0)?.name ?? l.t("manage.devices.noRoom") } : nil
        PageScroll(readableWidth: 700) {
            if items.isEmpty {
                switch scope {
                case .hidden: EmptyList(icon: "lucide.eye", title: l.t("manage.devices.nothingHidden"))
                case .favorites: EmptyList(icon: "lucide.star", title: l.t("manage.devices.noFavorites"))
                default: EmptyList(icon: "lucide.package-open", title: l.t("room.empty.devices"))
                }
            }
            if !shown.isEmpty {
                ManageSection(l.t("settings.roomsPage.shown"), icon: "lucide.eye", foot: hidden.isEmpty ? l.t("manage.devices.foot") : nil) {
                    DeviceRows(items: shown, room: room, open: { edited = EditedDevice(id: $0) })
                }
            }
            if !hidden.isEmpty {
                ManageSection(l.t("settings.roomsPage.hidden"), icon: "lucide.eye-off", foot: l.t("manage.devices.foot")) {
                    DeviceRows(items: hidden, room: room, open: { edited = EditedDevice(id: $0) })
                }
            }
        }
        .sheet(item: $edited) { DeviceEditSheet(id: $0.id) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.manage.devices.page.\(scope.id)")
    }
}

/// Devices as rows, made only as they come into view: "Ohne Raum" can have hundreds.
private struct DeviceRows: View {
    let items: [DeviceList.Item]
    /// the room a row names, where devices of several stand together
    var room: ((String) -> String?)?
    let open: (String) -> Void

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(items) { item in
                DeviceRow(item: item, room: room?(item.id), first: item.id == items.first?.id) { open(item.id) }
            }
        }
        .manageSurface()
    }
}

private struct DeviceRow: View {
    let item: DeviceList.Item
    let room: String?
    let first: Bool
    let open: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer
        let device = session.device(item.id)
        // under another name what Home Assistant calls it, else how it is
        let line = item.original.map { "Home Assistant: \($0)" } ?? state(device, l)
        let note = [room, line].compactMap { $0 }.joined(separator: " · ")
        ManageRow(icon: device?.icon ?? "lucide.box", title: item.name, note: note.isEmpty ? nil : note,
                  faded: item.hidden, first: first, open: open) {
            if item.favorite {
                StarMark(size: 18).accessibilityLabel(l.t("manage.device.favorite"))
            }
            EditEye(hidden: item.hidden, label: l.t(item.hidden ? "settings.entities.showAria" : "settings.entities.hideAria", ["name": .text(item.name)]),
                    place: .row) {
                withAnimation(.snappy) { _ = session.setHidden([item.id], !item.hidden) }
            }
            .disabled(!session.canEditLayout)
            .accessibilityIdentifier("hp.manage.device.\(item.id).eye")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.manage.device.\(item.id)")
    }

    /// How it is. A scene or a button only knows when it was last used, as a bare timestamp: nothing to read here.
    private func state(_ device: ShellDevice?, _ l: Localizer) -> String? {
        guard let device else { return nil }
        if ["scene", "button", "input_button", "event"].contains(device.domain), device.state != "unavailable" { return nil }
        return device.stateText(l, session)
    }
}

/// Nothing to list: a symbol, what is the case, and what may help.
private struct EmptyList: View {
    let icon: String
    let title: String
    var note: String?

    var body: some View {
        VStack(spacing: 4) {
            HPIcon(icon, size: 42, strokeWidth: 1.5).foregroundStyle(.glas(.label3)).padding(.bottom, 6).accessibilityHidden(true)
            Text(title).hpText(.title3).foregroundStyle(.glas(.label))
            if let note { Text(note).hpText(.subhead).foregroundStyle(.glas(.label2)) }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
        .padding(.top, 96)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// The × in a field that empties it.
struct ClearButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HPIcon("lucide.circle-x", size: 19, strokeWidth: 2).foregroundStyle(.glas(.label3))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hpPointer(.circle)
        .accessibilityLabel(label)
    }
}
