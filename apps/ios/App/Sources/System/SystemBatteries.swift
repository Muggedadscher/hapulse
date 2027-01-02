import SwiftUI
import HAPulseKit
import HAPulseUI

extension SystemPage.Battery.Level {
    var tone: HPTone {
        switch self {
        case .ok: .green
        case .medium: .yellow
        case .low: .orange
        case .critical: .red
        }
    }
}

/// The lowest batteries (web `BatteriesCard`), then how many do not report; the title leads to all of them.
struct BatteriesCard: View {
    let batteries: [SystemPage.Battery]
    let limit: Int
    let home: SystemHome
    let trends: BatteryTrendStore
    let onOpen: () -> Void
    /// The fewest rows it usually has, where the card ends on a line with others (`SystemPage.fewest`).
    static let least = 4
    @Environment(AppModel.self) private var model

    var body: some View {
        let l = model.localizer
        let known = batteries.filter { $0.charge != nil }
        let silent = batteries.count - known.count
        VStack(alignment: .leading, spacing: 6) {
            HPCardHead(l.t("system.batteries.title"), icon: "lucide.battery-medium", action: onOpen)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("hp.system.batteries.head")
            HPRowsThatFit(least: min(SystemPage.fewest, known.count), most: min(limit, known.count)) { n in
                BatteryGroup(batteries: Array(known.prefix(n)), home: home, trends: trends) {
                    if silent > 0 {
                        Button(action: onOpen) {
                            HPListRow(l.t("system.batteries.silentCount", ["count": .number(Double(silent))]), minHeight: 50) { RowChevron() }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .hpPointer(.row)
                        .accessibilityIdentifier("hp.system.batteries.silent")
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.system.batteries")
    }
}

/// All batteries: the weak ones, those that do not report, the rest.
struct BatteriesPage: View {
    let trends: BatteryTrendStore
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @State private var home = SystemHome()
    @State private var allSilent = false

    var body: some View {
        let l = model.localizer
        let all = session.batteries(l)
        let silent = all.filter { $0.charge == nil }
        // three stand for the rest, unless that would hide a single one
        let folded = !allSilent && silent.count > 4
        PageScroll(readableWidth: 700) {
            section("low", all.filter(\.isLow), l)
            section("silent", folded ? Array(silent.prefix(3)) : silent, count: silent.count, l) {
                if folded {
                    MoreRow(text: l.t("system.batteries.more", ["count": .number(Double(silent.count - 3))]), id: "hp.system.batteries.more") {
                        allSilent = true
                    }
                }
            }
            section("fine", all.filter { $0.charge != nil && !$0.isLow }, l)
        }
        .systemHome($home)
        .hpAnimation(HPMotion.smooth, value: allSilent)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.system.batteriesPage")
        .hpRefreshable()
    }

    private func section(_ key: String, _ batteries: [SystemPage.Battery], _ l: Localizer) -> some View {
        section(key, batteries, count: batteries.count, l) { EmptyView() }
    }

    @ViewBuilder
    private func section(_ key: String, _ batteries: [SystemPage.Battery], count: Int, _ l: Localizer,
                         @ViewBuilder last: () -> some View) -> some View {
        if !batteries.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                DevicesHead(title: l.t("system.batteries.\(key)"), count: count, l: l)
                BatteryGroup(batteries: batteries, home: home, trends: trends, last: last)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hp.system.batteries.\(key)")
        }
    }
}

/// "5 weitere anzeigen", the last row of a list that shows its first ones.
struct MoreRow: View {
    let text: String
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(verbatim: text).hpText(.body).foregroundStyle(.accentPart(.accentInk))
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hpPointer(.row)
        .accessibilityIdentifier(id)
    }
}

/// A list group on a page (`HPListGroup` on `card`) whose rows have a symbol in front and whose last row has none: the hairline starts at the
/// rows' names, above the last row at the edge. `last` can be nothing.
struct SystemListGroup<Rows: View, Last: View>: View {
    let inset: CGFloat
    let rows: Rows
    let last: Last
    @Environment(\.hpLevel) private var level

    init(inset: CGFloat = 60, @ViewBuilder rows: () -> Rows, @ViewBuilder last: () -> Last) {
        self.inset = inset
        self.rows = rows()
        self.last = last()
    }

    var body: some View {
        (level ? AnyLayout(HPSpreadRows()) : AnyLayout(VStackLayout(spacing: 0))) {
            Group(subviews: rows) { rows in
                ForEach(rows) { row in row.hpFillsRow().overlay(alignment: .top) { if row.id != rows.first?.id { line(inset) } } }
                Group(subviews: last) { last in
                    ForEach(last) { row in row.hpFillsRow().overlay(alignment: .top) { if !rows.isEmpty { line(16) } } }
                }
            }
        }
        .background(.glas(.card), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func line(_ inset: CGFloat) -> some View {
        HPSeparator(leading: inset)
    }
}

private struct BatteryGroup<Last: View>: View {
    let batteries: [SystemPage.Battery]
    let home: SystemHome
    let trends: BatteryTrendStore
    let last: Last

    init(batteries: [SystemPage.Battery], home: SystemHome, trends: BatteryTrendStore, @ViewBuilder last: () -> Last) {
        self.batteries = batteries
        self.home = home
        self.trends = trends
        self.last = last()
    }

    var body: some View {
        SystemListGroup(inset: 64) {
            ForEach(Array(batteries.enumerated()), id: \.element.id) { i, b in
                BatteryRow(battery: b, icon: home.icon(b.deviceId, else: "battery"), drop: trends.drop(b.id), index: i)
            }
        } last: {
            last
        }
    }
}

/// A battery: its charge as a ring around the device's symbol, the name with an unusual drop or the room, the percentage.
private struct BatteryRow: View {
    let battery: SystemPage.Battery
    let icon: String
    let drop: BatteryTrend.Drop?
    /// its place in the list: the rings fill one after the other
    let index: Int
    @Environment(AppModel.self) private var model
    @Environment(WindowNav.self) private var nav
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var drawn = false

    var body: some View {
        let l = model.localizer
        let source = "battery.\(battery.id)"
        let selected = !nav.compact && nav.batteryWindow == battery.id
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 8))
        Button { nav.showBattery(battery.id, from: source) } label: {
            HStack(spacing: 12) {
                HPRing(fraction: drawn ? Double(battery.percent ?? 0) / 100 : 0, tone: battery.level?.tone ?? .green, size: 36, lineWidth: 3,
                       delay: Double(min(index, 12)) * 0.06) {
                    HPIcon(battery.charge == nil ? "lucide.cloud-off" : icon, size: 16, strokeWidth: 2).foregroundStyle(.glas(.label2))
                }
                .accessibilityHidden(true)
                layout {
                    VStack(alignment: .leading, spacing: 0) {
                        HPWordText(battery.name, style: .body, lineLimit: 4, smallest: typeSize.isAccessibilitySize ? 0.5 : 0.8).foregroundStyle(.glas(.label))
                        if let drop {
                            Text(verbatim: drop.text(l)).hpText(.footnote).foregroundStyle(.glas(.orangeInk))
                                // with large text on a second line instead of cut off
                                .fixedSize(horizontal: false, vertical: true)
                        } else if let room = battery.room {
                            Text(verbatim: room).hpText(.footnote).foregroundStyle(.glas(.label2))
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    percent(l)
                }
                RowChevron()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
            .frame(minHeight: 56)
            .background { if selected { Rectangle().fill(.accentPart(.accentSoft)) } }
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
        .hpPointer(.row)
        .hpZoomSource(source)
        .onAppear { drawn = true }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("hp.system.battery.\(battery.id)")
    }

    /// Red and orange where it is time to change the battery, else grey like every value.
    private func percent(_ l: Localizer) -> some View {
        let text = battery.text(l)
        let p = battery.percent ?? 100
        return Text(verbatim: text).hpText(.body, weight: p <= 20 ? .semibold : nil).monospacedDigit()
            .foregroundStyle(.glas(p <= 10 ? .redInk : p <= 20 ? .orangeInk : .label2))
            .hpCounting(text)
            .accessibilityLabel(battery.charge == nil ? l.t("system.batteries.silent") : text)
    }
}
