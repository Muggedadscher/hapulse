import ActivityKit
import HAPulseKit
import HAPulsePush
import Observation
import UIKit

/// The app's side of the cards on the Lock Screen. In a real home the service in the house starts, changes and ends them
/// through Apple; the app only passes on Apple's addresses for that and closes the garage. The demo home's cards the app
/// starts and changes itself.
@MainActor
@Observable
final class HouseCards {
    static let shared = HouseCards()

    /// iOS lets the app show such cards (its settings → HAPulse → Live Activities).
    private(set) var enabled = ActivityAuthorizationInfo().areActivitiesEnabled

    /// Where the service is, also when the app was only started for a card.
    @ObservationIgnored var service: @MainActor () async -> (any PushService)? = { nil }
    @ObservationIgnored var deviceID = ""

    /// Apple's address for new cards, and those of the cards there are; "": the card is gone.
    @ObservationIgnored private var start: String?
    @ObservationIgnored private var cards: [String: String] = [:]
    /// What the service has of it.
    @ObservationIgnored private var toldStart: String?
    @ObservationIgnored private var told: [String: String] = [:]
    @ObservationIgnored private var telling = false
    /// Activities already followed, by iOS's own id.
    @ObservationIgnored private var followed: Set<String> = []
    @ObservationIgnored private var demo: Task<Void, Never>?

    private init() {}

    // MARK: following

    /// At every start of the app, also in the background: iOS starts it when the service has started a card.
    func listen(pushes: Bool) {
        // the demo's cards cannot go on without the app that made them
        for a in Activity<HouseActivity>.activities where HouseDemo.isDemo(a.attributes) { end(a.id) }
        Task { for await on in ActivityAuthorizationInfo().activityEnablementUpdates { enabled = on } }
        for a in Activity<HouseActivity>.activities { follow(a) }
        Task { for await a in Activity<HouseActivity>.activityUpdates { follow(a) } }
        guard pushes else { return }
        Task {
            if let token = Activity<HouseActivity>.pushToStartToken, start == nil {
                start = Self.hex(token)
                await tell()
            }
            for await token in Activity<HouseActivity>.pushToStartTokenUpdates {
                start = Self.hex(token)
                await tell()
            }
        }
    }

    private func follow(_ a: Activity<HouseActivity>) {
        guard !HouseDemo.isDemo(a.attributes), followed.insert(a.id).inserted else { return }
        let card = a.attributes.id
        // Apple's answer to the service got lost, and it asked again
        if Activity<HouseActivity>.activities.contains(where: { $0.id != a.id && $0.attributes.id == card && followed.contains($0.id) && Self.stands($0) }) {
            return end(a.id)
        }
        Task {
            await tell()
            for await token in a.pushTokenUpdates {
                cards[card] = Self.hex(token)
                await tell()
            }
        }
        Task {
            for await state in a.activityStateUpdates where state == .dismissed || state == .ended {
                // swiped away or over: the service need not send any more
                if cards[card] != nil { cards[card] = "" }
                await tell()
                break
            }
        }
    }

    private static func stands(_ a: Activity<HouseActivity>) -> Bool { a.activityState == .active || a.activityState == .stale }
    private static func hex(_ token: Data) -> String { token.map { String(format: "%02x", $0) }.joined() }

    private func end(_ id: String) { Task { await CardCalls.end(id) } }

    // MARK: the service

    /// The service knows this device anew, so it needs everything again.
    func again() async {
        toldStart = nil
        told = [:]
        await tell()
    }

    /// Addresses that iOS has already given a card. Its updates do not repeat one that came before the app listened, as when
    /// iOS starts the app for a card; without it the service cannot change the card (29.12.2026: for the first six minutes).
    private func collect() {
        for a in Activity<HouseActivity>.activities where followed.contains(a.id) && Self.stands(a) && cards[a.attributes.id] != "" {
            if let token = a.pushToken { cards[a.attributes.id] = Self.hex(token) }
        }
    }

    /// What the service does not have yet. What does not get through is due again the next time.
    func tell() async {
        collect()
        guard !telling else { return }
        telling = true
        // iOS may have started the app only for this and stops it soon
        let work = BackgroundWork("Live Activity address")
        defer {
            telling = false
            work.end()
        }
        // an address that comes while another one is on its way is found in the next round
        while true {
            if let start, start != toldStart {
                guard (try? await service()?.live(device: deviceID, start: start)) != nil else { return }
                toldStart = start
            } else if let (card, token) = cards.first(where: { told[$0.key] != $0.value }) {
                guard (try? await service()?.live(device: deviceID, card: card, token: token)) != nil else { return }
                told[card] = token
            } else { return }
        }
    }

