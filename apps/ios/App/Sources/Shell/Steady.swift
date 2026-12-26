import SwiftUI

/// Draws its content anew only when what it shows changed. The overview is worked out again with every bundle of states
/// from Home Assistant, and without this each card was built and laid out again although nothing in it was different: a
/// view with a closure never counts as unchanged for SwiftUI. What the content reads itself (a lamp, the settings, the
/// language) still brings it up to date.
///
/// `value` must hold everything the content takes from outside, also what its closures take; `phone` because nearly
/// every link opens something else on the iPad; `now` where the content says how long ago something was (to the minute).
struct Steady<Value: Equatable & Sendable, Content: View>: View {
    private let value: Value
    private let phone: Bool
    private let minute: Int?
    private let content: () -> Content

    init(_ value: Value, phone: Bool, now: Date? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.value = value
        self.phone = phone
        minute = now.map { Int($0.timeIntervalSince1970 / 60) }
        self.content = content
    }

    var body: some View {
        SteadyContent(value: value, phone: phone, minute: minute, content: content).equatable()
    }
}

private struct SteadyContent<Value: Equatable & Sendable, Content: View>: View, Equatable {
    let value: Value
    let phone: Bool
    let minute: Int?
    let content: () -> Content

    var body: some View { content() }

    nonisolated static func == (a: Self, b: Self) -> Bool { a.phone == b.phone && a.minute == b.minute && a.value == b.value }
}
