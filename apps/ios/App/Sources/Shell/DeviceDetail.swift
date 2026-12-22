import SwiftUI
import HAPulseKit
import HAPulseUI

/// The detail of a device in the inspector (iPad) or sheet (iPhone): head, state, switch, what can be set by its kind
/// (`DeviceControls`), history and activity (`DeviceHistory`), the members of a group and the attributes.
struct DeviceDetail: View {
    let device: ShellDevice
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(AppController.self) private var app
    @Environment(WindowNav.self) private var nav
    @State private var history = EntityHistoryStore()

    var body: some View {
        let l = model.localizer
        let d = device
        ScrollView {
            VStack(spacing: 0) {
                // one head: symbol, name, state with the time of the last change, room, switch. A scene or button has no
                // state (it is the time it last ran); what only measures shows its value large below
                let switches = d.hasSwitch
                TimelineView(.everyMinute) { context in
                    let when = session.entities[d.id].map { e in
                        // the demo home's clock stands still: the last change of the history shown below
                        let since = app.isDemo ? history.loaded.flatMap { $0.id == d.id ? $0.lastChange : nil } ?? e.lastChanged : e.lastChanged
                        return ChipWindows.relativeTime(l, since: since, now: max(context.date, Date.now))
                    }
                    VStack(spacing: 0) {
                        HPDetailHeader(icon: d.icon, title: d.shortName,
                                       // the slider beside its title says the percent
                                       subtitle: switches ? [d.stateText(l, session, withLevel: !d.dimmable), when].compactMap { $0 }.joined(separator: " · ") : d.room,
                                       caption: switches ? d.room : nil, tone: d.symbolTone,
                                       closeLabel: l.t("common.close"), onClose: { nav.detailID = nil }) {
                            if switches {
                                Toggle(d.name, isOn: Binding(get: { d.isOn }, set: { _ in session.toggle(d.id) }))
                                    .hpSwitch(showsLabel: false)
                                    .disabled(!d.reachable)
                                    .accessibilityIdentifier("hp.detail.switch")
                            }
                        }
                        .accessibilityIdentifier("hp.scene.sheet")
                        if !switches, !ShellDevice.runnable.contains(d.domain) {
                            Group {
                                if let open = session.entities[d.id].flatMap(BlindLook.open) {
                                    BlindValue(text: d.stateText(l, session), when: when, open: open)
                                } else {
                                    HPDetailValue(d.stateText(l, session), when: when)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.bottom, 12)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 24) {
                    if let e = session.entities[d.id], DeviceControls.has(d, e) { DeviceControls(device: d, entity: e) }
                    if let e = session.entities[d.id] {
                        // a scene's or button's state is only the time it last ran
                        if !ShellDevice.runnable.contains(d.domain) { DeviceHistory(device: d, entity: e, store: history).id(d.id) }
                        MemberList(entity: e)
                        AttributeList(entity: e).id(d.id)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .background(.glas(.card))
    }
}
