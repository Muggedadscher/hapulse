import HAPulseKit
import HAPulseUI
import SentinelKit
import SwiftUI
import UIKit

/// The camera page's timeline (web `VerticalTimeline`): newest at the top, a fixed white line with its time. One finger
/// moves it like any scroll view of iOS and the picture runs along, two fingers zoom around the line, a tap on a marker
/// or picture plays the event, a long press shows it large. What is where comes from `SentinelTimelineModel`.
struct NvrTimeline: View {
    let model: SentinelTimelineModel
    let client: SentinelClient
    let camera: String
    let clips: [SentinelClip]
    let runs: [SentinelRange]
    let motion: [SentinelRange]
    /// the clip being set, with the edge on the line
    var clip: SentinelRange?
    var edge: SentinelClipRules.Edge?
    /// nil = the plugin makes no clips
    var onClip: ((SentinelEvent) -> Void)?
    /// where VoiceOver counts the next event from; nil = the line
    var place: (() -> Double)?
    let onPick: (SentinelEvent) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // the columns: axis, recording, motion, badges, pictures
    private static let axis: CGFloat = 46, band: CGFloat = 60, bandWidth: CGFloat = 16, motionX: CGFloat = 80, badges: CGFloat = 92
    static let picture = CGSize(width: 102, height: 76)

    var body: some View {
        let l = app.localizer
        ZStack(alignment: .topLeading) {
            drawing(l)
            pictures(l)
            NvrTimelineScroll(model: model, onTap: tap, preview: held, actions: actions(l))
                .accessibilityHidden(true)
            line(l)
            // over the line, which would cross it out while live
            nowMark(l)
        }
        .clipped()
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { model.setHeight($0) }
        .onChange(of: reduceMotion, initial: true) { model.reduceMotion = reduceMotion }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.nvr.timeline")
    }

    // MARK: touching

    private func actions(_ l: Localizer) -> [NvrTimelineAction] {
        [NvrTimelineAction(title: l.t("nvr.player.play"), symbol: "play", run: onPick)]
            + (onClip.map { [NvrTimelineAction(title: l.t("nvr.clip.event"), symbol: "arrow.down.to.line", run: $0)] } ?? [])
    }

    /// The event or the group under a point: on the pictures the one under the finger, else the marker beside it.
    private func group(at p: CGPoint, width: CGFloat) -> SentinelEventGroup? {
        let onPicture = p.x >= width - Self.picture.width - 16
        return p.x < Self.axis ? nil : model.group(at: p.y, onPicture: onPicture)
    }

    private func tap(_ p: CGPoint, _ width: CGFloat) {
        guard let g = group(at: p, width: width) else { return }
        // a picture is its event, also when others hide behind its marker
        if p.x >= width - Self.picture.width - 16 { onPick(g.newest) } else if let ev = model.open(g, clips: clips) { onPick(ev) }
    }

    private func held(_ p: CGPoint, _ width: CGFloat) -> (SentinelEvent, AnyView)? {
        guard let ev = group(at: p, width: width)?.newest else { return nil }
        return (ev, AnyView(NvrEventPicture(client: client, camera: camera, ts: ev.timestamp, large: true).frame(width: 340, height: 255)))
    }

    // MARK: drawing

