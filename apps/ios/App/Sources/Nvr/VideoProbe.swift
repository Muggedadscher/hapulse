#if DEBUG
import HAPulseKit
import HAPulseUI
import HAPulseVideo
import SentinelKit
import SwiftUI

/// Probe of the video package, before the camera page is designed: live picture, a recording with jumps, scrubbing,
/// speed and sound, and how smoothly it runs. Only in debug builds, German only, goes away with the camera page.
/// On the page "NVR" with the house's Sentinel; as the scene `video` with a stream made inside the app.
struct VideoProbe: View {
    /// nil = the stream made inside the app
    let client: SentinelClient?
    @State private var video: CameraPlayer?
    /// jumps run fast to their target instead of cutting
    @State private var runs = true
    @State private var cameras: [SentinelCamera] = []
    @State private var camera: String?
    @State private var problem: String?
    /// the slider's place in the last hour, 0…1
    @State private var place = 1.0
    @State private var end = Date().timeIntervalSince1970 * 1000
    @Environment(\.scenePhase) private var phase

    private static let hour = 3_600_000.0

    var body: some View {
        if let video {
            content(video, video.player)
        } else {
            Color.clear.frame(height: 1).onAppear { video = if let client { CameraPlayer(client: client) } else { .loopback() } }
        }
    }

    private func content(_ video: CameraPlayer, _ p: SentinelPlayer) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if cameras.count > 1 {
                Picker("Kamera", selection: $camera) { ForEach(cameras) { Text($0.name).tag(Optional($0.id)) } }
            }
            CameraScreenView(video.screen)
                .aspectRatio(p.picture.height > 0 ? Double(p.picture.width) / Double(p.picture.height) : 4 / 3, contentMode: .fit)
                .background(.black)
                .clipShape(.rect(cornerRadius: 16))
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let m = video.measure()
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.label.rawValue).accessibilityIdentifier("hp.probe.label")
                    Text("\(m.fps) Bilder/s, längste Pause \(m.longestGap) ms, Breite \(p.picture.width)").accessibilityIdentifier("hp.probe.measure")
                    Text(p.position.map { Date(timeIntervalSince1970: $0 / 1000).formatted(date: .omitted, time: .standard) } ?? "live")
                    if let problem { Text(problem) }
                }
                .font(.footnote.monospacedDigit())
            }
            Slider(value: $place) { Text("Letzte Stunde") } onEditingChanged: { editing in
                if editing {
                    if p.live { p.play(at: ts) }
                    p.scrubBegin()
                } else {
                    p.scrubEnd(at: ts)
                }
            }
            .onChange(of: place) { p.scrubMove(to: ts) }
            HStack {
                Button("Live") { p.goLive() }
                Button("Aufnahme") { p.play(at: end - 600_000) }
                Button(p.paused ? "Weiter" : "Pause") { p.togglePause() }
            }
            HStack {
                Button("−15 s") { p.skip(-15_000) }
                Button("+15 s") { p.skip(15_000) }
                Button("−5 min") { p.skip(-300_000) }
            }
            HStack {
                Button("\(Int(p.rate))×") { p.setRate(p.rate == 8 ? 1 : p.rate * 2) }
                Button(p.sound ? "Ton aus" : "Ton an") { p.setSound(!p.sound) }
                Button(runs ? "läuft hin" : "springt") {
                    runs.toggle()
                    p.runsToTarget = runs
                }
            }
        }
        .buttonStyle(.bordered)
        .task { await load(video) }
        .task(id: camera) { await follow(video) }
        .onChange(of: phase) { _, now in
            switch now {
            case .background: p.suspend()
            case .active: p.resume()
            default: break
            }
        }
        .onDisappear { p.stop() }
    }

    private var ts: Double { end - (1 - place) * Self.hour }

    private func load(_ video: CameraPlayer) async {
        guard let client else { return start(video, [SentinelClip(id: "loop", startTime: end - Self.hour, duration: Self.hour)]) }
        do {
            cameras = try await client.cameras()
            camera = camera ?? cameras.first?.id
            if cameras.isEmpty { problem = "Keine Kamera" }
        } catch {
            problem = "Sentinel antwortet nicht"
        }
    }

    /// The chosen camera; its recordings again every 30 s.
    private func follow(_ video: CameraPlayer) async {
        guard let client, let camera else { return }
        video.screen.clear()
        video.player.setCamera { client.signalingURL(camera: camera, params: $0) }
        var first = true
        while !Task.isCancelled {
            end = Date().timeIntervalSince1970 * 1000
            if let day = try? await client.day(camera: camera, SentinelRange(from: end - Self.hour, to: end)), !Task.isCancelled {
                if first { start(video, day.clips) } else { video.player.setClips(day.clips, range: range) }
                first = false
            }
            try? await Task.sleep(for: .seconds(first ? 3 : 30))
        }
    }

    private var range: SentinelRange { SentinelRange(from: end - Self.hour, to: end + 1_200_000) }

    private func start(_ video: CameraPlayer, _ clips: [SentinelClip]) {
        video.player.setClips(clips, range: range)
        video.player.goLive()
    }
}

/// Until the camera page is there: the probe on the page "NVR", if the house has a Sentinel.
struct NvrProbePage: View {
    @Environment(HomeSession.self) private var session

    var body: some View {
        if let client = SentinelClient.from(settings: session.settings.customization) {
            PageScroll { VideoProbe(client: client) }
        } else {
            PlaceholderPage(page: .nvr)
        }
    }
}

/// The scene `video` of the UI tests.
struct VideoProbeScene: View {
    var body: some View {
        ScrollView { VideoProbe(client: nil).padding(16) }
            .background(.glas(.bg))
    }
}
#endif
