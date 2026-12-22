import SwiftUI
import HAPulseKit
import HAPulseUI

/// A heading on the music page: the title, on the right a count or a way on ("Alle ›"). With the accessibility text
/// sizes the right part stands below.
struct MusicSectionHead<Trailing: View>: View {
    let title: String
    let trailing: Trailing
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ title: String, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.trailing = trailing()
    }

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            HPWordText(title, style: .title3, lineLimit: 2).foregroundStyle(.glas(.label))
                .accessibilityAddTraits(.isHeader)
                .frame(minHeight: 44)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            trailing
        }
        .padding(.horizontal, 4)
    }
}

extension MusicSectionHead where Trailing == MusicCount {
    init(_ title: String, count: String?) { self.init(title) { MusicCount(text: count) } }
}

struct MusicCount: View {
    let text: String?

    var body: some View {
        if let text { Text(verbatim: text).hpText(.subhead).foregroundStyle(.glas(.label2)).lineLimit(1).hpCounting(text) }
    }
}

/// "Alle ›" on the right of a heading.
struct MusicAllLabel: View {
    let text: String

    var body: some View {
        HStack(spacing: 2) {
            Text(verbatim: text).hpText(.subhead)
            HPIcon("lucide.chevron-right", size: 16, strokeWidth: 2)
        }
        .foregroundStyle(.glas(.label2))
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

/// The head of the page's sheets: close on the left, the title in the middle (GLAS-DESIGN: window heads).
struct MusicSheetHead: View {
    let title: String
    let id: String
    let closeLabel: String
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onClose) {
                HPIcon("lucide.x", size: 18, strokeWidth: 2.25)
                    .foregroundStyle(.glas(.label2))
                    .frame(width: 32, height: 32)
                    .background(.glas(.fill), in: Circle())
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .hpPointer(.circle)
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel(closeLabel)
            .accessibilityIdentifier(id + ".close")
            Text(verbatim: title).hpText(.headline).foregroundStyle(.glas(.label))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(id + ".title")
            Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
        }
        .padding(.horizontal, 10)
        .padding(.top, 14)
        .padding(.bottom, 6)
    }
}

/// Play and pause of a row: a circle of 40 (44 to touch) in which the one sign turns into the other.
struct MusicPlayButton: View {
    let speaker: Music.Speaker
    let model: MusicModel
    @Environment(AppModel.self) private var app
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = app.localizer
        Button {
            model.send(.playPause(speaker), session)
        } label: {
            Image(systemName: speaker.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 16, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(.glas(.label))
                .frame(width: 40, height: 40)
                .background(.glas(.fill), in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(HPPressButtonStyle(scale: 0.9, pointer: .circle))
        .accessibilityLabel(Text(verbatim: l.t(speaker.isPlaying ? "music.player.pauseNamed" : "music.player.playNamed", ["name": .text(speaker.name)])))
        .accessibilityIdentifier("hp.music.play.\(speaker.id)")
    }
}

/// Mute on the left, the volume line, the loud sign on the right. Sent when the finger lifts; the line stays there
/// until Home Assistant reports it (at most 4 s).
struct MusicVolumeLine: View {
    /// 0…1, 0 while muted
    let volume: Double
    let muted: Bool
    /// nil: it cannot be muted
    let onMute: (() -> Void)?
    let label: String
    let muteLabel: String
    let id: String
    let onChange: (Double) -> Void
    @Environment(AppModel.self) private var app
    @State private var held: Double?
    @State private var dragging = false
    @State private var release: Task<Void, Never>?

    var body: some View {
        let l = app.localizer
        HStack(spacing: 12) {
            if let onMute {
                Button(action: onMute) { sign }
                    .buttonStyle(HPPressButtonStyle(scale: 0.9, pointer: .text))
                    .accessibilityLabel(muteLabel)
                    .accessibilityIdentifier(id + ".mute")
            } else {
                sign.accessibilityHidden(true)
            }
            HPLineSlider(value: Binding(get: { held ?? volume }, set: { held = $0 }), label: label,
                         valueText: { "\(l.number(($0 * 100).rounded(), maxDecimals: 0)) %" },
                         onEditing: { dragging = $0 }, onCancel: { held = nil }) { v in
                onChange(v)
                release?.cancel()
                release = Task {
                    try? await Task.sleep(for: .seconds(4))
                    if !Task.isCancelled, !dragging { held = nil }
                }
            }
            .accessibilityIdentifier(id)
            HPIcon("lucide.volume-2", size: 18, strokeWidth: 1.75).accessibilityHidden(true)
        }
        .foregroundStyle(.glas(.label2))
        .frame(height: 32)
        .onChange(of: volume) { _, reported in
            if !dragging, let held, abs(held - reported) < 0.015 { self.held = nil }
        }
    }

    private var sign: some View {
        HPIcon(muted ? "lucide.volume-x" : "lucide.volume-1", size: 18, strokeWidth: 1.75)
            .hpSymbolFade(muted ? "x" : "1")
            .frame(width: 18)
            // 44 to touch without moving the line
            .padding(.horizontal, 13).frame(height: 44).contentShape(Rectangle())
            .padding(.horizontal, -13)
    }
}

/// The volume of one speaker.
struct MusicSpeakerVolume: View {
    let speaker: Music.Speaker
    let model: MusicModel
    let id: String
    /// in the head: the speaker stays there from now on
    var holds = false
    @Environment(AppModel.self) private var app
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = app.localizer
        MusicVolumeLine(volume: speaker.volume, muted: speaker.muted,
                        onMute: speaker.canMute ? { act([.toggleMute(speaker)]) } : nil,
                        label: "\(l.t("music.control.volume")), \(speaker.name)",
                        muteLabel: "\(l.t(speaker.muted ? "music.control.unmute" : "music.control.mute")), \(speaker.name)", id: id) {
            act(MusicCall.turn(speaker, to: $0), feel: false)
        }
        // a line belongs to its speaker: where another one takes the place, a drag or a held value must not go over
        .id(speaker.id)
    }

    private func act(_ calls: [MusicCall], feel: Bool = true) {
        if holds { model.hold(speaker) }
        model.send(calls, session, feel: feel)
    }
}

/// The small picture of a speaker: its cover with moving bars while it plays, else its symbol.
struct MusicSpeakerPicture: View {
    let speaker: Music.Speaker
    let icon: String
    let base: URL?
    var side: CGFloat = 44

