import HAPulseKit
import HAPulseUI
import SentinelKit
import SwiftUI

/// The clip mode's bar above the timeline (web `ClipBar`): "Von" and "Bis" (the chosen one follows the line), the length
/// with what there is to know, and the export up to iOS's share sheet, where the clip goes to Photos, files or people.
struct NvrClipBar: View {
    let maker: SentinelClipMaker
    let clips: [SentinelClip]
    /// a tap on an edge: the video goes there too
    let onEdge: (SentinelClipRules.Edge) -> Void
    let onClose: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        if let range = maker.range {
            // the end may lie in the last seconds: what can be made changes with the clock
            TimelineView(.periodic(from: .now, by: 1)) { t in
                content(range, SentinelClipRules.hints(range, clips: clips, now: t.date.timeIntervalSince1970 * 1000))
            }
        }
    }

    private func content(_ range: SentinelRange, _ hints: SentinelClipRules.Hints) -> some View {
        let l = model.localizer, empty = range.to - range.from < 1000, note = self.note(hints, empty, l)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                edge(.from, range.from, bad: false, l)
                edge(.to, range.to, bad: hints.tooLong, l)
            }
            VStack(alignment: .leading, spacing: 4) {
                // a clip just begun has no length yet, only what to do
                if !empty {
                    Text(verbatim: [l.t("nvr.clip.length", ["d": .text(SentinelEvents.duration(range.to - range.from))]), working(l)].compactMap(\.self).joined(separator: " · "))
                        .monospacedDigit().foregroundStyle(.glas(.label2))
                }
                if let note { Text(verbatim: note.text).foregroundStyle(.glas(note.bad ? .redInk : .label2)).accessibilityIdentifier("hp.nvr.clip.note") }
                if case .running(let part) = maker.state { ProgressView(value: part).tint(AccentStyle(.prominent)).accessibilityHidden(true) }
            }
            .hpText(.footnote)
            .fixedSize(horizontal: false, vertical: true)
            .hpAnimation(HPMotion.snappy, value: note?.text)
            buttons(hints, l)
        }
        .padding(16)
        .background(.glas(.card), in: .rect(cornerRadius: 26, style: .continuous))
        .sensoryFeedback(.selection, trigger: maker.edge)
        .sensoryFeedback(trigger: maker.state) { _, new in
            switch new {
            case .ready: .success
            case .failed: .error
            default: nil
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(l.t("nvr.clip.download"))
        .accessibilityIdentifier("hp.nvr.clip")
    }

    private func edge(_ e: SentinelClipRules.Edge, _ ts: Double, bad: Bool, _ l: Localizer) -> some View {
        let on = maker.edge == e, name = l.t(e == .from ? "nvr.clip.from" : "nvr.clip.to"), time = Self.time(ts, l)
        return Button { onEdge(e) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name).hpText(.caption1).foregroundStyle(.glas(.label2))
                Text(verbatim: time).hpText(.headline).monospacedDigit().foregroundStyle(.glas(bad ? .redInk : .label)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .padding(.horizontal, 12)
            .background(.glas(.fill), in: .rect(cornerRadius: 14, style: .continuous))
            .overlay { if on { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.accentPart(.prominent), lineWidth: 2) } }
        }
        .buttonStyle(HPPressButtonStyle(scale: 0.97))
        .disabled(maker.busy)
        .accessibilityLabel(name)
        .accessibilityValue(time)
        .accessibilityHint(l.t("nvr.clip.edgeHint"))
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("hp.nvr.clip.\(e.rawValue)")
    }

    @ViewBuilder
    private func buttons(_ hints: SentinelClipRules.Hints, _ l: Localizer) -> some View {
        HStack(spacing: 8) {
            switch maker.state {
            case .starting, .running, .loading:
                second(l.t("nvr.clip.cancel"), "cancel") { maker.cancel() }
            case .ready(let file, _):
                second(l.t("nvr.clip.close"), "close", onClose)
                ShareLink(item: file) { main(l.t("nvr.clip.share"), "square.and.arrow.up") }
                    .buttonStyle(HPPressButtonStyle(scale: 0.97))
                    .accessibilityIdentifier("hp.nvr.clip.share")
            case .idle, .failed:
                second(l.t("nvr.clip.cancel"), "close", onClose)
                Button { maker.create() } label: { main(l.t(maker.state == .failed(.expired, number: nil) ? "nvr.clip.recreate" : "nvr.clip.create"), nil) }
                    .buttonStyle(HPPressButtonStyle(scale: 0.97))
                    .disabled(!hints.canCreate)
                    .opacity(hints.canCreate ? 1 : 0.4)
                    .accessibilityIdentifier("hp.nvr.clip.create")
            }
        }
    }

    private func main(_ title: String, _ symbol: String?) -> some View {
        HStack(spacing: 8) {
            if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
            Text(verbatim: title).lineLimit(1).minimumScaleFactor(0.8)
        }
        .hpText(.headline)
        .foregroundStyle(.accentPart(.onProminent))
        .frame(maxWidth: .infinity, minHeight: 48)
        .background(.accentPart(.prominent), in: Capsule())
    }

    private func second(_ title: String, _ id: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title).hpText(.headline).foregroundStyle(.glas(.label)).lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(.glas(.fill), in: Capsule())
        }
        .buttonStyle(HPPressButtonStyle(scale: 0.97))
        .accessibilityIdentifier("hp.nvr.clip.\(id)")
    }

    // MARK: texts

    private func working(_ l: Localizer) -> String? {
        switch maker.state {
        case .starting: l.t("nvr.clip.preparing", ["pct": .number(0)])
        case .running(let part): l.t("nvr.clip.preparing", ["pct": .number((part * 100).rounded())])
        case .loading: l.t("nvr.clip.loading")
        case .ready(_, let bytes):
            l.t("nvr.clip.ready", ["size": .text(Self.size(bytes, l))])
        case .idle, .failed: nil
        }
    }

    private static func size(_ bytes: Double, _ l: Localizer) -> String {
        let s = SentinelText.bytes(bytes, locale: l.locale.rawValue)
        return "\(s.value) \(s.unit)"
    }

    /// One line: the most important first.
    private func note(_ h: SentinelClipRules.Hints, _ empty: Bool, _ l: Localizer) -> (text: String, bad: Bool)? {
        func ends(_ ts: Double) -> (String, Bool) { (l.t("nvr.clip.endsAt", ["time": .text(Self.time(ts, l))]), false) }
        switch maker.state {
        case .failed(let kind, let number):
            var words: [String: I18nArg] = [:]
            if kind == .tooLong { words["max"] = .number(number ?? 30) }
            if kind == .streamChange, let number { words["time"] = .text(Self.time(number, l)) }
            return (l.t("nvr.clip.\(kind.rawValue)", words), kind != .expired)
        case .starting: return nil
        case .running, .loading, .ready:
            guard let job = maker.job else { return nil }
            if job.clipped == true { return ends(job.to) }
            return job.gaps?.isEmpty == false ? (l.t("nvr.clip.gaps"), false) : nil
        case .idle:
            if empty { return (l.t(maker.edge == .from ? "nvr.clip.pullStart" : "nvr.clip.pullEnd"), false) }
            if h.tooLong { return (l.t("nvr.clip.tooLong", ["max": .number(SentinelClipRules.maxMs / 60_000)]), true) }
            if h.noRecording { return (l.t("nvr.clip.noRecording"), true) }
            if maker.untouched { return (l.t("nvr.clip.edgeHint"), false) }
            if maker.open { return (l.t("nvr.clip.eventRunning"), false) }
            if let at = h.endsAt { return ends(at) }
            return h.gaps ? (l.t("nvr.clip.gaps"), false) : nil
        }
    }

    /// With its UTC offset in the hour that the end of summer time repeats.
    private static func time(_ ts: Double, _ l: Localizer) -> String {
        let time = NvrTime.seconds(ts, l)
        guard SentinelClock().ambiguous(ts) else { return time }
        return time + " " + Date(timeIntervalSince1970: ts / 1000).formatted(Date.FormatStyle(locale: Locale(identifier: l.locale.rawValue)).timeZone(.localizedGMT(.short)))
    }
}