    /// Signed out: nothing of the house stays on the Lock Screen.
    func clear() async {
        demo?.cancel()
        cards = [:]
        told = [:]
        toldStart = nil
        for id in Activity<HouseActivity>.activities.map(\.id) { await CardCalls.end(id) }
    }

    // MARK: "Schließen"

    /// The card says at once that the door closes; the service says when it is closed. Should nothing come of it, iOS calls
    /// the card old after a minute, and it shows the open door again (`HouseWords.shown`). false: Home Assistant refused.
    func close(_ card: String, _ call: @MainActor (String) async -> Bool) async -> Bool {
        guard let a = Activity<HouseActivity>.activities.first(where: { $0.attributes.id == card && Self.stands($0) }) else { return true }
        let before = a.content.state, stale = a.content.staleDate
        await CardCalls.update(a.id, HouseWords.closing(before), stale: .now + 60)
        guard await call(a.attributes.entity) else {
            // unless the service has changed it meanwhile
            if a.content.state.phase == .closing { await CardCalls.update(a.id, before, stale: stale) }
            return false
        }
        if HouseDemo.isDemo(a.attributes) {
            try? await Task.sleep(for: .seconds(2))
            await CardCalls.end(a.id, .init(phase: .closed), .after(.now + 30))
        }
        return true
    }

    // MARK: the demo home

    /// `still`: for a picture, nothing moves and nothing sounds. `ready`: what iOS says when the oven is hot. false: iOS does not allow it.
    func show(_ card: HouseActivity, _ state: HouseActivity.ContentState, still: Bool = false, ready: String? = nil) async -> Bool {
        if !still {
            demo?.cancel()
            let old = Activity<HouseActivity>.activities.filter { $0.attributes.kind == card.kind && HouseDemo.isDemo($0.attributes) }.map(\.id)
            for id in old { await CardCalls.end(id) }
        }
        guard enabled, let a = try? Activity.request(attributes: card, content: .init(state: state, staleDate: nil, relevanceScore: state.phase.rank), pushType: nil) else { return false }
        let id = a.id
        if state.phase == .closed { await CardCalls.end(id, state, .usual) }
        guard !still, card.kind == .oven else { return true }
        // iOS gives the app about 30 s after it was left; the oven is hot before that
        let work = BackgroundWork("Live Activity")
        demo = Task {
            for step in 1...HouseDemo.steps {
                try? await Task.sleep(for: .seconds(2.2))
                guard !Task.isCancelled, Activity<HouseActivity>.activities.contains(where: { $0.id == id && Self.stands($0) }) else { break }
                await CardCalls.update(id, HouseDemo.oven(step: step), ready: step == HouseDemo.steps ? ready : nil)
            }
            if !Task.isCancelled { await CardCalls.end(id, nil, .after(.now + 180)) }
            work.end()
        }
        return true
    }
}

/// iOS's own calls on a card. They leave the main actor, and an `Activity` may not be carried across (it is not
/// `Sendable`), so the card is found again there by iOS's id. One that is gone meanwhile needs nothing.
private enum CardCalls {
    enum Leaves: Sendable { case now, usual, after(Date) }

    /// `last`: what the card shows until it leaves; nil: what it shows now.
    @concurrent
    static func end(_ id: String, _ last: HouseActivity.ContentState? = nil, _ leaves: Leaves = .now) async {
        let policy: ActivityUIDismissalPolicy = switch leaves {
        case .now: .immediate
        case .usual: .default
        case .after(let date): .after(date)
        }
        for a in Activity<HouseActivity>.activities where a.id == id {
            await a.end(last.map { ActivityContent(state: $0, staleDate: nil, relevanceScore: $0.phase.rank) }, dismissalPolicy: policy)
        }
    }

    /// `ready`: iOS lights up the screen, sounds and says this.
    @concurrent
    static func update(_ id: String, _ state: HouseActivity.ContentState, stale: Date? = nil, ready: String? = nil) async {
        // iOS looks the words up in the app's own tables; not found, it shows them as they are
        let alert = ready.map { AlertConfiguration(title: LocalizedStringResource(stringLiteral: $0), body: "", sound: .default) }
        for a in Activity<HouseActivity>.activities where a.id == id {
            await a.update(ActivityContent(state: state, staleDate: stale, relevanceScore: state.phase.rank), alertConfiguration: alert)
        }
    }
}
