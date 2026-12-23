import AVFoundation
import SentinelKit
import UIKit

/// A camera page's player with its picture: `SentinelPlayer` (what is shown when) on WebRTC and the screen.
@MainActor public final class CameraPlayer {
    public let player: SentinelPlayer
    public let screen: CameraScreen
    public let pip: CameraPiP
    private let target: Target
    private var headphones: (any NSObjectProtocol)?

    /// Pictures of the last second and the longest wait between two of the last ten seconds in ms, to judge how smoothly
    /// it runs.
    public func measure() -> (fps: Int, longestGap: Int) {
        let now = Target.now, t = target.times.filter { now - $0 < 10_000 }
        return (t.count { now - $0 < 1000 }, zip(t, t.dropFirst()).map { Int($1 - $0) }.max() ?? 0)
    }

    public convenience init(client: SentinelClient) {
        self.init { peer in .live(client: client, device: Self.device, screen: Self.size, peer: peer) }
    }

    init(parts: (@escaping (SentinelPeerSetup, Int) -> any SentinelPeer) -> SentinelPlayerParts) {
        let gate = SentinelFrameGate(), screen = CameraScreen(gate: gate), target = Target()
        self.screen = screen
        self.target = target
        pip = CameraPiP(screen)
        player = SentinelPlayer(parts: parts { setup, epoch in
            WebRTCPeer(setup: setup, sink: FrameSink(epoch: epoch, gate: gate, output: screen.output) { target.frame($0, $1, $2, $3) })
        }, gate: gate)
        PeerCore.audio.page(true)
        target.player = player
        pip.player = player
        // headphones pulled out: the sound does not go on through the loudspeaker, like with any player of iOS
        headphones = NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak player] n in
            guard n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
            MainActor.assumeIsolated { player?.setSound(false) }
        }
    }

    isolated deinit {
        if let headphones { NotificationCenter.default.removeObserver(headphones) }
        player.stop()
        PeerCore.audio.page(false)
    }

    /// The player is made with the parts that report to it.
    @MainActor private final class Target {
        weak var player: SentinelPlayer?
        var times: [Double] = []
        static var now: Double { ProcessInfo.processInfo.systemUptime * 1000 }

        func frame(_ epoch: Int, _ width: Int, _ height: Int, _ shown: Bool) {
            if shown {
                times.append(Self.now)
                if times.count > 600 { times.removeFirst(300) }
            }
            player?.frame(epoch: epoch, width: width, height: height, shown: shown)
        }
    }

    /// The plugin reads the platform from it like from a browser's user agent.
    static var device: String {
        let d = UIDevice.current
        return "HAPulse iOS (\(d.userInterfaceIdiom == .pad ? "iPad" : "iPhone"); CPU OS \(d.systemVersion.replacingOccurrences(of: ".", with: "_")) like Mac OS X)"
    }

    static var size: (width: Double, height: Double, scale: Double) {
        let s = UIApplication.shared.connectedScenes.lazy.compactMap { ($0 as? UIWindowScene)?.screen }.first
        return (Double(s?.bounds.width ?? 402), Double(s?.bounds.height ?? 874), Double(s?.scale ?? 3))
    }
}