/// A picture of the camera as a small card in the corner, like a screenshot of iOS: it stays for some seconds, a tap
/// shares or saves it, a swipe to the side puts it away.
struct NvrShot: Equatable, Identifiable {
    let id = UUID()
    let image: UIImage
    let file: URL

    /// "Einfahrt_120409.jpg", as in the web
    @MainActor
    static func take(_ image: UIImage, camera: String, at ts: Double) -> NvrShot? {
        guard let data = image.jpegData(compressionQuality: 0.92) else { return nil }
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.dateFormat = "HHmmss"
        let name = camera.replacing(/[^\p{L}\p{N}._-]+/, with: "_")
        let folder = URL.temporaryDirectory.appending(path: "snapshots")
        let file = folder.appending(path: "\(name.isEmpty ? "snapshot" : name)_\(clock.string(from: Date(timeIntervalSince1970: ts / 1000))).jpg")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: file)
        } catch { return nil }
        return NvrShot(image: image, file: file)
    }
}

struct NvrShotCard: View {
    let shot: NvrShot
    let onGone: () -> Void
    @State private var shift: CGFloat = 0
    @Environment(AppModel.self) private var model

    var body: some View {
        ShareLink(item: shot.file, preview: SharePreview(shot.file.lastPathComponent, image: Image(uiImage: shot.image))) {
            Image(uiImage: shot.image).resizable().scaledToFit()
                .frame(width: 132)
                .clipShape(.rect(cornerRadius: 12, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white, lineWidth: 3) }
                .shadow(color: .black.opacity(0.4), radius: 10, y: 4)
        }
        .buttonStyle(HPPressButtonStyle(scale: 0.95))
        .offset(x: shift)
        .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { shift = min(0, $0.translation.width) }
            .onEnded { v in if v.translation.width < -40 { onGone() } else { withAnimation(HPMotion.snappy) { shift = 0 } } })
        .accessibilityLabel(model.localizer.t("nvr.player.snapshot"))
        .accessibilityHint(model.localizer.t("nvr.clip.share"))
        .accessibilityIdentifier("hp.nvr.shot")
        // VoiceOver needs longer to get there
        .task {
            try? await Task.sleep(for: .seconds(UIAccessibility.isVoiceOverRunning ? 20 : 6))
            if !Task.isCancelled { onGone() }
        }
    }
}