    var body: some View {
        let cover = MusicLook.picture(speaker)
        MusicCover(source: cover, base: base, icon: icon)
            .overlay {
                if speaker.isPlaying, !speaker.isTV, cover != nil {
                    ZStack {
                        Color.black.opacity(0.36)
                        MusicBars(color: AnyShapeStyle(Color.white))
                    }
                }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// A speaker's row: picture, name and what it does, play or pause; in the window "Medien" also its volume while it
/// plays.
struct MusicSpeakerRow: View {
    let speaker: Music.Speaker
    let look: MusicLook
    let model: MusicModel
    var volume = false
    /// nil: the row itself does nothing
    var onTap: (() -> Void)?
    @Environment(AppModel.self) private var app

    var body: some View {
        let l = app.localizer
        VStack(spacing: 4) {
            HStack(spacing: 14) {
                if let onTap {
                    Button(action: onTap) { words(l) }
                        .buttonStyle(HPPressButtonStyle(pointer: .row))
                        .accessibilityHint(Text(verbatim: l.t("music.player.selectAria", ["name": .text(speaker.name)])))
                        .accessibilityIdentifier("hp.music.player.\(speaker.id)")
                } else {
                    words(l).accessibilityElement(children: .combine)
                }
                MusicPlayButton(speaker: speaker, model: model)
            }
            if volume, speaker.isPlaying, speaker.canVolume {
                MusicSpeakerVolume(speaker: speaker, model: model, id: "hp.music.volume.\(speaker.id)")
                    .padding(.leading, 58)
                    .padding(.trailing, 4)
            }
        }
        .padding(.vertical, 9)
        .padding(.leading, 16)
        .padding(.trailing, 12)
    }

    private func words(_ l: Localizer) -> some View {
        HStack(spacing: 14) {
            MusicSpeakerPicture(speaker: speaker, icon: look.icon(speaker), base: look.base)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: speaker.name).hpText(.body, weight: .semibold).foregroundStyle(.glas(.label)).lineLimit(2)
                Text(verbatim: Music.line(speaker, l)).hpText(.footnote).foregroundStyle(.glas(.label2)).lineLimit(2)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 46)
        .contentShape(Rectangle())
    }
}

extension View {
    /// The confirmation over the page's lower edge: the cover and what happened.
    func musicToast(_ model: MusicModel, base: URL?) -> some View { modifier(MusicToast(model: model, base: base)) }
}

private struct MusicToast: ViewModifier {
    let model: MusicModel
    let base: URL?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let toast = model.toast {
                HStack(spacing: 10) {
                    MusicCover(source: toast.cover, base: base, iconSize: 16)
                        .frame(width: 34, height: 34)
                        .clipShape(Circle())
                    Text(verbatim: toast.text).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label)).lineLimit(2)
                }
                .padding(.leading, 8)
                .padding(.trailing, 18)
                .padding(.vertical, 7)
                .hpGlass(in: Capsule())
                .padding(.horizontal, 24)
                .padding(.bottom, 14)
                .allowsHitTesting(false)
                .id(toast.id)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("hp.music.toast")
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : HPMotion.snappy, value: model.toast)
    }
}
