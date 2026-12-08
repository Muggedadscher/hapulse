import SwiftUI
import HAPulseKit

/// The colour of a swipe action (web `--g-act-*`).
public enum HPSwipeTone: Sendable {
    case delete, ok, neutral

    var style: GlasStyle {
        switch self {
        case .delete: .glas(.actDel)
        case .ok: .glas(.actOk)
        case .neutral: .glas(.actNeutral)
        }
    }
}

extension View {
    /// One action behind the row, revealed by swiping to the left: the swipe actions of iOS (web Glas `SwipeRow`),
    /// so the press, the rubber band, "one open row at a time", closing on a tap elsewhere and the VoiceOver action
    /// come from the system. Outside a `List` the scroll view needs `swipeActionsContainer()` (iOS 27).
    /// `enabled: false` leaves the action out (web `SwipeRow disabled`); `fullSwipe` lets a long pull run it, which the
    /// web never does: only for actions that are safe and expected that way (dismissing a notification).
    public func hpSwipeAction(_ title: String, tone: HPSwipeTone, enabled: Bool = true, fullSwipe: Bool = false,
                              action: @escaping () -> Void) -> some View {
        modifier(HPSwipeAction(title: title, tone: tone, enabled: enabled, fullSwipe: fullSwipe, action: action))
    }
}

private struct HPSwipeAction: ViewModifier {
    let title: String
    let tone: HPSwipeTone
    let enabled: Bool
    let fullSwipe: Bool
    let action: () -> Void

    func body(content: Content) -> some View {
        // the row gets the group surface, so it covers the action while closed
        let row = content.background(.glas(.group))
        // without an action no swipe at all: empty `swipeActions` still let the row be pulled and left it a little
        // off to the side (iOS 27.2)
        if enabled {
            row.swipeActions(edge: .trailing, allowsFullSwipe: fullSwipe) {
                Button(title, role: tone == .delete ? .destructive : nil, action: action)
                    .tint(tone.style)
            }
        } else {
            row
        }
    }
}
