import Foundation
import Testing
@testable import HAPulseKit

/// The forecast over the connection and the admin's choice of the weather source.
@MainActor
struct WeatherSourceTests {
    @Test func theForecastComesByItselfAndEnds() async throws {
        let ha = DemoHA(home: try DemoHome.load().withOverview())
        let s = try SettingsWriteTests().session(ha)
        await s.start()
        try await eventuallyMain("weather") { s.weatherEntity != nil }
        #expect(s.weatherEntity?.entityId == "weather.demo_other" || s.weatherEntity?.entityId == "weather.home")
        let store = WeatherForecastStore()
        let running = Task { await store.follow(s, "weather.home") }
        try await eventuallyMain("both kinds") { store.hourly.count == 48 && store.daily.count == 10 }
        #expect(await ha.forecastSubs.count == 2)
        let now = Date()
        #expect(Weather.hours(store.hourly, from: now).count == 24)
        #expect(Weather.days(store.daily, from: now, calendar: .current).count == 10)
        guard case .starts(.rain, _)? = Weather.outlook(now: "cloudy", store.hourly, at: now) else { Issue.record("no rain ahead"); return }
        running.cancel()
        await running.value
        try await eventuallyMainAsync("both ended") { await ha.forecastSubs.isEmpty }
        await s.stop()
    }

    /// What the overview's screenshots need: the blinds card shown, the weather of the chosen source, its words.
    @Test func theOverviewsDemoHome() async throws {
        let s = try HomeSession.demo(.de, overview: true)
        await s.start()
        try await eventuallyMain("the user's settings") { s.weatherEntity?.entityId == "weather.home" && !s.rooms.isEmpty }
        #expect(!s.settings.strings("hiddenSections").contains("blinds"))
        let blinds = BlindRoom.list(s.rooms) { s.entities[$0] }
        #expect(blinds.flatMap(\.covers).count == 6 && blinds.first { $0.id == "living_room" }?.open == 87)
        await s.loadStateTranslations(language: "de")
        for state in ["cloudy", "partlycloudy", "rainy", "clear-night", "lightning-rainy", "snowy", "sunny"] {
            #expect(s.stateTranslations["component.weather.entity_component._.state.\(state)"] != nil, "\(state)")
        }
        await s.close()
    }

    @Test func anEntityWithoutForecast() async throws {
        let s = try SettingsWriteTests().session(DemoHA(home: try DemoHome.load()))
        await s.start()
        try await eventuallyMain("states") { s.weatherEntity != nil }
        let store = WeatherForecastStore()
        await store.follow(s, "weather.nowhere") // returns at once
        #expect(store.hourly.isEmpty && store.daily.isEmpty)
        #expect(await s.forecast("light.kitchen_ceiling", .daily) { _ in } == nil)
        await s.stop()
    }

    @Test func theAdminChoosesTheSourceForEverybody() async throws {
        let ha = DemoHA(home: try DemoHome.load().withOverview())
        await ha.setSystemData(HomeSession.globalKey, SettingsWriteTests.globalDoc)
        let s = try SettingsWriteTests().session(ha)
        await s.start()
        try await eventuallyMain("managed") { s.canEditLayout && s.managed && s.weatherSources.count == 2 }
        let before = try #require(await ha.systemValue(HomeSession.globalKey)?["settings"]?["customization"]?.object)
        #expect(!s.setWeatherSource("light.kitchen_ceiling") && !s.setWeatherSource("weather.nowhere"))
        for id in ["weather.demo_other", "weather.home"] {
            #expect(s.setWeatherSource(id))
            #expect(s.weatherEntity?.entityId == id) // at once
        }
        await s.flushSettings()
        var after = try #require(await ha.systemValue(HomeSession.globalKey)?["settings"]?["customization"]?.object)
        #expect(after["weatherEntity"] == "weather.home")
        after["weatherEntity"] = before["weatherEntity"]
        #expect(after == before) // nothing else changed
        await s.stop()

        let ha2 = DemoHA(home: try DemoHome.load().withOverview())
        await ha2.setAdmin(false)
        let s2 = try SettingsWriteTests().session(ha2)
        await s2.start()
        try await eventuallyMain("ready") { s2.canSaveSettings && s2.user != nil && s2.weatherEntity != nil }
        #expect(!s2.setWeatherSource("weather.demo_other"))
        await s2.stop()
    }
}
