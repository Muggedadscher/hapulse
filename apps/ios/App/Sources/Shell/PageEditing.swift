import SwiftUI
import HAPulseKit
import HAPulseUI

// The edit mode of a page of cards (web `EditToggle`, `SortableGrid` and the Glas `SizeBar`), the same on every page
// that has one: "Bearbeiten" for an admin, a bar above each card (size, order, hide, hide on phones), and besides the
// web's arrows a card can be dragged to its place (iOS 27 `reorderable`). The rules are the page's `PageLayout`, saved
// for everybody by `HomeSession.updateLayout`. The parts of a page:
//
//     @State private var editing = false
//     OverviewGrid(spans: spans) { ForEach(ids, id: \.self) { id in   // not `layoutValue`: `reorderable` drops it
//         PageEditCard(.system, id, shown: ids, editing: editing, scope: "hp.system") { card(id) }
//     }.reorderable(while: editing) }
//     .pageReorder(.system, shown: ids, spans: spans, editing: editing, session: session)
//     …
//     .pageEditButton($editing, scope: "hp.system")
//
// `ids` are, while editing, all cards of the page, hidden ones included; `spans` their columns, for the grid and for the small
// picture of it in the "⋯" window. A card can be limited in height and shows more in size L (`hpCardCap`, `hpCardTall`). A page whose cards keep their places
// (`PageLayout.hidesOnly`, the music page) goes without grid and reorder.

extension View {
    /// "Bearbeiten" / "Fertig" beside the avatar, only for an admin (web `EditToggle`); on the phone "Bearbeiten" is in the
    /// avatar's menu and only "Fertig" stands in the bar, so the title keeps its room. Needs `hpPageToolbar` around it. Edit mode
    /// ends when the page changes or editing is no longer allowed. `available`: there is something to edit.
    func pageEditButton(_ editing: Binding<Bool>, available: Bool = true, scope: String) -> some View {
        modifier(PageEditButton(editing: editing, available: available, scope: scope))
    }

    /// A card dragged to its place while editing, saved like the arrows (those stay for VoiceOver and the keyboard).
    /// `spans`, `maxColumns` and `narrowest` are those of the page's `OverviewGrid`.
    @MainActor
    func pageReorder(_ layout: PageLayout, shown: [String], spans: [Int], maxColumns: Int = .max, narrowest: Double = HomeGrid.minColumnWidth,
                     editing: Bool, session: HomeSession) -> some View {
        dragReorder(editing) { id, before in
            session.saveOrder(layout, layout.dragged(id, before: before, shown: shown, stored: session.settings.strings(layout.order)))
        }
        .modifier(PageGridReader(spans: spans, maxColumns: maxColumns, narrowest: narrowest))
    }
}

/// The page's grid as its cards stand in it now, for the "⋯" window.
struct PageGrid: Equatable {
    var columns = 1
    /// each card's columns, in the order of the page
    var spans: [Int] = []
}

extension EnvironmentValues {
    @Entry var pageGrid = PageGrid()
}

private struct PageGridReader: ViewModifier {
    let spans: [Int]
    let maxColumns: Int
    let narrowest: Double
    @State private var columns = 1
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        content
            .environment(\.pageGrid, PageGrid(columns: typeSize.isAccessibilitySize ? 1 : min(maxColumns, columns), spans: spans))
            .onGeometryChange(for: Int.self) { HomeGrid.columns($0.size.width, narrowest: narrowest) } action: { columns = $0 }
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
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize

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
        let c = session.settings.customization, compact = sizeClass == .compact
        // the card keeps its place in the tree, so it does not start anew (rings, loaded pictures) with edit mode
        VStack(alignment: .leading, spacing: 8) {
            if editing { PageEditBar(layout: layout, id: id, shown: shown, scope: scope, name: name) }
            card
                .environment(\.hpCardLinksOff, editing)
                .environment(\.hpCardTall, layout.isTall(id, in: c, compact: compact))
                // with the largest letters a limited card would show a line or two
                .environment(\.hpCardCap, typeSize.isAccessibilitySize ? nil : layout.surfaceCap(id, in: c, compact: compact).map { CGFloat($0) })
                .disabled(editing && acts)
                .overlay {
                    if editing { Color.clear.contentShape(Rectangle()).accessibilityHidden(true) }
                }
                .opacity(editing && session.settings.strings(layout.hidden).contains(id) ? 0.4 : 1)
        }
    }
}

