import SwiftUI
import HAPulseKit
import HAPulseUI

// The edit mode of a page of cards (web `EditToggle`, `SortableGrid` and the Glas `SizeBar`), the same on every page
// that has one: "Bearbeiten" for an admin, a bar above each card (order, hide, hide on phones), and besides the
// web's arrows a card can be dragged to its place (iOS 27 `reorderable`). The rules are the page's `PageLayout`, saved
// for everybody by `HomeSession.updateLayout`. The parts of a page:
//
//     @State private var editing = false
//     OverviewGrid(spans: spans) { ForEach(ids, id: \.self) { id in   // not `layoutValue`: `reorderable` drops it
//         PageEditCard(.system, id, shown: ids, editing: editing, scope: "hp.system") { card(id) }
//     }.reorderable() }
//     .pageReorder(.system, shown: ids, editing: editing, session: session)
//     …
//     .pageEditButton($editing, scope: "hp.system")
//
// `ids` are, while editing, all cards of the page, hidden ones included; `spans` their columns, which the page fixes: nobody sets a
// card's size. A page whose cards keep their places (`PageLayout.hidesOnly`, the music page) goes without grid and reorder.

extension View {
    /// "Bearbeiten" / "Fertig" beside the avatar, only for an admin (web `EditToggle`); on the phone "Bearbeiten" is in the
    /// avatar's menu and only "Fertig" stands in the bar, so the title keeps its room. Needs `hpPageToolbar` around it. Edit mode
    /// ends when the page changes or editing is no longer allowed. `available`: there is something to edit.
    func pageEditButton(_ editing: Binding<Bool>, available: Bool = true, scope: String) -> some View {
        modifier(PageEditButton(editing: editing, available: available, scope: scope))
    }

    /// A card dragged to its place while editing, saved like the arrows (those stay for VoiceOver and the keyboard).
    @MainActor
    func pageReorder(_ layout: PageLayout, shown: [String], editing: Bool, session: HomeSession) -> some View {
        dragReorder(editing) { id, before in
            session.saveOrder(layout, layout.dragged(id, before: before, shown: shown, stored: session.settings.strings(layout.order)))
        }
    }
}

private extension HomeSession {
    /// nil: nothing moved.
    func saveOrder(_ layout: PageLayout, _ order: [String]?) {
        guard let order else { return }
        withAnimation(.snappy) { _ = updateLayout([layout.order: .array(order.map(JSONValue.string))]) }
    }
}

/// A page's edit mode for the avatar's menu.
struct PageEdit {
    let editing: Binding<Bool>
    /// The binding's value when the page reported it, so the menu follows it.
    let running: Bool
}

/// What a page tells the bar around it (`hpPageToolbar` puts one into the environment of its page).
@MainActor @Observable
final class PageBar {
    var edit: PageEdit?
}

private struct PageEditButton: ViewModifier {
    @Binding var editing: Bool
    let available: Bool
    let scope: String
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(PageBar.self) private var bar: PageBar?
    @Environment(\.horizontalSizeClass) private var sizeClass

    /// What the bar has to know; nil: nothing to edit here.
    private var running: Bool? { session.canEditLayout && available ? editing : nil }

    func body(content: Content) -> some View {
        let l = model.localizer
        content
            .toolbar {
                if running != nil, sizeClass != .compact || editing {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(editing ? l.t("glas.edit.done") : l.t("glas.edit.label")) {
                            withAnimation(.snappy) { editing.toggle() }
                        }
                        .accessibilityLabel(editing ? l.t("editToggle.doneTitle") : l.t("editToggle.editTitle"))
                        .accessibilityIdentifier("\(scope).edit")
                    }
                }
            }
            .onChange(of: running, initial: true) { _, now in
                bar?.edit = now.map { PageEdit(editing: $editing, running: $0) }
            }
            // a keyboard shortcut can change the page, too
            .onChange(of: nav.selection) { editing = false }
            .onChange(of: session.canEditLayout) { _, allowed in
                if !allowed { editing = false }
            }
    }
}

