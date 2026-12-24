import Foundation

/// The alarm card's rules (port of `components/security/alarmLogic.ts` and `AlarmPanelCard.tsx`): which modes the
/// panel offers, which are disabled, the colour of its state.
extension Alarm {
    public enum Action: String, Sendable, CaseIterable, Identifiable {
        case armHome = "arm_home", armAway = "arm_away", armNight = "arm_night", armVacation = "arm_vacation", disarm

        public var id: String { rawValue }
        /// `alarm_<action>` of the domain `alarm_control_panel`
        public var service: String { "alarm_" + rawValue }
        public var targetState: String {
            switch self {
            case .armHome: "armed_home"
            case .armAway: "armed_away"
            case .armNight: "armed_night"
            case .armVacation: "armed_vacation"
            case .disarm: "disarmed"
            }
        }
        public var labelKey: String {
            switch self {
            case .armHome: "security.alarmPanel.action.armHome"
            case .armAway: "security.alarmPanel.action.armAway"
            case .armNight: "security.alarmPanel.action.armNight"
            case .armVacation: "security.alarmPanel.action.vacation"
            case .disarm: "security.alarmPanel.action.disarm"
            }
        }
        /// The mode's symbol in the list.
        public var icon: String {
            switch self {
            case .armHome: "lucide.house"
            case .armAway: "lucide.log-out"
            case .armNight: "lucide.moon"
            case .armVacation: "lucide.luggage"
            case .disarm: "lucide.shield-off"
            }
        }
        /// HA's `AlarmControlPanelEntityFeature` bit; disarming always exists
        var featureBit: Int? {
            switch self {
            case .armHome: 1
            case .armAway: 2
            case .armNight: 4
            case .armVacation: 32
            case .disarm: nil
            }
        }
    }

    /// Modes the panel does not support are left out; without `supported_features` (old integrations, demo) all are
    /// offered (`isAlarmActionSupported`).
    public static func isSupported(_ action: Action, features: JSONValue?) -> Bool {
        guard let bit = action.featureBit, let f = features?.number else { return true }
        return Int(f) & bit != 0
    }

    /// The modes in the web's order, the unsupported ones left out.
    public static func actions(_ panel: HAEntity) -> [Action] {
        Action.allCases.filter { isSupported($0, features: panel.attributes["supported_features"]) }
    }

    /// Disabled while the panel is already there, unreachable, or arming / in its entry delay (then only disarming
    /// is left: cancelling is what the panel is for) (`isAlarmActionDisabled`).
    public static func isDisabled(_ state: String, _ action: Action) -> Bool {
        if state == action.targetState { return true }
        if state == "unavailable" || state == "unknown" { return true }
        if state == "arming" || state == "pending" { return action != .disarm }
        return false
    }

    /// The mode that stands out in the list: the one the panel is in, or disarming while it arms, waits for the code or
    /// has gone off. nil: none of the offered ones (no connection, a mode of the panel's own).
    public static func marked(_ state: String, _ actions: [Action]) -> Action? {
        let urged = [.warning, .triggered].contains(stateTone(state))
        return actions.first { urged ? $0 == .disarm : $0.targetState == state }
    }

    /// A code is asked for when the panel has a `code_format` (web `requiresCode`).
    public static func needsCode(_ panel: HAEntity) -> Bool {
        guard let f = panel.attributes["code_format"]?.string else { return false }
        return !f.isEmpty
    }

    /// The colour of the state's circle in Glas: armed green, arming or pending amber, triggered red, else grey.
    public enum StateTone: String, Sendable { case calm, armed, warning, triggered }

    public static func stateTone(_ state: String) -> StateTone {
        if state == "triggered" { return .triggered }
        if state == "arming" || state == "pending" { return .warning }
        if state.hasPrefix("armed_") { return .armed }
        return .calm
    }

    /// The state's icon (`StateIcon`).
    public static func stateIcon(_ state: String) -> String {
        if state == "disarmed" { return "lucide.shield-off" }
        if state == "triggered" { return "lucide.shield-alert" }
        if state.hasPrefix("armed_") { return "lucide.shield-check" }
        return "lucide.shield"
    }
}
