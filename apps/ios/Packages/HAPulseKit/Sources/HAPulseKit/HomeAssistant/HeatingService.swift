import Foundation
import Observation

/// What the heating plan sends to Home Assistant (port of `ha/heatingPlan.ts` and `heatingSave.ts`; the way through
/// Home Assistant: docs/HEIZPLAN.md). Every call works without admin rights. Writing the schedule starts the automation
/// `automation.heizplan_speichern`; that call succeeds even when the automation refuses the request, so the schedule
/// is read back and compared, and the editor stays open when it does not match.
extension HomeSession {
    /// The periods of a schedule; nil when they cannot be read (no connection, error, unexpected answer).
    public func heatingWeek(_ scheduleId: String) async -> HeatingWeek? {
        let r = try? await client.callService("schedule", "get_schedule", target: ["entity_id": .string(scheduleId)], returnResponse: true)
        return HeatingPlans.parseWeek(r?["response"], scheduleId)
    }

    /// Switches a room's plan, i.e. its whole automation (its window and frost handling too: the caller asks before
    /// switching off). After switching on, the automation is started once, so the plan applies at once.
    public func setHeatingPlan(_ automation: String, on: Bool) async throws {
        let target: [String: JSONValue] = ["entity_id": .string(automation)]
        try await call("automation", on ? "turn_on" : "turn_off", target: target)
        if on { try await call("automation", "trigger", target: target) }
    }

    /// What ✓ in the plan's window sends; nil = not touched.
    public struct HeatingDraft: Equatable, Sendable {
        public var on: Bool?
        public var comfort: Double?
        public var eco: Double?
        public init(on: Bool? = nil, comfort: Double? = nil, eco: Double? = nil) {
            self.on = on
            self.comfort = comfort
            self.eco = eco
        }

        private static func changed(_ draft: Double?, _ helper: HeatingPlans.Helper?) -> Double? {
            guard let helper, let draft, draft != helper.value else { return nil }
            return draft
        }

        /// The draft without what Home Assistant already holds.
        public func changes(_ plan: HeatingPlanState) -> HeatingDraft {
            HeatingDraft(on: on == plan.on ? nil : on, comfort: Self.changed(comfort, plan.comfort), eco: Self.changed(eco, plan.eco))
        }

        public var isEmpty: Bool { on == nil && comfort == nil && eco == nil }
    }

    /// Sends the changed values. When the plan goes on, the temperatures first, so that switching on applies the new
    /// ones; when it goes off, the switch first, so that the automation no longer sets the thermostat. A refused call
    /// throws and stops the steps after it.
    public func saveHeatingDraft(_ plan: HeatingPlanState, _ draft: HeatingDraft) async throws {
        let d = draft.changes(plan)
        func set(_ helper: HeatingPlans.Helper?, _ value: Double?) async throws {
            guard let helper, let value else { return }
            try await call("input_number", "set_value", data: ["value": .number(value)], target: ["entity_id": .string(helper.id)])
        }
        if d.on == false { try await setHeatingPlan(plan.plan.automation, on: false) }
        try await set(plan.comfort, d.comfort)
        try await set(plan.eco, d.eco)
        if d.on == true { try await setHeatingPlan(plan.plan.automation, on: true) }
    }

    public struct HeatingSaveResult: Equatable, Sendable {
        /// The schedule now has the new periods on every saved day.
        public var ok: Bool
        /// The schedule as read after saving; nil when it could not be read.
        public var week: HeatingWeek?
    }

    /// Saves `days` of `week` with one start of the save automation, then reads the schedule back; a second read
    /// after `retry` when the first does not match yet. Invalid periods are never sent.
    public func saveHeatingWeek(_ scheduleId: String, _ week: HeatingWeek, days: [HeatingWeekday],
                                retry: Duration = .milliseconds(600)) async -> HeatingSaveResult {
        guard days.allSatisfy({ HeatingPlans.valid(week[$0]) }) else { return HeatingSaveResult(ok: false, week: nil) }
        if days.isEmpty { return HeatingSaveResult(ok: true, week: await heatingWeek(scheduleId)) }
        let sent = (try? await call(
            "automation", "trigger",
            data: ["variables": .object(["zeitplan": .string(scheduleId), "tage": HeatingPlans.saveDays(week, days)])],
            target: ["entity_id": .string(HeatingPlans.saveAutomation)])) != nil
        var actual = await heatingWeek(scheduleId)
        if sent, let first = actual, !HeatingPlans.matches(week, first, days) {
            try? await Task.sleep(for: retry)
            actual = await heatingWeek(scheduleId) ?? first
        }
        return HeatingSaveResult(ok: sent && actual.map { HeatingPlans.matches(week, $0, days) } == true, week: actual)
    }
}

