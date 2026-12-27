import HAPulseKit
import HAPulsePush
import SwiftUI

/// One window's part of the notifications: keeps this device known to the service, and goes where a tapped notification
/// leads. Inside `DoorbellHost`, whose model it needs.
struct PushHost: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(AppController.self) private var app
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(DoorbellModel.self) private var doorbell
    @Environment(\.scenePhase) private var phase
    @AppStorage(AssistantAddress.key) private var address = ""
    private let center = PushCenter.shared

    func body(content: Content) -> some View {
        content
            .task(id: key) { await center.follow(session) }
            .onChange(of: phase) { _, new in
                // back from iOS's settings, or after a day
                if new == .active { Task { await center.follow(session) } }
            }
            .onChange(of: Lead(way: center.way, ready: session.loaded && phase == .active), initial: true) { _, lead in
                guard lead.ready, let route = lead.way == nil ? nil : center.takeWay() else { return }
                Task { await go(route) }
            }
            .task(id: Ring(ready: session.loaded && center.store.phase == .ready, off: center.store.prefs.ringRepliesOff)) { await rings() }
            .task(id: session.loaded) {
                guard session.loaded, let kind = LaunchOptions.current.notify.flatMap(PushNote.Kind.init(rawValue:)) else { return }
                try? await Task.sleep(for: .seconds(2)) // rooms and doorbell
                _ = await center.show(kind, .of(session, doorbell, model.localizer), after: 6)
            }
    }

    private struct Ring: Equatable {
        let ready: Bool
        let off: [String]
    }

    /// The buttons of a ring, once the doorbell and this person's choices are known. Asked now and then instead of
    /// following every state of the home.
    private func rings() async {
        guard session.loaded, center.store.phase == .ready else { return }
        let locale = Locale(identifier: model.localizer.locale.rawValue)
        var doors = doorbell.doorbells(session, locale: locale)
        for _ in 0..<10 where doors.isEmpty { // the registries come a moment later
            guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            doors = doorbell.doorbells(session, locale: locale)
        }
        guard doors.count == 1, let bell = doors.first else { return center.rings(nil) }
        let options = Doorbell.quickReplyOptions(bell.quickReplyEntity.flatMap { session.entities[$0] })
        center.rings(PushSample.ring(bell, options, off: center.store.prefs.ringRepliesOff))
    }

    private struct Lead: Equatable {
        let way: PushCenter.Way?
        let ready: Bool
    }

    private var key: String {
        [String(session.loaded), session.settings.hapulseURL, address, session.user?.id ?? "", center.told].joined(separator: "|")
    }

    private func go(_ route: PushRoute) async {
        let state = doorbell.state
        switch route {
        case .ring(let entity, let at, let open):
            guard let door = await door(entity) else { return security() }
            state.answer(door, at: at, open: open)
        case .rings:
            clear { state.historyOpen = true }
        case .camera(let id, let at, let event):
            clear { nav.openCamera(CameraMoment(camera: id, at: at, event: event, place: "push")) }
        case .room(let id):
            for _ in 0..<50 where session.rooms.isEmpty { try? await Task.sleep(for: .milliseconds(100)) }
            guard session.rooms.contains(where: { $0.id == id }) else { return security() }
            clear { nav.openRoom(id) }
        case .security: security()
        case .windows:
            clear {
                nav.open(.overview, compact: nav.compact, more: session.nav.more)
                nav.chipWindow = .doors
            }
        case .overview: clear { nav.open(.overview, compact: nav.compact, more: session.nav.more) }
        case .detail(let id):
            guard session.entities[id] != nil else { return }
            clear { nav.showDetail(id) }
        }
    }

    /// The doorbell of this entity: after a cold start it is only found once the registries are there.
    private func door(_ entity: String) async -> String? {
        for _ in 0..<80 {
            let doors = doorbell.doorbells(session, locale: Locale(identifier: model.localizer.locale.rawValue))
            if let d = doors.first(where: { $0.entityId == entity }) { return d.id }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return nil
    }

    private func security() { clear { nav.open(.security, compact: nav.compact, more: session.nav.more) } }

    /// What lies over the page closes first.
    private func clear(then action: @escaping () -> Void) {
        doorbell.state.close()
        doorbell.state.historyOpen = false
        nav.notificationsOpen = false
        nav.closeWindows()
        nav.leaveChipWindow(then: action)
    }
}

extension PushSample.Home {
    /// This home, for the demo's samples.
    @MainActor
    static func of(_ session: HomeSession, _ doorbell: DoorbellModel, _ l: Localizer) -> PushSample.Home {
        let locale = Locale(identifier: l.locale.rawValue)
        return .init(entities: session.inventorySorted, rooms: session.rooms, doorbell: doorbell.doorbells(session, locale: locale).first,
                     cameras: PushOffers.cameras(session, doorbell), bin: WasteCard.bins(session, l, now: .now).first?.name,
                     name: { session.name(of: $0) })
    }
}

extension PushOffers {
    @MainActor
    static func of(_ session: HomeSession, _ doorbell: DoorbellModel, _ l: Localizer) -> PushOffers {
        var o = PushOffers()
        let entities = session.inventorySorted
        o.ring = !doorbell.doorbells(session, locale: Locale(identifier: l.locale.rawValue)).isEmpty
        o.rain = hasRain(entities)
        o.waste = !WasteCard.bins(session, l, now: .now).isEmpty
        o.cameras = cameras(session, doorbell).map(\.name)
        o.dangers = dangers(entities)
        return o
    }

    /// Sentinel's cameras; the demo home without a drawn Sentinel has Home Assistant's.
    @MainActor
    static func cameras(_ session: HomeSession, _ doorbell: DoorbellModel) -> [(id: String, name: String)] {
        guard doorbell.cameras.isEmpty, NvrAccess.client(session) == nil, PushCenter.shared.isDemo else { return doorbell.cameras }
        return session.entities.domain("camera").values.sorted { $0.entityId < $1.entityId }.map { ($0.entityId, session.name(of: $0)) }
    }
}
