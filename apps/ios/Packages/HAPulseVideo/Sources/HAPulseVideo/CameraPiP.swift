import AVFoundation
import AVKit
import Observation
import SentinelKit

/// Picture in picture of a camera: the same layer in the small window of iOS, also after the app was left. Only from the
/// button, never by itself; the page keeps the stream while it is on.
@MainActor @Observable public final class CameraPiP: NSObject {
    public private(set) var active = false
    /// It was asked for and did not come up (counts, the page says so once).
    public private(set) var refused = 0
    public static var supported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }

    @ObservationIgnored weak var player: SentinelPlayer?
    @ObservationIgnored private let screen: CameraScreen
    @ObservationIgnored private var controller: AVPictureInPictureController?
    @ObservationIgnored private var starting: Task<Void, Never>?

    init(_ screen: CameraScreen) { self.screen = screen }

    public func toggle() {
        if active || starting != nil { stop() } else { start() }
    }

    private func start() {
        guard Self.supported else {
            refused += 1
            return
        }
        // iOS opens the window for an app that plays; with the sound off the user's music goes on
        if player?.sound != true { try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: .mixWithOthers) }
        let c = controller ?? AVPictureInPictureController(contentSource: .init(sampleBufferDisplayLayer: screen.layer, playbackDelegate: self))
        c.delegate = self
        controller = c
        starting = Task {
            // it takes a moment until the window is possible
            for _ in 0..<20 where !c.isPictureInPicturePossible && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
            starting = nil
            guard !Task.isCancelled else { return }
            if c.isPictureInPicturePossible { c.startPictureInPicture() } else { refused += 1 }
        }
    }

    public func stop() {
        starting?.cancel()
        starting = nil
        controller?.stopPictureInPicture()
    }

    /// Pause and play of the window follow the page's.
    public func update() { controller?.invalidatePlaybackState() }
}

extension CameraPiP: @preconcurrency AVPictureInPictureControllerDelegate {
    public func pictureInPictureControllerDidStartPictureInPicture(_ c: AVPictureInPictureController) { active = true }
    public func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) { active = false }
    public func pictureInPictureController(_ c: AVPictureInPictureController, failedToStartPictureInPictureWithError error: any Error) {
        active = false
        refused += 1
    }
}

extension CameraPiP: @preconcurrency AVPictureInPictureSampleBufferPlaybackDelegate {
    public func pictureInPictureController(_ c: AVPictureInPictureController, setPlaying playing: Bool) {
        // live has no pause
        if let player, !player.live, player.paused == playing { player.togglePause() }
        c.invalidatePlaybackState()
    }

    /// Without an end: iOS shows no progress, the time is on the page.
    public func pictureInPictureControllerTimeRangeForPlayback(_ c: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }

    public func pictureInPictureControllerIsPlaybackPaused(_ c: AVPictureInPictureController) -> Bool { player?.paused ?? false }
    public func pictureInPictureController(_ c: AVPictureInPictureController, didTransitionToRenderSize size: CMVideoDimensions) {}
    public func pictureInPictureController(_ c: AVPictureInPictureController, skipByInterval interval: CMTime) async {
        player?.skip(interval.seconds * 1000)
    }
}
