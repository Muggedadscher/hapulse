import Foundation
import Observation

extension HomeSession {
    /// Keeps a forecast coming; nil when Home Assistant refuses it (the entity has none of this kind).
    func forecast(_ entityId: String, _ kind: Weather.ForecastKind,
                  _ handler: @escaping @Sendable ([Weather.Entry]) -> Void) async -> HASubscription? {
        do {
            return try await client.subscribe(Weather.subscription(entityId, kind)) { handler(Weather.entries($0, kind)) }
        } catch {
            Log("weather").error("no \(kind.rawValue) forecast from \(entityId): \(error)")
            return nil
        }
    }

    func endForecast(_ sub: HASubscription) async { await client.unsubscribe(sub) }

    /// The weather entity of this home (web `useWeatherEntity`).
    public var weatherEntity: HAEntity? {
        let preferred = settings.customization["weatherEntity"]?.string
        return preferred.flatMap { entities[$0] } ?? Weather.entity(entities.domain("weather"), preferred: nil)
    }

    /// All of them, for the admin's choice, by name.
    public var weatherSources: [HAEntity] {
        entities.domain("weather").values
            .sorted { ($0.friendlyName ?? $0.entityId, $0.entityId) < ($1.friendlyName ?? $1.entityId, $1.entityId) }
    }
}

/// The forecast of the weather entity on screen. Home Assistant pushes it (`weather/subscribe_forecast`) and sends a new
/// one whenever the source has one; the subscriptions last as long as `follow` runs.
@MainActor
@Observable
public final class WeatherForecastStore {
    public private(set) var hourly: [Weather.Entry] = []
    public private(set) var daily: [Weather.Entry] = []
    private var source: String?

    public init() {}

    /// Follows the entity until the task is cancelled. Another entity starts empty. An entity from before Home Assistant
    /// 2024.4 still carries its days in an attribute, which the web reads as well.
    public func follow(_ session: HomeSession, _ entityId: String) async {
        if source != entityId {
            source = entityId
            hourly = []
            daily = []
        }
        guard let e = session.entities[entityId] else { return }
        if let own = e.attributes["forecast"] {
            let list = Weather.entries(["forecast": own], .daily)
            if list.count > 1, list[1].date.timeIntervalSince(list[0].date) < 6 * 3600 { hourly = list } else { daily = list }
        }
        let kinds = [Weather.offers(e, .hourly) ? .hourly : nil, Weather.daysKind(e)].compactMap { $0 }
        guard !kinds.isEmpty else { return }
        let (events, feed) = AsyncStream.makeStream(of: (Weather.ForecastKind, [Weather.Entry]).self)
        var subs: [HASubscription] = []
        for kind in kinds {
            // in tasks of their own: closing the window in between must not cut the message off on its way
            let sub = Task { await session.forecast(entityId, kind) { feed.yield((kind, $0)) } }
            if let s = await sub.value { subs.append(s) }
        }
        // ends when the task is cancelled
        for await (kind, entries) in events {
            guard source == entityId, !Task.isCancelled else { break }
            if kind == .hourly { hourly = entries } else { daily = entries }
        }
        let done = subs
        Task { for s in done { await session.endForecast(s) } }
    }
}
