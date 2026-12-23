import HAPulseKit
import HAPulseUI
import SentinelKit
import SwiftUI

extension SentinelEventClass {
    var icon: String {
        switch self {
        case .ring: "lucide.bell"
        case .person: "lucide.user"
        case .animal: "lucide.paw-print"
        case .bike: "lucide.bike"
        case .car: "lucide.car"
        case .package: "lucide.package"
        case .motion: "lucide.activity"
        }
    }

    /// The colour of the class on the timeline and its badge, the same in the web (`--nvr-c-*`).
    var color: GlasColor {
        switch self {
        case .ring: .red
        case .person: .blue
        case .animal: .green
        case .bike: .purple
        case .car: .orange
        case .package: .yellow
        case .motion: .gray
        }
    }
}

/// What an event was: a coloured square with the symbol of its class.
struct NvrClassBadge: View {
    let kind: SentinelEventClass
    var size: CGFloat = 18

    var body: some View {
        HPIcon(kind.icon, size: size * 0.62, strokeWidth: 2.25)
            .foregroundStyle(.black.opacity(0.8))
            .frame(width: size, height: size)
            .background(.glas(kind.color), in: .rect(cornerRadius: size * 0.28, style: .continuous))
            .accessibilityHidden(true)
    }
}

enum NvrTime {
    /// "12:04:09", "12:04:09 PM"
    static func seconds(_ ts: Double, _ l: Localizer) -> String {
        Date(timeIntervalSince1970: ts / 1000).formatted(Date.FormatStyle(locale: Locale(identifier: l.locale.rawValue))
            .hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits).second(.twoDigits))
    }

    /// "Di., 6. Okt."
    static func day(_ ts: Double, _ l: Localizer) -> String {
        Date(timeIntervalSince1970: ts / 1000).formatted(Date.FormatStyle(locale: Locale(identifier: l.locale.rawValue)).weekday(.abbreviated).day().month(.abbreviated))
    }
}

/// The events of the loaded days, newest first, a heading per day (web `EventList`). A tap plays the recording there; a
/// long press shows the whole picture first.
struct NvrEventList: View {
    let client: SentinelClient
    let camera: String
    let events: [SentinelEvent]
    let now: Double
    /// nil = the plugin makes no clips
    var onClip: ((SentinelEvent) -> Void)?
    let onPick: (SentinelEvent) -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        let l = model.localizer
        if events.isEmpty {
            Text(l.t("nvr.events.none")).hpText(.subhead).foregroundStyle(.glas(.label2))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 12)
                .accessibilityIdentifier("hp.nvr.cam.noEvents")
        } else {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(days, id: \.day) { group in
                    Text(verbatim: NvrTime.day(group.day, l)).hpText(.footnote, weight: .semibold).foregroundStyle(.glas(.label2))
                        .id(group.day)
                        .padding(.top, 12).padding(.bottom, 4)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(group.events) { ev in
                        row(ev, l)
                        if ev.id != group.events.last?.id { Rectangle().fill(.glas(.sep)).frame(height: 0.5).padding(.leading, 92) }
                    }
                }
            }
        }
    }

    private var days: [(day: Double, events: [SentinelEvent])] {
        let clock = SentinelClock()
        return Dictionary(grouping: events) { clock.day(of: $0.timestamp) }
            .map { ($0.key, $0.value.sorted { $0.timestamp > $1.timestamp }) }
            .sorted { $0.0 > $1.0 }
    }

    private func row(_ ev: SentinelEvent, _ l: Localizer) -> some View {
        let span = ev.span(now: now)
        return HStack(spacing: 0) {
            play(ev, span, l)
            if let onClip {
                Button { onClip(ev) } label: {
                    Image(systemName: "arrow.down.to.line").font(.system(size: 17, weight: .medium)).foregroundStyle(.glas(.label2))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(NvrControlStyle())
                .padding(.trailing, -10)
                .accessibilityLabel(l.t("nvr.clip.event"))
                .accessibilityIdentifier("hp.nvr.cam.eventClip")
            }
        }
    }

    private func play(_ ev: SentinelEvent, _ span: SentinelEventSpan?, _ l: Localizer) -> some View {
        Button { onPick(ev) } label: {
            HStack(spacing: 12) {
                NvrEventPicture(client: client, camera: camera, ts: ev.timestamp)
                    .frame(width: 80, height: 60)
                    .clipShape(.rect(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        ForEach(ev.knownClasses, id: \.self) { NvrClassBadge(kind: $0) }
                        Text(verbatim: ev.label(l)).hpText(.headline).foregroundStyle(.glas(.label)).lineLimit(1)
                    }
                    HStack(spacing: 0) {
                        Text(verbatim: NvrTime.seconds(ev.timestamp, l))
                        if let span {
                            if span.open {
                                Text(verbatim: " · ")
                                Text(l.t("nvr.events.running")).foregroundStyle(.accentPart(.accentInk))
                            } else {
                                Text(verbatim: " · " + SentinelEvents.duration(span.end - span.start))
                            }
                        }
                    }
                    .hpText(.subhead).monospacedDigit().foregroundStyle(.glas(.label2))
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(HPPressButtonStyle(scale: 0.98))
        .contextMenu {
            Button(l.t("nvr.player.play"), systemImage: "play") { onPick(ev) }
            if let onClip { Button(l.t("nvr.clip.event"), systemImage: "arrow.down.to.line") { onClip(ev) } }
        } preview: {
            NvrEventPicture(client: client, camera: camera, ts: ev.timestamp, large: true).frame(width: 340, height: 255)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hp.nvr.cam.event")
    }
}
