import SwiftUI
import HAPulseKit
import HAPulseUI

/// What the overview showed the last time, on this device only: whom it greets, which stands there at once while the home is
/// still on its way, how many cameras there are and whether they saw something, for their place until Sentinel answers, the
/// energy card's comparison with yesterday, for the lines it needs, and in how many columns the cards stood. Forgotten with
/// the sign-out.
enum LastOverview {
    static let nameKey = "hp.start.name"
    static let camerasKey = "hp.start.cameras"
    private static let noEventsKey = "hp.start.noEvents"
    /// whole percent, or `none`: there was nothing to compare with
    static let changeKey = "hp.start.change"
    private static let none = "none"
    /// The pool page had its runtime chart, so it keeps its place while the days load. In the winter there is none.
    private static let poolChartKey = "hp.start.poolChart"
    private static let doorCameraKey = "hp.start.doorCamera"
    /// by how many columns fit (upright, landscape): how many there were
    private static let columnsKey = "hp.start.columns"
    /// the main room's name, until 12/2026
    private static let roomKey = "hp.start.room"

    static var name: String? { UserDefaults.standard.string(forKey: nameKey) }
    static var cameras: Int { max(1, UserDefaults.standard.integer(forKey: camerasKey)) }

    static var change: Int? {
        let kept = UserDefaults.standard.string(forKey: changeKey)
        return kept == none ? nil : kept.flatMap { Int($0) } ?? EnergyStore.usualChange
    }

    static func keep(name: String?) {
        UserDefaults.standard.set(name, forKey: nameKey)
        UserDefaults.standard.removeObject(forKey: roomKey)
    }

    static var poolChart: Bool { UserDefaults.standard.bool(forKey: poolChartKey) }
    static func keep(poolChart: Bool) { UserDefaults.standard.set(poolChart, forKey: poolChartKey) }

    /// The front door's page had a picture.
    static var doorCamera: Bool { UserDefaults.standard.bool(forKey: doorCameraKey) }
    static func keep(doorCamera: Bool) { UserDefaults.standard.set(doorCamera, forKey: doorCameraKey) }

    static var events: Bool { !UserDefaults.standard.bool(forKey: noEventsKey) }
    static func keep(events: Bool) { UserDefaults.standard.set(!events, forKey: noEventsKey) }

    static func keep(cameras: Int) { UserDefaults.standard.set(cameras, forKey: camerasKey) }

    static func keep(change: Int?) { UserDefaults.standard.set(change.map { String($0) } ?? none, forKey: changeKey) }

    static func columns(of most: Int) -> Int {
        (UserDefaults.standard.dictionary(forKey: columnsKey)?["\(most)"] as? Int).map { min(max(1, $0), most) } ?? most
    }

    static func keep(columns: Int, of most: Int) {
        var kept = UserDefaults.standard.dictionary(forKey: columnsKey) ?? [:]
        kept["\(most)"] = columns
        UserDefaults.standard.set(kept, forKey: columnsKey)
    }

    @MainActor static func forget() {
        PageMemory.forget()
        keep(name: nil)
        UserDefaults.standard.removeObject(forKey: camerasKey)
        UserDefaults.standard.removeObject(forKey: noEventsKey)
        UserDefaults.standard.removeObject(forKey: changeKey)
        UserDefaults.standard.removeObject(forKey: columnsKey)
        UserDefaults.standard.removeObject(forKey: poolChartKey)
        UserDefaults.standard.removeObject(forKey: doorCameraKey)
    }
}

/// The overview while the home is on its way: the shape of the page in grey where the weather, the chips and the cards
/// come (the greeting above is the real one); as the page looked the last time once that is known (`KeptPage`). A light runs through it (`HPGrey`).
struct OverviewPlaceholder: View {
    /// As many as the cards stood in the last time.
    let columns: Int
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // the weather stands that much closer to the greeting than this
        KeptPage(above: 22) {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 14) {
                    GreyLine(158, 15)
                    chips
                }
                OverviewGrid(singleColumn: typeSize.isAccessibilitySize, maxColumns: columns, spans: [1, 1, 1]) {
                    section { rows }
                    section { rows }
                    section { rows }
                }
            }
        } own: {}
        .waits(model.localizer.t("onboarding.connecting"))
        .accessibilityIdentifier("hp.home.start")
    }

    private var chips: some View {
        // wider than the page like the real row, which scrolls
        Color.clear.frame(height: 56).frame(maxWidth: .infinity).overlay(alignment: .leading) {
            HStack(spacing: 10) {
                // enough for the widest iPad
                ForEach(0..<9, id: \.self) { i in
                    let title: CGFloat = [53, 40, 58, 46][i % 4]
                    HStack(spacing: 10) {
                        HPGrey(Circle()).hpSymbolFrame(40)
                        VStack(alignment: .leading, spacing: 9) {
                            GreyLine(title, 9)
                            GreyLine(title - 17, 9)
                        }
                    }
                    .padding(.leading, 8)
                    .frame(width: title + 86, height: 56, alignment: .leading)
                    .background(.glas(.card), in: Capsule())
                }
            }
            .fixedSize()
        }
    }

    private func section(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            GreyHead()
            content()
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.glas(.card), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(0..<3, id: \.self) { i in
                HStack(spacing: 12) {
                    HPGrey(Circle()).hpSymbolFrame(34)
                    GreyLine([150, 118, 136][i], 12)
                    Spacer(minLength: 12)
                    GreyLine(44, 12)
                }
            }
        }
    }
}
