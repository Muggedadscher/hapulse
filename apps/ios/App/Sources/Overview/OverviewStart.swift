import SwiftUI
import HAPulseKit
import HAPulseUI

/// What the overview showed the last time, on this device only: whom it greets, which stands there at once while the home is
/// still on its way, how many cameras there are, for their place until Sentinel answers, the energy card's comparison with
/// yesterday, for the lines it needs, and in how many columns the cards stood. Forgotten with the sign-out.
enum LastOverview {
    static let nameKey = "hp.start.name"
    static let camerasKey = "hp.start.cameras"
    /// whole percent, or `none`: there was nothing to compare with
    static let changeKey = "hp.start.change"
    private static let none = "none"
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

    static func forget() {
        keep(name: nil)
        UserDefaults.standard.removeObject(forKey: camerasKey)
        UserDefaults.standard.removeObject(forKey: changeKey)
        UserDefaults.standard.removeObject(forKey: columnsKey)
    }
}

/// The overview while the home is on its way: the shape of the page in grey where the weather, the chips and the cards
/// come (the greeting above is the real one). It breathes a little, with reduced motion it stands still.
struct OverviewPlaceholder: View {
    /// As many as the cards stood in the last time.
    let columns: Int
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hpScene) private var hpScene

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 14) {
                bar(158, 15)
                chips
            }
            OverviewGrid(singleColumn: typeSize.isAccessibilitySize, maxColumns: columns, spans: [1, 1, 1]) {
                section { rows }
                section { rows }
                section { rows }
            }
        }
        .modifier(Breathing(on: !reduceMotion && !hpScene))
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.localizer.t("onboarding.connecting"))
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
                        Circle().fill(.glas(.fill)).hpSymbolFrame(40)
                        VStack(alignment: .leading, spacing: 9) {
                            bar(title, 9)
                            bar(title - 17, 9)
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
            bar(120, 18).padding(.leading, 4).frame(minHeight: 44)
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
                    Circle().fill(.glas(.fill)).hpSymbolFrame(34)
                    bar([150, 118, 136][i], 12)
                    Spacer(minLength: 12)
                    bar(44, 12)
                }
            }
        }
    }

    private func bar(_ width: CGFloat?, _ height: CGFloat) -> some View {
        Capsule().fill(.glas(.fill)).frame(width: width, height: height)
    }

    private struct Breathing: ViewModifier {
        let on: Bool

        func body(content: Content) -> some View {
            if on {
                content.phaseAnimator([1, 0.55]) { view, opacity in view.opacity(opacity) } animation: { _ in .easeInOut(duration: 0.9) }
            } else {
                content
            }
        }
    }
}
