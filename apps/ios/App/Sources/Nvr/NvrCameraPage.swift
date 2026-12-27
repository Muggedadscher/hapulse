import HAPulseKit
import HAPulseUI
import HAPulseVideo
import SentinelKit
import SwiftUI

/// A camera's page, always dark (web `CameraPage`): the picture up to the edges with the controls as glass on it, below
/// it what is on and the events of the loaded days. It opens live, or in the recording at a moment. The picture grows
/// out of the tile it was opened from, starts with that tile's still and is zoomed with two fingers. The timeline with
/// its filter and date is `NvrPanel`, clips and snapshots are in `NvrClip`. The iPhone turns while the page is open:
/// across there is only the picture, on the iPad the button "Vollbild" does the same.
struct NvrCameraPage: View {
    let moment: CameraMoment
    @Environment(HomeSession.self) private var session

    var body: some View {
        if let client = NvrAccess.client(session) {
            Camera(client: client, moment: moment).id(Identity(base: client.base, moment: moment))
        } else {
            PlaceholderPage(page: .nvr)
        }
    }

    /// another moment of the same camera (doorbell) is a page of its own too
    private struct Identity: Hashable {
        let base: String
        let moment: CameraMoment
    }
}

private struct Camera: View {
    let client: SentinelClient
    let moment: CameraMoment
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var video: CameraPlayer?
    @State private var book: SentinelDayBook?
    @State private var timeline: SentinelTimelineModel?
    @State private var camera: SentinelCamera?
    @State private var clip: SentinelClipMaker?
    @State private var shot: NvrShot?
    /// the iPad's full screen; the iPhone's is its width
    @State private var full = false
    @State private var size = CGSize.zero
    /// classes switched off in the filter
    @State private var off: Set<SentinelEventClass> = []
    /// a place without a recording was asked for: the status says so for a moment
    @State private var nothing = false
    /// what the picture starts with: the tile's still, or the recording's first frame
    @State private var poster: UIImage?
    @State private var visible = false
    @State private var turning = UUID()
    #if DEBUG
    @State private var runs = true
    #endif
    @State private var now = Date.now.timeIntervalSince1970 * 1000

