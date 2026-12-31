import SwiftUI
import HAPulseKit
import HAPulseUI
import SentinelKit

/// The overview's "Security" (web `SecurityCard` in Glas, phone): a row per kind of device the home has, calm rows grey,
/// only a deviation in colour; "All sensors normal" below while nothing deviates. "Details" opens the security page
/// like the web; the web's rows open nothing, the app's open the window of their chip (alarm, locks, garage, doors).
struct SecurityCard: View {
    let card: SecurityOverview.Card
    let onDetails: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(WindowNav.self) private var nav
    @Environment(\.dynamicTypeSize) private var typeSize

    /// `cameras`: Sentinel's while it is set up, else nil and Home Assistant's count.
    @MainActor static func card(_ session: HomeSession, _ l: Localizer, cameras: [SentinelCamera]?) -> SecurityOverview.Card? {
        SecurityOverview.card(session.summary.sorted, l, session.stateTranslations,
                              sentinel: cameras.map { ($0.count, SentinelRooms.activeCount($0)) }) {
            session.settings.ownName($0.entityId) ?? $0.friendlyName
        }
    }

    static func window(_ kind: SecurityOverview.Kind) -> SummaryChips.Chip? {
        switch kind {
        case .locks: .locks
        case .garage: .garage
        case .windows, .doors: .doors
        case .alarm: .alarm
        case .motion, .cameras: nil
        }
    }

    var body: some View {
        let l = model.localizer
        VStack(alignment: .leading, spacing: 6) {
            HPCardHead(l.t("home.security.title"), icon: "lucide.shield", link: l.t("home.security.details"), action: onDetails)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("hp.security.details")
            HPListGroup(separatorInset: 56) {
                ForEach(card.rows) { row in
                    if let chip = Self.window(row.kind) {
                        Button { nav.show(chip, from: "security.\(row.kind.rawValue)") } label: { line(row, opens: true) }
                            .buttonStyle(.plain)
                            .hpPointer(.row)
                            .hpWindowSource("security.\(row.kind.rawValue)")
                            .accessibilityIdentifier("hp.security.\(row.kind.rawValue)")
                    } else {
                        line(row, opens: false)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("hp.security.\(row.kind.rawValue)")
                    }
                }
            }
            if card.allNormal {
                Text(l.t("home.security.allNormal")).hpText(.footnote).foregroundStyle(.glas(.label2))
                    .padding(.horizontal, 16)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.security")
    }

    private func line(_ row: SecurityOverview.Row, opens: Bool) -> some View {
        let ink: GlasColor? = switch row.tone {
        case .alarm: .redInk
        case .warn: .warnInk
        case .info: .blueInk
        case nil: nil
        }
        let label = Text(verbatim: row.label).hpText(.body).foregroundStyle(.glas(.label)).lineLimit(1)
        let value = Text(verbatim: row.value).hpText(.body, weight: row.tone == .alarm || row.tone == .warn ? .semibold : nil)
            .monospacedDigit()
            .foregroundStyle(.glas(ink ?? .label2)).lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
            .hpCounting(row.value)
        let stacked = VStack(alignment: .leading, spacing: 0) { label; value }
            .frame(maxWidth: .infinity, alignment: .leading)
        return HStack(spacing: 0) {
            HPIcon(row.icon, size: 22, strokeWidth: 1.75).hpSymbolFade(row.icon).foregroundStyle(.glas(ink ?? .label2))
                .hpSymbolFrame(width: 24, alignment: .leading)
                .padding(.trailing, 16)
                .accessibilityHidden(true)
            // the value stands under the label with the accessibility text sizes, and where both do not fit into one
            // line (a lock's own name beside "1 nicht erreichbar" in a narrow column on the iPad)
            if typeSize.isAccessibilitySize {
                stacked
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 0) { label; Spacer(minLength: 8); value }
                    stacked
                }
            }
            if opens {
                HPIcon("lucide.chevron-right", size: 16, strokeWidth: 2.25).foregroundStyle(.glas(.label3))
                    .padding(.leading, 8)
                    .accessibilityHidden(true)
            }
        }
        .hpStateFade(row.tone)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
        .hpFillsRow()
        .contentShape(Rectangle())
    }
}
