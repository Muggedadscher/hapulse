import SwiftUI
import HAPulseKit
import HAPulseUI

/// The overview's "Waste collection" (web `WasteCard` in Glas, `.g-waste`): one list, a row per bin with its colour
/// dot, the next pickup first and stressed; a tap opens the bin window with its next dates. The page shows the section
/// only while there is a bin (`hasWaste`). The iPad variant of the web (desktop: "Next up" above the first row, the
/// date at the end) is not ported; the app shows the phone rows everywhere.
struct WasteCard: View {
    let bins: [Waste.Bin]
    /// Opens a bin's window; the page keeps it, so it outlives the card.
    let onOpen: (OpenBin) -> Void
    /// The title: the window with all bins.
    let onAll: () -> Void
    @Environment(AppModel.self) private var model

    /// `detectWasteBins` over the visible entities, as the web passes the hidden list.
    @MainActor static func bins(_ session: HomeSession, _ l: Localizer, now: Date) -> [Waste.Bin] {
        Waste.bins(session.summary.sorted, now: now, locale: Locale(identifier: l.locale.rawValue))
    }

    static func dot(_ tone: Waste.Tone) -> GlasColor {
        switch tone {
        case .info: .binPaper
        case .warning: .binYellow
        case .positive: .binBio
        case .danger: .red
        case .neutral: .binRest
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HPCardHead(model.localizer.t("waste.title"), icon: "lucide.trash-2", action: onAll)
                .hpZoomSource(Self.allSource)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("hp.waste.head")
            HPRowsThatFit(least: min(Self.least, bins.count), most: bins.count) { n in
                WasteRows(bins: Array(bins.prefix(n)), place: "waste", onOpen: onOpen)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.waste")
    }

    /// The fewest bins, where the card ends on a line with others (`HPRowsThatFit`); its title opens them all.
    static let least = 3
    static let allSource = "waste.all"
}

/// The bins with their next date, the next one first and bolder; on the card and in the window with all of them.
struct WasteRows: View {
    let bins: [Waste.Bin]
    /// where the row stands: a bin's window grows out of it
    let place: String
    let onOpen: (OpenBin) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let l = model.localizer
        let locale = Locale(identifier: l.locale.rawValue)
        HPListGroup(separatorInset: 56) {
            ForEach(Array(bins.enumerated()), id: \.element.id) { index, bin in
                let first = index == 0
                let source = "\(place).\(bin.entityId)"
                let date = bin.nextDate.map { HintsCard.wasteDate($0, locale: locale) }
                let countdown = Waste.countdown(bin.daysTo, l)
                Button {
                    onOpen(OpenBin(bin: bin, source: source))
                } label: {
                    HStack(spacing: 0) {
                        Circle()
                            .fill(.glas(WasteCard.dot(Waste.tone(name: bin.name, icon: bin.icon))))
                            .frame(width: 14, height: 14)
                            .overlay(Circle().strokeBorder(.glas(.sep), lineWidth: 0.5))
                            .padding(.leading, 21)
                            .padding(.trailing, 21)
                        // with the accessibility text sizes the countdown stands under the name
                        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 8))
                        HStack(spacing: 8) {
                            layout {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(verbatim: bin.name).hpText(.body, weight: first ? .semibold : nil)
                                        .foregroundStyle(.glas(.label)).lineLimit(1)
                                        .minimumScaleFactor(0.72) // a narrow column on the iPad
                                    if let date {
                                        Text(verbatim: date).hpText(.subhead).monospacedDigit()
                                            .foregroundStyle(.glas(.label2)).lineLimit(1)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                if let countdown {
                                    Text(verbatim: countdown).hpText(.body, weight: first ? .semibold : nil)
                                        .foregroundStyle(.glas(first ? .label : .label2)).lineLimit(1)
                                        .layoutPriority(1) // web `.g-waste__when`: flex none, the name shrinks
                                }
                            }
                            HPIcon("lucide.chevron-right", size: 16, strokeWidth: 2.25).foregroundStyle(.glas(.label3))
                        }
                        .padding(.vertical, 8)
                        .padding(.trailing, 12)
                    }
                    .frame(minHeight: 60)
                    .hpFillsRow()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hpPointer(.row)
                .hpZoomSource(source)
                .accessibilityIdentifier("hp.\(source)")
            }
        }
    }
}

/// All bins with their next date (Jannick, 30.12.2026: "Müll sollte man dann aber irgendwo alle sehen können"): the card shows as
/// many as fit, its title opens this. A bin opens its dates on top.
struct WasteAllSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @State private var open: OpenBin?

