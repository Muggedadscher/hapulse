import Foundation
import Observation

/// What HAPulse is connected to, for the page "Verbindungen" in the settings (admins): the home, the cameras, the music
/// and the assistant, each with how it is, and what the head says about all of them.
public enum Connections {
    public enum Part: String, CaseIterable, Sendable, Identifiable {
        case home, cameras, music, assistant, push
        public var id: Self { self }

        public var icon: String {
            switch self {
            case .home: "lucide.house"
            case .cameras: "lucide.cctv"
            case .music: "lucide.music"
            case .assistant: "lucide.sparkles"
            case .push: "lucide.bell"
            }
        }

        public func title(_ l: Localizer) -> String {
            switch self {
            case .home: l.t("settings.group.home")
            case .cameras: l.t("cameraSource.room.title")
            case .music: l.t("nav.music")
            case .assistant: l.t("nav.assistant")
            case .push: l.t("notify.title")
            }
        }
    }

    public enum State: Equatable, Sendable {
        case checking
        case on(Detail)
        /// nobody has set it up
        case missing
        /// set up, but it does not answer
        case failed
        /// this home does not have it: it is not shown
        case absent
    }

    public enum Detail: Equatable, Sendable {
        case home(version: String)
        case cameras(Int)
        case music(version: String?, own: Bool)
        case assistant(ownAddress: Bool)
        case push(devices: Int)
    }

    /// Music Assistant's answer as a state. `players`: Home Assistant has players of Music Assistant, so there is one
    /// somewhere that the app does not find on its own.
    public static func music(_ link: HomeSession.MusicLink, players: Bool) -> State {
        switch link {
        case .on(let version, let own): .on(.music(version: version, own: own))
        case .none: players ? .missing : .absent
        case .failed: .failed
        }
    }

    /// The assistant service's answer: no service behind HAPulse's address means the home has none.
    public static func assistant(_ problem: Assistant.Problem?, ownAddress: Bool) -> State {
        switch problem {
        case nil: .on(.assistant(ownAddress: ownAddress))
        // an address typed here that leads nowhere is a mistake to show
        case .unavailable: ownAddress ? .failed : .absent
        default: .failed
        }
    }

    /// The notification service's answer; without Apple's key it cannot send anything yet.
    public static func push(_ answer: Result<Push.Overview, any Error>) -> State {
        switch answer {
        case .success(let o): o.hasKey ? .on(.push(devices: o.devices.count)) : .missing
        case .failure(let e): e as? Push.Problem == .absent ? .absent : .failed
        }
    }

    /// The row's second line.
    public static func note(_ state: State, _ l: Localizer) -> String {
        switch state {
        case .checking: l.t("connections.checking")
        case .missing: l.t("connections.notSetUp")
        case .failed: l.t("connections.unreachable")
        case .absent: ""
        case .on(.home(let version)): version.isEmpty ? "Home Assistant" : "Home Assistant " + version
        case .on(.cameras(let count)): "Sentinel · " + l.t("glas.nvr.setup.cameras", ["count": .number(Double(count))])
        case .on(.music(_, let own)): l.t(own ? "connections.ownServer" : "connections.throughHome")
        case .on(.assistant(let own)): l.t(own ? "connections.ownAddress" : "connections.found")
        case .on(.push(let count)): l.t("notify.devices.count", ["count": .number(Double(count))])
        }
    }

    /// The head: one line and one below it. `shared`: everybody uses what is set up here.
    public static func head(_ states: [Part: State], shared: Bool, _ l: Localizer) -> (title: String, note: String) {
        let shown = shown(states)
        // through the home comes nearly everything else
        if states[.home] == .failed { return (l.t("connections.failed.home"), l.t("settings.status.reconnecting")) }
        if shown.contains(where: { states[$0] == .checking }) { return (l.t("connections.checking"), " ") }
        let open = shown.filter { !isOn(states[$0]) }
        guard let first = open.first else {
            return (l.t("connections.allOn"), l.t(shared ? "connections.everybody" : "connections.thisDevice"))
        }
        let count = l.t("connections.count", ["on": .number(Double(shown.count - open.count)), "total": .number(Double(shown.count))])
        if open.count > 1 { return (l.t("connections.several"), count) }
        return states[first] == .missing
            ? (l.t("connections.missing.\(first.rawValue)"), l.t("connections.rest"))
            : (l.t("connections.failed.\(first.rawValue)"), count)
    }

    /// The value of the row in the settings; "" while it is not known yet.
    public static func summary(_ states: [Part: State], _ l: Localizer) -> String {
        let shown = shown(states)
        guard !shown.isEmpty, !shown.contains(where: { states[$0] == .checking }) else { return "" }
        let on = shown.count { isOn(states[$0]) }
        return on == shown.count ? l.t("connections.allActive")
            : l.t("connections.count", ["on": .number(Double(on)), "total": .number(Double(shown.count))])
    }

    public static func shown(_ states: [Part: State]) -> [Part] {
        Part.allCases.filter { states[$0] != nil && states[$0] != .absent }
    }

    public static func isOn(_ state: State?) -> Bool { if case .on = state { true } else { false } }
}

/// Asks the connections how they are, each on its own so that a slow one holds up nobody. An answer to an older round is
/// dropped.
@MainActor
@Observable
public final class ConnectionsStore {
    public private(set) var states: [Connections.Part: Connections.State] = [:]
    @ObservationIgnored private var round = 0

    public init() {}

    /// What is known already stays on screen until the new answer is there.
    public func check(_ ask: [Connections.Part: @MainActor @Sendable () async -> Connections.State]) async {
        round += 1
        let mine = round
        for part in Connections.Part.allCases where ask[part] != nil && states[part] == nil { states[part] = .checking }
        let asked = ask.map { part, question in
            Task {
                let state = await question()
                if mine == round, !Task.isCancelled, states[part] != state { states[part] = state }
            }
        }
        await withTaskCancellationHandler {
            for task in asked { await task.value }
        } onCancel: {
            for task in asked { task.cancel() }
        }
    }
}
