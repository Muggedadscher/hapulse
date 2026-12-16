#if canImport(UIKit)
import SwiftUI
import UIKit

/// A time of day as the compact clock field of iOS, in steps of 5 minutes. SwiftUI's `DatePicker` has no steps and
/// keeps showing a time its owner did not take; here the field always ends on what `resolve` makes of it. While the
/// wheel is open, a time that is not possible yet waits (22:30 → 00:00 goes over 00:30 when the hour is set first);
/// the nearest possible one is taken when the field closes.
public struct HPTimeField: UIViewRepresentable {
    let minutes: Int
    let label: String
    let locale: Locale
    let resolve: (Int) -> Int
    let commit: (Int) -> Void
    @Binding var unsettled: Bool

    /// - Parameters:
    ///   - minutes: 0…1440; the end of the day shows as 00:00
    ///   - resolve: the possible time for a chosen one
    ///   - commit: takes a chosen time (the owner resolves it the same way)
    ///   - unsettled: true while the field shows a time that is not possible; the owner must not save then (a tap on
    ///     its button goes through the open wheel)
    public init(minutes: Int, label: String, locale: Locale, unsettled: Binding<Bool>, resolve: @escaping (Int) -> Int, commit: @escaping (Int) -> Void) {
        self.minutes = minutes
        self.label = label
        self.locale = locale
        self.resolve = resolve
        self.commit = commit
        _unsettled = unsettled
    }

    public func makeCoordinator() -> Coordinator { Coordinator(self) }

    public func makeUIView(context: Context) -> UIDatePicker {
        let p = UIDatePicker()
        p.datePickerMode = .time
        p.preferredDatePickerStyle = .compact
        p.minuteInterval = 5
        // a day without a shifted hour
        p.calendar = Self.calendar
        p.timeZone = Self.calendar.timeZone
        p.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        p.addTarget(context.coordinator, action: #selector(Coordinator.began(_:)), for: .editingDidBegin)
        p.addTarget(context.coordinator, action: #selector(Coordinator.ended(_:)), for: .editingDidEnd)
        p.setContentHuggingPriority(.required, for: .horizontal)
        p.setContentCompressionResistancePriority(.required, for: .horizontal)
        return p
    }

    public func updateUIView(_ p: UIDatePicker, context: Context) {
        context.coordinator.field = self
        p.locale = locale
        p.isEnabled = context.environment.isEnabled
        p.accessibilityLabel = label
        if !context.coordinator.waiting { Self.show(minutes, p) }
    }

    public func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIDatePicker, context: Context) -> CGSize? {
        uiView.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
    }

    private static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return c
    }()

    static func show(_ minutes: Int, _ p: UIDatePicker) {
        let date = Date(timeIntervalSinceReferenceDate: Double(minutes % 1440) * 60)
        if p.date != date { p.date = date }
    }

    static func minutes(_ p: UIDatePicker) -> Int {
        let c = calendar.dateComponents([.hour, .minute], from: p.date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    @MainActor
    public final class Coordinator: NSObject {
        var field: HPTimeField
        /// the field shows a time that is not possible as it is
        private(set) var waiting = false { didSet { if waiting != oldValue { field.unsettled = waiting } } }
        /// the wheel is open; a change that arrives later (it was still turning) is settled at once
        private var open = false
        init(_ field: HPTimeField) { self.field = field }

        @objc func began(_ p: UIDatePicker) { open = true }

        @objc func changed(_ p: UIDatePicker) {
            let m = HPTimeField.minutes(p)
            waiting = field.resolve(m) % 1440 != m
            if !waiting { field.commit(m) } else if !open { settle(p) }
        }

        @objc func ended(_ p: UIDatePicker) {
            open = false
            if waiting { settle(p) }
        }

        private func settle(_ p: UIDatePicker) {
            waiting = false
            let m = HPTimeField.minutes(p)
            HPTimeField.show(field.resolve(m), p)
            field.commit(m)
        }
    }
}
#endif
