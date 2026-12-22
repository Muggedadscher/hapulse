import SwiftUI

/// The thin line of a player (volume, time), as in Apple's music player: 6 high, 44 to touch, it grows a little under
/// the finger and has no knob. The value moves by as much as the finger does, so a touch alone never jumps it (no
/// sudden loudness). It is committed once the finger lifts; VoiceOver adjusts in steps.
public struct HPLineSlider: View {
    @Binding var value: Double
    let step: Double
    let label: String
    let valueText: (Double) -> String
    let onEditing: (Bool) -> Void
    let onCommit: (Double) -> Void
    /// the value the drag started from
    @State private var start: Double?
    @Environment(\.isEnabled) private var enabled

    /// - Parameters:
    ///   - value: 0…1
    ///   - valueText: what VoiceOver reads for a value, e.g. "30 %"
    ///   - onEditing: the finger is on the line, or no longer
    public init(value: Binding<Double>, step: Double = 0.05, label: String, valueText: @escaping (Double) -> String,
                onEditing: @escaping (Bool) -> Void = { _ in }, onCommit: @escaping (Double) -> Void) {
        self._value = value
        self.step = step
        self.label = label
        self.valueText = valueText
        self.onEditing = onEditing
        self.onCommit = onCommit
    }

    public var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            ZStack(alignment: .leading) {
                Rectangle().fill(.glas(.label)).opacity(0.14)
                Rectangle().fill(.glas(.label)).opacity(0.62)
                    .frame(width: width * clamped(value))
            }
            .frame(height: start == nil ? 6 : 12)
            .clipShape(Capsule())
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .hpHorizontalPan { v in
                guard enabled else { return }
                let from = start ?? value
                if start == nil {
                    start = from
                    onEditing(true)
                }
                value = clamped(from + v.translation / width)
                if v.phase == .ended {
                    start = nil
                    onEditing(false)
                    onCommit(value)
                }
            }
        }
        .frame(height: 44)
        .hpAnimation(HPMotion.snappy, value: start == nil)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(valueText(value))
        .accessibilityAdjustableAction { direction in
            let new: Double
            switch direction {
            case .increment: new = clamped(value + step)
            case .decrement: new = clamped(value - step)
            @unknown default: return
            }
            guard new != value else { return }
            value = new
            onCommit(new)
        }
    }

    private func clamped(_ v: Double) -> Double { min(max(v, 0), 1) }
}
