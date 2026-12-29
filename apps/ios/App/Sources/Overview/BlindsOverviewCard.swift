import SwiftUI
import HAPulseKit
import HAPulseUI

/// The overview's "Blinds" (web `BlindsCard` in Glas): the chosen room's window with its blind to pull, how far it is
/// open, and Open, Stop, Close for all of the room's blinds. Below the rooms as a strip; a house with blinds in one
/// room only sees the single blinds there. "Show all" and the room's name open the blinds window.
struct BlindsOverviewCard: View {
    let rooms: [BlindRoom]
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @State private var chosen: String?
    @State private var width: CGFloat = 0

    @MainActor
    static func rooms(_ session: HomeSession, _ rooms: [Room]) -> [BlindRoom] {
        BlindRoom.list(rooms) { session.entities[$0] }
    }

    private struct Single: Identifiable {
        let entity: HAEntity
        var id: String { entity.entityId }
    }

    var body: some View {
        let l = model.localizer
        let room = rooms.first { $0.id == chosen } ?? rooms.first
        VStack(alignment: .leading, spacing: 6) {
            HPCardHead(l.t("home.blinds.title"), icon: "lucide.blinds", link: l.t("home.blinds.seeAll")) { nav.show(.blinds, from: "card.blinds") }
                .hpWindowSource("card.blinds")
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("hp.blinds.all")
            if let room {
                VStack(alignment: .leading, spacing: 14) {
                    BlindControl(room: room, narrow: width > 0 && width < 340)
                        .id(room.id) // a new room is a new window, not a moving blind
                        .padding(.horizontal, 16)
                    if rooms.count > 1 {
                        OverviewStrip(items: rooms, selected: room.id, label: l.t("glas.blinds.pickAria"), id: "hp.blinds.room",
                                      onTap: { r in
                                          if r.id != room.id { session.feel(.tick) }
                                          chosen = r.id
                                      }) { r, on in
                            chip(r.name, BlindWords(l).state(r.state), open: Double(r.open), on: on)
                        }
                    } else if room.covers.count > 1 {
                        OverviewStrip(items: room.covers.map(Single.init), selected: nil, label: l.t("home.blinds.title"), id: "hp.blinds.cover",
                                      onTap: { nav.showDetail($0.id) }) { c, _ in
                            let d = ShellDevice.make(c.entity, room: nil, ownName: session.settings.ownName(c.id))
                            chip(d.named ? d.name : RoomSections.stripRoomName(d.name, room.name), d.stateText(l, session),
                                 open: BlindLook.open(c.entity) ?? (c.entity.state == "closed" ? 0 : 100), on: false)
                        }
                    }
                }
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .hpCapped()
                .background(.glas(.card), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            }
        }
        .cardWidth($width)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.blinds")
    }

    private func chip(_ name: String, _ state: String, open: Double, on: Bool) -> some View {
        HStack(spacing: 9) {
            HPBlindWindow(open: open, size: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: name).hpText(.footnote, weight: .semibold)
                    .foregroundStyle(on ? AnyShapeStyle(.accentPart(.accentInk)) : AnyShapeStyle(.glas(.label)))
                Text(verbatim: state).hpText(.subhead).foregroundStyle(.glas(.label2)).hpCounting(state)
            }
        }
        .lineLimit(1)
        .fixedSize()
        .padding(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 12))
    }
}

/// How far a room's blinds are open, in words.
private struct BlindWords {
    let l: Localizer
    init(_ l: Localizer) { self.l = l }

    func state(_ s: BlindRoom.State) -> String {
        switch s {
        case .open: l.t("home.blinds.state.open")
        case .closed: l.t("home.blinds.state.closed")
        case .moving: l.t("home.blinds.state.moving")
        case .partly(let percent): partly(percent)
        }
    }

    func partly(_ percent: Int) -> String {
        l.t("glas.blinds.openPercent", ["percent": .text(l.number(Double(percent), maxDecimals: 0) + "\u{00A0}%")])
    }

    /// "3 von 4 offen"
    func openOf(_ covers: [HAEntity]) -> String {
        let open = covers.count { $0.state != "closed" }
        return l.t("glas.blinds.openOf", ["open": .number(Double(open)), "total": .number(Double(covers.count))])
    }
}

/// A room's blinds as one: the window to pull, its state and the three buttons.
private struct BlindControl: View {
    let room: BlindRoom
    let narrow: Bool
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Where the finger holds the blind.
    @State private var dragging: Int?
    /// Where it was let go: shown until the blinds have arrived there, or did not move at all.
    @State private var target: Int?
    @State private var hold: Task<Void, Never>?

