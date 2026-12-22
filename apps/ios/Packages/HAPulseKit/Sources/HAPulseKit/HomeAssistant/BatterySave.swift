import Foundation

/// Saving the battery's window (port of the web's `ha/battery.ts`).
///
/// `runBattery` sends the calls of `BatteryControl.saveCalls` one after the other and waits for each: Home Assistant
/// answers once the integration has written to the battery, which can take half a minute. After `scheduler.add`, which answers without the new entity, it waits until
/// the schedule with HAPulse's tag is there. When a call fails, the calls before it that have an undo (the plan
/// switched off) are put back, so the last command does not run on; the error says how many calls still hold.
/// A call waits as long as the connection lives, as in the web: Home Assistant answers once the battery has it, and a
/// dead connection is noticed by the ping (`HAClient`), which ends the call. The limit is only a last stop.
/// `recheckBattery` looks once more a moment after a save and sends what Home Assistant does not show, only while no
/// newer save or call of the window has come since.
extension HomeSession {
    /// A save that broke off: `kept` calls hold (0 = nothing changed in the end).
    public struct BatterySaveError: Error, Equatable {
        public let kept: Int
    }

    /// How long one call may take, how long a new plan may take to appear, and when a save is checked again.
    static let batteryCallLimit: Duration = .seconds(600)
    static let batteryPlanWait: Duration = .seconds(10)
    static let batteryRecheckAfter: Duration = .seconds(2)

    private func batteryCall(_ c: BatteryControl.Call) async throws {
        try await call(c.domain, c.service, data: c.data, target: c.target.map { ["entity_id": .string($0)] },
                       timeout: Self.batteryCallLimit)
    }

    /// Sends the calls in order; throws `BatterySaveError` when one fails (`call` has shown Home Assistant's error).
    public func runBattery(_ calls: [BatteryControl.Call], setpointId: String?) async throws {
        batteryGeneration += 1
        batterySaving += 1
        defer { batterySaving -= 1 }
        try await working {
            var undo: [BatteryControl.Call] = []
            var kept = 0
            for c in calls {
                do {
                    try await batteryCall(c)
                } catch {
                    for u in undo.reversed() where (try? await batteryCall(u)) != nil { kept -= 1 }
                    throw BatterySaveError(kept: max(0, kept))
                }
                kept += 1
                if let u = c.undo { undo.append(u) }
                if c.part == .planAdd, let setpointId, !(await waitForBatteryPlan(setpointId)) {
                    Log("battery").info("the new plan has not appeared yet")
                }
            }
        }
    }

    /// True once the entities hold HAPulse's plan for this setpoint, false after `batteryPlanWait`.
    private func waitForBatteryPlan(_ setpointId: String) async -> Bool {
        let end = ContinuousClock.now + Self.batteryPlanWait
        while ContinuousClock.now < end, !Task.isCancelled {
            if BatteryControl.planState(entities.entities, setpointId) != nil { return true }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return BatteryControl.planState(entities.entities, setpointId) != nil
    }

    /// One more look a moment after a save; what differs is sent once more.
    public func recheckBattery(_ ids: BatteryControl.Ids?, _ saved: BatteryControl.Saved) {
        let gen = batteryGeneration
        Task {
            try? await Task.sleep(for: Self.batteryRecheckAfter)
            guard gen == batteryGeneration else { return }
            let all = entities.entities
            let again = BatteryControl.recheck(BatteryControl.controls(ids, all), BatteryControl.steer(ids?.setpoint, all), saved)
            guard !again.isEmpty else { return }
            Log("battery").info("sent again after saving: \(again.map(\.part.rawValue).joined(separator: ", "))")
            await working {
                for c in again {
                    do { try await batteryCall(c) } catch { return }
                }
            }
        }
    }

    /// A single call of the window outside ✓ ("Send again", "Switch the plan off").
    public func sendBatteryCall(_ c: BatteryControl.Call) async throws {
        batteryGeneration += 1
        try await batteryCall(c)
    }
}
