import SwiftUI
import HAPulseKit
import HAPulseUI

/// What the Automations page, its page of all runs and an automation's window show; one per window (`WindowNav`), so the
/// window, which the frame presents, has the same runs as the page.
@MainActor
@Observable
final class AutomationsModel {
    /// nil until Home Assistant's lists are there
    fileprivate(set) var items: [AutomationItem]?
    fileprivate(set) var rooms: [(id: String, name: String)] = []
    let runs = AutomationRunsStore()
    @ObservationIgnored private var reload: Task<Void, Never>?

    func item(_ id: String?) -> AutomationItem? { id.flatMap { id in items?.first { $0.id == id } } }
    func room(_ item: AutomationItem) -> String? { rooms.first { $0.id == item.areaId }?.name }

    /// A live run has no trigger yet: Home Assistant writes its logbook every 5 s. One wait for all that run meanwhile.
    fileprivate func reloadSoon(_ session: HomeSession) {
        guard reload == nil else { return }
        reload = Task {
            try? await Task.sleep(for: .seconds(6))
            reload = nil
            await runs.load(session)
        }
    }
}

extension View {
    /// Keeps the automations and today's runs current while this view is on screen.
    func automationsFeed() -> some View { modifier(AutomationsFeed()) }
}

/// What the list is made of: read on its own, so that a state somewhere in the house draws only this anew, not the page.
private struct AutomationsSource: Equatable {
    let entities: [String: HAEntity]?
    let registries: Registries?
    let names: [String: String]?

    @MainActor
    init(_ session: HomeSession) {
        entities = session.loaded ? session.entities.entities.filter { $0.key.hasPrefix("automation.") } : nil
        registries = session.registries
        names = session.automationCategories
    }
}

private struct AutomationsFeed: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav

    func body(content: Content) -> some View {
        content
            .onChange(of: AutomationsSource(session), initial: true) { _, source in take(source) }
            // today's runs now, after a new connection, when the page is pulled down and at midnight; after a failure
            // again in 30 s
            .task(id: fetches) {
                guard fetches != nil else { return }
                while !Task.isCancelled {
                    await nav.automations.runs.load(session)
                    if nav.automations.runs.failed {
                        try? await Task.sleep(for: .seconds(30))
                        continue
                    }
                    let now = Date(), day = Calendar.current.startOfDay(for: now)
                    let next = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? now.addingTimeInterval(86400)
                    try? await Task.sleep(for: .seconds(max(1, next.timeIntervalSince(now) + 1)))
                }
            }
    }

    /// How often this connection's lists were read; nil while there is nothing to ask for (the runs are asked for by the
    /// automations' ids).
    private var fetches: Int? {
        guard case .connected = session.status, session.loaded, session.registryFetches > 0 else { return nil }
        return session.registryFetches
    }

    private func take(_ source: AutomationsSource) {
        guard let entities = source.entities, let names = source.names else { return }
        let data = nav.automations, locale = Locale(identifier: model.localizer.locale.rawValue)
        let items = Automations.items(entities, source.registries, categoryNames: names)
        if items != data.items { data.items = items }
        data.rooms = Automations.rooms(items, source.registries, locale: locale)
        if nav.automationWindow != nil, data.item(nav.automationWindow) == nil { nav.automationWindow = nil }
        var fresh = false
        for e in entities.values where data.runs.follow(e) { fresh = true }
        if fresh { data.reloadSoon(session) }
    }
}

/// The page's words: times, hours, triggers.
@MainActor
struct AutomationWords {
    let l: Localizer
    let session: HomeSession
    let locale: Locale
    let calendar = Calendar.current
    /// The day shown: with the next one a row's "Heute" becomes "Gestern", though the row itself did not change.
    let day: Date?

    init(_ l: Localizer, _ session: HomeSession, day: Date?) {
        self.l = l
        self.session = session
        self.day = day
        locale = Locale(identifier: l.locale.rawValue)
    }

    private var style: Date.FormatStyle { Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone) }

    func time(_ d: Date) -> String { d.formatted(style.hour().minute()) }
    func seconds(_ d: Date) -> String { d.formatted(style.hour().minute().second()) }

    /// "Heute, 21:00", "Gestern, 12:51", "23. Okt.", "Nie".
    func when(_ d: Date?) -> String {
        guard let d else { return l.t("automations.time.never") }
        if calendar.isDateInToday(d) { return "\(l.t("entityDetail.today")), \(time(d))" }
        if calendar.isDateInYesterday(d) { return "\(l.t("entityDetail.yesterday")), \(time(d))" }
        let day = style.day().month(.abbreviated)
        return d.formatted(calendar.isDate(d, equalTo: .now, toGranularity: .year) ? day : day.year())
    }

    /// The hours on a day without a clock change, so that each has its own word.
    private static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .gmt
        return c
    }()
    private func at(_ hour: Int) -> Date { Date(timeIntervalSinceReferenceDate: Double(hour) * 3600) }

    /// "20 Uhr", "20:00", "8 PM"
    func hour(_ h: Int) -> String {
        guard twelveHours else { return l.t("energy.chart.hourLast", ["hour": .number(Double(h))]) }
        return at(h).formatted(Date.FormatStyle(locale: locale, calendar: Self.utc, timeZone: .gmt).hour())
    }

    private var twelveHours: Bool { locale.hourCycle == .oneToTwelve || locale.hourCycle == .zeroToEleven }

    /// "6–7 Uhr", "6 – 7 AM". By hand with a 24-hour clock: the system writes "06–07 Uhr", and midnight as another day.
    func hours(_ h: Int) -> String {
        guard twelveHours else {
            let end = hour(h + 1)
            // "6–7 Uhr", but "6:00–7:00"
            return end.contains(":") ? "\(h):00–\(end)" : "\(h)–\(end)"
        }
        guard h < 23 else { return "\(hour(h)) – \(hour(0))" }
        return (at(h)..<at(h + 1)).formatted(Date.IntervalFormatStyle(locale: locale, calendar: Self.utc, timeZone: .gmt).hour())
    }

    /// Under the bars: "0", "6", "12", "18" and "24 Uhr"; with a 12-hour clock "12 AM", "6 AM", "12 PM", "6 PM" and no end.
    var marks: (at: [String], end: String) {
        ([0, 6, 12, 18].map { twelveHours ? hour($0) : String($0) },
         twelveHours ? "" : l.t("energy.chart.hourLast", ["hour": .number(24)]))
    }

    func times(_ n: Int) -> String { l.t("automations.day.times", ["count": .number(Double(n))]) }

    func group(_ category: String) -> String { category == Automations.general ? l.t("automations.section.generalLabel") : category }

    /// What started a run, in words; nil while Home Assistant has not said.
    func trigger(_ t: AutomationTrigger?) -> String? {
        switch t {
        case nil: nil
        case .time: l.t("automations.trigger.time")
        case .sun: l.t("automations.trigger.sun")
        case .system: "Home Assistant"
        case .other: l.t("automations.trigger.unknown")
        case .entity(let id): session.settings.ownName(id) ?? session.entities[id]?.friendlyName ?? id
        }
    }

    func icon(_ t: AutomationTrigger?) -> String {
        var entity: HAEntity?
        if case .entity(let id) = t { entity = session.entities[id] }
        return "lucide.\((t ?? .other).icon(entity))"
    }
}
