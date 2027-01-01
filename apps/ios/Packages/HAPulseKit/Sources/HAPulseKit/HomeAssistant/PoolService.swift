import Foundation
import Observation

/// What the pool page sends to Home Assistant (port of `ha/pool.ts`). Single steps and switches are sent without
/// waiting, a failure shows its notice; starting a manual run and saving the schedule are waited for, so their windows
/// stay open when Home Assistant refuses.
///
/// Home Assistant takes a call for something it cannot reach and does nothing. Such a call is not sent; its notice says
/// so (`unavailable`). Values are kept within what their helpers allow. Who may switch the controller is the page's
/// question, as in the web.
extension HomeSession {
    /// The pool now; nil in a home without one.
    public var pool: PoolState? { PoolState(entities.entities) }

    private func target(_ id: String) -> [String: JSONValue] { ["entity_id": .string(id)] }

    /// Whether Home Assistant reaches `id`; if not, the notice of a failed call and its error.
    private func unavailable(_ id: String, _ domain: String, _ service: String) -> HAError? {
        // `unknown` is reachable: a button nobody has pressed yet. A switch then tells too little to switch it on, while
        // switching off is only held back when it cannot arrive
        if let e = entities[id], service == "turn_on" && domain == "switch" ? Pool.Power(e.state) != .unreachable : e.state != "unavailable" { return nil }
        return refused(domain, service, "\(id) is not available")
    }

    /// The error of a call that is not sent, with its notice.
    private func refused(_ domain: String, _ service: String, _ why: String) -> HAError {
        let error = HAError("unavailable", why)
        let n = Notices.failure(domain, service, error)
        notify(n.key, n.vars)
        return error
    }

    // MARK: mode and manual run

    /// Selects a mode by Home Assistant's word for it. The manual mode has a length and starts with `startPoolManual`.
    /// Ends a manual start that is still on its way.
    public func setPoolMode(_ option: String) {
        poolGeneration += 1
        guard unavailable(Pool.ID.mode, "input_select", "select_option") == nil else { return }
        send("input_select", "select_option", data: ["option": .string(option)], target: target(Pool.ID.mode), feel: .success)
    }

    /// Ends a manual run: back to the automatic mode. False when nothing was sent: the mode is not manual any more (someone
    /// switched the pump off meanwhile, automatic could start it again), or, with a notice, there is no automatic mode.
    @discardableResult
    public func stopPoolManual() -> Bool {
        poolGeneration += 1
        guard let mode = pool?.mode, mode.current != nil, let auto = mode.option(.auto) else {
            _ = refused("input_select", "select_option", "no automatic mode")
            return false
        }
        guard mode.tone == .manual else { return false }
        setPoolMode(auto)
        return true
    }

    /// Starts a manual run (`startManualRun`): the length first, Home Assistant reads it when the mode turns to manual;
    /// then the mode, or while it already is manual the script that starts the timer anew (choosing the same mode again
    /// changes nothing). Which of the two is looked up after the length is set: a run may end in between.
    ///
    /// Throws `CancellationError` without a notice, and starts nothing, when the task was cancelled or the user chose
    /// something else while the length was on its way: another mode, the pump off, another start.
    public func startPoolManual(minutes: Int) async throws {
        guard let mode = pool?.mode, let manual = mode.option(.manual) else {
            throw refused("input_select", "select_option", "no manual mode")
        }
        if let e = unavailable(Pool.ID.pump, "switch", "turn_on") { throw e }
        if let e = unavailable(Pool.ID.manualDuration, "input_number", "set_value") { throw e }
        // a run already on would go on with its old length
        if mode.current == manual, let e = unavailable(Pool.ID.manualRestart, "script", "turn_on") { throw e }
        poolGeneration += 1
        let mine = poolGeneration
        try await working {
            try await call("input_number", "set_value", data: ["value": .number(Double(Pool.clampManual(Double(minutes))))], target: target(Pool.ID.manualDuration))
            guard mine == poolGeneration, !Task.isCancelled else { throw CancellationError() }
            if entities[Pool.ID.mode]?.state == manual {
                if let e = unavailable(Pool.ID.manualRestart, "script", "turn_on") { throw e }
                try await call("script", "turn_on", target: target(Pool.ID.manualRestart))
            } else {
                try await call("input_select", "select_option", data: ["option": .string(manual)], target: target(Pool.ID.mode))
            }
        }
    }

    // MARK: settings (without a feedback of their own: the steppers give it with the tap)

    private func setPoolNumber(_ id: String, _ value: Double) {
        guard value.isFinite, unavailable(id, "input_number", "set_value") == nil else { return }
        send("input_number", "set_value", data: ["value": .number(value)], target: target(id))
    }

    /// Hours a day.
    public func setPoolTarget(_ hours: Double) {
        setPoolNumber(Pool.ID.dailyTarget, pool?.target?.range.clamp(hours) ?? hours)
    }

    /// Minutes past midnight.
    public func setPoolFinishBy(_ minutes: Int) {
        guard unavailable(Pool.ID.finishBy, "input_datetime", "set_datetime") == nil else { return }
        let minutes = min(Pool.finishRange.upperBound, max(Pool.finishRange.lowerBound, minutes))
        send("input_datetime", "set_datetime", data: ["time": .string(Pool.clockState(minutes))], target: target(Pool.ID.finishBy))
    }

