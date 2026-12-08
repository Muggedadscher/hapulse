import SwiftUI

/// One option of an `HPSegment`: a text, an Apple symbol or both; `accessibilityLabel` is read for symbol-only options.
public struct HPSegmentOption<Value: Hashable>: Identifiable {
    public let value: Value
    public let title: String?
    /// An SF Symbol name: the segment of iOS shows text and images only, not the web's drawn icons (`HPIcon`).
    public let systemImage: String?
    public let accessibilityLabel: String
    public var id: Value { value }

    public init(_ value: Value, title: String? = nil, systemImage: String? = nil, accessibilityLabel: String? = nil) {
        self.value = value
        self.title = title
        self.systemImage = systemImage
        self.accessibilityLabel = accessibilityLabel ?? title ?? ""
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