/// The bar above a card (web Glas `SizeBar`): S / M / L, move, hide, hide on phones. Like the web, the phone shows no
/// size (one column, a width has no effect there); where the web only drags the cards on a phone, the app also moves them
/// with up and down. On the iPad "⋯" opens the card's window (`PageSizeWindow`: columns, height, on phones).
private struct PageEditBar: View {
    let layout: PageLayout
    let id: String
    let shown: [String]
    let scope: String
    let name: String?
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var sizing = false

    var body: some View {
        let l = model.localizer
        let compact = sizeClass == .compact
        let c = session.settings.customization
        let name = self.name ?? l.t(layout.nameKey(id))
        HStack(spacing: 6) {
            if !compact, layout.hasSize(id) {
                let preset = Binding<PageLayout.Preset?>(get: { layout.preset(id, in: c) }, set: { if let p = $0 { session.updateLayout { [layout, id] in layout.sizePatch(id, p, in: $0) } } })
                HPSegment(PageLayout.Preset.allCases.map { HPSegmentOption(Optional($0), title: $0.rawValue, accessibilityLabel: l.t("glas.edit.size\($0.rawValue)")) },
                          selection: preset, label: l.t("glas.edit.size"))
                    .frame(maxWidth: 150)
                    .accessibilityIdentifier("\(scope).edit.size.\(id)")
            }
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
            if !compact, layout.hasSize(id) {
                button("lucide.ellipsis", label: l.t("glas.edit.customize"), id: "more", pressed: sizing) { sizing = true }
                    // no `arrowEdge`: iOS keeps to a named one even without room there and cuts the window off
                    .popover(isPresented: $sizing) {
                        PageSizeWindow(layout: layout, id: id, name: name, index: shown.firstIndex(of: id) ?? 0, scope: scope)
                    }
            } else {
                // no window: the phone, and a card that is always as wide as the page
                button("lucide.smartphone", label: l.t(layout.hideMobileKey(id), ["label": .text(name)]), id: "mobile",
                       pressed: session.settings.strings(layout.mobileHidden).contains(id)) { toggle(layout.mobileHidden) }
            }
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

/// "Größe anpassen" (web `SizeSheet`): a card's columns and how high it may get, and whether phones show it. On top the page
/// in small, which sorts itself anew with every choice; the page behind follows as well.
private struct PageSizeWindow: View {
    let layout: PageLayout
    let id: String
    let name: String
    /// the card's place among those of the page
    let index: Int
    let scope: String
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.pageGrid) private var grid
    /// the slider's place until it is saved: once the finger lifts, so the card does not jump under it
    @State private var held: Int?
    @State private var dragging = false
    @State private var settle: Task<Void, Never>?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // with the largest letters the window can be higher than the screen
        if typeSize.isAccessibilitySize {
            ScrollView { content }.scrollBounceBehavior(.basedOnSize).frame(width: 480)
        } else {
            // a low iPad window can have no side with room for all of it
            ViewThatFits(in: .vertical) {
                content
                ScrollView { content }
            }
            .frame(width: 330)
        }
    }

    private var content: some View {
        let l = model.localizer
        let c = session.settings.customization
        let level = held ?? layout.size(id, in: c).height
        let span = grid.spans.indices.contains(index) ? grid.spans[index] : layout.size(id, in: c).span
        return VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 1) {
                Text(l.t("glas.edit.customize")).hpText(.headline).foregroundStyle(.glas(.label))
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: name).hpText(.footnote).foregroundStyle(.glas(.label2))
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            GridPicture(spans: grid.spans, columns: grid.columns, chosen: index, share: level == 0 ? 1 : [0.4, 0.55, 0.7, 0.85][level - 1])
                .padding(.top, 14)
            row(l.t("glas.edit.columns"), width(span, l)).padding(.top, 16)
            HPSegment((1...HomeGrid.maxColumns).map { HPSegmentOption($0, title: l.number(Double($0), maxDecimals: 0)) },
                      selection: Binding(get: { span }, set: { n in save { [layout, id] in layout.columnsPatch(id, n, in: $0) } }),
                      label: l.t("glas.edit.columns"))
                .padding(.top, 6)
                .accessibilityIdentifier("\(scope).size.columns")
            row(l.t("glas.edit.maxHeight"), height(level, l)).padding(.top, 16)
            Slider(value: Binding(get: { Double(level) }, set: { move(Int($0.rounded())) }), in: 0...Double(PageLayout.caps.count), step: 1) {
                Text(l.t("glas.edit.maxHeight"))
            } onEditingChanged: { now in
                dragging = now
                if !now { commit(after: .zero) }
            }
            .tint(AccentStyle(.prominent))
            .sensoryFeedback(.selection, trigger: level)
            .accessibilityValue(height(level, l))
            .accessibilityIdentifier("\(scope).size.height")
            Rectangle().fill(.glas(.sep)).frame(height: 0.5).padding(.top, 12).accessibilityHidden(true)
            Toggle(isOn: Binding(get: { !session.settings.strings(layout.mobileHidden).contains(id) },
                                 set: { on in save { [layout, id] in layout.listed(layout.mobileHidden, id, !on, in: $0) } })) {
                Text(l.t("glas.edit.onPhones")).hpText(.body).foregroundStyle(.glas(.label))
            }
            .hpSwitch()
            // its track lies in a hit area of 64 × 44: at the edge and as high as the rows above
            .padding(.trailing, -6)
            .padding(.top, 6)
            .padding(.bottom, -6)
            .accessibilityIdentifier("\(scope).size.phones")
        }
        .padding(18)
        .onDisappear { commit(after: .zero) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("\(scope).size")
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).hpText(.body).foregroundStyle(.glas(.label))
            Spacer(minLength: 8)
            Text(verbatim: value).hpText(.subhead).monospacedDigit().foregroundStyle(.glas(.label2)).hpCounting(value)
        }
        .accessibilityElement(children: .combine)
    }

    /// "eine von 3", "volle Breite": what the number means on this page now, which can have fewer columns than the card.
    private func width(_ span: Int, _ l: Localizer) -> String {
        if span >= grid.columns { return l.t("glas.edit.columnsFull") }
        return span == 1 ? l.t("glas.edit.columnsOne", ["total": .number(Double(grid.columns))])
            : l.t("glas.edit.columnsOf", ["columns": .number(Double(span)), "total": .number(Double(grid.columns))])
    }

    private func height(_ level: Int, _ l: Localizer) -> String {
        level == 0 ? l.t("glas.edit.heightOff") : l.t("glas.edit.heightMost", ["height": .number(PageLayout.caps[level - 1])])
    }

    /// Without a finger (VoiceOver, the keyboard) nothing says that the change is over: saved once it rests.
    private func move(_ level: Int) {
        held = min(PageLayout.caps.count, max(0, level))
        if !dragging { commit(after: .milliseconds(400)) }
    }

    private func commit(after delay: Duration) {
        settle?.cancel()
        guard delay > .zero else { return write() }
        settle = Task {
            try? await Task.sleep(for: delay)
            if !Task.isCancelled, !dragging { write() }
        }
    }

    private func write() {
        guard let level = held else { return }
        if level != layout.size(id, in: session.settings.customization).height { save { [layout, id] in layout.capPatch(id, level, in: $0) } }
        held = nil
    }

    private func save(_ change: @escaping @Sendable (JSONObject) -> JSONObject) {
        withAnimation(.snappy) { _ = session.updateLayout(change) }
    }
}