    /// Keeps the gap also to the other edge's value that was just sent and is not reported yet: two quick taps, one on
    /// each edge, would close it.
    public func setPoolSurplus(_ edge: Pool.SurplusEdge, _ percent: Double, now: Date = .now) {
        var value = percent
        if let l = pool?.battery?.limits {
            let reported = edge == .on ? l.off : l.on
            let others = [reported, poolSurplusSent[edge == .on ? .off : .on]?.shown(reported, now: now)].compactMap { $0 }
            switch edge {
            case .on: value = max(l.onRange.clamp(value), (others.max() ?? 0) + Pool.surplusGap)
            case .off: value = min(l.offRange.clamp(value), (others.min() ?? 100) - Pool.surplusGap)
            }
        }
        poolSurplusSent[edge, default: PendingSetpoint()].sent(value, now: now)
        setPoolNumber(edge == .on ? Pool.ID.surplusOn : Pool.ID.surplusOff, value)
    }

    public func setPoolSunThreshold(_ power: Double) {
        setPoolNumber(Pool.ID.solarThreshold, pool?.sun?.range.clamp(power) ?? power)
    }

    public func setPoolSiriMinutes(_ minutes: Int) { setPoolNumber(Pool.ID.siriDuration, Double(Pool.clampManual(Double(minutes)))) }

    // MARK: schedule

    public func setPoolSchedule(on: Bool) { setPoolSwitch(Pool.ID.schedule, on) }

    /// Saves the edited schedule. Not without a day, and not while the scheduler does not tell its slots. Nothing is sent
    /// for a draft nobody touched, nor when Home Assistant already has it. That is asked now, not when the editor opened:
    /// a save whose answer got lost may have changed it since.
    public func savePoolSchedule(_ draft: Pool.ScheduleDraft) async throws {
        guard draft.valid, let schedule = pool?.schedule, schedule.readable else {
            throw refused("scheduler", "edit", "\(Pool.ID.schedule) cannot be saved")
        }
        guard draft.touched, draft.result != schedule.plan else { return }
        try await call("scheduler", "edit", data: draft.result.editData(Pool.ID.schedule, switches: Pool.ID.scheduleBoolean))
    }

    // MARK: the controller (admins)

    private func setPoolSwitch(_ id: String, _ on: Bool) {
        let service = on ? "turn_on" : "turn_off"
        guard unavailable(id, "switch", service) == nil else { return }
        send("switch", service, target: target(id), feel: .success)
    }

    /// Switches the pump itself, past mode and schedule.
    public func setPoolPump(on: Bool) {
        if !on { poolGeneration += 1 }
        setPoolSwitch(Pool.ID.pump, on)
    }
    public func setPoolBypass(on: Bool) { setPoolSwitch(Pool.ID.bypass, on) }

    /// Restarts the controller; the caller asks before.
    public func restartPoolController() {
        guard unavailable(Pool.ID.restartButton, "button", "press") == nil else { return }
        send("button", "press", target: target(Pool.ID.restartButton), feel: .success)
    }
}

/// The pump's runtime of the last days (web `PoolChartCard`), from the history of today's counter. While it loads anew
/// the old days stay.
@MainActor
@Observable
public final class PoolRuntimeStore {
    public enum Phase: Sendable { case loading, ready, empty, failed }
    public private(set) var phase = Phase.loading
    /// Oldest first, today last, from the first day Home Assistant still knows.
    public private(set) var days: [Pool.DayRuntime] = []
    private var generation = 0

    public init() {}

    /// The days the chart will show, without their values.
    public static func blank(now: Date = .now, calendar: Calendar = .current) -> [Pool.DayRuntime] {
        Pool.runtimes([], dayStarts: Pool.dayStarts(now, days: Pool.chartDays, calendar: calendar))
    }

    /// Changes when the days are to be read again: the counter began a new day.
    public static func key(_ e: HAEntity?, calendar: Calendar = .current) -> String {
        guard let e else { return "" }
        let day = calendar.startOfDay(for: e.lastUpdated).timeIntervalSince1970
        return "\(Int(day)) \(e.attributes["last_reset"].map(JSString.of) ?? "")"
    }

    public func load(_ session: HomeSession, now: Date = .now, calendar: Calendar = .current) async {
        generation += 1
        let mine = generation
        let starts = Pool.dayStarts(now, days: Pool.chartDays, calendar: calendar)
        let points = try? await session.sensorHistory(Pool.ID.runtimeToday, start: starts[0], end: now)
        // a newer request took over; a closed page cancels this one
        guard mine == generation, !Task.isCancelled else { return }
        guard let points else {
            if days.isEmpty { phase = .failed }
            return
        }
        days = Array(Pool.runtimes(points, dayStarts: starts).drop { !$0.hasData })
        phase = days.isEmpty ? .empty : .ready
        follow(session.entities[Pool.ID.runtimeToday], calendar: calendar)
    }

    /// Today grows on while the page is open.
    public func follow(_ e: HAEntity?, calendar: Calendar = .current) {
        guard let e, let v = JSCompare.parseFloat(e.state), let today = days.last, v > today.value,
              calendar.isDate(e.lastUpdated, inSameDayAs: today.start) else { return }
        days[days.count - 1].value = v
        days[days.count - 1].hasData = true
    }
}
