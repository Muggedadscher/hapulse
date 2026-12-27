import HAPulseKit
import HAPulseUI
import SentinelKit
import SwiftUI

/// What stands beside or below the camera's picture (web `CameraPage`'s side): timeline or events, the filter by class,
/// the day with its arrows and the way back to live. On an upright iPad timeline and events stand next to each other.
struct NvrPanel: View {
    let client: SentinelClient
    let camera: String
    let player: SentinelPlayer
    let book: SentinelDayBook
    let timeline: SentinelTimelineModel
    let clip: SentinelClipMaker
    @Binding var off: Set<SentinelEventClass>
    let now: Double
    /// to a day, or to a moment in it
    let go: (_ day: Double, _ at: Double?) -> Void
    @Environment(AppModel.self) private var model
    @State private var tab = Tab.timeline
    @State private var date = false
    /// the day the list scrolls to
    @State private var toDay: Double?
    private var twoCards = false
    /// what the date and "Live" keep free below them
    private var foot: CGFloat = 12

    private enum Tab: Hashable { case timeline, events }

    init(client: SentinelClient, camera: String, player: SentinelPlayer, book: SentinelDayBook, timeline: SentinelTimelineModel,
         clip: SentinelClipMaker, off: Binding<Set<SentinelEventClass>>, now: Double, go: @escaping (Double, Double?) -> Void) {
        (self.client, self.camera, self.player, self.book, self.timeline, self.clip) = (client, camera, player, book, timeline, clip)
        (self.now, self.go) = (now, go)
        _off = off
    }

    func both() -> NvrPanel {
        var new = self
        new.twoCards = true
        return new
    }

    /// Down to the window's edge (iPhone): the date stands as low as a bar of iOS.
    func toEdge(_ foot: CGFloat) -> NvrPanel {
        var new = self
        new.foot = foot
        return new
    }

