import SwiftUI
import HAPulseKit
import HAPulseUI

/// The overview's "Recent activity" (web `ActivityCard` in Glas): the five devices that changed last, each with what
/// happened and when. A tap opens the device (the web's rows open nothing).
struct ActivityCard: View {
    let items: [RecentActivity.Item]
    @Environment(AppModel.self) private var model
    @Environment(WindowNav.self) private var nav

    @MainActor static func items(_ session: HomeSession, _ l: Localizer) -> [RecentActivity.Item] {
        RecentActivity.list(Array(session.visibleEntities.values), l, session.stateTranslations) {
            session.settings.ownName($0.entityId) ?? $0.friendlyName
        }
    }

    var body: some View {
        let l = model.localizer
        VStack(alignment: .leading, spacing: 6) {
            HPCardHead(l.t("home.activity.title"), icon: "lucide.activity")
            HPListGroup(separatorInset: 56) {
                ForEach(items) { item in
                    let source = "activity.\(item.id)"
                    let time = item.at.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: l.locale.rawValue)))
                    Button { nav.showDetail(item.id, from: source) } label: {
                        HStack(spacing: 0) {
                            HPIcon(item.icon, size: 22, strokeWidth: 1.75).foregroundStyle(.glas(.label2))
                                .frame(width: 24, alignment: .leading)
                                .padding(.trailing, 16)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(verbatim: item.name).hpText(.body).foregroundStyle(.glas(.label)).lineLimit(1)
                                Text(verbatim: item.text).hpText(.subhead).foregroundStyle(.glas(.label2)).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Text(verbatim: time).hpText(.subhead).monospacedDigit().foregroundStyle(.glas(.label2))
                                .padding(.leading, 8)
                                .accessibilityLabel(l.t("home.activity.atTimeAria", ["time": .text(time)]))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .frame(minHeight: 60)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .hpPointer(.row)
                    .hpMenuRow()
                    .hpZoomSource(source)
                    .entityMenu(item.id, source: source)
                    .accessibilityIdentifier("hp.activity.\(item.id)")
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.activity")
    }
}
