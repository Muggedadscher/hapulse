import SwiftUI
import HAPulseKit
import HAPulseUI

/// What the overview showed the last time, on this device only: whom it greets and the main room's name, so both stand
/// there at once while the home is still on its way. Forgotten with the sign-out.
enum LastOverview {
    static let nameKey = "hp.start.name"
    static let roomKey = "hp.start.room"

    static var name: String? { UserDefaults.standard.string(forKey: nameKey) }
    static var room: String? { UserDefaults.standard.string(forKey: roomKey) }

    static func keep(name: String?, room: String?) {
        UserDefaults.standard.set(name, forKey: nameKey)
        UserDefaults.standard.set(room, forKey: roomKey)
    }

    static func forget() { keep(name: nil, room: nil) }
}

/// The overview while the home is on its way: the shape of the page in grey where the weather, the chips and the cards
/// come (the greeting above is the real one). It breathes a little, with reduced motion it stands still.
struct OverviewPlaceholder: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hpScene) private var hpScene

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 14) {
                bar(158, 15)
                chips
            }
            // the main room as wide as it will be, so the page does not jump
            OverviewGrid(singleColumn: typeSize.isAccessibilitySize, spans: [hero, 1, 1]) {
                section(LastOverview.room) { mainRoom }
                section(nil) { rows }
                section(nil) { rows }
            }
        }
        .modifier(Breathing(on: !reduceMotion && !hpScene))
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.localizer.t("onboarding.connecting"))
        .accessibilityIdentifier("hp.home.start")
    }

    private var hero: Int { HomeGrid.span("hero", stored: session.settings.customization["homeSectionSpans"]) }

    private var chips: some View {
        // wider than the page like the real row, which scrolls
        Color.clear.frame(height: 56).frame(maxWidth: .infinity).overlay(alignment: .leading) {
            HStack(spacing: 10) {
                // enough for the widest iPad
                ForEach(0..<9, id: \.self) { i in
                    let title: CGFloat = [53, 40, 58, 46][i % 4]
                    HStack(spacing: 10) {
                        Circle().fill(.glas(.fill)).frame(width: 40, height: 40)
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

    private func section(_ title: String?, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if let title {
                    HPRoomHead(name: title, icon: "lucide.house", status: nil, climate: nil, tone: nil, label: title) {}
                        .environment(\.hpPlainHeads, true)
                } else {
                    bar(120, 18).padding(.leading, 4).frame(minHeight: 44)
                }
            }
            content()
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.glas(.card), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
    }

    private var mainRoom: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 6) {
                bar(nil, 12).frame(maxWidth: 142)
                Spacer(minLength: 20)
                bar(82, 32)
                bar(80, 32)
            }
            HStack(spacing: 8) {
                bar(nil, 44)
                bar(nil, 44)
                Circle().fill(.glas(.fill)).frame(width: 44, height: 44).padding(.leading, 12)
            }
        }
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(0..<3, id: \.self) { i in
                HStack(spacing: 12) {
                    Circle().fill(.glas(.fill)).frame(width: 34, height: 34)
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
