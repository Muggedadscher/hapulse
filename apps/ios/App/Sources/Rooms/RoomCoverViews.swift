import SwiftUI
import HAPulseKit
import HAPulseUI

/// How a blind looks.
enum BlindLook {
    /// How far the blind is open (0…100) for its little window; nil without a reported position (then its symbol
    /// stays, a drawn one would be made up) and for a garage door.
    static func open(_ e: HAEntity) -> Double? {
        guard e.domain == "cover", !Garage.isGarageDoor(e) else { return nil }
        return e.attributes["current_position"]?.number
    }
}

/// A blind of the room page (web `CoverCard`): its little window as far down as it is, its name and position, and Open,
/// Stop, Close below. A tap on the head opens the detail.
struct CoverTile: View {
    let entity: HAEntity
    let roomName: String
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(\.hpTileCorner) private var corner

    var body: some View {
        let l = model.localizer
        let e = entity
        let d = ShellDevice.make(e, room: nil, ownName: session.settings.ownName(e.entityId))
        let name = d.named ? d.name : RoomSections.stripRoomName(d.name, roomName)
        let state = d.stateText(l, session)
        let zoomID = "page.\(e.entityId)"
        VStack(alignment: .leading, spacing: 8) {
            Button { nav.showDetail(e.entityId, from: zoomID) } label: {
                HStack(spacing: 12) {
                    Group {
                        if let open = BlindLook.open(e) {
                            HPBlindWindow(open: open)
                        } else {
                            HPIcon(d.icon, size: 20, strokeWidth: 1.75).foregroundStyle(.glas(.label2))
                                .hpSymbolFrame(40)
                                .background(.glas(.fill), in: Circle())
                        }
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(name).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label)).lineLimit(2)
                        Text(state).hpText(.footnote).foregroundStyle(.glas(.label2)).hpCounting(state)
                    }
                    Spacer(minLength: corner ? 16 : 0)
                }
                .opacity(d.reachable ? 1 : 0.6)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(HPSteadyButtonStyle())
            .hpPointer(.row)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("hp.cover.\(e.entityId)")
            CoverControls(entity: e, name: name)
                .disabled(!d.reachable)
        }
        .padding(12)
        .hpFillsRow()
        .background(.glas(.card), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .hpZoomSource(zoomID)
        .entityMenu(e.entityId, source: zoomID, hides: true)
    }
}

/// The detail's value of a blind: the window large, "40 % open" and when it last moved beside it.
struct BlindValue: View {
    let text: String
    let when: String?
    let open: Double

    var body: some View {
        HStack(spacing: 14) {
            HPBlindWindow(open: open, size: 64)
            VStack(alignment: .leading, spacing: 2) {
                Text(text).hpText(.title2).foregroundStyle(.glas(.label)).lineLimit(1).minimumScaleFactor(0.6).hpCounting(text)
                if let when { Text(when).hpText(.footnote).foregroundStyle(.glas(.label2)) }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}
