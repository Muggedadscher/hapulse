import Foundation
import Observation

/// Settings of this device alone, never synced (web `deviceStore.ts`). "Wand-Display": it hangs on a wall and is always
/// open, so the screen stays on, the doorbell's picture is live at once and the gong follows the admin's choice for wall
/// displays.
@MainActor
@Observable
public final class DeviceMode {
    static let wallKey = "hp.device.wallDisplay"

    public var wallDisplay: Bool { didSet { if wallDisplay != oldValue { defaults.set(wallDisplay, forKey: Self.wallKey) } } }
    @ObservationIgnored private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        wallDisplay = defaults.bool(forKey: Self.wallKey)
    }
}
