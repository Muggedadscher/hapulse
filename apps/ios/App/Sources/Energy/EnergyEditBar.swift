import SwiftUI
import HAPulseKit
import HAPulseUI

/// The bar above each card in the energy page's edit mode (web Glas `SizeBar`): S / M / L, move, hide, hide on
/// phones. Like the web, the phone shows no size (one column, a width has no effect there); where the web drags the
/// cards on a phone, the app moves them with up and down. The "⋯" window of the web (columns 1–4, height cap) is not
/// built: an own size shows no preset here.
struct EnergyEditBar: View {
    let id: String
    let name: String
    let size: EnergyLayout.Size
    let first: Bool
    let last: Bool
    let hidden: Bool
    let mobileHidden: Bool
    let onPreset: (EnergyLayout.Preset) -> Void
    let onMove: (Int) -> Void
    let onToggleHidden: () -> Void
    let onToggleMobileHidden: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let l = model.localizer
        let compact = sizeClass == .compact
        let key = EnergyEditBar.textKey(id)
        HStack(spacing: 6) {
            if !compact {
                let preset = Binding<EnergyLayout.Preset?>(get: { EnergyLayout.preset(of: size) }, set: { if let p = $0 { onPreset(p) } })
                HPSegment(EnergyLayout.Preset.allCases.map { HPSegmentOption(Optional($0), title: $0.rawValue, accessibilityLabel: l.t("glas.edit.size\($0.rawValue)")) },
                          selection: preset, label: l.t("glas.edit.size"))
                    .frame(maxWidth: 150)
                    .accessibilityIdentifier("hp.energyPage.edit.size.\(id)")
            }
            Spacer(minLength: 0)
            button(compact ? "lucide.chevron-up" : "lucide.chevron-left",
                   label: compact ? l.t("settings.rooms.moveUpAria", ["name": .text(name)]) : l.t("editBadge.moveLeftTitle"),
                   id: "back", disabled: first) { onMove(-1) }
            button(compact ? "lucide.chevron-down" : "lucide.chevron-right",
                   label: compact ? l.t("settings.rooms.moveDownAria", ["name": .text(name)]) : l.t("editBadge.moveRightTitle"),
                   id: "forward", disabled: last) { onMove(1) }
            button(hidden ? "lucide.eye-off" : "lucide.eye", label: l.t("energy.section.hide.\(key)"), id: "hide", pressed: hidden, action: onToggleHidden)
            button("lucide.smartphone", label: l.t("energy.section.hideMobile.\(key)"), id: "mobile", pressed: mobileHidden, action: onToggleMobileHidden)
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name)
        .accessibilityIdentifier("hp.energyPage.edit.\(id)")
    }

    /// A round glass button of the bar; `pressed` (hidden) draws it inverted and reads as selected (web `aria-pressed`).
    private func button(_ icon: String, label: String, id: String, disabled: Bool = false, pressed: Bool = false,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HPIcon(icon, size: 17, strokeWidth: 2)
                .foregroundStyle(pressed ? AnyShapeStyle(.glas(.bg)) : AnyShapeStyle(.glas(.label)))
                .frame(width: 36, height: 36)
                .background(pressed ? AnyShapeStyle(.glas(.label)) : AnyShapeStyle(.glas(.fill)), in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(HPPressButtonStyle(scale: 0.9, pointer: .circle))
        .disabled(disabled)
        .opacity(disabled ? 0.35 : 1)
        .accessibilityLabel(label)
        .accessibilityAddTraits(pressed ? .isSelected : [])
        .accessibilityIdentifier("hp.energyPage.edit.\(self.id).\(id)")
    }

    /// The id in the web's texts: the card "usage" is "consumption" there (web `SECTION_TOGGLE_KEYS`).
    static func textKey(_ id: String) -> String { id == "usage" ? "consumption" : id }

    /// The card's name (web `SECTION_NAME_KEYS`).
    static func nameKey(_ id: String) -> String {
        switch id {
        case "hero": "nav.overview"
        case "usage": "energy.usage.title"
        default: "energy.\(id).title"
        }
    }
}
