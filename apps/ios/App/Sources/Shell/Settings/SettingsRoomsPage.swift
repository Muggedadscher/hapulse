import HAPulseKit
import HAPulseUI
import SwiftUI

/// Settings → "Räume" (admins, for everybody in the home; web `RoomsPage`): the rooms in their order, dragged to another
/// place, hidden with the eye. The hidden ones stand below, without a place of their own.
struct SettingsRoomsPage: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer
        let rooms = Dictionary(session.rooms.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let off = Set(session.settings.strings("hiddenRooms"))
        let all = RoomSections.applyStoredOrder(session.rooms.map(\.id), session.settings.strings("roomOrder"))
        let shown = all.filter { !off.contains($0) }, hidden = all.filter { off.contains($0) }
        let devices = session.deviceList(l)
        PageScroll(readableWidth: 700) {
            if !shown.isEmpty {
                ManageSection(l.t("settings.roomsPage.shown"), icon: "lucide.eye", foot: l.t("manage.rooms.foot")) {
                    VStack(spacing: 0) {
                        ForEach(shown, id: \.self) { id in
                            if let room = rooms[id] { row(room, hidden: false, first: id == shown.first, shown, devices, l) }
                        }
                        .reorderable()
                    }
                    .dragReorder(session.canEditLayout) { move($0, before: $1, in: shown) }
                    .manageSurface()
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("hp.manage.rooms.shown")
                }
            }
            if !hidden.isEmpty {
                ManageSection(l.t("settings.roomsPage.hidden"), icon: "lucide.eye-off", foot: l.t("settings.roomsPage.hiddenFoot")) {
                    VStack(spacing: 0) {
                        ForEach(hidden, id: \.self) { id in
                            if let room = rooms[id] { row(room, hidden: true, first: id == hidden.first, shown, devices, l) }
                        }
                    }
                    .manageSurface()
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("hp.manage.rooms.hidden")
                }
            }
        }
        .disabled(!session.canEditLayout)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.settings.page.rooms")
    }

    private func row(_ room: Room, hidden: Bool, first: Bool, _ shown: [String], _ devices: DeviceList, _ l: Localizer) -> some View {
        ManageRow(icon: "lucide.\(RoomLook.iconName(name: room.name, icon: room.icon))", title: room.name, faded: hidden, first: first) {
            Text(verbatim: l.number(Double(devices.count(.room(room.id))))).hpText(.subhead).monospacedDigit()
                .foregroundStyle(.glas(.label2)).opacity(hidden ? 0.42 : 1)
                .padding(.trailing, 4)
                .accessibilityHidden(true)
            EditEye(hidden: hidden, label: l.t(hidden ? "settings.rooms.showAria" : "settings.rooms.hideAria", ["name": .text(room.name)]),
                    place: .row) {
                withAnimation(.snappy) { _ = session.setRoomHidden(room.id, !hidden) }
            }
            .accessibilityIdentifier("hp.manage.room.\(room.id).eye")
            if !hidden {
                Image(systemName: "line.3.horizontal").font(.system(size: 18)).foregroundStyle(.glas(.label3))
                    .frame(width: 32, height: 44)
                    .accessibilityHidden(true)
            }
        }
        .editSteps(room.name, l, back: hidden ? nil : step(room.id, -1, shown), forward: hidden ? nil : step(room.id, 1, shown))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.manage.room.\(room.id)")
    }

    private func move(_ id: String, before: String?, in shown: [String]) {
        var ids = shown.filter { $0 != id }
        ids.insert(id, at: before.flatMap { ids.firstIndex(of: $0) } ?? ids.count)
        withAnimation(.snappy) { _ = session.setRoomOrder(shown: ids) }
    }

    /// One place up or down for VoiceOver and the keyboard.
    private func step(_ id: String, _ by: Int, _ shown: [String]) -> (() -> Void)? {
        guard let i = shown.firstIndex(of: id), shown.indices.contains(i + by) else { return nil }
        return {
            var ids = shown
            ids.swapAt(i, i + by)
            withAnimation(.snappy) { _ = session.setRoomOrder(shown: ids) }
        }
    }
}
