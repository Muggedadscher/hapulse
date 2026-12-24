import AVFoundation
import SentinelKit
import SwiftUI
import VideoToolbox
import WebRTC

/// Where the pictures of a player appear: a layer that keeps its last picture until the next one is let through
/// (`SentinelFrameGate`). It lives as long as the page, not as long as a stream or a view.
@MainActor public final class CameraScreen {
    let layer = AVSampleBufferDisplayLayer()
    let gate: SentinelFrameGate
    let output: ScreenOutput

    public init(gate: SentinelFrameGate) {
        self.gate = gate
        layer.videoGravity = .resizeAspect
        output = ScreenOutput(layer.sampleBufferRenderer)
    }

    /// The picture on the screen as an image (snapshot); nil before the first one.
    public func image() -> UIImage? {
        guard let pixels = output.last else { return nil }
        var out: CGImage?
        VTCreateCGImageFromCVPixelBuffer(pixels, options: nil, imageOut: &out)
        return out.map { UIImage(cgImage: $0) }
    }

    /// Another camera: the old picture goes.
    public func clear() { output.clear() }
}

/// The only way to the layer's renderer; called from WebRTC's threads, one picture at a time.
final class ScreenOutput: @unchecked Sendable {
    private let lock = NSLock()
    private let renderer: AVSampleBufferVideoRenderer
    private var format: CMVideoFormatDescription?
    private var shown: CVPixelBuffer?

    var last: CVPixelBuffer? { lock.withLock { shown } }

    init(_ renderer: AVSampleBufferVideoRenderer) { self.renderer = renderer }

    func clear() {
        lock.withLock {
            shown = nil
            renderer.flush(removingDisplayedImage: true, completionHandler: nil)
        }
    }

    /// false = the picture could not be put on the layer
    func show(_ pixels: CVPixelBuffer) -> Bool {
        lock.withLock {
            // after the app was in the background the renderer takes nothing until it is flushed
            if renderer.status == .failed || renderer.requiresFlushToResumeDecoding { renderer.flush() }
            if let f = format, CMVideoFormatDescriptionMatchesImageBuffer(f, imageBuffer: pixels) {} else {
                format = try? CMVideoFormatDescription(imageBuffer: pixels)
            }
            guard let format else { return false }
            let now = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
            guard let sample = try? CMSampleBuffer(imageBuffer: pixels, formatDescription: format, sampleTiming: now) else { return false }
            // WebRTC has already waited for the right moment
            if let all = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true), CFArrayGetCount(all) > 0 {
                let first = unsafeBitCast(CFArrayGetValueAtIndex(all, 0), to: CFMutableDictionary.self)
                CFDictionarySetValue(first, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                     Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
            }
            renderer.enqueue(sample)
            shown = pixels
            return true
        }
    }
}

/// Takes the decoded pictures of one stream.
final class FrameSink: NSObject, RTCVideoRenderer, @unchecked Sendable {
    private let epoch: Int
    private let gate: SentinelFrameGate
    private let output: ScreenOutput
    private let onFrame: @MainActor (_ epoch: Int, _ width: Int, _ height: Int, _ shown: Bool) -> Void

    init(epoch: Int, gate: SentinelFrameGate, output: ScreenOutput, onFrame: @escaping @MainActor (Int, Int, Int, Bool) -> Void) {
        self.epoch = epoch
        self.gate = gate
        self.output = output
        self.onFrame = onFrame
    }

    func setSize(_ size: CGSize) {}

    func renderFrame(_ frame: RTCVideoFrame?) {
        // the server sends H.264 only: the decoder of iOS delivers pixel buffers
        guard let frame, let pixels = (frame.buffer as? RTCCVPixelBuffer)?.pixelBuffer else { return }
        let w = Int(frame.width), h = Int(frame.height)
        guard let open = gate.admit(epoch: epoch, width: w) else { return }
        let shown = open && output.show(pixels)
        let (epoch, onFrame) = (epoch, onFrame)
        DispatchQueue.main.async { MainActor.assumeIsolated { onFrame(epoch, w, h, shown) } }
    }
}

public struct CameraScreenView: UIViewRepresentable {
    private let screen: CameraScreen
    private let fills: Bool
    /// - Parameter fills: the picture covers the view and is cut at its edges, like a still with `scaledToFill`
    public init(_ screen: CameraScreen, fills: Bool = false) {
        self.screen = screen
        self.fills = fills
    }

    public func makeUIView(context: Context) -> UIView {
        screen.layer.videoGravity = fills ? .resizeAspectFill : .resizeAspect
        return Host(screen.layer)
    }
    public func updateUIView(_ view: UIView, context: Context) { (view as? Host)?.take(screen.layer) }

    private final class Host: UIView {
        private var video: CALayer?

        init(_ layer: CALayer) {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            take(layer)
        }

        required init?(coder: NSCoder) { nil }

        func take(_ l: CALayer) {
            guard video !== l || l.superlayer !== layer else { return }
            if video !== l, video?.superlayer === layer { video?.removeFromSuperlayer() }
            video = l
            layer.addSublayer(l)
            setNeedsLayout()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard let video, video.superlayer === layer else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            video.frame = bounds
            CATransaction.commit()
        }
    }
}
