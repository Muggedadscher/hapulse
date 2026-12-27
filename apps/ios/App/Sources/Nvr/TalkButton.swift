import AVFAudio
import HAPulseKit
import HAPulseUI
import HAPulseVideo
import SentinelKit
import SwiftUI

/// One camera's live picture and who runs it. The ring window owns it itself: there the button "Sprechen" stands below
/// the picture and starts it too.
@MainActor @Observable final class LiveCamera {
    private(set) var video: CameraPlayer?

    var live: Bool { video?.player.label == .live }
    /// the person at the door hears this device, or is about to
    var talking: Bool { video.map { $0.player.talk.state != .off } ?? false }

    @discardableResult
    func start(_ client: SentinelClient, _ camera: String) -> CameraPlayer {
        if let video { return video }
        let v = NvrAccess.player(client, camera: camera)
        video = v
        v.player.goLive()
        return v
    }

    func stop() {
        video?.player.stop()
        video = nil
    }
}

/// "Sprechen": talks to the person at a camera with a speaker, on and off with a tap, both hear each other. Grey until
/// the camera listens ("Verbindet"), then white like FaceTime's buttons, with rings that follow the own voice. iOS asks
/// for the microphone at the first tap; once refused, a tap leads to the settings.
struct TalkButton: View {
    enum Look: Equatable {
        /// round glass on the picture, like the sound's button
        case picture
        /// a button of the ring window's row, with its word below
        case call(circle: CGFloat, symbol: CGFloat, width: CGFloat)
    }

    let look: Look
    let id: String
    /// nil = not live yet
    let video: CameraPlayer?
    /// makes it live if it is not
    let begin: () -> CameraPlayer
    /// the camera's speaker did not open
    let onFail: () -> Void
    var onTouch: () -> Void = {}
    @Environment(AppModel.self) private var model
    @Environment(\.isEnabled) private var enabled
    /// iOS asks for the microphone
    @State private var asking = false
    @State private var refused = TalkButton.microphoneRefused
    @State private var explains = false

    var body: some View {
        let l = model.localizer, state = state
        Button(action: tap) {
            switch look {
            case .picture: circle(44, 18, state)
            case .call(let size, let symbol, let width):
                VStack(spacing: 8) {
                    circle(size, symbol, state)
                    CallWord(l.t(state == .connecting ? "nvr.talk.connecting" : "nvr.talk.speak"), width)
                        .contentTransition(.opacity)
                }
                .foregroundStyle(.white)
            }
        }
        .buttonStyle(NvrControlStyle(dims: false))
        .hpPointer(look == .picture ? .circle : .row)
        .hpAnimation(HPMotion.snappy, value: state)
        // only once the camera really listens
        .sensoryFeedback(trigger: state) { _, new in
            switch new {
            case .on: .impact(weight: .medium)
            case .off: .impact(weight: .light)
            case .connecting: nil
            }
        }
        .accessibilityLabel(l.t("nvr.talk.speak"))
        .accessibilityValue(state == .on ? l.t("nvr.talk.on") : state == .connecting ? l.t("nvr.talk.connecting") : "")
        // VoiceOver is quiet when the talk begins, else the door hears it
        .accessibilityAddTraits(state == .off ? .startsMediaSession : .isSelected)
        .accessibilityIdentifier(id)
        .alert(l.t("nvr.talk.micOff"), isPresented: $explains) {
            Button(l.t("glas.sheet.cancel"), role: .cancel) {}
            Button(l.t("nav.settings")) {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .keyboardShortcut(.defaultAction)
        } message: {
            Text(l.t("nvr.talk.micOffApp"))
        }
    }

    private var state: SentinelTalk.State { video?.player.talk.state ?? .off }

    private func circle(_ size: CGFloat, _ symbol: CGFloat, _ state: SentinelTalk.State) -> some View {
        ZStack {
            if state == .connecting {
                ProgressView().controlSize(look == .picture ? .small : .regular).tint(.white).transition(.opacity)
            } else {
                Image(systemName: refused ? "mic.slash" : "mic")
                    .symbolVariant(look == .picture ? .fill : .none)
                    .font(.system(size: symbol, weight: look == .picture ? .semibold : .medium))
                    .foregroundStyle(state == .on ? Color.black.opacity(0.85) : Color.white.opacity(enabled ? 1 : 0.4))
                    .transition(.opacity)
            }
        }
        .frame(width: size, height: size)
        .background { Circle().fill(.white).opacity(state == .on ? 1 : 0) }
        .modifier(Ground(glass: look == .picture))
        .overlay {
            if state == .on, let talk = video?.player.talk { TalkRings(talk: talk, size: size).transition(.opacity) }
        }
        .contentShape(Circle())
    }

    private func tap() {
        onTouch()
        if state != .off {
            video?.player.setTalk(false)
            return
        }
        guard !asking else { return }
        asking = true
        let camera = begin()
        camera.player.talk.onFail = onFail
        Task { @MainActor in
            defer { asking = false }
            refused = await !camera.mayTalk()
            if refused { explains = true } else { camera.player.setTalk(true) }
        }
    }

    private static var microphoneRefused: Bool {
        #if DEBUG
        if LaunchOptions.current.talk == "denied" { return true }
        #endif
        return AVAudioApplication.shared.recordPermission == .denied
    }

    /// What the circle stands on: glass over a picture, a light disc in the ring window.
    private struct Ground: ViewModifier {
        let glass: Bool
        func body(content: Content) -> some View {
            if glass { content.hpGlass(.clear, in: Circle(), interactive: true) } else { content.background(.white.opacity(0.18), in: Circle()) }
        }
    }
}

/// The word below a round button of the ring window. One line for each word at most: a long word gets smaller, it is
/// never cut in the middle.
struct CallWord: View {
    let title: String
    let width: CGFloat

    init(_ title: String, _ width: CGFloat) {
        self.title = title
        self.width = width
    }

    var body: some View {
        Text(verbatim: title).hpText(.subhead).multilineTextAlignment(.center)
            .lineLimit(title.split(separator: " ").count)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: width)
    }
}

/// "Live", or while the microphone is on "Live · Mikrofon an".
enum NvrTalkText {
    static func live(_ l: Localizer, _ talks: Bool) -> String {
        [l.t("nvr.cameras.live"), talks ? l.t("nvr.talk.on") : nil].compactMap(\.self).joined(separator: " · ")
    }
}

/// Two rings around the button that go out with the own voice; one that stands still with "Reduce Motion".
private struct TalkRings: View {
    let talk: SentinelTalk
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hpScene) private var scene

    var body: some View {
        let voice = scene ? 0.6 : talk.voice
        ZStack {
            if reduceMotion {
                ring(5, 0.55)
            } else {
                ring(2 + 5 * voice, 0.55)
                ring(3 + 9 * voice, 0.1 + 0.2 * voice)
            }
        }
        .animation(reduceMotion || scene ? nil : .easeOut(duration: 0.12), value: voice)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// `out`: how far it stands off the button
    private func ring(_ out: CGFloat, _ opacity: Double) -> some View {
        Circle().stroke(.white.opacity(opacity), lineWidth: 2).frame(width: size, height: size).scaleEffect((size + 2 * out) / size)
    }
}
