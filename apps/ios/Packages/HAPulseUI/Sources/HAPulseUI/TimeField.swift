#if canImport(UIKit)
import SwiftUI
import UIKit

/// A time of day in large digits; a tap opens the wheel of iOS in steps of 5 minutes (`step`). The digits always end on what
/// `resolve` makes of the wheel. While it is open, a time that is not possible yet waits (22:30 → 00:00 goes over 00:30
/// when the hour is set first); the nearest possible one is taken when it closes.
public struct HPTimeField: View {
    let minutes: Int
    let label: String
    let locale: Locale
    let step: Int
    let lead: CGFloat
    let text: (Int) -> String
    let resolve: (Int) -> Int
    let commit: (Int) -> Void
    @Binding var unsettled: Bool
    @State private var open = false
    /// what the wheel shows while that is not possible as it is
    @State private var waiting: Int?

    /// - Parameters:
    ///   - minutes: 0…1440
    ///   - lead: free room before the digits that counts as theirs for the wheel. At the screen's edge its arrow finds no
    ///     place above the digits alone, and the wheel lies beside and over them.
    ///   - text: the time in words of the language
    ///   - resolve: the possible time for a chosen one
    ///   - commit: takes a chosen time (the owner resolves it the same way)
    ///   - unsettled: true while the field shows a time that is not possible; the owner must not save then
    public init(minutes: Int, label: String, locale: Locale, step: Int = 5, lead: CGFloat = 0, unsettled: Binding<Bool>, text: @escaping (Int) -> String,
                resolve: @escaping (Int) -> Int, commit: @escaping (Int) -> Void) {
        self.minutes = minutes
        self.label = label
        self.locale = locale
        self.step = step
        self.lead = lead
        self.text = text
        self.resolve = resolve
        self.commit = commit
        _unsettled = unsettled
    }

    public var body: some View {
        let shown = text(waiting ?? minutes)
        Button { open = true } label: {
            Text(shown)
                .hpText(.title1, weight: .semibold)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(open ? AnyShapeStyle(.accentPart(.accentInk)) : AnyShapeStyle(.glas(.label)))
                // 44 points to tap on
                .contentShape(Rectangle().inset(by: -6))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(shown)
        .padding(.leading, lead)
        .popover(isPresented: $open) {
            TimeWheel(minutes: waiting ?? minutes, label: label, locale: locale, step: step, turned: turned)
                .padding(.horizontal, 8)
                .presentationCompactAdaptation(.popover)
        }
        .onChange(of: open) { _, open in
            if !open, let waiting { settle(waiting) }
        }
        .onChange(of: waiting) { _, waiting in unsettled = waiting != nil }
    }

    private func turned(_ m: Int) {
        if resolve(m) % 1440 == m {
            waiting = nil
            commit(m)
        } else if open {
            waiting = m
        } else {
            settle(m) // it was still turning when it closed
        }
    }

    private func settle(_ m: Int) {
        waiting = nil
        commit(m)
    }
}

private struct TimeWheel: UIViewRepresentable {
    let minutes: Int
    let label: String
    let locale: Locale
    let step: Int
    let turned: (Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(turned) }

    func makeUIView(context: Context) -> UIDatePicker {
        let p = UIDatePicker()
        p.datePickerMode = .time
        p.preferredDatePickerStyle = .wheels
        p.minuteInterval = step
        // a day without a shifted hour
        p.calendar = Self.calendar
        p.timeZone = Self.calendar.timeZone
        p.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        return p
    }

    func updateUIView(_ p: UIDatePicker, context: Context) {
        context.coordinator.turned = turned
        p.locale = locale
        p.accessibilityLabel = label
        let date = Date(timeIntervalSinceReferenceDate: Double(minutes % 1440) * 60)
        if p.date != date { p.date = date }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIDatePicker, context: Context) -> CGSize? {
        uiView.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
    }

    private static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return c
    }()

    @MainActor
    final class Coordinator: NSObject {
        var turned: (Int) -> Void
        init(_ turned: @escaping (Int) -> Void) { self.turned = turned }

        @objc func changed(_ p: UIDatePicker) {
            let c = TimeWheel.calendar.dateComponents([.hour, .minute], from: p.date)
            turned((c.hour ?? 0) * 60 + (c.minute ?? 0))
        }
    }
}
#endif
