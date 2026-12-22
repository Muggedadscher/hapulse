import HAPulseKit
import HAPulseUI
import HAPulseVideo
import SentinelKit
import SwiftUI

/// A camera's page, always dark (web `CameraPage`): the picture up to the edges with the controls as glass on it, below
/// it what is on and the events of the loaded days. It opens live, or in the recording at a moment. The picture grows
/// out of the tile it was opened from, starts with that tile's still and is zoomed with two fingers. The timeline with
/// its filter and date is `NvrPanel`. Clips, snapshots and full screen come with their stage.
struct NvrCameraPage: View {
    let moment: CameraMoment
    @Environment(HomeSession.self) private var session

    var body: some View {
        if let client = NvrAccess.client(session) {
            Camera(client: client, moment: moment).id("\(client.base)|\(moment.camera)")
        } else {
            PlaceholderPage(page: .nvr)
        }
    }
}

private struct Camera: View {
    let client: SentinelClient
    let moment: CameraMoment
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var video: CameraPlayer?
    @State private var book: SentinelDayBook?
    @State private var timeline: SentinelTimelineModel?
    @State private var camera: SentinelCamera?
    /// classes switched off in the filter
    @State private var off: Set<SentinelEventClass> = []
    /// a place without a recording was asked for: the status says so for a moment
    @State private var nothing = false
    /// what the picture starts with: the tile's still, or the recording's first frame
    @State private var poster: UIImage?
    @State private var visible = false
    #if DEBUG
    @State private var runs = true
    #endif
    @State private var now = Date.now.timeIntervalSince1970 * 1000