    var body: some View {
        let l = model.localizer
        let words = BlindWords(l)
        let ids = room.covers.map(\.entityId)
        let positionable = room.positionable
        let shown = dragging ?? target ?? room.open
        let state = dragging.map { $0 >= 100 ? words.state(.open) : $0 <= 0 ? words.state(.closed) : words.partly($0) } ?? words.state(room.state)
        let moving = room.state == .moving
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: narrow ? 12 : 16))
        layout {
            HPBlindPicture(open: Double(shown), night: session.entities["sun.sun"]?.state == "below_horizon",
                           size: narrow ? CGSize(width: 100, height: 132) : CGSize(width: 128, height: 148),
                           drags: !positionable.isEmpty,
                           onChange: { v in
                               // felt every tenth and at the ends, not at every percent
                               let now = Int(v)
                               if now / 10 != (dragging ?? shown) / 10 || now == 0 || now == 100 { session.feel(.tick) }
                               dragging = now
                           },
                           onCommit: { v in
                               dragging = nil
                               move(positionable, to: Int(v))
                           },
                           onCancel: { dragging = nil })
            VStack(alignment: .leading, spacing: 0) {
                Button { nav.show(.blinds, from: "card.blinds.name") } label: {
                    HStack(spacing: 4) {
                        Text(verbatim: room.name).hpText(.headline).foregroundStyle(.glas(.label)).lineLimit(2).minimumScaleFactor(0.8)
                            .multilineTextAlignment(.leading)
                        HPIcon("lucide.chevron-right", size: 16, strokeWidth: 2.25).foregroundStyle(.glas(.label3))
                    }
                    // the finger gets its 44 points
                    .padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(HPSteadyButtonStyle())
                .hpPointer(.text)
                .hpWindowSource("card.blinds.name")
                .padding(.vertical, -11)
                .accessibilityLabel(l.t("glas.blinds.openRoomAria", ["room": .text(room.name)]))
                .accessibilityIdentifier("hp.blinds.name")
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: state).hpText(.title2, weight: .semibold).foregroundStyle(.glas(.label))
                        .lineLimit(1).minimumScaleFactor(0.6).hpCounting(state)
                    Text(l.t("glas.blinds.count", ["count": .number(Double(room.covers.count))])).hpText(.footnote).foregroundStyle(.glas(.label2))
                }
                .padding(.top, 4)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("hp.blinds.state")
                HStack(spacing: narrow ? 6 : 8) {
                    BlindButtons(canOpen: room.canOpen, canClose: room.canClose) { service in
                        hold?.cancel()
                        target = nil
                        session.run(ids, "cover", service, feel: .tap)
                    }
                }
                .padding(.top, 14)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(l.t("glas.blinds.roomAria", ["room": .text(room.name)]))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // the overview gives a card its measured height: without this the lines that may shrink do
            .fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: moving) { _, now in
            // arrived, or stopped on the way: what the blinds report counts again
            if !now { target = nil }
        }
    }

    private func move(_ ids: [String], to position: Int) {
        // a blind still on its way elsewhere is sent back, even to where it was last reported
        guard target != nil || !room.stands(at: position) else { return }
        target = position
        session.feel(.tap)
        hold?.cancel()
        let room = room
        hold = Task {
            do {
                try await session.call("cover", "set_cover_position", data: ["position": .number(Double(position))],
                                       target: ["entity_id": .array(ids.map { .string($0) })])
                try await Task.sleep(for: .seconds(PendingSetpoint.hold))
                // still on their way: the end of the move clears it
                if room.covers.contains(where: { ["opening", "closing"].contains(session.entities[$0.entityId]?.state) }) { return }
            } catch {
                // a newer move took over; a refusal shows its notice
                if Task.isCancelled { return }
            }
            target = nil
        }
    }
}

/// Open, Stop, Close as round buttons; what a blind already is cannot be asked again.
private struct BlindButtons: View {
    let canOpen: Bool
    let canClose: Bool
    /// where several blinds stand below each other: VoiceOver says which one
    var name: String?
    let run: (String) -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        let l = model.localizer
        button("lucide.chevron-up", 22, name == nil ? "home.blinds.openAria" : "cards.cover.open", "open_cover", enabled: canOpen, l)
        button("lucide.square", 15, name == nil ? "home.blinds.stopAria" : "cards.cover.stop", "stop_cover", enabled: true, l)
        button("lucide.chevron-down", 22, name == nil ? "home.blinds.closeAria" : "cards.cover.close", "close_cover", enabled: canClose, l)
    }

    private func button(_ icon: String, _ size: CGFloat, _ key: String, _ service: String, enabled: Bool, _ l: Localizer) -> some View {
        HPRoundButton(icon: icon, iconSize: size, label: name.map { "\(l.t(key)): \($0)" } ?? l.t(key)) { run(service) }
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.35)
    }
}

/// All blinds (web `BlindsAllModal`) by room, each with its little window and buttons, and two buttons for the whole
/// house.
struct BlindsWindow: View {
    let onClose: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Two rows beside each other need room for the names next to three buttons: iPadOS makes this window as wide as a
    /// form, too narrow for that.
    @State private var width: CGFloat = 0

    /// The rooms' blinds, then those without a room.
    private func groups(_ l: Localizer) -> [BlindRoom] {
        let rooms = BlindRoom.list(session.rooms) { session.entities[$0] }
        let placed = Set(rooms.flatMap { $0.covers.map(\.entityId) })
        let rest = session.entities.entities.values
            .filter { $0.domain == "cover" && $0.state != "unavailable" && !Garage.isGarageDoor($0) && !placed.contains($0.entityId) }
            .sorted { $0.entityId < $1.entityId }
        return rooms + (rest.isEmpty ? [] : [BlindRoom(id: "", name: l.t("room.section.label.misc"), covers: rest)])
    }

