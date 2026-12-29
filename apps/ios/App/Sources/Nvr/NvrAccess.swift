import HAPulseKit
import HAPulseVideo
import SentinelKit

/// Where the app gets its cameras from.
@MainActor
enum NvrAccess {
    /// The house's Sentinel from the settings; nil = not set up. A start option (`-hp-nvr`) puts a drawn one in its place.
    static func client(_ session: HomeSession) -> SentinelClient? {
        #if DEBUG
        // `setup`: not connected until the window has saved an address, then the drawn cameras answer there
        if look == .setup { return SentinelClient.from(settings: session.settings.customization, http: http) }
        if let demo { return demo }
        #endif
        return SentinelClient.from(settings: session.settings.customization)
    }

    /// The player of a camera's page; with the drawn Sentinel a stream made inside the app.
    static func player(_ client: SentinelClient, camera: String) -> CameraPlayer {
        #if DEBUG
        if look != nil {
            let talk = LaunchOptions.current.talk
            return .loopback(microphone: talk != "denied", speaker: talk == "slow" ? .seconds(8) : .milliseconds(600), opens: talk != "fails")
        }
        #endif
        let video = CameraPlayer(client: client)
        video.player.setCamera { client.signalingURL(camera: camera, params: $0) }
        return video
    }

    /// Where the setup window asks.
    static var http: any SentinelHTTP {
        #if DEBUG
        if let look { return DemoSentinel(look: look) }
        #endif
        return URLSessionSentinelHTTP()
    }

    #if DEBUG
    private static var look: DemoSentinel.Look? { LaunchOptions.current.nvr.flatMap(DemoSentinel.Look.init(rawValue:)) }
    private static var demo: SentinelClient? { drawn }
    private static var drawn: SentinelClient? = make()
    private static func make() -> SentinelClient? {
        look.map { SentinelClient(origin: "https://192.0.2.7:10443", token: "demo", http: DemoSentinel(look: $0)) }
    }

    /// A new start inside the same process (`TestRestart`).
    static func restart() { drawn = make() }
    #endif
}