    var body: some View {
        Group {
            if let video, let book, let timeline {
                layout(video, video.player, book, timeline)
                    .background { keys(video.player, book, timeline) }
                    .task(id: timeline.days) { await load(timeline.days, video.player, book) }
                    .onChange(of: off) { update(video.player, book) }
                    .task(id: video.player.nothingThere) { await say(video.player.nothingThere) }
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black, ignoresSafeAreaEdges: .all)
        .containerBackground(.black, for: .navigation)
        // the camera page is dark whatever the app is
        .environment(\.colorScheme, .dark)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .toolbarVisibility(.hidden, for: .tabBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { bar }
        .onAppear(perform: open)
        .onDisappear {
            visible = false
            video?.player.suspend()
        }
        .onChange(of: phase) { _, new in
            if new == .background { video?.player.suspend() }
            if new == .active, visible { video?.player.resume() }
        }
        .task { await start() }
        .task { await follow() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.nvr.cam")
    }

    // MARK: loading

    private func open() {
        visible = true
        if video == nil {
            poster = moment.at == nil ? NvrPictures.last(moment.camera, of: client) : nil
            let v = NvrAccess.player(client, camera: moment.camera)
            video = v
            book = SentinelDayBook(client: client, camera: moment.camera)
            timeline = SentinelTimelineModel(player: v.player, at: moment.at)
            // live needs no recordings: it starts before they are loaded
            if moment.at == nil { v.player.goLive() }
        } else {
            video?.player.resume()
        }
    }

    /// The camera's name, how far back it reaches, and the days around the moment; then the recording from there.
    private func start() async {
        guard let book, let video else { return }
        async let cameras = try? client.cameras()
        async let stats = try? client.stats()
        if let at = moment.at {
            async let still = NvrPictures.load(client.frameURL(camera: moment.camera, ts: at), client)
            async let day = book.loadAround(at)
            // an older server has no frame of the recording: the event's stored picture
            var first = await still
            if first == nil, let event = moment.event { first = await NvrPictures.load(client.eventFrameURL(camera: moment.camera, ts: event), client) }
            if video.player.picture.width == 0 { poster = first }
            _ = await day
            guard !Task.isCancelled else { return }
            update(video.player, book)
            video.player.play(at: book.start(for: at) ?? at)
        }
        camera = await cameras?.first { $0.id == moment.camera }
        book.earliest = await stats?.earliest
        if poster == nil, moment.at == nil, let camera, let thumb = camera.latestThumbId { poster = await NvrPictures.load(client.segmentThumbURL(thumb), client) }
    }

    /// Today again every 15 s, live and during playback; not in the background or while the picture runs to a place.
    private func follow() async {
        while !Task.isCancelled {
            if let book, let video {
                let player = video.player
                now = Date.now.timeIntervalSince1970 * 1000
                if visible, phase != .background, !player.settling {
                    await book.load(now, again: true)
                    guard !Task.isCancelled else { return }
                    update(player, book)
                    await book.load(book.clock.addDays(now, -1))
                    guard !Task.isCancelled else { return }
                    update(player, book)
                }
            }
            try? await Task.sleep(for: .seconds(15))
        }
    }

    private func update(_ p: SentinelPlayer, _ book: SentinelDayBook) {
        p.setClips(book.merged.clips, range: book.range)
        timeline?.set(events: book.merged.events.filter { !$0.hidden(off: off) }, range: book.range)
    }

    /// The days on screen and the one before, so there is always more to scroll to.
    private func load(_ days: SentinelRange, _ p: SentinelPlayer, _ book: SentinelDayBook) async {
        var day = days.to
        let last = book.clock.addDays(days.from, -1)
        while day >= last, !Task.isCancelled {
            await book.load(day)
            update(p, book)
            day = book.clock.addDays(day, -1)
        }
    }

    /// The date chip, the calendar: a day (today = live, another one from noon) or a moment.
    private func go(to day: Double, at: Double?, _ p: SentinelPlayer, _ book: SentinelDayBook) {
        if at == nil && day >= book.today || (at ?? 0) > Date.now.timeIntervalSince1970 * 1000 {
            timeline?.goLive()
            return
        }
        // noon by the clock, also on the days of the time change
        let wanted = at ?? book.clock.wallMarks(from: day, to: book.clock.dayEnd(day) - 1, step: 43_200_000).last ?? day
        Task {
            await book.loadAround(wanted)
            guard visible else { return }
            update(p, book)
            p.play(at: book.start(for: wanted) ?? wanted)
        }
    }

    private func say(_ count: Int) async {
        guard count > 0 else { return }
        nothing = true
        try? await Task.sleep(for: .seconds(3))
        if !Task.isCancelled { nothing = false }
    }

    // MARK: keyboard

    /// Shown by iPadOS while ⌘ is held; as in the web, with the 15 s of the buttons.
    private func keys(_ p: SentinelPlayer, _ book: SentinelDayBook, _ timeline: SentinelTimelineModel) -> some View {
        let l = model.localizer
        func event(later: Bool) {
            if let ev = book.neighbour(of: p.position ?? Date.now.timeIntervalSince1970 * 1000, later: later, off: off) { p.play(at: ev.playTs) }
        }
        return Group {
            Button(l.t(p.paused ? "nvr.player.play" : "nvr.player.pause")) { p.togglePause() }.keyboardShortcut(.space, modifiers: []).disabled(p.live)
            Button(l.t("nvr.player.back15")) { p.skip(-15_000) }.keyboardShortcut(.leftArrow, modifiers: [])
            Button(l.t("nvr.player.fwd15")) { p.skip(15_000) }.keyboardShortcut(.rightArrow, modifiers: []).disabled(p.live)
            Button { p.skip(-60_000) } label: { Text(verbatim: "−60 s") }.keyboardShortcut(.leftArrow, modifiers: .shift)
            Button { p.skip(60_000) } label: { Text(verbatim: "+60 s") }.keyboardShortcut(.rightArrow, modifiers: .shift).disabled(p.live)
            Button(l.t("glas.nvr.prevEvent")) { event(later: false) }.keyboardShortcut("p", modifiers: [])
            Button(l.t("glas.nvr.nextEvent")) { event(later: true) }.keyboardShortcut("n", modifiers: []).disabled(p.live)
            Button(l.t("nvr.cameras.live")) { timeline.goLive() }.keyboardShortcut("l", modifiers: []).disabled(p.live)
        }
        .opacity(0)
        .accessibilityHidden(true)
    }

    // MARK: layout

    /// Upright the picture at the top and the timeline below, on the iPad with the events beside it; across all of it
    /// beside the picture.
    @ViewBuilder
    private func layout(_ video: CameraPlayer, _ p: SentinelPlayer, _ book: SentinelDayBook, _ timeline: SentinelTimelineModel) -> some View {
        let panel = NvrPanel(client: client, camera: moment.camera, player: p, book: book, timeline: timeline, off: $off, now: now) { go(to: $0, at: $1, p, book) }
        GeometryReader { g in
            let ratio = p.picture.height > 0 ? Double(p.picture.width) / Double(p.picture.height)
                : poster.map { $0.size.width / max(1, $0.size.height) } ?? 4 / 3
            let top = g.safeAreaInsets.top
            if g.size.width > g.size.height, g.size.width >= 900 {
                HStack(alignment: .top, spacing: 20) {
                    let width = min(g.size.width - 400, (g.size.height - 44) * ratio)
                    VStack(alignment: .leading, spacing: 0) {
                        stage(video, p).frame(width: width, height: width / ratio).clipShape(.rect(cornerRadius: 20, style: .continuous))
                        status(p, book)
                    }
                    .frame(maxWidth: .infinity)
                    panel.frame(width: 360).background(.glas(.card), in: .rect(cornerRadius: 26, style: .continuous))
                        .clipShape(.rect(cornerRadius: 26, style: .continuous))
                        .padding(.bottom, 20)
                }
                .padding(.horizontal, 20)
            } else if g.size.width > g.size.height {
                // iPhone across: only the picture
                stage(video, p).frame(maxWidth: .infinity, maxHeight: .infinity).ignoresSafeArea()
            } else if g.size.width >= 700 {
                VStack(spacing: 0) {
                    let width = min(g.size.width - 40, g.size.height * 0.55 * ratio)
                    stage(video, p).frame(width: width, height: width / ratio).clipShape(.rect(cornerRadius: 20, style: .continuous))
                    status(p, book)
                    panel.both()
                }
                .padding(.horizontal, 20).padding(.bottom, 20)
            } else {
                VStack(spacing: 0) {
                    // at most a bit more than half: the timeline stays in reach
                    stage(video, p)
                        .frame(height: min(g.size.width / ratio, (g.size.height + top) * 0.55) + (ratio > 1.5 ? top : 0))
                        .frame(maxWidth: .infinity)
                    status(p, book).padding(.horizontal, 16)
                    panel
                }
                .ignoresSafeArea(edges: .top)
            }
        }
    }

    private func stage(_ video: CameraPlayer, _ p: SentinelPlayer) -> some View {
        NvrStage(video: video, poster: poster)
    }

    private func status(_ p: SentinelPlayer, _ book: SentinelDayBook) -> some View {
        let l = model.localizer
        let failed = book.failed && !p.live
        return HStack(spacing: 8) {
            if p.live, p.label == .live { NvrLiveDot(state: .ok) } else { Circle().fill(.glas(.label3)).frame(width: 8, height: 8).accessibilityHidden(true) }
            Text(verbatim: nothing ? l.t("nvr.player.noRecording") : failed ? l.t("nvr.error.loadFailed") : text(p, l)).lineLimit(1)
            Spacer(minLength: 0)
            if p.label == .failed {
                Button(l.t("nvr.error.retry")) { p.retry() }.foregroundStyle(.accentPart(.accentInk)).accessibilityIdentifier("hp.nvr.cam.retry")
            }
        }
        .hpText(.subhead).foregroundStyle(.glas(.label2))
        .frame(minHeight: 48)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.nvr.cam.status")
    }

    private func text(_ p: SentinelPlayer, _ l: Localizer) -> String {
        switch p.label {
        case .none: ""
        case .live: l.t("nvr.cameras.live")
        case .failed: l.t("nvr.error.title")
        default: l.t("nvr.player.\(p.label.rawValue)")
        }
    }

    // MARK: bar

    @ToolbarContentBuilder
    private var bar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            if let video { NvrCameraTitle(name: camera?.name ?? "", player: video.player) }
        }
        if let entry = URL(string: SentinelURL.timelineLink(origin: client.origin, cameraId: moment.camera)) {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(model.localizer.t("nvr.open"), systemImage: "arrow.up.forward.square") {
                        // the same moment there; read when tapped, not when the menu was drawn
                        let link = SentinelURL.timelineLink(origin: client.origin, cameraId: moment.camera, atMs: video?.player.position)
                        UIApplication.shared.open(URL(string: link) ?? entry)
                    }
                    #if DEBUG
                    // to compare on a real iPhone (Jannick 22.12.2026), until one of the two is chosen
                    Toggle(isOn: $runs) { Text(verbatim: "Läuft zum Ziel") }
                        .onChange(of: runs) { video?.player.runsToTarget = runs }
                    #endif
                } label: {
                    Label(model.localizer.t("glas.headerMenu.label"), systemImage: "ellipsis")
                }
                .accessibilityIdentifier("hp.nvr.cam.menu")
            }
        }
    }
}

