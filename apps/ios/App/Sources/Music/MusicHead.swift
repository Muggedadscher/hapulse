import SwiftUI
import HAPulseKit
import HAPulseUI

/// What plays now (web `NowPlayingCard`): the big cover on its own colours, title, time, the controls, the volume and
/// below the speaker, which opens "Wo soll es spielen?", and its sources. The cover grows while it plays and shrinks
/// in a pause, as in Apple Music. A speaker without a title, or with the television's sound, gets the small head.
struct MusicHead: View {
    let speaker: Music.Speaker
    let look: MusicLook
    let model: MusicModel
    /// the cover beside the controls (iPad)
    let wide: Bool
    let openPlaces: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(HomeSession.self) private var session
    @Environment(\.dynamicTypeSize) private var typeSize

    private var big: Bool { speaker.title != nil && !speaker.isTV && (speaker.isPlaying || speaker.isPaused || speaker.isLoading) }

    var body: some View {
        Group {
            if big { playing } else { quiet }
        }
        .background(.glas(.card))
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.musicPage.head")
        .measuredHead()
    }

    // MARK: something plays

    @ViewBuilder private var playing: some View {
        let source = MusicLook.picture(speaker)
        Group {
            if wide {
                HStack(spacing: 26) {
                    cover(source, side: 264)
                    controls
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 22)
            } else {
                VStack(spacing: 16) {
                    cover(source, side: 252)
                    controls
                }
                .padding(.horizontal, 18)
                .padding(.top, 20)
                .padding(.bottom, 14)
            }
        }
        .hpFillsRow()
        .background { MusicBackdrop(source: source, base: look.base).clipped() }
    }

