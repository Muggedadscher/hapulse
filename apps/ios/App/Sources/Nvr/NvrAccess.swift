import HAPulseKit
import HAPulseVideo
import SentinelKit

/// Where the app gets its cameras from.
@MainActor
enum NvrAccess {
    /// The house's Sentinel from the settings; nil = not set up. A start option (`-hp-nvr`) puts a drawn one in its place.
    static func client(_ session: HomeSession) -> SentinelClient? {
        #if DEBUG
        if let demo { return demo }
        #endif
        return SentinelClient.from(settings: session.settings.customization)
    }

    /// The player of a camera's page; with the drawn Sentinel a stream made inside the app.
    static func player(_ client: SentinelClient, camera: String) -> CameraPlayer {
        #if DEBUG
        if demo != nil { return .loopback() }
        #endif
        let video = CameraPlayer(client: client)
        video.player.setCamera { client.signalingURL(camera: camera, params: $0) }
        return video
    }

    #if DEBUG
    private static let demo = LaunchOptions.current.nvr.flatMap(DemoSentinel.Look.init(rawValue:)).map {
        SentinelClient(origin: "https://192.0.2.7:10443", token: "demo", http: DemoSentinel(look: $0))
    }
    #endif
}
