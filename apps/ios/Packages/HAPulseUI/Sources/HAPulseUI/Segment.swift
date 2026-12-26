import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// One option of an `HPSegment`: a text, an Apple symbol or both; `accessibilityLabel` is read for symbol-only options.
public struct HPSegmentOption<Value: Hashable>: Identifiable {
    public let value: Value
    public let title: String?
    /// An SF Symbol name: the segment of iOS shows text and images only, not the web's drawn icons (`HPIcon`).
    public let systemImage: String?
    public let accessibilityLabel: String
    /// false: grey, a tap does nothing (the web's `disabled` option)
    public let isEnabled: Bool
    public var id: Value { value }

    public init(_ value: Value, title: String? = nil, systemImage: String? = nil, accessibilityLabel: String? = nil, isEnabled: Bool = true) {
        self.value = value
        self.title = title
        self.systemImage = systemImage
        self.accessibilityLabel = accessibilityLabel ?? title ?? ""
        self.isEnabled = isEnabled
    }
}

/// The segmented control of iOS (web `Segment.tsx`): a `Picker` in the segmented style, so height, lens, motion,
/// press state, pointer on iPad and VoiceOver ("1 of 3, selected") are the system's. Options share the width.
public struct HPSegment<Value: Hashable>: View {
    let options: [HPSegmentOption<Value>]
    @Binding var selection: Value
    let label: String

    /// - Parameter label: read by VoiceOver for the whole control (the segment shows no title of its own)
    public init(_ options: [HPSegmentOption<Value>], selection: Binding<Value>, label: String = "") {
        self.options = options
        self._selection = selection
        self.label = label
    }

    public var body: some View {
        #if canImport(UIKit)
        if options.allSatisfy(\.isEnabled) { picker } else { LockableSegment(options: options, selection: $selection, label: label) }
        #else
        picker
        #endif
    }

    private var picker: some View {
        Picker(label, selection: $selection) {
            ForEach(options) { option in
                segmentLabel(option)
                    .accessibilityLabel(option.accessibilityLabel)
                    .tag(option.value)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    @ViewBuilder
    private func segmentLabel(_ option: HPSegmentOption<Value>) -> some View {
        switch (option.title, option.systemImage) {
        case let (title?, image?): Label(title, systemImage: image)
        case let (nil, image?): Image(systemName: image)
        case let (title, nil): Text(title ?? "")
        }
    }
}

#if canImport(UIKit)
/// The same control straight from UIKit, for when one of its options is locked: a `Picker` cannot grey out a single one.
private struct LockableSegment<Value: Hashable>: UIViewRepresentable {
    let options: [HPSegmentOption<Value>]
    @Binding var selection: Value
    let label: String

    /// What the control was built from, and what a tap on it does now.
    final class Coordinator {
        var shown: [[String?]] = []
        var choose: (Int) -> Void = { _ in }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UISegmentedControl {
        let control = UISegmentedControl()
        // as wide as its place, like the picker, however long the names are
        control.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let coordinator = context.coordinator
        control.addAction(UIAction { [weak coordinator] action in
            guard let control = action.sender as? UISegmentedControl else { return }
            coordinator?.choose(control.selectedSegmentIndex)
        }, for: .valueChanged)
        return control
    }

    func updateUIView(_ control: UISegmentedControl, context: Context) {
        let options = options, selection = $selection
        context.coordinator.choose = { i in if options.indices.contains(i) { selection.wrappedValue = options[i].value } }
        let shown = options.map { [$0.title, $0.systemImage, $0.accessibilityLabel] }
        if shown != context.coordinator.shown {
            context.coordinator.shown = shown
            control.removeAllSegments()
            for (i, option) in options.enumerated() {
                if let title = option.title {
                    control.insertSegment(withTitle: title, at: i, animated: false)
                } else {
                    let image = option.systemImage.flatMap { UIImage(systemName: $0) }
                    image?.accessibilityLabel = option.accessibilityLabel
                    control.insertSegment(with: image, at: i, animated: false)
                }
            }
        }
        for (i, option) in options.enumerated() where control.isEnabledForSegment(at: i) != option.isEnabled {
            control.setEnabled(option.isEnabled, forSegmentAt: i)
        }
        let index = options.firstIndex { $0.value == selection.wrappedValue } ?? UISegmentedControl.noSegment
        if control.selectedSegmentIndex != index { control.selectedSegmentIndex = index }
        control.accessibilityLabel = label
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UISegmentedControl, context: Context) -> CGSize? {
        let own = uiView.intrinsicContentSize
        return CGSize(width: proposal.width ?? own.width, height: own.height)
    }
}
#endif