    var body: some View {
        let l = model.localizer
        let shown = book.merged.events.filter { !$0.hidden(off: off) }
        let count = SentinelCameraRules.events(shown, on: timeline.day, clock: timeline.clock)
        let title = l.t("nvr.tab.events") + " (\(count))"
        VStack(spacing: 0) {
            if twoCards {
                if clip.range != nil { bar.padding(.bottom, 12) } else { filter(l) }
                HStack(spacing: 12) {
                    card { line.overlay(alignment: .bottom) { floating(l) } }
                    card {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(verbatim: title).hpText(.headline).foregroundStyle(.glas(.label))
                                .padding(.horizontal, 16).padding(.top, 16)
                                .accessibilityAddTraits(.isHeader)
                            list(shown)
                        }
                    }
                }
            } else if clip.range != nil {
                bar.padding(.horizontal, 12).padding(.vertical, 8)
                line.ignoresSafeArea(edges: .bottom)
            } else {
                HPSegment([HPSegmentOption(Tab.timeline, title: l.t("nvr.tab.timeline")), HPSegmentOption(Tab.events, title: title)],
                          selection: $tab, label: l.t("nvr.title"))
                    .padding(.horizontal, 16).padding(.top, 8)
                    .accessibilityIdentifier("hp.nvr.cam.tabs")
                filter(l)
                Group {
                    if tab == .timeline { line.ignoresSafeArea(edges: .bottom) } else { list(shown) }
                }
                .overlay(alignment: .bottom) { floating(l) }
            }
        }
        .hpAnimation(HPMotion.snappy, value: clip.range != nil)
        .sensoryFeedback(.selection, trigger: timeline.passed)
        .sensoryFeedback(.impact(weight: .medium), trigger: timeline.arrived)
        // without its drawing nothing moves the timeline on; the day and its number still follow the picture
        .task(id: tab == .events && clip.range == nil) {
            while tab == .events, clip.range == nil, !Task.isCancelled {
                timeline.tick()
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
        .sheet(isPresented: $date) {
            NvrDateSheet(start: min(timeline.center, Date.now.timeIntervalSince1970 * 1000), oldest: book.earliest) { at in
                if let at { show(timeline.clock.day(of: at), at) } else { show(book.today, nil) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.nvr.panel")
    }

    private func show(_ day: Double, _ at: Double?) {
        toDay = day
        go(day, at)
    }

    private func card(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.glas(.card), in: .rect(cornerRadius: 26, style: .continuous))
            .clipShape(.rect(cornerRadius: 26, style: .continuous))
    }

    private var line: some View {
        NvrTimeline(model: timeline, client: client, camera: camera, clips: book.merged.clips, runs: book.runs, motion: book.merged.motion,
                    clip: clip.range, edge: clip.edge, onClip: onClip, place: clip.range == nil ? { player.eventPlace } : nil) { ev in
            // while a clip is set, an event is its range
            if clip.range != nil { cut(ev) } else { player.play(ev) }
        }
    }

    // MARK: clip

    /// An event as a clip: its range on the timeline, the video at its start.
    private func cut(_ ev: SentinelEvent) {
        player.play(at: clip.start(with: ev, oldest: book.earliest))
        if let range = clip.range { timeline.closer(to: range) }
    }

    /// Only when Sentinel can export. As a closure: `… ? cut : nil` with the method itself crashes the type checker.
    private var onClip: ((SentinelEvent) -> Void)? {
        book.has("export") ? { cut($0) } : nil
    }

    private var bar: some View {
        NvrClipBar(maker: clip, clips: book.merged.clips) { edge in
            clip.choose(edge)
            // the last seconds are not recorded yet: only the timeline goes there
            if let at = clip.line, at < Date.now.timeIntervalSince1970 * 1000 - 8000 { player.play(at: at) }
        } onClose: { clip.close() }
    }

    private func list(_ events: [SentinelEvent]) -> some View {
        ScrollViewReader { reader in
            ScrollView {
                NvrEventList(client: client, camera: camera, events: events, now: now, onClip: onClip) { player.play($0) }
                    .padding(.horizontal, 16)
                    // the last row stays reachable above the date
                    .padding(.bottom, foot + 60)
            }
            .onChange(of: toDay) {
                guard let toDay else { return }
                reader.scrollTo(toDay, anchor: .top)
                self.toDay = nil
            }
        }
    }

    // MARK: filter

    /// A chip per class that occurs in the loaded days; off = its events are hidden, unless another class of them is on.
    @ViewBuilder
    private func filter(_ l: Localizer) -> some View {
        let counts = SentinelEvents.counts(book.merged.events)
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(SentinelEventClass.priority.filter { counts[$0] != nil }, id: \.self) { kind in
                    let on = !off.contains(kind)
                    Button { if on { off.insert(kind) } else { off.remove(kind) } } label: {
                        HStack(spacing: 6) {
                            NvrClassBadge(kind: kind, size: 22)
                            Text(verbatim: "\(counts[kind] ?? 0)").hpText(.subhead, weight: .medium).monospacedDigit().foregroundStyle(.glas(.label))
                        }
                        .padding(.leading, 6).padding(.trailing, 12)
                        .frame(minHeight: 34)
                        .background(.glas(.fill), in: Capsule())
                        .opacity(on ? 1 : 0.4)
                        // the finger gets 44
                        .padding(.vertical, 5)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(HPPressButtonStyle(scale: 0.95))
                    .accessibilityLabel(kind.label(l))
                    .accessibilityValue(Text(verbatim: "\(counts[kind] ?? 0)"))
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("hp.nvr.filter.\(kind.rawValue)")
                }
            }
            .padding(.horizontal, twoCards ? 0 : 16)
        }
        .scrollIndicators(.hidden)
        .frame(minHeight: 52)
        .fixedSize(horizontal: false, vertical: true)
        .hpAnimation(HPMotion.snappy, value: off)
        .sensoryFeedback(.selection, trigger: off)
    }

    // MARK: date and live

    private func floating(_ l: Localizer) -> some View {
        let nav = SentinelCameraRules.dateNav(day: timeline.day, oldest: book.earliest.map(timeline.clock.day(of:)), today: book.today, clock: timeline.clock)
        return HStack(spacing: 8) {
            HStack(spacing: 0) {
                arrow("chevron.left", l.t("nvr.date.prevDay"), "prev") { show(timeline.clock.addDays(timeline.day, -1), nil) }.disabled(nav.prevDisabled)
                Button { date = true } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "calendar").accessibilityHidden(true)
                        Text(verbatim: NvrTime.day(timeline.day, l)).contentTransition(.numericText()).lineLimit(1)
                    }
                    .hpText(.subhead, weight: .semibold)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l.t("nvr.date.title"))
                .accessibilityValue(NvrTime.day(timeline.day, l))
                .accessibilityIdentifier("hp.nvr.cam.date")
                arrow("chevron.right", l.t("nvr.date.nextDay"), "next") { show(timeline.clock.addDays(timeline.day, 1), nil) }.disabled(nav.nextDisabled)
            }
            .hpGlass(in: Capsule(), interactive: true)
            .hpAnimation(HPMotion.snappy, value: timeline.day)
            Spacer(minLength: 0)
            if !player.live, player.label != .none {
                Button { timeline.goLive() } label: {
                    HStack(spacing: 8) {
                        Circle().fill(.glas(.liveDot)).frame(width: 8, height: 8).accessibilityHidden(true)
                        Text(l.t("nvr.cameras.live")).hpText(.subhead, weight: .semibold)
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .hpGlass(in: Capsule(), interactive: true)
                }
                .buttonStyle(.plain)
                .transition(.opacity)
                .accessibilityIdentifier("hp.nvr.cam.golive")
            }
        }
        .foregroundStyle(.glas(.label))
        .padding(.horizontal, 16).padding(.bottom, foot)
        .hpAnimation(HPMotion.snappy, value: player.live)
    }

