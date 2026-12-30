import HAPulseKit
import HAPulseUI
import HAPulseVideo
import SentinelKit
import SwiftUI

/// The camera at the door, on the front door's page and in the ring window: a new still every two seconds, and live in
/// the same place on a tap. The video fades in over the still once it runs, so nothing flashes. It ends when the picture
/// goes away or the app goes to the background.
struct LivePicture: View {
    /// What differs between the two places.
    enum Place: Equatable {
        /// `fills`: beside the words on the iPad, as high as they are, else 4:3; the still says when it was taken
        case door(fills: Bool)
        /// in the camera's own shape; the window's title already says the time
        case ring
    }

    let client: SentinelClient
    let camera: String
    let place: Place
    /// the camera has a speaker: with a button to talk (in the ring window it stands with the others)
    var talks = false
    /// live without a tap (Wand-Display)
    var startsLive = false
    /// every new still, also (small) while the video runs: the ring window glows in its colours
    var onStill: ((UIImage) -> Void)?
    /// a button was tapped
    var onTouch: () -> Void = {}
    /// the ring window's, whose button "Sprechen" starts it too
    var shared: LiveCamera?
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    /// The app is in the background. Not from `scenePhase`: the ring window hangs in a `UIHostingController` of its own,
    /// where that always says "background" (24.12.2026: no new stills and no glow there).
    @State private var away = false
    @State private var image: UIImage?
    @State private var at: Date?
    @State private var own = LiveCamera()

    var body: some View {
        let l = model.localizer
        frame
            .overlay {
                if let shown {
                    Image(uiImage: shown).resizable().scaledToFill()
                } else {
                    HPIcon("lucide.camera", size: 28, strokeWidth: 1.5).hpSymbolsFixed().foregroundStyle(.glas(.onMedia)).opacity(0.55)
                }
            }
            // over the still from the start, seen once it runs
            .overlay { if let video { CameraScreenView(video.screen, fills: true).opacity(live ? 1 : 0) } }
            .clipped()
            .overlay(alignment: .top) { shade(0.35, 76, .top) }
            .overlay(alignment: .bottom) { shade(0.45, 90, .bottom) }
            .accessibilityHidden(true)
            .overlay(alignment: .topLeading) { state(l).padding(12).padding(.trailing, place == .ring ? 56 : 0) } // beside the ring window's way to the camera
            .overlay(alignment: .bottom) { if video == nil { play(l).padding(.horizontal, 12).padding(.bottom, 16) } }
            .overlay(alignment: .bottomLeading) {
                if talks, place != .ring, let video {
                    TalkButton(look: .picture, id: id("talk"), video: video, begin: { video }, onFail: { session.notify("nvr.talk.failed") }, onTouch: onTouch)
                        .padding(12)
                }
            }
            .overlay(alignment: .bottomTrailing) { if let video, live || place != .ring { sound(video, l).padding(12) } }
            .hpAnimation(HPMotion.smooth, value: video == nil)
            .hpAnimation(HPMotion.smooth, value: live)
            .task(id: "\(camera)|\(live)|\(away)") { await follow() }
            .onAppear { if startsLive { start() } }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
                away = true
                stop()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in away = false }
            .onChange(of: camera) { stop() }
            // no connection: the still picture again, with its button
            .onChange(of: video?.player.label == .failed) { _, failed in if failed { stop() } }
            .onDisappear { stop() }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(id("picture"))
    }

    private var running: LiveCamera { shared ?? own }
    private var video: CameraPlayer? { running.video }
    private var live: Bool { running.live }
    private var shown: UIImage? { image ?? NvrPictures.last(camera, of: client) }
    private func id(_ part: String) -> String { (place == .ring ? "hp.doorbell." : "hp.door.") + part }

    @ViewBuilder private var frame: some View {
        let back = Rectangle().fill(.glas(.mediaBg))
        switch place {
        case .door(fills: true): back
        case .door(fills: false): back.aspectRatio(4 / 3, contentMode: .fit)
        case .ring: back.aspectRatio(shape, contentMode: .fit)
        }
    }

    /// The camera's shape, from its still; 4:3 until there is one.
    private var shape: CGFloat {
        guard let size = shown?.size, size.width > 0, size.height > 0 else { return 4 / 3 }
        return size.width / size.height
    }

    private func shade(_ opacity: Double, _ height: CGFloat, _ from: UnitPoint) -> some View {
        LinearGradient(colors: [.black.opacity(opacity), .clear], startPoint: from, endPoint: from == .top ? .bottom : .top)
            .frame(height: height).allowsHitTesting(false)
    }

    @ViewBuilder private func state(_ l: Localizer) -> some View {
        if video != nil || (at != nil && place != .ring) {
            HStack(spacing: 6) {
                if live {
                    HPBreathing(dot: 8, color: .liveDot)
                    Text(verbatim: NvrTalkText.live(l, video?.player.talk.state == .on))
                } else if video != nil {
                    ProgressView().controlSize(.mini).tint(.white)
                    Text(l.t("door.loading"))
                } else if let at {
                    Text(verbatim: DoorText(l).picture(at, now: .now)).monospacedDigit()
                }
            }
            .hpText(.footnote, weight: .semibold)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundStyle(.glas(.onMedia))
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .hpGlass(.clear, in: Capsule())
            .accessibilityElement(children: .combine)
        }
    }

    private func play(_ l: Localizer) -> some View {
        Button {
            onTouch()
            start()
        } label: {
            HStack(spacing: 8) {
                HPIcon("lucide.play", size: 18)
                Text(l.t("doorbell.watchLive")).hpText(.headline).lineLimit(1).minimumScaleFactor(0.6)
            }
            .foregroundStyle(.glas(.onMedia))
            .padding(.horizontal, 20)
            .frame(minHeight: 44)
            .hpGlass(.clear, in: Capsule(), interactive: true)
        }
        .buttonStyle(HPPressButtonStyle())
        .accessibilityIdentifier(id("live"))
    }

    private func sound(_ video: CameraPlayer, _ l: Localizer) -> some View {
        let on = video.player.sound
        return Button {
            onTouch()
            video.player.setSound(!on)
        } label: {
            Image(systemName: on ? "speaker.wave.2.fill" : "speaker.slash.fill")
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(.glas(.onMedia))
                .frame(width: 44, height: 44)
                .hpGlass(.clear, in: Circle(), interactive: true)
        }
        .buttonStyle(HPPressButtonStyle(pointer: .circle))
        .accessibilityLabel(l.t(on ? "doorbell.soundOff" : "doorbell.soundOn"))
        .accessibilityIdentifier(id("sound"))
    }

    private func start() { running.start(client, camera) }
    private func stop() { running.stop() }

    private func follow() async {
        guard !away else { return }
        // under the running video only the glow needs a picture, a small one is enough
        let under = live
        if under, onStill == nil { return }
        if let shown { onStill?(shown) }
        while !Task.isCancelled {
            let asked = Date.now
            let url = client.snapshotURL(camera: camera, bust: asked.timeIntervalSince1970 * 1000, width: under ? 160 : 960)
            let next = await NvrPictures.load(url, client)
            guard !Task.isCancelled else { return }
            if let next {
                if !under {
                    image = next
                    at = asked
                    NvrPictures.remember(next, camera, of: client)
                }
                onStill?(next)
            }
            try? await Task.sleep(for: .seconds(next == nil ? 10 : 2))
        }
    }
}
