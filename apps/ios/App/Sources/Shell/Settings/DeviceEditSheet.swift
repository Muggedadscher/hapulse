import HAPulseKit
import HAPulseUI
import SwiftUI

/// The window "Gerät anpassen" (admins; web: the row in edit mode on `EntitiesPage`): the device's name in HAPulse,
/// whether it is a favourite of one's own and whether HAPulse shows it. The tile on top changes along; ✓ saves.
struct DeviceEditSheet: View {
    let id: String
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var name = ""
    @State private var favorite = false
    @State private var shown = true
    /// what it was when the window opened
    @State private var before: DeviceList.Item?
    @FocusState private var typing: Bool

    var body: some View {
        let l = model.localizer
        let entity = session.entities[id]
        let original = entity.map(DeviceList.original) ?? id
        FittedSheet(title: l.t("manage.device.title"), subtitle: session.deviceList(l).room(of: id)?.name ?? l.t("manage.devices.noRoom"),
                    id: "hp.manage.edit", held: changed,
                    confirm: .init(label: l.t("manage.save"), enabled: before != nil && session.canEditLayout) { save() }) {
            tile(original, l)
                .padding(.top, 4)
                .padding(.bottom, 18)
            HPListGroup {
                field(original, l)
                Toggle(l.t("manage.device.favorite"), isOn: $favorite).modifier(SwitchRow())
                    .accessibilityIdentifier("hp.manage.edit.favorite")
                Toggle(l.t("manage.device.show"), isOn: $shown).modifier(SwitchRow())
                    .accessibilityIdentifier("hp.manage.edit.show")
            }
            GroupFoot(l.t("manage.device.foot", ["name": .text(original), "id": .text(id)])).padding(.top, 8)
        }
        .onAppear { fill(l) }
        .onChange(of: entity == nil) { _, gone in
            if gone { dismiss() } // removed in Home Assistant
        }
    }

    private func fill(_ l: Localizer) {
        guard before == nil, let item = session.deviceList(l).item(id) else { return }
        name = item.name
        favorite = item.favorite
        shown = !item.hidden
        before = item
    }

    private var changed: Bool {
        guard let before else { return false }
        return name != before.name || favorite != before.favorite || shown == before.hidden
    }

    /// The device's tile as it will look, not to be used.
    private func tile(_ original: String, _ l: Localizer) -> some View {
        let device = session.device(id), typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return HPDeviceTile(icon: device?.icon ?? "lucide.box", name: typed.isEmpty ? original : typed,
                            state: device?.stateText(l, session) ?? "", isOn: device?.isOn ?? false, tone: device?.tone ?? .neutral,
                            toggleLabel: "", openLabel: typed.isEmpty ? original : typed, onToggle: nil) {}
            .allowsHitTesting(false)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: typeSize.isAccessibilitySize ? 300 : 190)
            .hpShadow(.tileLift)
            .opacity(shown ? 1 : 0.42)
            .hpAnimation(HPMotion.snappy, value: shown)
            .overlay(alignment: .topTrailing) {
                if favorite {
                    StarMark(size: 15).padding(9)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .hpAnimation(HPMotion.bouncy, value: favorite)
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
    }

    private func field(_ original: String, _ l: Localizer) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        return HStack(spacing: 0) {
            layout {
                Text(l.t("manage.device.name")).foregroundStyle(.glas(.label2)).frame(minWidth: 62, alignment: .leading).accessibilityHidden(true)
                TextField(l.t("manage.device.name"), text: $name, prompt: Text(original))
                    .foregroundStyle(.glas(.label))
                    .submitLabel(.done)
                    .focused($typing)
                    .accessibilityIdentifier("hp.manage.edit.name")
            }
            .hpText(.body)
            .padding(.vertical, 8)
            if !name.isEmpty {
                ClearButton(label: l.t("manage.device.clear")) {
                    name = ""
                    typing = true
                }
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, name.isEmpty ? 16 : 4)
        .frame(minHeight: 52)
    }

    private func save() {
        guard let before else { return }
        typing = false
        // under its own name it stays without one of its own
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let original = session.entities[id].map(DeviceList.original)
        var done = true
        if name != before.name { done = session.rename(id, typed == original ? "" : typed) && done }
        if shown == before.hidden { done = session.setHidden([id], !shown) && done }
        if favorite != session.settings.favorites.contains(id), favorite != before.favorite { session.toggleFavorite(id) }
        session.feel(done ? .success : .failure)
        if done { dismiss() }
    }
}

/// A switch as a row of a group.
private struct SwitchRow: ViewModifier {
    func body(content: Content) -> some View {
        content.toggleStyle(HPSwitchStyle()).hpText(.body).foregroundStyle(.glas(.label))
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .frame(minHeight: 52)
    }
}