    private func arrow(_ symbol: String, _ label: String, _ id: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(NvrControlStyle())
        .accessibilityLabel(label)
        .accessibilityIdentifier("hp.nvr.cam.\(id)")
    }
}

/// Day and time: the calendar of iOS, the time below in large digits; ✓ plays from there, "Live" goes back to now.
private struct NvrDateSheet: View {
    let oldest: Double?
    /// nil = live
    let onGo: (Double?) -> Void
    @State private var at: Date
    /// the time shows what is still to come; the nearest possible one is taken when its wheel closes
    @State private var unsettled = false
    @State private var height: CGFloat?
    @State private var safeBottom: CGFloat = 0
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    init(start: Double, oldest: Double?, onGo: @escaping (Double?) -> Void) {
        (self.oldest, self.onGo) = (oldest, onGo)
        _at = State(initialValue: Date(timeIntervalSince1970: start / 1000))
    }

    var body: some View {
        let l = model.localizer
        // back to the oldest recording; unknown = no limit, as with the arrows
        let first = oldest.map { min(Date(timeIntervalSince1970: SentinelClock().day(of: $0) / 1000), at) } ?? .distantPast
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    DatePicker(l.t("nvr.date.title"), selection: Binding(get: { at }, set: { at = min($0, .now) }), in: first...max(at, .now), displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .labelsHidden()
                        // the same orange as ✓
                        .tint(AccentStyle(.prominent))
                        .accessibilityIdentifier("hp.nvr.date.picker")
                    Rectangle().fill(.glas(.sep)).frame(height: 0.5).accessibilityHidden(true)
                    time(l)
                    Button {
                        onGo(nil)
                        dismiss()
                    } label: {
                        Text(l.t("nvr.cameras.live")).hpText(.headline).foregroundStyle(.glas(.label))
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(.glas(.fill), in: Capsule())
                    }
                    .buttonStyle(HPPressButtonStyle(scale: 0.98))
                    .accessibilityIdentifier("hp.nvr.date.live")
                }
                .padding(.horizontal, 16)
                .padding(.bottom, HPWindowFoot.padding(safeBottom: safeBottom))
            }
            .scrollBounceBehavior(.basedOnSize)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height + $0.contentInsets.top } action: { _, new in
                if new > 0, abs(new - (height ?? 0)) > 1 { height = new }
            }
            .hpSafeBottom($safeBottom)
            .navigationTitle(l.t("nvr.date.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }.tint(.primary).accessibilityLabel(l.t("common.close"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    SheetConfirmButton {
                        onGo(at.timeIntervalSince1970 * 1000)
                        dismiss()
                    }
                    .disabled(unsettled)
                    .accessibilityLabel(l.t("nvr.date.go"))
                    .accessibilityIdentifier("hp.nvr.date.go")
                }
                .sharedBackgroundVisibility(.hidden)
            }
        }
        .environment(\.locale, Locale(identifier: l.locale.rawValue))
        // no emptiness below the button
        .hpWindowHeight(height)
        // the timeline's pictures and colours lie behind it: the bare glass left the days hard to read
        .presentationBackground(.ultraThickMaterial)
        // like the page it belongs to
        .preferredColorScheme(.dark)
    }

    private func time(_ l: Localizer) -> some View {
        let locale = Locale(identifier: l.locale.rawValue)
        return HStack(spacing: 12) {
            Text(l.t("nvr.date.time")).hpText(.body).foregroundStyle(.glas(.label)).accessibilityHidden(true)
            Spacer(minLength: 8)
            HPTimeField(minutes: minutes(at), label: l.t("nvr.date.time"), locale: locale, step: 1, lead: 44, unsettled: $unsettled) {
                moment($0).formatted(Date.FormatStyle(locale: locale).hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits))
            } resolve: {
                minutes(min(moment($0), .now))
            } commit: {
                at = min(moment($0), .now)
            }
            .monospacedDigit()
            .accessibilityIdentifier("hp.nvr.date.time")
        }
        .frame(minHeight: 60)
    }

    private func minutes(_ d: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// That time on the chosen day.
    private func moment(_ minutes: Int) -> Date {
        Calendar.current.date(bySettingHour: minutes / 60 % 24, minute: minutes % 60, second: 0, of: at) ?? at
    }
}
