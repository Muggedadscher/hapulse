import SwiftUI
import HAPulseKit
import HAPulseUI

/// A question in a half sheet: what happens, "Abbrechen" and the action in red beside each other, and what iOS asks
/// next (Face ID). As high as its words.
struct QuestionSheet: View {
    let title: String
    let question: String
    let confirm: String
    /// Face ID (or the code) comes after it: say so
    var asksOwner = false
    let onConfirm: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var height: CGFloat = 0
    /// one answer per question: a second tap while the sheet closes does nothing
    @State private var answered = false
    /// read once: every read asks the system
    @State private var method: DeviceOwner.Method?

    var body: some View {
        let l = model.localizer
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Text(question).hpText(.headline).foregroundStyle(.glas(.label))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                    let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
                    layout {
                        button(l.t("security.locks.cancel"), ink: AnyShapeStyle(.glas(.label)), fill: AnyShapeStyle(.glas(.fill)), "cancel") { dismiss() }
                        button(confirm, ink: HPTone.red.glyph, fill: HPTone.red.fill, "confirm") {
                            guard !answered else { return }
                            answered = true
                            dismiss()
                            onConfirm()
                        }
                    }
                    if asksOwner, let method {
                        HStack(spacing: 6) {
                            HPIcon(method == .code ? "lucide.lock" : method == .touchID ? "lucide.fingerprint-pattern" : "lucide.scan-face", size: 16)
                            Text(method == .code ? l.t("door.thenCode")
                                : l.t("door.thenBiometry", ["method": .text(method == .touchID ? "Touch ID" : "Face ID")]))
                                .hpText(.footnote)
                        }
                        .foregroundStyle(.glas(.label2))
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 20)
            }
            .scrollBounceBehavior(.basedOnSize)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height + $0.contentInsets.top } action: { _, new in
                if new > 0, abs(new - height) > 1 { height = new }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .background(.glas(.sheetSolid))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                        .tint(.primary)
                        .accessibilityLabel(l.t("common.close"))
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hp.question")
        }
        .onAppear { method = DeviceOwner.method }
        .presentationDetents(height > 0 ? [.height(height)] : [.height(280)])
        .presentationDragIndicator(.visible)
        .hpSheetSurface()
    }

    private func button(_ title: String, ink: AnyShapeStyle, fill: AnyShapeStyle, _ id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).hpText(.headline)
                .foregroundStyle(ink)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(fill, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(HPPressButtonStyle())
        .accessibilityIdentifier("hp.question.\(id)")
    }
}