/// A room's heating plan as its card and window show it (port of `useHeatingPlan`).
public struct HeatingPlanState: Equatable, Sendable {
    public var plan: HeatingPlanEntities
    /// The room's automation is on (= the plan runs).
    public var on: Bool
    /// The automation can be switched (Home Assistant reaches it).
    public var switchable: Bool
    public var comfort: HeatingPlans.Helper?
    public var eco: HeatingPlans.Helper?
    /// The schedule's periods; nil while loading or when they cannot be read (`weekFailed`).
    public var week: HeatingWeek?
    public var weekFailed: Bool
    public var status: HeatingPlans.Status
    /// The thermostat does not hold what the plan wants.
    public var deviates: Bool

    /// nil when Home Assistant does not know the plan's automation.
    /// - Parameter followsPlan: false in the demo home, whose thermostat does not follow the plan
    public init?(_ plan: HeatingPlanEntities, roomEntityIds: [String], week: HeatingWeek?, weekFailed: Bool,
                 followsPlan: Bool = true, now: Date, calendar: Calendar = .current, _ entity: (String) -> HAEntity?) {
        guard let automation = entity(plan.automation) else { return nil }
        let schedule = plan.schedule.flatMap(entity)
        let comfortEntity = plan.comfort.flatMap(entity), ecoEntity = plan.eco.flatMap(entity)
        let windows = HeatingPlans.windowSensors(roomEntityIds, entity).compactMap(entity)
        self.plan = plan
        on = automation.state == "on"
        switchable = automation.state == "on" || automation.state == "off"
        comfort = HeatingPlans.Helper(comfortEntity)
        eco = HeatingPlans.Helper(ecoEntity)
        self.week = plan.schedule == nil ? nil : week
        self.weekFailed = plan.schedule == nil || weekFailed
        let scheduleOn: Bool? = switch schedule?.state { case "on": true; case "off": false; default: nil }
        status = HeatingPlans.status(automationOn: on, scheduleOn: scheduleOn, windowOpen: windows.contains { $0.state == "on" },
                                     week: self.week, nextEvent: schedule?.attributes["next_event"]?.string, now: now, calendar: calendar)
        let expected: Double? = switch status.phase { case .comfort: comfort?.value; case .eco: eco?.value; default: nil }
        let changed = ([automation, schedule, comfortEntity, ecoEntity].compactMap { $0 } + windows).map(\.lastChanged).max()
        deviates = followsPlan && HeatingPlans.deviates(phase: status.phase, expected: expected, thermostats: plan.thermostats.map(entity),
                                                        changedAt: changed ?? .distantPast, now: now)
    }
}

/// The periods of one schedule for the card and its window: read again when the schedule changes or the connection
/// is back, or taken from a save that read them back. A read whose answer comes after a newer one is dropped.
@MainActor
@Observable
public final class HeatingWeekStore {
    public private(set) var week: HeatingWeek?
    public private(set) var failed = false
    /// Counts the adopted saves: each wants one more read to confirm it.
    public private(set) var adopted = 0
    private var generation = 0
    private var confirming = false

    public init() {}

    public func load(_ scheduleId: String, _ session: HomeSession) async {
        generation += 1
        let mine = generation
        let keep = confirming
        confirming = false
        let w = await session.heatingWeek(scheduleId)
        // a failed confirmation keeps the saved week
        guard mine == generation, !Task.isCancelled, !(keep && w == nil) else { return }
        week = w
        failed = w == nil
    }

    /// Takes the periods a save has read back; a read still under way no longer overwrites them.
    public func adopt(_ week: HeatingWeek) {
        generation += 1
        confirming = true
        self.week = week
        failed = false
        adopted += 1
    }
}