    var body: some View {
        let l = model.localizer
        let words = BlindWords(l)
        let groups = groups(l)
        let all = groups.flatMap(\.covers)
        // a room with one blind is one row with the room's name; those stand first, the rooms with several below them
        let alone = Set(session.rooms.filter { BlindRoom.isAlone($0) { session.entities[$0] } }.map(\.id))
        let singles = groups.count > 1 ? groups.filter { alone.contains($0.id) } : []
        let several = groups.filter { g in !singles.contains { $0.id == g.id } }
        let pairs = width >= 720 && !typeSize.isAccessibilitySize
        VStack(spacing: 0) {
            HPDetailHeader(title: l.t("home.blinds.title"), subtitle: all.isEmpty ? nil : words.openOf(all),
                           closeLabel: l.t("common.close"), onClose: onClose)
                .accessibilityIdentifier("hp.scene.blinds")
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if all.isEmpty {
                        ChipWindowEmpty(icon: "lucide.blinds", title: l.t("home.chipmodals.blindsAll.emptyTitle"),
                                        text: l.t("home.chipmodals.blindsAll.emptyDescription"))
                    } else {
                        everything(all.map(\.entityId), l)
                    }
                    if !singles.isEmpty {
                        HPPairs(items: singles.map { room in
                            BlindRow(entity: room.covers[0], roomName: room.name, title: session.settings.ownName(room.covers[0].entityId) ?? room.name)
                        }, pairs: pairs)
                    }
                    ForEach(several) { group in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Text(verbatim: group.name).hpText(.subhead, weight: .semibold).accessibilityAddTraits(.isHeader)
                                Spacer(minLength: 0)
                                // the window's head counts the same when it is the only room
                                if groups.count > 1 { Text(verbatim: words.openOf(group.covers)).hpText(.subhead) }
                            }
                            .foregroundStyle(.glas(.label2))
                            .padding(.horizontal, 4)
                            HPPairs(items: group.covers.map { BlindRow(entity: $0, roomName: group.name) }, pairs: pairs)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .cardWidth($width)
        .background(.glas(.sheetSolid))
        .presentationDetents([.medium, .large])
        .hpSheetSurface()
    }

    private func everything(_ ids: [String], _ l: Localizer) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            wideButton(l.t("glas.blinds.openAll"), "lucide.chevron-up") { session.run(ids, "cover", "open_cover", feel: .tap) }
                .accessibilityIdentifier("hp.blinds.openAll")
            wideButton(l.t("glas.blinds.closeAll"), "lucide.chevron-down") { session.run(ids, "cover", "close_cover", feel: .tap) }
                .accessibilityIdentifier("hp.blinds.closeAll")
        }
    }

    private func wideButton(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                HPIcon(icon, size: 18, strokeWidth: 2)
                Text(title).hpText(.subhead, weight: .semibold).multilineTextAlignment(.center)
            }
            .foregroundStyle(.glas(.label))
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(.glas(.group), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(HPPressButtonStyle(scale: 0.97, pointer: .capsule))
    }
}

/// A blind of the window: how far down it is, its name (a tap opens the detail) and its buttons.
private struct BlindRow: View, Identifiable {
    let entity: HAEntity
    let roomName: String
    /// the only blind of its room is called like the room
    var title: String?
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(\.dynamicTypeSize) private var typeSize

    nonisolated var id: String { entity.entityId }

    var body: some View {
        let l = model.localizer
        let e = entity
        let d = ShellDevice.make(e, room: nil, ownName: session.settings.ownName(e.entityId))
        let name = title ?? (d.named ? d.name : RoomSections.stripRoomName(d.name, roomName))
        let open = BlindLook.open(e)
        // in the card's words
        let state = if e.state == "open", let open, open > 0, open < 100 { BlindWords(l).partly(Int(open.rounded())) } else { d.stateText(l, session) }
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            Button { nav.showDetail(e.entityId) } label: {
                HStack(spacing: 12) {
                    if let open {
                        HPBlindWindow(open: open, size: 48)
                    } else {
                        HPIcon(d.icon, size: 22, strokeWidth: 1.75).foregroundStyle(.glas(.label2))
                            .frame(width: 48, height: 48)
                            .background(.glas(.fill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: name).hpText(.headline).foregroundStyle(.glas(.label)).lineLimit(2).minimumScaleFactor(0.8)
                        Text(verbatim: state).hpText(.footnote).foregroundStyle(.glas(.label2)).hpCounting(state)
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(HPSteadyButtonStyle())
            .hpPointer(.row)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("hp.blinds.row.\(e.entityId)")
            HStack(spacing: 8) {
                let one = BlindRoom(id: "", name: "", covers: [e])
                BlindButtons(canOpen: one.canOpen, canClose: one.canClose, name: name) { service in
                    session.run(e.entityId, "cover", service, feel: .tap)
                }
            }
        }
        .padding(12)
        .frame(maxHeight: .infinity)
        .background(.glas(.group), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
