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
            .onChange(of: rings, initial: true) { _, new in if new.ready { tellRings() } }
            .task(id: session.loaded) {
                guard session.loaded, let kind = LaunchOptions.current.notify.flatMap(PushNote.Kind.init(rawValue:)) else { return }
                try? await Task.sleep(for: .seconds(2)) // rooms and doorbell
                _ = await center.show(kind, .of(session, doorbell, model.localizer), after: 6)
            }
            .task(id: session.loaded) {
                guard session.loaded, let live = LaunchOptions.current.live else { return }
                let phase = HouseActivity.Phase(rawValue: live) ?? .heating
                _ = await center.show(phase == .heating || phase == .ready ? .oven : .garage, session, still: phase)
                if live == "both" { _ = await center.show(.garage, session, still: .open) }
            }
    }

    /// What the buttons of a ring hang on. Rooms and names, the settings and the cameras arrive one after the other, and
    /// each of them adds a button. Not the state of anything, which would ask with every change in the home.
    private struct Rings: Equatable {
        let ready: Bool
        let off: [String]
        let inventory: Int
        let doorbells: JSONValue?
        let cameras: [String]
    }

    private var rings: Rings {
        .init(ready: session.loaded && session.registries != nil && center.store.phase == .ready, off: center.store.prefs.ringRepliesOff,
              inventory: session.inventory, doorbells: session.settings.customization["doorbells"], cameras: doorbell.cameras.map(\.id))
    }

    private func tellRings() {
        // Sentinel's cameras are still on their way: what is known from the last time is better than a ring without one
        if doorbell.cameras.isEmpty, doorbell.sentinel(session) != nil { return }
        let doors = doorbell.doorbells(session, locale: Locale(identifier: model.localizer.locale.rawValue))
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
                nav.show(.doors)
            }
        case .overview: clear { nav.open(.overview, compact: nav.compact, more: session.nav.more) }
        case .detail(let id):
            guard session.entities[id] != nil else { return }
            clear { nav.showDetail(id) }
        case .message(let id): message(id)
        }
    }

    /// The notifications window at this message. One that is open stays and goes there.
    private func message(_ id: String) {
        Task { await center.load(session) } // it may have come while nobody was looking
        func show() {
            // a camera on the iPad has no avatar the window could hang at
            if !nav.compact, nav.cameraInFront { nav.open(.overview, compact: false, more: session.nav.more) }
            nav.notificationsSource = nil
            nav.notificationsMessage = id
            nav.notificationsOpen = true
        }
        guard nav.notificationsOpen else { return clear { show() } }
        doorbell.state.close()
        doorbell.state.historyOpen = false
        show()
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
        o.live = hasLive(entities, session.registries)
        return o
    }

    /// Sentinel's cameras; the demo home without a drawn Sentinel has Home Assistant's.
    @MainActor
    static func cameras(_ session: HomeSession, _ doorbell: DoorbellModel) -> [(id: String, name: String)] {
        guard doorbell.cameras.isEmpty, NvrAccess.client(session) == nil, PushCenter.shared.isDemo else { return doorbell.cameras }
        return session.entities.domain("camera").values.sorted { $0.entityId < $1.entityId }.map { ($0.entityId, session.name(of: $0)) }
    }
}