/// The page's grid in small, the chosen card in the accent; `share`: how much of its height a limit leaves it.
private struct GridPicture: View {
    let spans: [Int]
    let columns: Int
    let chosen: Int
    let share: Double

    var body: some View {
        // a card is three gaps high; many rows stand closer together
        let placed = HomeGrid.place(spans.enumerated().map { (span: $1, height: HomeGrid.gap * 3 * ($0 == chosen ? share : 1)) }, columns: columns)
        let scale = min(0.25, 120 / max(1, placed.height))
        GeometryReader { geo in
            let gap: CGFloat = 5
            let column = max(0, (geo.size.width - gap * CGFloat(columns - 1)) / CGFloat(columns))
            ZStack(alignment: .topLeading) {
                ForEach(Array(placed.slots.enumerated()), id: \.offset) { i, slot in
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(i == chosen ? AnyShapeStyle(.accentPart(.prominent)) : AnyShapeStyle(.glas(.card)))
                        .frame(width: column * CGFloat(slot.span) + gap * CGFloat(slot.span - 1),
                               height: HomeGrid.gap * 3 * (i == chosen ? share : 1) * scale)
                        .offset(x: CGFloat(slot.column) * (column + gap), y: slot.y * scale)
                }
            }
        }
        .frame(height: placed.height * scale)
        .padding(10)
        .background(.glas(.fill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .hpAnimation(HPMotion.snappy, value: placed.slots)
        .hpAnimation(HPMotion.snappy, value: share)
        .accessibilityHidden(true)
    }
}