    var body: some View {
        FittedSheet(title: model.localizer.t("waste.title"), id: "hp.wasteAll") {
            TimelineView(.everyMinute) { context in
                WasteRows(bins: WasteCard.bins(session, model.localizer, now: max(context.date, Date.now)), place: "wasteAll") { open = $0 }
            }
        }
        .sheet(item: $open) { open in
            WasteBinSheet(bin: open.bin) { self.open = nil }
                .hpZoomTarget(open.source)
        }
    }
}

/// The bin whose window is open and the row or hint it grew out of.
struct OpenBin: Identifiable {
    let bin: Waste.Bin
    let source: String
    var id: String { source }
}

/// A bin's next dates (web `WasteBinModal` in Glas): the countdown big (warn ink today/tomorrow) with the date, then
/// "Upcoming" as a list of 48 rows; a date's own type only when it differs from the bin ("(verlegt)", warn ink).
struct WasteBinSheet: View {
    let bin: Waste.Bin
    let onClose: () -> Void
    @Environment(AppModel.self) private var model
    /// the content's height: the sheet opens just as high as its dates need (iOS fits short sheets to them), not at half
    @State private var contentHeight: CGFloat = 0
    @State private var detent: PresentationDetent = .medium

    static func headerIcon(_ icon: String?) -> String {
        if let icon, icon.hasPrefix("mdi:") {
            let name = ChipWindows.appIcon(mdi: icon)
            if IconLibrary.icon(name) != nil { return name }
        }
        return "lucide.trash-2"
    }

    static func tone(_ t: Waste.Tone) -> HPTone? {
        switch t {
        case .info: .blue
        case .warning: .yellow
        case .positive: .green
        case .danger: .red
        case .neutral: nil
        }
    }

    var body: some View {
        let l = model.localizer
        let locale = Locale(identifier: l.locale.rawValue)
        ScrollView {
            VStack(spacing: 0) {
                HPDetailHeader(icon: Self.headerIcon(bin.icon), title: bin.name, subtitle: nil,
                               tone: Self.tone(Waste.tone(name: bin.name, icon: bin.icon)),
                               closeLabel: l.t("common.close"), onClose: onClose)
                VStack(alignment: .leading, spacing: 0) {
                    if let countdown = Waste.countdown(bin.daysTo, l) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(verbatim: countdown).hpText(.title1)
                                .foregroundStyle(.glas(Waste.isSoon(bin.daysTo) ? .warnInk : .label))
                            if let next = bin.nextDate {
                                Text(verbatim: HintsCard.wasteDate(next, locale: locale)).hpText(.subhead)
                                    .foregroundStyle(.glas(.label2))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(.glas(.group), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .accessibilityElement(children: .combine)
                    }
                    Text(l.t("waste.upcoming")).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label2))
                        .padding(.horizontal, 4)
                        .padding(.top, 20)
                        .padding(.bottom, 8)
                        .accessibilityAddTraits(.isHeader)
                    if bin.upcoming.isEmpty {
                        Text(l.t("waste.noUpcoming")).hpText(.subhead).foregroundStyle(.glas(.label2))
                            .padding(.horizontal, 4)
                    } else {
                        HPListGroup(separatorInset: 43) {
                            ForEach(Array(bin.upcoming.enumerated()), id: \.offset) { _, c in
                                HStack(spacing: 12) {
                                    HPIcon("lucide.calendar-clock", size: 15, strokeWidth: 1.75).foregroundStyle(.glas(.label2))
                                    Text(verbatim: HintsCard.wasteDate(c.date, locale: locale)).hpText(.body)
                                        .foregroundStyle(.glas(.label))
                                    if let type = Waste.shownType(c, binName: bin.name) {
                                        Text(verbatim: type).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.warnInk)).lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 16)
                                .frame(minHeight: 48)
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                guard height > 0, abs(height - contentHeight) > 1 else { return }
                let follow = contentHeight == 0 || detent == .height(contentHeight)
                contentHeight = height
                if follow { detent = .height(height) }
            }
        }
        .background(.glas(.sheetSolid))
        .presentationDetents(contentHeight > 0 ? [.height(contentHeight), .large] : [.medium, .large], selection: $detent)
        .hpSheetSurface()
    }
}