/// A card of the page; while editing with its bar above it, a hidden card faded (web `overview-grid__cell--hidden`).
///
/// A card in edit mode is moved, not used (as on the Home Screen): its head's link is off, and a clear layer over head and
/// card takes every touch, so a press anywhere on it lifts it and nothing opens. VoiceOver still reads the card and moves
/// it with the bar's arrows; it does not stop at the layer, so the menus of its rows are empty (`entityMenu`), and a page
/// whose cards act on the house (`acts`: locks, scenes) has them switched off as well.
struct PageEditCard<Card: View>: View {
    let layout: PageLayout
    let id: String
    let shown: [String]
    let editing: Bool
    let scope: String
    let acts: Bool
    let name: String?
    let card: Card
    @Environment(HomeSession.self) private var session

    /// - Parameter name: the card's name where the page has no text for it (a room), else `nameKey`'s
    init(_ layout: PageLayout, _ id: String, shown: [String], editing: Bool, scope: String, acts: Bool = false, name: String? = nil,
         @ViewBuilder card: () -> Card) {
        self.layout = layout
        self.id = id
        self.shown = shown
        self.editing = editing
        self.scope = scope
        self.acts = acts
        self.name = name
        self.card = card()
    }

    var body: some View {
        // the card keeps its place in the tree, so it does not start anew (rings, loaded pictures) with edit mode
        VStack(alignment: .leading, spacing: 8) {
            if editing { PageEditBar(layout: layout, id: id, shown: shown, scope: scope, name: name) }
            card
                .environment(\.hpCardLinksOff, editing)
                .disabled(editing && acts)
                .overlay {
                    if editing { Color.clear.contentShape(Rectangle()).accessibilityHidden(true) }
                }
                .opacity(editing && session.settings.strings(layout.hidden).contains(id) ? 0.4 : 1)
        }
    }
}

/// The bar above a card (web Glas `EditBar`): move, hide, hide on phones. Where the web only drags the cards on a phone, the
/// app also moves them with up and down.
private struct PageEditBar: View {
    let layout: PageLayout
    let id: String
    let shown: [String]
    let scope: String
    let name: String?
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let l = model.localizer
        let compact = sizeClass == .compact
        let name = self.name ?? l.t(layout.nameKey(id))
        HStack(spacing: 6) {
            Spacer(minLength: 0)
            if !layout.hidesOnly {
                button(compact ? "lucide.chevron-up" : "lucide.chevron-left",
                       label: compact ? l.t("settings.rooms.moveUpAria", ["name": .text(name)]) : l.t("editBadge.moveLeftTitle"),
                       id: "back", disabled: id == shown.first) { move(-1) }
                button(compact ? "lucide.chevron-down" : "lucide.chevron-right",
                       label: compact ? l.t("settings.rooms.moveDownAria", ["name": .text(name)]) : l.t("editBadge.moveRightTitle"),
                       id: "forward", disabled: id == shown.last) { move(1) }
            }
            let hidden = session.settings.strings(layout.hidden).contains(id)
            button(hidden ? "lucide.eye-off" : "lucide.eye", label: l.t(layout.hideKey(id), ["label": .text(name)]), id: "hide", pressed: hidden) { toggle(layout.hidden) }
            button("lucide.smartphone", label: l.t(layout.hideMobileKey(id), ["label": .text(name)]), id: "mobile",
                   pressed: session.settings.strings(layout.mobileHidden).contains(id)) { toggle(layout.mobileHidden) }
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name)
        .accessibilityIdentifier("\(scope).edit.\(id)")
    }

    // each change starts from what is saved now, not from what the bar was drawn with

    private func toggle(_ field: String) {
        let on = !session.settings.strings(field).contains(id)
        session.updateLayout { [layout, id] in layout.listed(field, id, on, in: $0) }
    }

    private func move(_ dir: Int) {
        session.saveOrder(layout, layout.moved(id, by: dir, shown: shown, stored: session.settings.strings(layout.order)))
    }

    private func button(_ icon: String, label: String, id: String, disabled: Bool = false, pressed: Bool = false,
                        action: @escaping () -> Void) -> some View {
        EditBarButton(icon: icon, label: label, disabled: disabled, pressed: pressed, action: action)
            .accessibilityIdentifier("\(scope).edit.\(self.id).\(id)")
    }
}
