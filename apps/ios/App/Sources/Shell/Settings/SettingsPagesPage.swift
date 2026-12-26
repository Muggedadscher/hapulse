import SwiftUI
import HAPulseKit
import HAPulseUI

/// Settings → "Seiten" (admins, for everybody in the home): the pages of the navigation in their order, those of the phone's tab
/// bar and those behind "Mehr"; dragged within and between the two, hidden with the eye. The web does this in its sidebar
/// (`AppLayout` in edit mode); iOS draws bar and sidebar itself, so the app has a page for it. The overview is always there,
/// "Einstellungen" is not listed while it is the last page.
struct SettingsPagesPage: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var drops = 0

    /// A page as the drag knows it.
    private struct Row: Identifiable, Hashable {
        let page: NavPage
        var id: String { page.rawValue }
    }

    var body: some View {
        let l = model.localizer
        let edit = NavEdit(navOrder: session.settings.strings("navOrder"), hiddenNav: session.settings.strings("hiddenNav"))
        let more = l.t("nav.more")
        PageScroll(readableWidth: 700) {
            VStack(alignment: .leading, spacing: 24) {
                group(.bar, edit.bar, title: l.t("settings.pages.bar"), edit, l)
                if !edit.more.isEmpty {
                    group(.more, edit.more, title: l.t("settings.pages.more", ["more": .text(more)]), edit, l)
                }
            }
            .reorderContainer(for: Row.self, in: NavEdit.Part.self, isEnabled: session.canEditLayout) { difference in
                guard let id = difference.sources.first else { return }
                let before: String? = switch difference.destination.position {
                case .before(let other): other
                case .end: nil
                }
                drops += 1
                save(.movePage(id, to: difference.destination.collectionID, before: before))
            }
            .sensoryFeedback(.impact(weight: .light), trigger: drops)
            if sizeClass == .regular {
                Text(l.t("settings.pages.phoneFoot", ["more": .text(more)]))
                    .hpText(.footnote).foregroundStyle(.glas(.label2)).padding(.horizontal, 16)
            }
        }
        .disabled(!session.canEditLayout)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.settings.page.pages")
    }

    // not an `HPListGroup`: that takes its rows apart (`Group(subviews:)`), and they could no longer be dragged
    private func group(_ part: NavEdit.Part, _ ids: [String], title: String, _ edit: NavEdit, _ l: Localizer) -> some View {
        let rows = ids.compactMap(NavPage.init(rawValue:)).map(Row.init)
        return VStack(alignment: .leading, spacing: 8) {
            Text(title).hpText(.subhead).foregroundStyle(.glas(.label2)).padding(.horizontal, 16)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    self.row(row.page, first: row.id == rows.first?.id, edit, l)
                }
                .reorderable(collectionID: part)
            }
            .background(.glas(.group), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.settings.pages.\(part.rawValue)")
    }

    private func row(_ page: NavPage, first: Bool, _ edit: NavEdit, _ l: Localizer) -> some View {
        let id = page.rawValue
        let name = l.t(page.labelKey)
        let hidden = edit.hidden.contains(id)
        return HStack(spacing: 4) {
            HStack(spacing: 12) {
                Image(systemName: page.symbol).font(.system(size: 19)).foregroundStyle(.glas(.label2))
                    .frame(width: 32, height: 32)
                    .accessibilityHidden(true)
                HPWordText(name, style: .body, lineLimit: 3).foregroundStyle(.glas(.label))
            }
            .opacity(hidden ? 0.4 : 1)
            .accessibilityElement(children: .combine)
            .editSteps(name, l, back: step(id, -1, edit), forward: step(id, 1, edit))
            Spacer(minLength: 8)
            // one hidden elsewhere (an older web) can always be shown again
            if hidden || NavEdit.canHide(id) {
                EditEye(hidden: hidden, label: l.t(hidden ? "nav.editBadge.show" : "nav.editBadge.hide", ["label": .text(name)]), place: .row) {
                    save(.showPage(id, hidden))
                }
                .accessibilityIdentifier("hp.settings.pages.\(id).eye")
            }
            Image(systemName: "line.3.horizontal").font(.system(size: 18)).foregroundStyle(.glas(.label3))
                .frame(width: 32, height: 44)
                .accessibilityHidden(true)
        }
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .padding(.vertical, 4)
        .frame(minHeight: 52)
        .overlay(alignment: .top) {
            if !first { Rectangle().fill(.glas(.sep)).frame(height: 0.5).padding(.leading, 60).accessibilityHidden(true) }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.settings.pages.\(id)")
    }

    /// One place up or down for VoiceOver and the keyboard.
    private func step(_ id: String, _ dir: Int, _ edit: NavEdit) -> (() -> Void)? {
        edit.step(id, by: dir).map { to in { save(.movePage(id, to: to.part, before: to.before)) } }
    }

    private func save(_ step: LayoutEdit) {
        withAnimation(.snappy) { _ = session.updateLayout(step) }
    }
}