    private func cover(_ source: String?, side: CGFloat) -> some View {
        let playing = speaker.isPlaying
        return MusicCover(source: source, base: look.base, large: true, iconSize: 72)
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.glas(.card))
                    .shadow(color: .black.opacity(playing ? 0.26 : 0.16), radius: playing ? 19 : 8, y: playing ? 18 : 6)
            }
            // the picture only looks smaller, the text below keeps its place
            .scaleEffect(playing ? 1 : 0.825)
            .hpAnimation(HPMotion.bouncy, value: playing)
            .frame(maxWidth: wide ? nil : .infinity)
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: speaker.title ?? "").hpText(.title2).foregroundStyle(.glas(.label)).lineLimit(2)
                let under = [speaker.artist, speaker.album == speaker.title ? nil : speaker.album].compactMap(\.self).joined(separator: " · ")
                if !under.isEmpty {
                    Text(verbatim: under).hpText(.subhead).foregroundStyle(.glas(.label)).opacity(0.68).lineLimit(2)
                }
            }
            .contentTransition(.opacity)
            .hpAnimation(.easeInOut(duration: 0.35), value: speaker.title)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("hp.musicPage.title")
            MusicTime(speaker: speaker, model: model).id(speaker.id)
            transport.padding(.top, 8).padding(.bottom, 14)
            if speaker.canVolume { MusicSpeakerVolume(speaker: speaker, model: model, id: "hp.musicPage.volume", holds: true) }
            buttons.padding(.top, 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var transport: some View {
        let l = app.localizer
        let can = speaker.lead.features
        return HStack(spacing: 0) {
            side(icon: "lucide.shuffle", on: speaker.shuffle, enabled: can.contains(.shuffle), label: l.t("music.control.shuffle"), id: "shuffle") {
                act(.toggleShuffle(speaker))
            }
            .accessibilityAddTraits(speaker.shuffle ? .isSelected : [])
            Spacer(minLength: 0)
            skip("backward.end.fill", enabled: can.contains(.previous), label: l.t("music.control.previous"), id: "previous") {
                act(.previous(speaker))
            }
            Spacer(minLength: 0)
            MusicBigPlay(speaker: speaker, model: model, size: 68)
            Spacer(minLength: 0)
            skip("forward.end.fill", enabled: can.contains(.next), label: l.t("music.control.next"), id: "next") {
                act(.next(speaker))
            }
            Spacer(minLength: 0)
            let mode = speaker.repeats
            side(icon: mode == .one ? "lucide.repeat-1" : "lucide.repeat", on: mode != .off, enabled: can.contains(.repeats),
                 label: l.t("music.control.repeatAria", ["mode": .text(l.t(mode == .one ? "music.repeat.single" : "music.repeat.\(mode.rawValue)"))]), id: "repeat") {
                act(.nextRepeat(speaker))
            }
        }
    }

    /// Shuffle and repeat: in the accent with a dot below while they are on.
    private func side(icon: String, on: Bool, enabled: Bool, label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HPIcon(icon, size: 20, strokeWidth: 2)
                .hpSymbolFade(icon)
                .hpSymbolFrame(44)
                .overlay(alignment: .bottom) {
                    if on { Circle().frame(width: 4, height: 4).padding(.bottom, 5) }
                }
                .foregroundStyle(on ? AnyShapeStyle(.accentPart(.accentInk)) : AnyShapeStyle(.glas(.label)))
                .contentShape(Rectangle())
        }
        .buttonStyle(HPPressButtonStyle(scale: 0.9, pointer: .circle))
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.3)
        .accessibilityLabel(label)
        .accessibilityIdentifier("hp.musicPage.\(id)")
    }

    private func skip(_ symbol: String, enabled: Bool, label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).hpSymbolFont(22, weight: .semibold)
                .foregroundStyle(.glas(.label))
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(HPPressButtonStyle(scale: 0.85, pointer: .circle))
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.3)
        .accessibilityLabel(label)
        .accessibilityIdentifier("hp.musicPage.\(id)")
    }

    // MARK: nothing plays

    private var quiet: some View {
        let l = app.localizer
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                HPIcon(MusicLook.deviceIcon(speaker), size: 26, strokeWidth: 1.75)
                    .foregroundStyle(.glas(.label2))
                    .hpSymbolFrame(60)
                    .background(.glas(.fill), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    HPWordText(speaker.name, style: .title2, lineLimit: 2).foregroundStyle(.glas(.label))
                    Text(verbatim: Music.state(speaker, l)).hpText(.subhead).foregroundStyle(.glas(.label2))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("hp.musicPage.title")
                if speaker.available { MusicBigPlay(speaker: speaker, model: model, size: 52) }
            }
            if speaker.canVolume { MusicSpeakerVolume(speaker: speaker, model: model, id: "hp.musicPage.volume", holds: true) }
            buttons
        }
        .padding(16)
        .hpFillsRow()
    }

    /// What is used here stays here: the head keeps its speaker from the first tap on.
    private func act(_ call: MusicCall) {
        model.hold(speaker)
        model.send(call, session)
    }

    // MARK: speaker and source

    @ViewBuilder private var buttons: some View {
        // under each other with the accessibility text sizes
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            place
            if speaker.offersSource { sources }
        }
    }

    private var place: some View {
        let l = app.localizer
        let with = Music.companions(speaker, look.all).filter(\.joined).count
        return Button {
            model.hold(speaker)
            openPlaces()
        } label: {
            HStack(spacing: 7) {
                HPIcon(MusicLook.deviceIcon(speaker), size: 17, strokeWidth: 1.75)
                Text(verbatim: with > 0 ? "\(speaker.name) + \(l.number(Double(with), maxDecimals: 0))" : speaker.name)
                    .hpText(.subhead, weight: .semibold).lineLimit(1)
                Spacer(minLength: 0)
                HPIcon("lucide.chevrons-up-down", size: 15, strokeWidth: 2)
            }
            .modifier(MusicPill())
        }
        .buttonStyle(HPPressButtonStyle())
        .accessibilityLabel(Text(verbatim: l.t("music.place.aria", ["name": .text(speaker.name)])))
        .accessibilityIdentifier("hp.musicPage.place")
    }

    private var sources: some View {
        let l = app.localizer
        let playing = speaker.source
        // Sonos lists its favourites as sources
        let own = Set(speaker.members.filter { $0.platform == "sonos" }.map(\.id))
        return Menu {
            ForEach(speaker.sources, id: \.name) { source in
                Button {
                    // choosing what plays would start it anew
                    if source.name != playing { act(.select(source)) }
                } label: {
                    if source.name == playing {
                        Label(source.name, systemImage: "checkmark")
                    } else if own.contains(source.entityId) {
                        Label(source.name, systemImage: "star")
                    } else {
                        Text(verbatim: source.name)
                    }
                }
            }
        } label: {
            HStack(spacing: 7) {
                Text(l.t("music.control.source")).hpText(.subhead, weight: .semibold).lineLimit(1)
                HPIcon("lucide.chevron-down", size: 15, strokeWidth: 2)
            }
            .modifier(MusicPill())
        }
        .tint(GlasStyle.glas(.label))
        .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: false)
        .accessibilityIdentifier("hp.musicPage.source")
    }
}

