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
        for a in Activity<HouseActivity>.activities where HouseDemo.isDemo(a.attributes) { end(a) }
        Task { for await on in ActivityAuthorizationInfo().activityEnablementUpdates { enabled = on } }
        for a in Activity<HouseActivity>.activities { follow(a) }
        Task { for await a in Activity<HouseActivity>.activityUpdates { follow(a) } }
        guard pushes else { return }
        Task {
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
            return end(a)
        }
        Task {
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

    private func end(_ a: Activity<HouseActivity>) { Task { await a.end(nil, dismissalPolicy: .immediate) } }

    // MARK: the service

    /// The service knows this device anew, so it needs everything again.
    func again() async {
        toldStart = nil
        told = [:]
        await tell()
    }

    /// What the service does not have yet. What does not get through is due again the next time.
    func tell() async {
        guard !telling else { return }
        telling = true
        defer { telling = false }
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
        for a in Activity<HouseActivity>.activities { await a.end(nil, dismissalPolicy: .immediate) }
    }

    // MARK: "Schließen"

    /// The card says at once that the door closes; the service says when it is closed. Should nothing come of it, iOS calls
    /// the card old after a minute, and it shows the open door again (`HouseWords.shown`). false: Home Assistant refused.
    func close(_ card: String, _ call: @MainActor (String) async -> Bool) async -> Bool {
        guard let a = Activity<HouseActivity>.activities.first(where: { $0.attributes.id == card && Self.stands($0) }) else { return true }
        let before = a.content
        await a.update(.init(state: HouseWords.closing(before.state), staleDate: .now + 60, relevanceScore: before.relevanceScore))
        guard await call(a.attributes.entity) else {
            // unless the service has changed it meanwhile
            if a.content.state.phase == .closing { await a.update(before) }
            return false
        }
        if HouseDemo.isDemo(a.attributes) {
            try? await Task.sleep(for: .seconds(2))
            await a.end(.init(state: .init(phase: .closed), staleDate: nil), dismissalPolicy: .after(.now + 30))
        }
        return true
    }

    // MARK: the demo home

    /// `still`: for a picture, nothing moves and nothing sounds. false: iOS does not allow it.
    func show(_ card: HouseActivity, _ state: HouseActivity.ContentState, still: Bool = false, ready: AlertConfiguration? = nil) async -> Bool {
        if !still {
            demo?.cancel()
            for a in Activity<HouseActivity>.activities where a.attributes.kind == card.kind && HouseDemo.isDemo(a.attributes) {
                await a.end(nil, dismissalPolicy: .immediate)
            }
        }
        guard enabled, let a = try? Activity.request(attributes: card, content: .init(state: state, staleDate: nil), pushType: nil) else { return false }
        if state.phase == .closed { await a.end(a.content, dismissalPolicy: .default) }
        guard !still, card.kind == .oven else { return true }
        // iOS gives the app about 30 s after it was left; the oven is hot before that
        let work = BackgroundWork("Live Activity")
        demo = Task {
            for step in 1...HouseDemo.steps {
                try? await Task.sleep(for: .seconds(2.2))
                guard !Task.isCancelled, Self.stands(a) else { break }
                await a.update(.init(state: HouseDemo.oven(step: step), staleDate: nil), alertConfiguration: step == HouseDemo.steps ? ready : nil)
            }
            if !Task.isCancelled { await a.end(a.content, dismissalPolicy: .after(.now + 180)) }
            work.end()
        }
        return true
    }
}