/// The camera's name with "LIVE", or the time of the picture (before today with its day).
private struct NvrCameraTitle: View {
    let name: String
    let player: SentinelPlayer
    @Environment(AppModel.self) private var model

    var body: some View {
        let l = model.localizer
        HStack(spacing: 8) {
            Text(verbatim: name).hpText(.headline).lineLimit(1)
            if player.live {
                Text(l.t("nvr.live")).hpText(.caption1, weight: .bold)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.glas(.live), in: .rect(cornerRadius: 6, style: .continuous))
                    .accessibilityIdentifier("hp.nvr.cam.live")
            } else {
                TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                    if let at = player.position {
                        let time = NvrTime.seconds(at, l)
                        let day = SentinelText.dayPrefix(at, now: Date.now.timeIntervalSince1970 * 1000, locale: Locale(identifier: l.locale.rawValue))
                        Text(verbatim: [day, time].compactMap(\.self).joined(separator: " "))
                            .hpText(.footnote, weight: .semibold).monospacedDigit()
                            .contentTransition(.numericText())
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(.black.opacity(0.45), in: .rect(cornerRadius: 8, style: .continuous))
                            .accessibilityIdentifier("hp.nvr.cam.time")
                    }
                }
            }
        }
        .foregroundStyle(.glas(.onMedia))
        .shadow(color: .black.opacity(0.4), radius: 3)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Picture

