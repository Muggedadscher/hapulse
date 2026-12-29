import SwiftUI
import HAPulseKit
import HAPulseUI

/// A round button of a bar in edit mode (above a card or a room's section); `pressed` (hidden) draws it inverted and reads
/// as selected (web `aria-pressed`).
struct EditBarButton: View {
    let icon: String
    let label: String
    var disabled = false
    var pressed = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HPIcon(icon, size: 17, strokeWidth: 2)
                .foregroundStyle(pressed ? AnyShapeStyle(.glas(.bg)) : AnyShapeStyle(.glas(.label)))
                .hpSymbolFrame(36)
                .background(pressed ? AnyShapeStyle(.glas(.label)) : AnyShapeStyle(.glas(.fill)), in: Circle())
                .hpSymbolFrame(44)
                .contentShape(Circle())
        }
        .buttonStyle(HPPressButtonStyle(scale: 0.9, pointer: .circle))
        .disabled(disabled)
        .opacity(disabled ? 0.35 : 1)
        .accessibilityLabel(label)
        .accessibilityAddTraits(pressed ? .isSelected : [])
    }
}

/// The eye that hides one thing or shows it again: at a tile's corner, inside a chip or in a row. Open on a quiet circle;
/// struck through and inverted while the thing is hidden. The two change over into each other.
struct EditEye: View {
    enum Place {
        /// at a tile's corner, over its edge: a surface of its own with a shadow
        case corner
        case chip
        case row
    }

    let hidden: Bool
    /// "… ausblenden" (or "einblenden")
    let label: String
    let place: Place
    let action: () -> Void

    private var size: CGFloat {
        switch place {
        case .corner: 32
        case .chip: 30
        case .row: 36
        }
    }

    private var circle: AnyShapeStyle {
        if hidden { return AnyShapeStyle(.glas(.label)) }
        return AnyShapeStyle(.glas(place == .corner ? .group : .fill))
    }

    var body: some View {
        Button(action: action) {
            let icon = hidden ? "lucide.eye-off" : "lucide.eye"
            HPIcon(icon, size: place == .row ? 18 : 16, strokeWidth: 2)
                .hpSymbolFade(icon)
                .foregroundStyle(hidden ? AnyShapeStyle(.glas(.bg)) : AnyShapeStyle(.glas(.label)))
                .hpSymbolFrame(size)
                .background(circle, in: Circle())
                .hpShadow(place == .corner ? .tileLift : nil)
                .hpSymbolFrame(44)
                // at a corner it would cover the tile
                .hpSymbolsFixed(place == .corner)
                .contentShape(Circle())
        }
        .buttonStyle(HPPressButtonStyle(scale: 0.9, pointer: .circle))
        .sensoryFeedback(.selection, trigger: hidden)
        .accessibilityLabel(label)
        .accessibilityAddTraits(hidden ? .isSelected : [])
    }
}

/// The container of a `reorderable()` `ForEach` over ids; a tap of the haptics when something is put down.
private struct DragReorder: ViewModifier {
    let on: Bool
    let move: (String, String?) -> Void
    @State private var drops = 0

    func body(content: Content) -> some View {
        content
            .reorderContainer(for: String.self, itemID: \.self, isEnabled: on) { difference in
                guard let id = difference.sources.first else { return }
                let before: String? = switch difference.destination.position {
                case .before(let other): other
                case .end: nil
                }
                drops += 1
                move(id, before)
            }
            .sensoryFeedback(.impact(weight: .light), trigger: drops)
    }
}

extension DynamicViewContent {
    /// `reorderable()`, but not in a UI test started with `-hp-drag off`: while the context menu of something inside is open,
    /// iOS never tells XCTest that the app is at rest, although dragging is switched off outside the edit mode, and the test
    /// waits 60 s, twice per menu. Fixed for the whole run: put on and taken off with the edit mode, it would build the
    /// cards anew each time (they lose what was chosen in them, the energy bars grow again).
    @ViewBuilder
    func cardsReorderable() -> some View {
        if LaunchOptions.dragOff { self } else { reorderable() }
    }
}

extension View {
    /// Dragging the items of a `ForEach(ids).reorderable()` inside this view: `move` gets the id and the one it now stands
    /// before (nil: at the end).
    func dragReorder(_ on: Bool, move: @escaping (_ id: String, _ before: String?) -> Void) -> some View {
        modifier(DragReorder(on: on, move: move))
    }

    /// One step forward or back for VoiceOver and the keyboard, where a finger drags; nil: no step that way.
    func editSteps(_ name: String, _ l: Localizer, back: (() -> Void)?, forward: (() -> Void)?) -> some View {
        accessibilityActions {
            if let back { Button(l.t("settings.rooms.moveUpAria", ["name": .text(name)]), action: back) }
            if let forward { Button(l.t("settings.rooms.moveDownAria", ["name": .text(name)]), action: forward) }
        }
    }
}

/// A tile of the room page while editing: held and dragged to its place, not used, with an eye at its corner; hidden it
/// stays, faded. `back` and `forward` as in `editSteps`.
struct EditTile: ViewModifier {
    let id: String
    let name: String
    let editing: Bool
    var back: (() -> Void)?
    var forward: (() -> Void)?
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    func body(content: Content) -> some View {
        let l = model.localizer
        let hidden = editing && session.settings.hiddenEntities.contains(id)
        content
            // no menu, and room for the eye, so a long name never runs under it
            .environment(\.hpCardLinksOff, editing)
            .environment(\.hpTileCorner, editing)
            .disabled(editing)
            .overlay {
                if editing { Color.clear.contentShape(Rectangle()).accessibilityHidden(true) }
            }
            .opacity(hidden ? 0.4 : 1)
            .overlay(alignment: .topTrailing) {
                if editing {
                    // its circle lies 8 points inside the corner, a little over both edges
                    EditEye(hidden: hidden, label: l.t(hidden ? "editBadge.show" : "editBadge.hide", ["label": .text(name)]), place: .corner) {
                        HPMotion.run(.snappy) { _ = session.setHidden([id], !hidden) }
                    }
                    .editSteps(name, l, back: back, forward: forward)
                    .accessibilityIdentifier("hp.room.eye.\(id)")
                    .offset(x: 14, y: -15)
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
                }
            }
    }
}
