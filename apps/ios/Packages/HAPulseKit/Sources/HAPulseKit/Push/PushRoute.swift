import Foundation
import HAPulsePush

/// Where a tap on a notification or on one of its buttons leads in the app.
public enum PushRoute: Equatable, Sendable {
    /// the ring window of this doorbell; `open`: "Öffnen" was tapped, Face ID comes at once
    case ring(doorbell: String, at: Int64, open: Bool)
    /// the list "Es hat geklingelt"
    case rings
    /// a camera, live without `at` (ms); `event`: what happened there
    case camera(String, at: Double?, event: Double?)
    case room(String)
    case security
    case windows
    case overview
    case detail(String)
    /// the notifications window at this message
    case message(String)

    /// So long after the ring somebody may still stand at the door: then the ring window opens, later the recording.
    public static let ringFresh: TimeInterval = 5 * 60

    /// nil: the app opens where it was.
    public static func of(_ note: PushNote, _ action: PushAction? = nil, now: Date = Date()) -> PushRoute? {
        switch note.kind {
        case .ring:
            if action == .live, let camera = note.cameraId { return .camera(camera, at: nil, event: nil) }
            let fresh = now.timeIntervalSince(note.date) < ringFresh && note.done != true
            if fresh || action == .open, let bell = note.entityId {
                // an old notification still leads to the door, but asks like the ring window does
                return .ring(doorbell: bell, at: Int64(note.at), open: action == .open && fresh)
            }
            // 10 s before the ring, as from the list of rings: the visitor walks up
            return note.cameraId.map { .camera($0, at: note.at - 10_000, event: nil) } ?? .rings
        case .smoke, .gas, .leak: return note.areaId.map(PushRoute.room) ?? .security
        case .alarm: return .security
        case .rain: return .windows
        case .waste: return .overview
        case .person: return note.cameraId.map { .camera($0, at: note.at - 5000, event: note.at) }
        case .camera: return note.cameraId.map { .camera($0, at: nil, event: nil) }
        case .fault: return note.entityId.map(PushRoute.detail)
        case .message: return .message(note.id)
        case .test: return nil
        }
    }
}

/// The buttons that are done without opening the app. The app then runs for a few seconds in the background, without a
/// connection to Home Assistant: one call each.
public struct PushButtons: Sendable {
    private let rest: any HARest

    public init(rest: any HARest = URLSessionRest()) { self.rest = rest }

    /// Closes a garage door from its card on the Lock Screen. Opening does not exist there.
    public func close(_ door: String, home: URL, token: String) async -> Bool {
        guard door.hasPrefix("cover."), let body = try? JSONEncoder().encode(JSONValue.object(["entity_id": .string(door)])),
              let answer = try? await rest.send("POST", "api/services/cover/close_cover", at: home, token: token,
                                                type: "application/json", body: body) else { return false }
        return (200..<300).contains(answer.status)
    }

    /// `home`: Home Assistant's address, `service`: the notification service. false: it did not work, the person is told.
    public func perform(_ action: PushAction, _ note: PushNote, home: URL, token: String, service: (any PushService)?) async -> Bool {
        switch action {
        case .reply(let i):
            guard let entity = note.replyEntity, let replies = note.replies, replies.indices.contains(i) else { return false }
            guard let body = try? JSONEncoder().encode(JSONValue.object(["entity_id": .string(entity), "option": .string(replies[i])])),
                  let answer = try? await rest.send("POST", "api/services/select/select_option", at: home, token: token,
                                                    type: "application/json", body: body) else { return false }
            return (200..<300).contains(answer.status)
        case .take:
            do { try await service?.take(note: note.id) } catch Push.Problem.over {} catch { return false }
            return service != nil
        case .notToday:
            do { try await service?.quietRainToday() } catch { return false }
            return service != nil
        case .open, .live, .show: return true
        }
    }
}