/// The picture with its controls: −15 s, pause, +15 s and speed in a glass capsule, the sound beside it. Two fingers
/// zoom in, a double tap goes back to the whole picture, a finger held on a recording plays it faster.
struct NvrStage: View {
    let video: CameraPlayer
    let poster: UIImage?
    @Environment(AppModel.self) private var model
    /// the speed to go back to when the finger lifts
    @State private var before: Double?

    var body: some View {
        let p = video.player, l = model.localizer
        NvrZoom {
            ZStack {
                Color.black
                // under the video, which is clear until its first picture
                if let poster { Image(uiImage: poster).resizable().scaledToFit() }
                CameraScreenView(video.screen)
            }
        }
        // a finger held on a recording: faster as long as it stays
        .gesture(NvrHold { held in
            if held, !p.live, !p.paused, p.label == .playing {
                before = p.rate
                p.setRate(min(8, p.rate * 4))
            } else if !held, let rate = before {
                before = nil
                p.setRate(rate)
            }
        })
        .overlay {
            if before != nil {
                Label { Text(verbatim: "\(Int(p.rate))×") } icon: { Image(systemName: "forward.fill") }
                    .hpText(.title3, weight: .semibold).monospacedDigit().foregroundStyle(.glas(.onMedia))
                    .padding(.horizontal, 16).frame(minHeight: 44)
                    .hpGlass(.clear, in: Capsule())
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .hpAnimation(HPMotion.snappy, value: before != nil)
        .overlay(alignment: .top) {
            LinearGradient(colors: [.black.opacity(0.45), .clear], startPoint: .top, endPoint: .bottom).frame(height: 110).allowsHitTesting(false)
        }
        .overlay(alignment: .bottom) { controls(p, l).padding(.horizontal, 12).padding(.bottom, 12) }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.nvr.stage")
    }

    private func controls(_ p: SentinelPlayer, _ l: Localizer) -> some View {
        ZStack {
            HStack(spacing: 4) {
                button("gobackward.15", l.t("nvr.player.back15"), "back") { p.skip(-15_000) }
                button(p.paused ? "play.fill" : "pause.fill", l.t(p.paused ? "nvr.player.play" : "nvr.player.pause"), "pause") { p.togglePause() }
                    .disabled(p.live)
                button("goforward.15", l.t("nvr.player.fwd15"), "forward") { p.skip(15_000) }
                    .disabled(p.live)
                Menu {
                    Picker(l.t("nvr.player.speed"), selection: Binding(get: { p.rate }, set: { p.setRate($0) })) {
                        ForEach(SentinelPlayer.speeds, id: \.self) { Text(verbatim: "\(Int($0))×").tag($0) }
                    }
                } label: {
                    Text(verbatim: "\(Int(p.rate))×").hpText(.headline).monospacedDigit().frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .disabled(p.live)
                .accessibilityLabel(l.t("nvr.player.speed"))
                .accessibilityValue(Text(verbatim: "\(Int(p.rate))×"))
                .accessibilityIdentifier("hp.nvr.cam.speed")
            }
            .padding(.horizontal, 8)
            .hpGlass(.clear, in: Capsule(), interactive: true)
            HStack {
                Spacer()
                button(p.sound ? "speaker.wave.2.fill" : "speaker.slash.fill", l.t("nvr.player.sound"), "sound") { p.setSound(!p.sound) }
                    .hpGlass(.clear, in: Circle(), interactive: true)
                    .accessibilityAddTraits(p.sound ? .isSelected : [])
            }
        }
        .foregroundStyle(.glas(.onMedia))
        .sensoryFeedback(.impact(weight: .light), trigger: p.paused)
        .sensoryFeedback(.selection, trigger: p.rate)
    }

    private func button(_ symbol: String, _ label: String, _ id: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(NvrControlStyle())
        .accessibilityLabel(label)
        .accessibilityIdentifier("hp.nvr.cam.\(id)")
    }
}

/// A finger that rests on the picture (UIKit's recognizer: SwiftUI's long press ends when it is recognised, not when the
/// finger lifts).
private struct NvrHold: UIGestureRecognizerRepresentable {
    let changed: (Bool) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let g = UILongPressGestureRecognizer()
        g.minimumPressDuration = 0.35
        return g
    }

    func handleUIGestureRecognizerAction(_ g: UILongPressGestureRecognizer, context: Context) {
        switch g.state {
        case .began: changed(true)
        case .ended, .cancelled, .failed: changed(false)
        default: break
        }
    }
}

/// Dimmed while it can do nothing (live: no pause, no speed).
struct NvrControlStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(enabled ? 1 : 0.4).hpPressScale(configuration.isPressed, to: 0.9)
    }
}