    private func drawing(_ l: Localizer) -> some View {
        let clock = model.clock
        let marks = model.marks(clock), nights = model.midnights(clock)
        let now = Date.now.timeIntervalSince1970 * 1000
        // the closure of a canvas is not on the main actor: it gets values, not the model
        let scale = model.scale, bars = model.bars
        let recorded = runs.filter { model.onScreen($0.from, $0.to) }, moved = motion.filter { model.onScreen($0.from, $0.to) }
        let hours = Date.FormatStyle(locale: Locale(identifier: l.locale.rawValue)).hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits)
        return Canvas { c, size in
            func at(_ ts: Double) -> CGFloat { CGFloat(scale.y(ts)) }
            func fill(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ style: some ShapeStyle, radius: CGFloat = 0) {
                c.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: radius), with: .style(style))
            }
            /// from … to in ms, at least `least` high
            func bar(_ x: CGFloat, _ w: CGFloat, _ from: Double, _ to: Double, _ least: CGFloat, _ style: some ShapeStyle, radius: CGFloat = 0) {
                let top = max(-20, at(to)), bottom = min(size.height + 20, at(from))
                fill(x, top, w, max(least, bottom - top), style, radius: radius)
            }
            for t in marks.ticks {
                let w: CGFloat = t.size == 2 ? 10 : t.size == 1 ? 6 : 4
                fill(Self.band - 2 - w, at(t.ts) - 0.5, w, 1, .glas(.label3))
            }
            // an edge of the clip would cross out the time beside it
            let edges = clip.map { [at($0.from), at($0.to)] } ?? []
            for ts in marks.labels where !nights.contains(ts) && !edges.contains(where: { abs($0 - at(ts)) < 11 }) {
                let text = c.resolve(Text(verbatim: Date(timeIntervalSince1970: ts / 1000).formatted(hours)).font(.hp(.caption1)).monospacedDigit().foregroundStyle(.glas(.label2)))
                c.draw(text, at: CGPoint(x: Self.axis, y: at(ts)), anchor: .trailing)
            }
            // the band runs on where nothing is recorded, so a gap shows
            fill(Self.band, 0, Self.bandWidth, size.height, .glas(.fill))
            // recorded: a calm blue-grey, so that only what happened has a colour
            for r in recorded {
                bar(Self.band, Self.bandWidth, r.from, r.to, 2, GlasStyle(.label2).opacity(0.25))
                bar(Self.band, Self.bandWidth, r.from, r.to, 2, GlasStyle(.blue).opacity(0.12))
            }
            if let clip {
                let top = at(clip.to), bottom = at(clip.from), bad = clip.to - clip.from > SentinelClipRules.maxMs
                let tone = bad ? AnyShapeStyle(.glas(.red)) : AnyShapeStyle(.accentPart(.prominent))
                bar(0, size.width, clip.from, clip.to, 0, tone.opacity(0.16))
                for (y, e) in [(top, SentinelClipRules.Edge.to), (bottom, .from)] {
                    fill(0, y - 1, size.width, edge == e ? 3 : 2, tone)
                    fill(Self.band - 4, y - 3, Self.bandWidth + 8, 6, tone, radius: 3)
                }
            }
            // movement only where its length can be seen; far away it would be dots without a meaning
            for m in moved where at(m.from) - at(m.to) >= 12 { bar(Self.motionX, 3, m.from, m.to, 12, .glas(.green), radius: 1.5) }
            for ts in nights {
                let y = at(ts)
                fill(Self.band, y - 0.5, size.width - Self.band - 16, 1, .glas(.sepStrong))
                let text = c.resolve(Text(verbatim: NvrTime.day(ts, l)).font(.hp(.caption1)).fontWeight(.semibold).foregroundStyle(.glas(.label)))
                c.draw(text, at: CGPoint(x: Self.badges, y: y - 4), anchor: .bottomLeading)
            }
            // one bar per event, as long as it lasted; several close together are one capsule with their number
            for b in bars {
                let g = b.group, many = g.events.count > 1, middle = Self.band + Self.bandWidth / 2
                // of a long one the number stays in the middle of the part on screen
                let top = max(-40, CGFloat(b.top)), bottom = min(size.height + 40, CGFloat(b.bottom))
                let text = many ? c.resolve(Text(verbatim: g.countLabel).font(.system(size: 10, weight: .bold)).monospacedDigit().foregroundStyle(.black)) : nil
                let w = text.map { max(Self.bandWidth + 6, $0.measure(in: size).width + 8) } ?? Self.bandWidth
                let h = max(many ? 16 : 8, bottom - top), y = (top + bottom) / 2, r: CGFloat = many ? 8 : 4
                fill(middle - w / 2 - 1.5, y - h / 2 - 1.5, w + 3, h + 3, .black, radius: r + 1.5)
                fill(middle - w / 2, y - h / 2, w, h, .glas(g.mainClass.color), radius: r)
                if let text { c.draw(text, at: CGPoint(x: middle, y: y)) }
            }
        }
        .accessibilityHidden(true)
    }

    private func pictures(_ l: Localizer) -> some View {
        let clock = model.clock
        let today = clock.day(of: Date.now.timeIntervalSince1970 * 1000)
        return ForEach(model.shown.filter { model.pictured.contains($0.newest.id) }, id: \.newest.id) { g in
            let ev = g.newest
            HStack(spacing: 4) {
                ForEach(ev.knownClasses, id: \.self) { NvrClassBadge(kind: $0, size: 22) }
                    .hpSymbolsFixed() // between the band and the picture
                Rectangle().fill(.glas(.sepStrong)).frame(height: 1).padding(.horizontal, 4)
                NvrEventPicture(client: client, camera: camera, ts: ev.timestamp)
                    .overlay(alignment: .bottomTrailing) {
                        Text(verbatim: NvrTime.seconds(ev.timestamp, l)).hpText(.caption2, weight: .semibold).monospacedDigit()
                            .foregroundStyle(.glas(.onMedia))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(.black.opacity(0.55), in: .rect(cornerRadius: 5, style: .continuous))
                            .padding(4)
                    }
                    .frame(width: Self.picture.width, height: Self.picture.height)
                    .clipShape(.rect(cornerRadius: 12, style: .continuous))
            }
            .padding(.leading, Self.badges).padding(.trailing, 16)
            .frame(height: Self.picture.height)
            .offset(y: model.y(ev.timestamp) - Self.picture.height / 2)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([ev.label(l), clock.day(of: ev.timestamp) == today ? nil : NvrTime.day(ev.timestamp, l), NvrTime.seconds(ev.timestamp, l)].compactMap(\.self).joined(separator: ", "))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onPick(ev) }
            .accessibilityIdentifier("hp.nvr.timeline.event")
        }
    }

    /// "LIVE" on the band at now.
    @ViewBuilder
    private func nowMark(_ l: Localizer) -> some View {
        let y = model.y(Date.now.timeIntervalSince1970 * 1000)
        if y > -12 {
            Text(l.t("nvr.live")).hpText(.caption2, weight: .bold).foregroundStyle(.glas(.onMedia))
                .fixedSize()
                .padding(.horizontal, 5).padding(.vertical, 2)
                .background(.glas(.live), in: .rect(cornerRadius: 6, style: .continuous))
                .frame(width: 60)
                .offset(x: Self.band + Self.bandWidth / 2 - 30, y: y - 9)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// The fixed line with its time. VoiceOver moves event by event and zooms here.
    private func line(_ l: Localizer) -> some View {
        let ts = model.center
        let day = SentinelText.dayPrefix(ts, now: Date.now.timeIntervalSince1970 * 1000, locale: Locale(identifier: l.locale.rawValue))
        let time = [day, NvrTime.seconds(ts, l)].compactMap(\.self).joined(separator: " ")
        return ZStack(alignment: .trailing) {
            Rectangle().fill(.white).frame(height: 2).shadow(color: .black.opacity(0.5), radius: 2)
            Text(verbatim: time).hpText(.subhead, weight: .semibold).monospacedDigit().foregroundStyle(.black)
                .contentTransition(.numericText())
                .animation(reduceMotion || model.moving ? nil : HPMotion.snappy, value: time)
                .padding(.horizontal, 10).frame(minHeight: 26)
                .background(.white, in: Capsule())
                .padding(.trailing, 8)
        }
        .frame(height: 30)
        .offset(y: model.height * SentinelTimelineModel.line - 15)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(l.t("nvr.tab.timeline"))
        .accessibilityValue(time)
        .accessibilityAdjustableAction { way in
            let events = model.events, at = place?() ?? ts
            if let ev = way == .increment ? events.last(where: { $0.timestamp > at + 500 }) : events.first(where: { $0.timestamp < at - 500 }) { onPick(ev) }
        }
        .accessibilityAction(named: l.t("nvr.timeline.zoomIn")) { model.zoomStep(true) }
        .accessibilityAction(named: l.t("nvr.timeline.zoomOut")) { model.zoomStep(false) }
        .accessibilityIdentifier("hp.nvr.timeline.line")
    }
}

struct NvrTimelineAction {
    let title: String
    let symbol: String
    let run: (SentinelEvent) -> Void
}

/// The scroll view of iOS over the drawing: it brings the feel of scrolling (momentum, edges, trackpad); its place is
/// translated into a time. Empty itself, so a fortnight at the finest scale costs nothing. It also drives the
/// timeline's own movement, frame by frame only while something moves.
private struct NvrTimelineScroll: UIViewRepresentable {
    let model: SentinelTimelineModel
    let onTap: (CGPoint, CGFloat) -> Void
    let preview: (CGPoint, CGFloat) -> (SentinelEvent, AnyView)?
    /// of the long press; a tap on the preview does the first one
    let actions: [NvrTimelineAction]

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIScrollView {
        let v = UIScrollView()
        let c = context.coordinator
        v.backgroundColor = .clear
        // the symbols of the long press's menu
        v.tintColor = .label
        v.showsVerticalScrollIndicator = false
        v.alwaysBounceVertical = true
        v.contentInsetAdjustmentBehavior = .never
        v.scrollsToTop = false
        // the second finger zooms
        v.panGestureRecognizer.maximumNumberOfTouches = 1
        v.delegate = c
        v.addGestureRecognizer(UITapGestureRecognizer(target: c, action: #selector(Coordinator.tapped)))
        let pinch = UIPinchGestureRecognizer(target: c, action: #selector(Coordinator.pinched))
        pinch.delegate = c
        v.addGestureRecognizer(pinch)
        v.addInteraction(UIContextMenuInteraction(delegate: c))
        c.start(v)
        return v
    }

    func updateUIView(_ v: UIScrollView, context: Context) { context.coordinator.parent = self }

    static func dismantleUIView(_ v: UIScrollView, coordinator: Coordinator) { coordinator.stop() }

    @MainActor final class Coordinator: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate, UIContextMenuInteractionDelegate {
        var parent: NvrTimelineScroll
        private weak var view: UIScrollView?
        private var link: CADisplayLink?
        /// the time at offset 0, held while the finger scrolls
        private var top = 0.0
        private var pinchFrom = 0.0
        private var held: SentinelEvent?
        /// set by the code, not by the finger
        private var placing = false

        init(_ parent: NvrTimelineScroll) { self.parent = parent }

        func start(_ v: UIScrollView) {
            view = v
            let link = CADisplayLink(target: Weak(self), selector: #selector(Weak.step))
            link.preferredFrameRateRange = Self.calm
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        func stop() {
            link?.invalidate()
            link = nil
            // gone in the middle of a gesture (page left): it ends here
            parent.model.end()
        }

        private static let calm = CAFrameRateRange(minimum: 8, maximum: 15, preferred: 10)
        private static let busy = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)

        fileprivate func step() {
            let busy = parent.model.tick()
            link?.preferredFrameRateRange = busy ? Self.busy : Self.calm
            place()
        }

        /// The scroll view at the model's time. While the finger scrolls only the end moves, when an older day has come.
        private func place() {
            guard let view, parent.model.px > 0, view.bounds.height > 0 else { return }
            let m = parent.model
            placing = true
            defer { placing = false }
            if !m.moving { top = min(m.range.to, max(m.center, Date.now.timeIntervalSince1970 * 1000)) }
            let size = CGSize(width: view.bounds.width, height: view.bounds.height + max(0, top - m.range.from) * m.px)
            if abs(size.height - view.contentSize.height) > 0.5 || size.width != view.contentSize.width { view.contentSize = size }
            if !m.moving {
                let y = (top - m.center) * m.px
                if abs(view.contentOffset.y - y) > 0.01 { view.contentOffset = CGPoint(x: 0, y: y) }
            }
        }

        func scrollViewWillBeginDragging(_ v: UIScrollView) {
            place()
            parent.model.begin()
        }

        func scrollViewDidScroll(_ v: UIScrollView) {
            guard !placing, parent.model.moving, parent.model.px > 0 else { return }
            parent.model.move(to: top - v.contentOffset.y / parent.model.px)
        }

        func scrollViewDidEndDragging(_ v: UIScrollView, willDecelerate: Bool) { if !willDecelerate { finish() } }
        func scrollViewDidEndDecelerating(_ v: UIScrollView) { finish() }
        func scrollViewDidEndScrollingAnimation(_ v: UIScrollView) { finish() }

        private func finish() {
            parent.model.end()
            place()
        }

        @objc func tapped(_ g: UITapGestureRecognizer) {
            guard let view else { return }
            parent.onTap(point(g.location(in: view)), view.bounds.width)
        }

        @objc func pinched(_ g: UIPinchGestureRecognizer) {
            let m = parent.model
            switch g.state {
            case .began:
                // the finger that already scrolled lets go; momentum stops
                if let view {
                    view.panGestureRecognizer.isEnabled = false
                    view.setContentOffset(view.contentOffset, animated: false)
                    view.panGestureRecognizer.isEnabled = true
                }
                finish()
                pinchFrom = m.px
            case .changed:
                m.zoom(to: pinchFrom * g.scale)
                place()
            default: break
            }
        }

        /// A second finger may come while the first one already scrolls.
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            other === view?.panGestureRecognizer
        }

        /// In the visible part: a scroll view's own coordinates move with it.
        private func point(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: p.y - (view?.contentOffset.y ?? 0)) }

        // MARK: long press

        func contextMenuInteraction(_ i: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
            guard let view, let (ev, picture) = parent.preview(point(location), view.bounds.width) else { return nil }
            held = ev
            let parent = parent
            return UIContextMenuConfiguration(identifier: nil) {
                let host = UIHostingController(rootView: picture)
                host.preferredContentSize = CGSize(width: 340, height: 255)
                return host
            } actionProvider: { _ in
                UIMenu(children: parent.actions.map { a in UIAction(title: a.title, image: UIImage(systemName: a.symbol)) { _ in a.run(ev) } })
            }
        }

        /// The preview grows out of the event under the finger, not out of the whole timeline.
        func contextMenuInteraction(_ i: UIContextMenuInteraction, configuration: UIContextMenuConfiguration,
                                    highlightPreviewForItemWithIdentifier identifier: any NSCopying) -> UITargetedPreview? { spot() }
        func contextMenuInteraction(_ i: UIContextMenuInteraction, configuration: UIContextMenuConfiguration,
                                    dismissalPreviewForItemWithIdentifier identifier: any NSCopying) -> UITargetedPreview? { spot() }

        private func spot() -> UITargetedPreview? {
            guard let view, view.window != nil, let held else { return nil }
            let size = NvrTimeline.picture
            let look = UIPreviewParameters()
            look.backgroundColor = .clear
            let center = CGPoint(x: view.bounds.width - 16 - size.width / 2, y: view.contentOffset.y + parent.model.y(held.timestamp))
            return UITargetedPreview(view: UIView(frame: CGRect(origin: .zero, size: size)), parameters: look, target: UIPreviewTarget(container: view, center: center))
        }

        func contextMenuInteraction(_ i: UIContextMenuInteraction, willPerformPreviewActionForMenuWith configuration: UIContextMenuConfiguration,
                                    animator: any UIContextMenuInteractionCommitAnimating) {
            if let held { parent.actions.first?.run(held) }
        }
    }

    /// The display link keeps its target alive; this one lets the timeline go.
    @MainActor private final class Weak: NSObject {
        weak var target: Coordinator?
        init(_ target: Coordinator) { self.target = target }
        @objc func step() { target?.step() }
    }
}
