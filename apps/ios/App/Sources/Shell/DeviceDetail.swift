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
                // the head: symbol, name, room and star; below it the state large with the time of the last change, and
                // the switch beside it. A scene or button has no state (it is the time it last ran); a blind shows its
                // window instead of the symbol
                let switches = d.hasSwitch
                TimelineView(.everyMinute) { context in
                    let when = session.entities[d.id].map { e in
                        // the demo home's clock stands still: the last change of the history shown below
                        let since = app.isDemo ? history.loaded.flatMap { $0.id == d.id ? $0.lastChange : nil } ?? e.lastChanged : e.lastChanged
                        return ChipWindows.relativeTime(l, since: since, now: max(context.date, Date.now))
                    }
                    VStack(spacing: 0) {
                        let open = session.entities[d.id].flatMap(BlindLook.open)
                        HPDetailHeader(icon: open == nil ? d.icon : nil, title: d.shortName, subtitle: d.room, tone: d.symbolTone,
                                       closeLabel: l.t("common.close"), onClose: { nav.detailID = nil }) {
                            // as in the web: only while the admin manages the settings for everybody
                            if session.managed, session.canSaveSettings { FavoriteStar(id: d.id) }
                        }
                        .accessibilityIdentifier("hp.scene.sheet")
                        if !ShellDevice.runnable.contains(d.domain) {
                            Group {
                                if switches {
                                    HStack(spacing: 12) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            // the slider beside its title says the percent
                                            let state = d.stateText(l, session, withLevel: !d.dimmable)
                                            Text(state).hpText(.title2).foregroundStyle(.glas(.label)).lineLimit(2).minimumScaleFactor(0.6).hpCounting(state)
                                            if let when { Text(when).hpText(.footnote).foregroundStyle(.glas(.label2)) }
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .accessibilityElement(children: .combine)
                                        .accessibilityIdentifier("hp.detail.state")
                                        Toggle(d.name, isOn: Binding(get: { d.isOn }, set: { _ in session.toggle(d.id) }))
                                            .hpSwitch(showsLabel: false)
                                            .disabled(!d.reachable)
                                            .accessibilityIdentifier("hp.detail.switch")
                                    }
                                } else if let open {
                                    BlindValue(text: d.stateText(l, session), when: when, open: open)
                                } else {
                                    HPDetailValue(d.stateText(l, session), when: when)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.bottom, 24)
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

/// The star in a detail's head (web `FavoriteToggle`): puts the entity among this user's own favourites or takes it out.
private struct FavoriteStar: View {
    let id: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let on = session.settings.favorites.contains(id)
        Button { session.toggleFavorite(id) } label: { HPHeadSymbol("lucide.star", filled: on) }
            .buttonStyle(.plain)
            // it jumps a little when it is given or taken
            .keyframeAnimator(initialValue: 1.0, trigger: reduceMotion ? false : on) { star, scale in star.scaleEffect(scale) } keyframes: { _ in
                SpringKeyframe(1.18, duration: 0.14, spring: .snappy)
                SpringKeyframe(1, duration: 0.36, spring: .bouncy)
            }
            .hpPointer(.circle)
            .sensoryFeedback(.selection, trigger: on)
            .accessibilityLabel(model.localizer.t(on ? "globalSettings.favorite.remove" : "globalSettings.favorite.add"))
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityIdentifier("hp.detail.favorite")
    }
}