    var body: some View {
        Group {
            if let video, let book, let timeline, let clip {
                layout(video, video.player, book, timeline, clip)
                    .background { keys(video.player, book, timeline, clip) }
                    .task(id: timeline.days) { await load(timeline.days, video.player, book) }
                    .onChange(of: off) { update(video.player, book) }
                    .task(id: video.player.nothingThere) { await say(video.player.nothingThere) }
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .background(.black, ignoresSafeAreaEdges: .all)
        .containerBackground(.black, for: .navigation)
        // the camera page is dark whatever the app is
        .environment(\.colorScheme, .dark)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .background { NvrWindow().accessibilityHidden(true) }
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .toolbarVisibility(.hidden, for: .tabBar)
        .toolbarVisibility(filled ? .hidden : .automatic, for: .navigationBar)
        .statusBarHidden(filled)
        .persistentSystemOverlays(filled ? .hidden : .automatic)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { bar }
        .onAppear(perform: open)
        .onDisappear {
            visible = false
            video?.pip.stop()
            video?.player.suspend()
            clip?.close()
            Orientation.allow(false, for: turning)
        }
        .onChange(of: phase) { _, new in
            // the small window goes on without the page
            if new == .background, video?.pip.wanted != true { video?.player.suspend() }
            if new == .active, visible { video?.player.resume() }
        }
        .onChange(of: video?.player.paused) { video?.pip.update() }
        .onChange(of: clip?.range == nil) { _, closed in if closed { timeline?.back() } }
        .task { await start() }
        .task { await firstPicture() }
        .task { await follow() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.nvr.cam")
    }

    // MARK: loading

    private func open() {
        visible = true
        Orientation.allow(true, for: turning)
        if video == nil {
            poster = moment.at == nil ? NvrPictures.last(moment.camera, of: client) : nil
            let v = NvrAccess.player(client, camera: moment.camera)
            video = v
            book = SentinelDayBook(client: client, camera: moment.camera)
            let line = SentinelTimelineModel(player: v.player, at: moment.at), maker = SentinelClipMaker(client: client, camera: moment.camera)
            line.hold = { [weak maker] in maker?.line }
            line.onMoved = { [weak maker] in maker?.moved(to: $0) }
            (timeline, clip) = (line, maker)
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
        // once: coming back to the page goes on where it was, and what was tapped while the day loads counts
        if let at = moment.at, video.player.choices == 0 {
            await book.loadAround(at)
            guard !Task.isCancelled else { return }
            update(video.player, book)
            if video.player.choices == 0 { video.player.play(at: book.start(for: at) ?? at) }
        }
        camera = await cameras?.first { $0.id == moment.camera }
        book.earliest = await stats?.earliest
        if poster == nil, moment.at == nil, let camera, let thumb = camera.latestThumbId { poster = await NvrPictures.load(client.segmentThumbURL(thumb), client) }
    }

    /// The recording's first picture until the video runs, beside its loading: a slow one holds nothing up.
    private func firstPicture() async {
        guard let at = moment.at, let video, poster == nil else { return }
        var first = await NvrPictures.load(client.frameURL(camera: moment.camera, ts: at), client)
        // an older server has no frame of the recording: the event's stored picture
        if first == nil, let event = moment.event { first = await NvrPictures.load(client.eventFrameURL(camera: moment.camera, ts: event), client) }
        if video.player.picture.width == 0 { poster = first }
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
        let choice = p.choices
        Task {
            await book.loadAround(wanted)
            guard visible else { return }
            update(p, book)
            // something else was tapped meanwhile
            guard p.choices == choice else { return }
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
    private func keys(_ p: SentinelPlayer, _ book: SentinelDayBook, _ timeline: SentinelTimelineModel, _ clip: SentinelClipMaker) -> some View {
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
            if clip.range != nil {
                Button(l.t("nvr.clip.from")) { clip.set(.from, to: timeline.center) }.keyboardShortcut("i", modifiers: [])
                Button(l.t("nvr.clip.to")) { clip.set(.to, to: timeline.center) }.keyboardShortcut("o", modifiers: [])
                Button(l.t("nvr.clip.close")) { clip.close() }.keyboardShortcut(.escape, modifiers: [])
            } else if filled {
                Button(l.t("nvr.player.fullscreen")) { fill(false) }.keyboardShortcut(.escape, modifiers: [])
            }
        }
        .opacity(0)
        .accessibilityHidden(true)
    }

    // MARK: layout

    /// Upright the picture at the top and the timeline below, on the iPad with the events beside it; across all of it
    /// beside the picture.
    @ViewBuilder
    private func layout(_ video: CameraPlayer, _ p: SentinelPlayer, _ book: SentinelDayBook, _ timeline: SentinelTimelineModel, _ clip: SentinelClipMaker) -> some View {
        let panel = NvrPanel(client: client, camera: moment.camera, player: p, book: book, timeline: timeline, clip: clip, off: $off, now: now) { go(to: $0, at: $1, p, book) }
        GeometryReader { g in
            let ratio = self.ratio(p)
            let top = g.safeAreaInsets.top
            if filled {
                stage(video, p).frame(maxWidth: .infinity, maxHeight: .infinity).ignoresSafeArea()
            } else if g.size.width > g.size.height {
                HStack(alignment: .top, spacing: 20) {
                    let width = min(g.size.width - 420, (g.size.height - 44) * ratio) // margins, gap and panel
                    VStack(alignment: .leading, spacing: 0) {
                        stage(video, p).frame(width: width, height: width / ratio).clipShape(.rect(cornerRadius: 20, style: .continuous))
                        status(video, p, book)
                    }
                    .frame(maxWidth: .infinity)
                    panel.frame(width: 360).background(.glas(.card), in: .rect(cornerRadius: 26, style: .continuous))
                        .clipShape(.rect(cornerRadius: 26, style: .continuous))
                        .padding(.bottom, 20)
                }
                .padding(.horizontal, 20)
            } else if g.size.width >= 700 {
                VStack(spacing: 0) {
                    let width = min(g.size.width - 40, g.size.height * 0.55 * ratio)
                    stage(video, p).frame(width: width, height: width / ratio).clipShape(.rect(cornerRadius: 20, style: .continuous))
                    status(video, p, book)
                    panel.both()
                }
                .padding(.horizontal, 20).padding(.bottom, 20)
            } else {
                VStack(spacing: 0) {
                    // at most a bit more than half: the timeline stays in reach
                    stage(video, p)
                        .frame(height: min(g.size.width / ratio, (g.size.height + top) * 0.55) + (ratio > 1.5 ? top : 0))
                        .frame(maxWidth: .infinity)
                    status(video, p, book).padding(.horizontal, 16)
                    panel.toEdge(Self.foot)
                }
                // at the bottom too: the hidden tab bar still counts there, the date stood its height too far up
                .ignoresSafeArea(edges: [.top, .bottom])
            }
        }
    }

    /// From the window's edge up to the date: just over the home indicator, 12 pt on a phone without one.
    private static var foot: CGFloat {
        let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
        return max(12, (windows.first?.safeAreaInsets.bottom ?? 0) - 6)
    }

    /// Width by height of the picture, before the first one of its still.
    private func ratio(_ p: SentinelPlayer) -> CGFloat {
        if p.picture.height > 0 { return CGFloat(p.picture.width) / CGFloat(p.picture.height) }
        if let still = poster?.size, still.height > 0 { return still.width / still.height }
        return 4 / 3
    }

    private func stage(_ video: CameraPlayer, _ p: SentinelPlayer) -> some View {
        NvrStage(video: video, poster: poster, talks: camera?.intercom == true, full: filled ? NvrStage.Full(name: camera?.name ?? "") { fill(false) } : nil)
            .overlay(alignment: .bottomLeading) {
                if let shot {
                    NvrShotCard(shot: shot) { self.shot = nil }.id(shot.id)
                        .padding(.leading, 12).padding(.bottom, 68)
                        .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.scale(scale: 2.4, anchor: .bottomLeading).combined(with: .opacity))
                }
            }
            .hpAnimation(HPMotion.snappy, value: shot)
            .sensoryFeedback(.impact(weight: .light), trigger: shot) { _, new in new != nil }
    }

    // MARK: full screen

    /// Only the picture: the iPhone across, the iPad by its button.
    private var filled: Bool { full || (UIDevice.current.userInterfaceIdiom == .phone && size.width > size.height) }

    private func fill(_ on: Bool) {
        if UIDevice.current.userInterfaceIdiom == .phone { Orientation.turn(on ? .landscapeRight : .portrait) } else { withAnimation(HPMotion.smooth) { full = on } }
    }

    // MARK: snapshot, clip, picture in picture

    private func snap(_ video: CameraPlayer) {
        guard let image = video.screen.image() ?? poster else { return }
        shot = NvrShot.take(image, camera: camera?.name ?? "", at: video.player.position ?? Date.now.timeIntervalSince1970 * 1000)
    }

    @ViewBuilder
    private func actions(_ video: CameraPlayer, _ p: SentinelPlayer, _ book: SentinelDayBook) -> some View {
        let l = model.localizer
        action("camera", l.t("nvr.player.snapshot"), "snapshot") { snap(video) }
        if book.has("export"), let clip {
            action("arrow.down.to.line", l.t("nvr.clip.download"), "clip", on: clip.range != nil) {
                if clip.range != nil { clip.close() } else {
                    clip.start(playhead: p.live ? nil : p.position, oldest: book.earliest)
                    if let at = clip.line { timeline?.closer(to: SentinelRange(from: at, to: at + SentinelClipRules.beginMs)) }
                }
            }
        }
        action("pip.enter", l.t("nvr.player.pip"), "pip", on: video.pip.active) { video.pip.toggle() }.disabled(!CameraPiP.supported)
        action("arrow.up.left.and.arrow.down.right", l.t("nvr.player.fullscreen"), "full") { fill(true) }
    }

    private func action(_ symbol: String, _ label: String, _ id: String, on: Bool = false, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Image(systemName: symbol).font(.system(size: 17, weight: .medium))
                .foregroundStyle(on ? AnyShapeStyle(.accentPart(.accentInk)) : AnyShapeStyle(.glas(.label)))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(NvrControlStyle())
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("hp.nvr.cam.\(id)")
    }

    private func status(_ video: CameraPlayer, _ p: SentinelPlayer, _ book: SentinelDayBook) -> some View {
        let l = model.localizer
        let failed = book.failed && !p.live
        return HStack(spacing: 8) {
            if p.live, p.label == .live { NvrLiveDot(state: .ok) } else { Circle().fill(.glas(.label3)).frame(width: 8, height: 8).accessibilityHidden(true) }
            Text(verbatim: nothing ? l.t("nvr.player.noRecording") : failed ? l.t("nvr.error.loadFailed") : text(p, l)).lineLimit(1)
            Spacer(minLength: 0)
            if p.label == .failed {
                Button(l.t("nvr.error.retry")) { p.retry() }.foregroundStyle(.accentPart(.accentInk)).accessibilityIdentifier("hp.nvr.cam.retry")
            }
            // as close together as a finger allows, the last one flush with the edge
            HStack(spacing: 0) { actions(video, p, book) }.padding(.trailing, -10)
        }
        .hpText(.subhead).foregroundStyle(.glas(.label2))
        .frame(minHeight: 48)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.nvr.cam.status")
    }

    private func text(_ p: SentinelPlayer, _ l: Localizer) -> String {
        switch p.label {
        case .none: ""
        case .live: NvrTalkText.live(l, p.talk.state == .on)
        case .failed: l.t("nvr.error.title")
        default: l.t("nvr.player.\(p.label.rawValue)")
        }
    }

    // MARK: bar

    @ToolbarContentBuilder
    private var bar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            // as wide as fits between the buttons, whatever it shows: a bar does not measure its title again when the
            // time comes in, and cut it off
            if let video { NvrCameraTitle(name: camera?.name ?? "", player: video.player).frame(width: size.width > 0 ? min(480, size.width - 152) : 240) }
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
                // like the back button
                .tint(.white)
                .accessibilityIdentifier("hp.nvr.cam.menu")
            }
        }
    }
}

/// What the camera page needs from the window around it. The status bar is white: it follows the window, not the page,
/// so the window is dark while the page stands there, only from the end of the way in to the start of the way out, so
/// the page behind never shows dark. And the iPad's sidebar is closed: hiding the tab bar hides only the bar at the top.
private struct NvrWindow: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}
    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
        controller.restore()
        controller.openSidebar()
    }

    final class Controller: UIViewController {
        private weak var window: UIWindow?
        private var before = (window: UIUserInterfaceStyle.unspecified, root: UIUserInterfaceStyle.unspecified)
        private weak var tabs: UITabBarController?
        /// the sidebar was open and this page closed it
        private var closed = false

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard window == nil, let window = view.window else { return }
            self.window = window
            before = (window.overrideUserInterfaceStyle, window.rootViewController?.overrideUserInterfaceStyle ?? .unspecified)
            window.overrideUserInterfaceStyle = .dark
            window.rootViewController?.overrideUserInterfaceStyle = .dark
            window.rootViewController?.setNeedsStatusBarAppearanceUpdate()
            tabs = tabBarController
            closeSidebar(animated: animated)
        }

        // the system opens the sidebar again when the iPad turns to landscape
        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            // not inside UIKit's layout pass
            Task { @MainActor [weak self] in self?.closeSidebar(animated: true) }
        }

        // not before the page is gone: a swipe back that is let go again would move the page under the finger
        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            openSidebar()
        }

        private func closeSidebar(animated: Bool) {
            guard window != nil, let tabs, tabs.traitCollection.horizontalSizeClass == .regular, !tabs.sidebar.isHidden else { return }
            closed = true
            UIView.animate(withDuration: animated && !UIAccessibility.isReduceMotionEnabled ? 0.3 : 0) {
                tabs.sidebar.isHidden = true
                tabs.view.layoutIfNeeded()
            }
        }

        /// In portrait it stays closed, there the bar at the top is what the app shows.
        func openSidebar() {
            guard closed, window == nil else { return }
            closed = false
            guard let tabs, tabs.view.bounds.width > tabs.view.bounds.height else { return }
            tabs.sidebar.isHidden = false
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            restore()
        }

        func restore() {
            guard let window else { return }
            window.overrideUserInterfaceStyle = before.window
            window.rootViewController?.overrideUserInterfaceStyle = before.root
            window.rootViewController?.setNeedsStatusBarAppearanceUpdate()
            self.window = nil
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
                            .hpText(.footnote, weight: .semibold).monospacedDigit().fixedSize()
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
/// zoom in, a double tap goes back to the whole picture, a finger held on a recording plays it faster. Filling the
/// screen it carries the name and the way back itself, and a tap hides or shows everything on it.
struct NvrStage: View {
    struct Full {
        let name: String
        let onExit: () -> Void
    }

    let video: CameraPlayer
    let poster: UIImage?
    /// the camera has a speaker
    var talks = false
    var full: Full?
    /// full screen: the controls are hidden
    @State private var bare = false
    /// counts the touches of the controls, each lets them stay a while longer
    @State private var touched = 0
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    /// the speed to go back to when the finger lifts
    @State private var before: Double?

    var body: some View {
        let p = video.player, l = model.localizer
        let hidden = full != nil && bare
        NvrZoom(onTap: { if full != nil { bare.toggle() } }) {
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
                .opacity(hidden ? 0 : 1)
        }
        .overlay(alignment: .top) { if let full, !hidden { head(full, p, l).transition(.opacity) } }
        .overlay(alignment: .bottom) {
            if !hidden { controls(p, l).padding(.horizontal, 12).padding(.bottom, full == nil ? 12 : 24).transition(.opacity) }
        }
        .hpAnimation(HPMotion.smooth, value: hidden)
        // like Apple's player: gone after a while, not while it is paused, the user talks or VoiceOver looks for them
        .task(id: "\(full != nil) \(bare) \(touched) \(p.paused) \(p.talk.state)") {
            guard full != nil, !bare, !p.paused, p.talk.state == .off, !UIAccessibility.isVoiceOverRunning, !LaunchOptions.current.buttonsStay else { return }
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { bare = true }
        }
        .onChange(of: full == nil) { bare = false }
        .onChange(of: p.rate) { touched += 1 }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.nvr.stage")
    }

    private func head(_ full: Full, _ p: SentinelPlayer, _ l: Localizer) -> some View {
        ZStack {
            NvrCameraTitle(name: full.name, player: p)
            HStack(spacing: 22) {
                button("arrow.down.right.and.arrow.up.left", l.t("common.close"), "exit", full.onExit)
                    .hpGlass(.clear, in: Circle(), interactive: true)
                Spacer()
                talk(p)
                sound(p, l)
            }
        }
        .foregroundStyle(.glas(.onMedia))
        // clear of the camera at the iPhone's edge
        .padding(.horizontal, UIDevice.current.userInterfaceIdiom == .phone ? 64 : 20)
        .padding(.top, 20)
    }

    private func sound(_ p: SentinelPlayer, _ l: Localizer) -> some View {
        button(p.sound ? "speaker.wave.2.fill" : "speaker.slash.fill", l.t("nvr.player.sound"), "sound") { p.setSound(!p.sound) }
            .hpGlass(.clear, in: Circle(), interactive: true)
            .accessibilityAddTraits(p.sound ? .isSelected : [])
    }

    /// Dimmed in a recording: there is nobody at the door.
    @ViewBuilder private func talk(_ p: SentinelPlayer) -> some View {
        if talks {
            TalkButton(look: .picture, id: "hp.nvr.cam.talk", video: video, begin: { video }, onFail: { session.notify("nvr.talk.failed") }) { touched += 1 }
                .disabled(!p.live)
        }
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
                        // a menu's label does not dim by itself here
                        .opacity(p.live ? 0.4 : 1)
                }
                .disabled(p.live)
                .accessibilityLabel(l.t("nvr.player.speed"))
                .accessibilityValue(Text(verbatim: "\(Int(p.rate))×"))
                .accessibilityIdentifier("hp.nvr.cam.speed")
            }
            .padding(.horizontal, 8)
            .hpGlass(.clear, in: Capsule(), interactive: true)
            if full == nil {
                HStack {
                    talk(p)
                    Spacer()
                    sound(p, l)
                }
            }
        }
        .foregroundStyle(.glas(.onMedia))
        .sensoryFeedback(.impact(weight: .light), trigger: p.paused)
        .sensoryFeedback(.selection, trigger: p.rate)
    }

    private func button(_ symbol: String, _ label: String, _ id: String, _ action: @escaping () -> Void) -> some View {
        Button {
            touched += 1
            action()
        } label: {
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
    /// false for a button that is its own glass: it dims only its symbol, a pale glass is lost over a bright picture
    var dims = true
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(enabled || !dims ? 1 : 0.4).hpPressScale(configuration.isPressed, to: 0.9)
    }
}

/// Two fingers zoom into the content (up to 6×), one finger moves it while it is zoomed, a double tap toggles.
/// `onTap` hears a single one.
struct NvrZoom<Content: View>: View {
    var onTap: () -> Void = {}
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
            .onTapGesture(perform: onTap)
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
