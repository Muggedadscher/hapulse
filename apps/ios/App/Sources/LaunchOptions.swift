import SwiftUI
import HAPulseKit

/// Start arguments for screenshots and UI tests (`-hp-scene catalog -hp-locale de -hp-scheme dark -hp-accent 210`).
/// Without them the app starts normally.
struct LaunchOptions {
    var scene: String?
    var locale: AppLocale
    /// `-hp-locale` was given (it then wins over the stored language).
    var localeGiven = false
    var scheme: ColorScheme?
    var accentHue: Double?
    /// The room of the scene `room` (a Home Assistant area id of the demo home) and the device whose detail the scenes
    /// `room` and `sheet` open.
    var room: String?
    var detail: String?
    /// `-hp-doorbell on|ring|stuck`: the demo home gets a doorbell (the web's demo has none); `ring` rings it 3 s after
    /// the start, `stuck`: its speakers' automation is not removed at the first try.
    var doorbell: String?
    /// `-hp-assistant on`: the demo home gets a scripted assistant (`DemoAssistant`; the web's demo shows the assistant
    /// as not set up).
    var assistant: String?
    /// `-hp-nvr busy|calm|offline|setup`: a drawn Sentinel for all pages with cameras (`DemoSentinel`, debug builds only).
    var nvr: String?
    /// `-hp-talk denied|fails|slow`: talking through the drawn Sentinel's doorbell: the microphone is not allowed, the
    /// speaker does not open, or takes 8 s.
    var talk: String?
    /// `-hp-airfilter on`: the demo home gets an air filter with switches, choices and numbers (the web's demo has no
    /// device with these), for the devices page's window.
    var airFilter: String?
    /// `-hp-overview on`: the demo home gets more thermostats and blinds, a dehumidifier and a second weather source, for
    /// the overview's cards and windows.
    var overview = false
    /// `-hp-alarm arming|pending|triggered|armed_away|two`: the demo home's alarm is in this state; `two`: it has gone off
    /// and there is a second panel (`DemoHome.withAlarm`).
    var alarm: String?
    /// `-hp-door on|open|locked|offline|waiting|mismatch|timeout|bare`: how the demo home's front-door controller is
    /// (`DemoDoor.Scene`). The sign-in demo always has it, a screenshot scene only with this option.
    var door: String?
    /// `-hp-system on|busy|few|quiet`: the demo home gets devices that do not answer, batteries without a value and changes around
    /// now; `busy`: also a loaded server and two weak batteries, for the system page; `few`: only two changes, `quiet`: none.
    var system: String?

    /// `-hp-unavailable binary_sensor.bedroom_window,lock.front_door`: these devices of the demo home have no connection.
    var unavailable: [String] = []
    /// `-hp-managed on`: an admin manages the demo home's settings for everybody (star in a device's detail).
    var managed = false
    /// `-hp-network denied`: iOS keeps the app from the local network (sign-in page; the simulator never asks).
    var networkDenied = false
    /// `-hp-homes one|many|slow`: the homes the sign-in page offers; a screenshot scene without it has none.
    var homes: String?
    /// `-hp-wall on`: this device is a Wand-Display.
    var wall = false
    /// `-hp-heating open|blocked|fails|slow`: how setting up the bedroom's heating plan goes in the demo home
    /// (`DemoHA.HeatingScene`); a screenshot scene without it shows no notice about the missing plan.
    var heating: String?
    /// `-hp-backup sample`: "Sicherung laden" takes a made-up file instead of asking for one (the picker is iOS' own window).
    var backup: String?
    /// `-hp-push allowed|denied|unasked`: what iOS lets the app do in a screenshot scene, for the page "Mitteilungen".
    var push: Push.Permission?
    /// `-hp-notify ring|leak|rain|…`: the demo home notifies some seconds after the start (`PushSample`).
    var notify: String?
    /// `-hp-live heating|ready|open|closed|both`: this card of the demo home stands on the Lock Screen (`HouseCards`).
    var live: String?
    /// `-hp-sensors on`: the demo home gets smoke detectors and water sensors.
    var sensors = false
    /// `-hp-buttons stay`: the camera's full screen keeps its buttons. (A UI test on a busy Mac waits longer than the 4 s they show.)
    var buttonsStay = false
    /// `-hp-icon follow`: the icon on the Home Screen follows the demo home's choice too (else only a real home's).
    var iconFollows = false
    /// `-hp-mfa off|asked|on`: the demo home's user signs in with the password alone (`asked`: today's reminder is over) or
    /// with a code, too. Without it the demo offers no two-factor sign-in.
    var twoFactor: String?
    /// `-hp-states sensor.demo_battery_soc=31,sensor.demo_battery_power=0`: these entities of the demo home have this state.
    var states: [String: String] = [:]

