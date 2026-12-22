import HAPulseKit
import HAPulseUI
import SentinelKit
import SwiftUI

/// The last picture of each camera, in memory only: a tile that comes back shows it at once, the camera page starts
/// with it while the stream connects (web `snapshot-cache.ts`).
@MainActor
enum NvrPictures {
    private static var last: [String: UIImage] = [:]

    static func last(_ camera: String, of client: SentinelClient) -> UIImage? { last[client.base + camera] }
    static func remember(_ image: UIImage, _ camera: String, of client: SentinelClient) { last[client.base + camera] = image }

    /// Downloaded and decoded away from the main thread; nil when there is none.
    static func load(_ url: String, _ client: SentinelClient) async -> UIImage? {
        guard let data = await client.picture(url), let image = UIImage(data: data) else { return nil }
        return await image.byPreparingForDisplay() ?? image
    }
}

/// A camera's still, new every `every` seconds: the last picture stays until the next one is decoded, so nothing flashes. Without
/// one the newest recording's thumbnail, else a camera symbol; a failed still is tried again after 30 s (web
/// `GlassSnapshot`).
struct NvrStill: View {
    let client: SentinelClient
    let camera: SentinelCamera
    var every: Double = 5
    @State private var image: UIImage?
    @State private var width: CGFloat = 0
    @Environment(\.displayScale) private var scale

    var body: some View {
        Rectangle().fill(.glas(.mediaBg))
            .overlay {
                if let image = image ?? NvrPictures.last(camera.id, of: client) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    HPIcon("lucide.camera", size: 28, strokeWidth: 1.5).foregroundStyle(.glas(.onMedia)).opacity(0.55)
                }
            }
            .clipped()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .accessibilityHidden(true)
            .task(id: camera.id) { await follow() }
    }

    private func follow() async {
        while !Task.isCancelled {
            // the tile's width in pixels, in two steps as the web asks for them
            let pixels: Double = width * scale > 700 ? 960 : 640
            let url = client.snapshotURL(camera: camera.id, bust: Date.now.timeIntervalSince1970 * 1000, width: pixels)
            let next = await NvrPictures.load(url, client)
            guard !Task.isCancelled else { return }
            if let next {
                image = next
                NvrPictures.remember(next, camera.id, of: client)
            } else if let id = camera.latestThumbId, let thumb = await NvrPictures.load(client.segmentThumbURL(id), client), !Task.isCancelled {
                image = thumb
            }
            try? await Task.sleep(for: .seconds(next == nil ? 30 : every))
        }
    }
}

/// An event's picture; it never changes, so it is loaded once per view.
struct NvrEventPicture: View {
    let client: SentinelClient
    let camera: String
    let ts: Double
    /// the whole frame (long press) instead of the thumbnail
    var large = false
    @State private var image: UIImage?

    var body: some View {
        Rectangle().fill(.glas(.fill))
            .overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } }
            .clipped()
            .accessibilityHidden(true)
            .task(id: "\(camera)|\(ts)") {
                image = await NvrPictures.load(client.eventThumbURL(camera: camera, ts: ts), client)
                guard large, !Task.isCancelled, let full = await NvrPictures.load(client.eventFrameURL(camera: camera, ts: ts), client) else { return }
                image = full
            }
    }
}

/// The dot of a running recording: red and breathing calmly, still with "Reduce Motion"; grey when the camera is
/// offline, yellow while the recording hangs.
struct NvrLiveDot: View {
    let state: SentinelCamera.RecordingState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let dot = Circle().fill(state == .ok ? AnyShapeStyle(.glas(.liveDot)) : state == .stalled ? AnyShapeStyle(.glas(.yellow))
                                    : AnyShapeStyle(Color.white.opacity(0.55)))
            .frame(width: 8, height: 8)
        if state == .ok, !reduceMotion {
            dot.phaseAnimator([1, 0.35]) { view, opacity in view.opacity(opacity) } animation: { _ in .easeInOut(duration: 1) }
        } else {
            dot
        }
    }
}