/// The surface of the head's two buttons, 40 high (44 to touch).
private struct MusicPill: ViewModifier {
    func body(content: Content) -> some View {
        content
            .foregroundStyle(.glas(.label))
            .padding(.horizontal, 13)
            .frame(minHeight: 40)
            .background(.glas(.fill), in: Capsule())
            .frame(minHeight: 44)
            .contentShape(Capsule())
    }
}

/// The one accented control: play and pause.
private struct MusicBigPlay: View {
    let speaker: Music.Speaker
    let model: MusicModel
    let size: CGFloat
    @Environment(AppModel.self) private var app
    @Environment(HomeSession.self) private var session

    var body: some View {
        Button {
            model.hold(speaker)
            model.send(.playPause(speaker), session)
        } label: {
            Image(systemName: speaker.isPlaying ? "pause.fill" : "play.fill")
                .hpSymbolFont(size * 0.42, weight: .semibold)
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(HPTone.accent.glyph)
                .hpSymbolFrame(size)
                .background(HPTone.accent.fill, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(HPPressButtonStyle(scale: 0.92, pointer: .circle))
        .accessibilityLabel(app.localizer.t(speaker.isPlaying ? "music.control.pause" : "music.control.play"))
        .accessibilityIdentifier("hp.musicPage.play")
    }
}

/// How far the title is: the line, the time played and the time left. It moves every second while it plays; a drag
/// seeks when the finger lifts.
private struct MusicTime: View {
    let speaker: Music.Speaker
    let model: MusicModel
    @Environment(AppModel.self) private var app
    @Environment(HomeSession.self) private var session
    /// where the finger holds it, 0…1
    @State private var held: Double?
    @State private var dragging = false
    /// the title the drag began with
    @State private var draggedTitle: String?
    @State private var release: Task<Void, Never>?

    var body: some View {
        let e = speaker.lead.entity
        let length = e.attributes["media_duration"]?.number ?? 0
        if length > 0 {
            Group {
                if speaker.isPlaying {
                    TimelineView(.periodic(from: .now, by: 1)) { context in line(e, length, now: max(context.date, .now)) }
                } else {
                    line(e, length, now: .now)
                }
            }
            .padding(.top, 2)
            // the next report counts again, also when it comes from somewhere else
            .onChange(of: e.attributes["media_position_updated_at"]) { if !dragging { held = nil } }
            .onChange(of: speaker.title) { if !dragging { held = nil } }
        }
    }

    private func line(_ e: HAEntity, _ length: Double, now: Date) -> some View {
        let l = app.localizer
        let position = held.map { $0 * length } ?? Music.position(e, now: now)
        return VStack(spacing: 0) {
            HPLineSlider(value: Binding(get: { position / length }, set: { held = $0 }), step: min(1, 10 / length), label: l.t("music.control.position"),
                         valueText: { l.t("music.control.positionOf", ["position": .text(Music.time($0 * length)), "length": .text(Music.time(length))]) },
                         onEditing: { on in
                             dragging = on
                             if on { draggedTitle = speaker.title }
                         }, onCancel: { held = nil }) { v in
                // another title began under the finger: its place is not meant
                guard draggedTitle == nil || draggedTitle == speaker.title else {
                    (held, draggedTitle) = (nil, nil)
                    return
                }
                draggedTitle = nil
                model.hold(speaker)
                model.send([.seek(speaker, to: v * length)], session, feel: false)
                release?.cancel()
                release = Task {
                    try? await Task.sleep(for: .seconds(4))
                    if !Task.isCancelled, !dragging { held = nil }
                }
            }
            .disabled(!speaker.lead.features.contains(.seek))
            .accessibilityIdentifier("hp.musicPage.seek")
            HStack {
                Text(verbatim: Music.time(position))
                Spacer(minLength: 8)
                Text(verbatim: Music.remaining(position, of: length))
            }
            .hpText(.footnote).foregroundStyle(.glas(.label)).opacity(0.68)
            .padding(.top, -12) // the line's touch area reaches down to here
            .accessibilityHidden(true)
        }
    }
}
