import HAPulseKit
import HAPulsePush
import HAPulseUI
import SwiftUI

struct NotifyLargeView: View {
    let model: NotifyModel
    /// iOS asks how tall the view is
    let height: (CGFloat) -> Void

    var body: some View {
        Group {
            if let note = model.note, let l = model.localizer { content(note, l) } else { Color.clear.frame(height: 1) }
        }
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height($0) }
        .frame(maxHeight: .infinity, alignment: .top)
        // a card, not a page: it grows with the text size, but not beyond what fits under a notification
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    @ViewBuilder
    private func content(_ note: PushNote, _ l: Localizer) -> some View {
        switch note.kind {
        case .ring: DoorPicture(image: model.picture, takenAt: model.takenAt, l: l)
        case .smoke, .gas, .leak, .alarm: DangerCard(note: note, l: l).padding(12)
        case .rain: RainCard(note: note, l: l).padding(12)
        case .waste, .person, .fault, .camera, .message, .test: Color.clear.frame(height: 1)
        }
    }
}

/// The door from edge to edge; while it renews itself, with a red dot and the time of the picture.
private struct DoorPicture: View {
    let image: UIImage?
    let takenAt: Date?
    let l: Localizer

    var body: some View {
        if let image {
            Image(uiImage: image).resizable().scaledToFit()
                .frame(maxWidth: .infinity)
                .accessibilityLabel(l.t("notify.ring.picture"))
                .overlay(alignment: .topLeading) {
                    if let takenAt {
                        HStack(spacing: 6) {
                            Circle().fill(.glas(.red)).frame(width: 8, height: 8)
                            Text(takenAt, format: Date.FormatStyle(locale: Locale(identifier: l.locale.rawValue)).hour().minute().second())
                                .font(.footnote.weight(.semibold)).monospacedDigit()
                                .contentTransition(.numericText())
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.black.opacity(0.45), in: Capsule())
                        .padding(12)
                        .transition(.opacity)
                    }
                }
                .animation(.smooth, value: takenAt == nil)
        } else {
            // the words above say that there is none
            Color.clear.frame(height: 1)
        }
    }
}

/// What and where, how long already, and which rooms are fine.
private struct DangerCard: View {
    let note: PushNote
    let l: Localizer
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var beats = false

    private var icon: String {
        switch note.kind {
        case .leak: "lucide.droplets"
        case .alarm: "lucide.shield-alert"
        case .gas: "lucide.wind"
        default: "lucide.flame"
        }
    }

    var body: some View {
        HStack(spacing: 14) {
            HPIcon(icon, size: 26, strokeWidth: 2).hpSymbolsFixed()
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(.glas(.red), in: Circle())
                .background {
                    // it goes on: the circle beats
                    Circle().fill(.glas(.red)).opacity(beats ? 0 : 0.35).scaleEffect(beats ? 1.45 : 1)
                }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(note.room ?? l.t("notify.danger.\(note.kind.rawValue)")).hpText(.title3).foregroundStyle(.glas(.label))
                TimelineView(.periodic(from: note.date, by: 1)) { context in
                    let since = PushWords.since(note, now: max(context.date, note.date), l)
                    Text(since).hpText(.subhead).foregroundStyle(.glas(.label2)).monospacedDigit()
                        .contentTransition(.numericText())
                }
                if let dry = PushWords.dry(note, l) { Text(dry).hpText(.subhead).foregroundStyle(.glas(.label2)) }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(.glas(.redSoft), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
        .onAppear {
            guard !calm else { return }
            withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { beats = true }
        }
    }
}

/// The next hours' rain as in the app, and the windows that are open.
private struct RainCard: View {
    let note: PushNote
    let l: Localizer
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var grown = false

    var body: some View {
        let bars = PushWords.rain(note, now: .now, l)
        VStack(spacing: 12) {
            if !bars.isEmpty {
                VStack(spacing: 6) {
                    HStack(alignment: .bottom, spacing: 8) {
                        ForEach(bars.indices, id: \.self) { i in
                            Capsule().fill(.glas(.blue))
                                .opacity(0.55 + 0.45 * bars[i].height)
                                .frame(height: grown ? max(3, 52 * bars[i].height) : 3)
                                .frame(maxWidth: .infinity)
                                .animation(calm ? nil : .spring(duration: 0.5, bounce: 0.2).delay(Double(i) * 0.025), value: grown)
                        }
                    }
                    .frame(height: 52, alignment: .bottom)
                    HStack(spacing: 0) {
                        // one label for three bars, at the first one's edge
                        ForEach(Array(stride(from: 0, to: bars.count, by: 3)), id: \.self) { i in
                            Text(bars[i].label ?? "").hpText(.caption1).foregroundStyle(.glas(.label2))
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .accessibilityHidden(true)
            }
            if let windows = note.windows, !windows.isEmpty {
                if !bars.isEmpty { Rectangle().fill(.glas(.sep)).frame(height: 0.5) }
                VStack(spacing: 6) {
                    ForEach(Array(windows.enumerated()), id: \.offset) { _, name in
                        HStack(spacing: 10) {
                            HPIcon("lucide.grid-2x2", size: 18, strokeWidth: 1.9).hpSymbolsFixed().foregroundStyle(.glas(.label)).accessibilityHidden(true)
                            Text(name).foregroundStyle(.glas(.label2))
                            Spacer(minLength: 8)
                            Text(l.t("notify.view.open")).fontWeight(.semibold).foregroundStyle(.glas(.label))
                        }
                        .hpText(.subhead)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .padding(16)
        .background(.glas(.fill), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .onAppear { grown = true }
    }
}