    /// `-hp-energy-wait 4`: the demo home's statistics, histories, music library and Sentinel take so many seconds.
    var energyWait: Double?
    /// `-hp-start-wait 8`: the demo home answers only after so many seconds; the scene's page is open at once and waits.
    var startWait: Double?

    /// `-hp-drag off`: no card of the overview and the scenes page can be dragged (`cardsReorderable`). For the UI tests that
    /// open a context menu there, never for one that edits.
    static let dragOff: Bool = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-hp-drag"), i + 1 < args.count else { return false }
        return args[i + 1] == "off"
    }()

    /// `-hp-keep on`: the demo home's pages too are drawn the next time as they look now (`PageMemory`), for the UI test.
    static let keepsPages = ProcessInfo.processInfo.arguments.contains("-hp-keep")

    static var current: LaunchOptions { parse(ProcessInfo.processInfo.arguments) }

    static func parse(_ args: [String]) -> LaunchOptions {
        func value(_ name: String) -> String? {
            guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        let device = Locale.preferredLanguages
        let locale = value("-hp-locale").flatMap(AppLocale.init(rawValue:))
            ?? I18n.resolveLanguage(pref: "auto", haLanguage: nil, deviceLanguages: device)
        let scheme: ColorScheme? = switch value("-hp-scheme") {
        case "dark": .dark
        case "light": .light
        default: nil
        }
        return LaunchOptions(scene: value("-hp-scene"), locale: locale, localeGiven: value("-hp-locale").flatMap(AppLocale.init(rawValue:)) != nil,
                             scheme: scheme, accentHue: value("-hp-accent").flatMap(Double.init), room: value("-hp-room"), detail: value("-hp-detail"),
                             doorbell: value("-hp-doorbell"), assistant: value("-hp-assistant"),
                             nvr: value("-hp-nvr"), talk: value("-hp-talk"),
                             airFilter: value("-hp-airfilter"), overview: value("-hp-overview") != nil, alarm: value("-hp-alarm"), door: value("-hp-door"), system: value("-hp-system"),
                             unavailable: value("-hp-unavailable")?.split(separator: ",").map(String.init) ?? [],
                             managed: value("-hp-managed") != nil, networkDenied: value("-hp-network") == "denied", homes: value("-hp-homes"), wall: value("-hp-wall") != nil,
                             heating: value("-hp-heating"), backup: value("-hp-backup"),
                             push: value("-hp-push").flatMap(Push.Permission.init(rawValue:)), notify: value("-hp-notify"), live: value("-hp-live"),
                             sensors: value("-hp-sensors") != nil, buttonsStay: value("-hp-buttons") == "stay", iconFollows: value("-hp-icon") == "follow",
                             twoFactor: value("-hp-mfa"),
                             states: Dictionary((value("-hp-states") ?? "").split(separator: ",").compactMap {
                                 let pair = $0.split(separator: "=", maxSplits: 1).map(String.init)
                                 return pair.count == 2 ? (pair[0], pair[1]) : nil
                             }, uniquingKeysWith: { $1 }),
                             energyWait: value("-hp-energy-wait").flatMap(Double.init),
                             startWait: value("-hp-start-wait").flatMap(Double.init))
    }
}