/// Two fingers zoom into the content (up to 6×), one finger moves it while it is zoomed, a double tap toggles.
struct NvrZoom<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var scale: CGFloat = 1
    @State private var offset = CGSize.zero
    /// scale and offset when the gesture began
    @State private var from: (scale: CGFloat, offset: CGSize)?
    @State private var size = CGSize.zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static var most: CGFloat { 6 }

    var body: some View {
        content
            .scaleEffect(scale)
            .offset(offset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .clipped()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { new in
                size = new
                offset = kept(offset, scale)
            }
            .onTapGesture(count: 2) { at in
                withAnimation(reduceMotion ? nil : HPMotion.snappy) {
                    if scale > 1 { (scale, offset) = (1, .zero) } else { zoom(to: 2.5, around: at, from: (1, .zero)) }
                }
            }
            .gesture(MagnifyGesture().onChanged { v in
                let start = from ?? (scale, offset)
                from = start
                zoom(to: start.scale * v.magnification, around: v.startLocation, from: start)
            }.onEnded { _ in from = nil })
            // one finger belongs to the page (going back, scrolling) as long as nothing is zoomed
            .gesture(DragGesture(minimumDistance: 6).onChanged { v in
                let start = from ?? (scale, offset)
                from = start
                offset = kept(CGSize(width: start.offset.width + v.translation.width, height: start.offset.height + v.translation.height), scale)
            }.onEnded { _ in from = nil }, isEnabled: scale > 1)
    }

    /// The point under the fingers stays where it is.
    private func zoom(to wanted: CGFloat, around p: CGPoint, from start: (scale: CGFloat, offset: CGSize)) {
        let s = min(Self.most, max(1, wanted)), k = s / start.scale
        let x = p.x - size.width / 2, y = p.y - size.height / 2
        scale = s
        offset = kept(CGSize(width: x - (x - start.offset.width) * k, height: y - (y - start.offset.height) * k), s)
    }

    /// Never past the picture's edge.
    private func kept(_ o: CGSize, _ s: CGFloat) -> CGSize {
        let x = size.width * (s - 1) / 2, y = size.height * (s - 1) / 2
        return CGSize(width: min(x, max(-x, o.width)), height: min(y, max(-y, o.height)))
    }
}
