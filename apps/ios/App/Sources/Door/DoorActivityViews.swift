import SwiftUI
import HAPulseKit
import HAPulseUI
import SentinelKit

/// The newest lines of the door's activity; "Alle" opens the last ten days.
struct DoorActivityCard: View {
    let name: String
    let camera: DoorCamera?
    let onAll: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    /// "Alle" shows the rest
    static let rows = 5

    var body: some View {
        let l = model.localizer
        let all = session.door.activity
        VStack(alignment: .leading, spacing: 6) {
            HPCardHead(l.t("door.activity"), icon: "lucide.history", link: all.isEmpty ? nil : l.t("door.all"), action: onAll)
            if all.isEmpty, !session.door.activityLoaded {
                GreyRows(count: Self.rows, minHeight: 58, sub: true).waits(l.t(session.door.activityNote))
            } else if all.isEmpty {
                HPCard {
                    Text(l.t(session.door.activityNote)).hpText(.subhead).foregroundStyle(.glas(.label2))
                }
            } else {
                DoorActivityList(rows: Array(all.prefix(Self.rows)), camera: camera, surface: .card)
            }
            if session.door.activityLoaded, !session.door.activityFailed, !named { PoolNote(l.t("door.activityOnlyOpenings")) }
        }
        .hpZoomSource(DoorWindow.activity.zoomID)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.door.activity")
    }

    /// The controller's events reach Home Assistant's logbook, so wrong fingers and lockouts are here too.
    private var named: Bool {
        session.door.stem != nil ? session.doorLogAutomation?.state == "on" : session.door.fromAutomation
    }
}

/// Lines of the activity by day, on one surface.
struct DoorActivityList: View {
    let rows: [Door.Activity]
    let camera: DoorCamera?
    let surface: GlasColor
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let l = model.localizer, t = DoorText(l), names = session.personNames
        let guests = Set(Door.guests(session.door.list, now: Date.now.timeIntervalSince1970 * 1000).map(\.name))
        TimelineView(.everyMinute) { context in
            let days = t.days(rows, now: max(context.date, .now))
            VStack(alignment: .leading, spacing: 0) {
                ForEach(days, id: \.title) { day in
                    Text(verbatim: day.title).hpText(.footnote, weight: .semibold).foregroundStyle(.glas(.label2))
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(Array(day.rows.enumerated()), id: \.offset) { i, a in
                        if i > 0 { PoolHairline(inset: 64) }
                        line(a, t.row(a, names: names), guest: a.person.map(guests.contains) ?? false, t, l)
                    }
                }
            }
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.glas(surface), in: shape)
            .clipShape(shape)
        }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: surface == .card ? 26 : 22, style: .continuous) }

    @ViewBuilder
    private func line(_ a: Door.Activity, _ r: DoorText.Row, guest: Bool, _ t: DoorText, _ l: Localizer) -> some View {
        if a.kind == .ring, let camera {
            let at = Int64(a.at)
            Button {
                // from the window with all lines: that one goes first
                if surface != .card { dismiss() }
                nav.openCamera(CameraMoment(camera: camera.id, at: a.at - 10_000, place: "door"))
            } label: {
                row(r, guest: guest, time: t.time(a.date), l) {
                    RingThumb(client: camera.client, camera: camera.id, at: at)
                    chevron
                }
            }
            .buttonStyle(.plain)
            .hpPointer(.row)
            .accessibilityLabel(Text(verbatim: "\(l.t("door.act.ringAria", ["time": .text(t.time(a.date))])). \(r.sub)"))
            .accessibilityIdentifier("hp.door.ring")
        } else {
            row(r, guest: guest || r.guest, time: t.time(a.date), l) { EmptyView() }
                .accessibilityElement(children: .combine)
        }
    }

    private var chevron: some View { HPIcon("lucide.chevron-right", size: 17, strokeWidth: 2).foregroundStyle(.glas(.label3)) }

    /// - Parameter extra: the picture and the chevron of a ring, the time stands between them
    private func row<Extra: View>(_ r: DoorText.Row, guest: Bool, time: String, _ l: Localizer, @ViewBuilder extra: () -> Extra) -> some View {
        HStack(spacing: 12) {
            DoorLead(r.lead)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text(verbatim: r.title).hpText(.body).foregroundStyle(.glas(.label))
                    if guest {
                        Text(l.t("door.act.guest")).hpText(.caption1, weight: .semibold).foregroundStyle(.glas(.label2))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(.glas(.fill), in: Capsule())
                    }
                }
                if !r.sub.isEmpty { Text(verbatim: r.sub).hpText(.footnote).foregroundStyle(.glas(.label2)) }
                if typeSize.isAccessibilitySize { Text(verbatim: time).hpText(.footnote).monospacedDigit().foregroundStyle(.glas(.label2)) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            DoorTrailing(time: typeSize.isAccessibilitySize ? nil : time, extra: extra)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 58)
        .contentShape(Rectangle())
    }
}

/// What stands at the end of a line: the picture of a ring, the time, the chevron.
private struct DoorTrailing<Extra: View>: View {
    let time: String?
    @ViewBuilder let extra: Extra

    init(time: String?, extra: () -> Extra) {
        self.time = time
        self.extra = extra()
    }

    var body: some View {
        Group(subviews: extra) { parts in
            if let picture = parts.first { picture }
            if let time { Text(verbatim: time).hpText(.body).monospacedDigit().foregroundStyle(.glas(.label2)).fixedSize() }
            ForEach(parts.dropFirst()) { $0 }
        }
    }
}

/// All lines of the last ten days, filtered (`DoorWindow.activity`).
struct DoorActivityWindow: View {
    let name: String
    let camera: DoorCamera?
    let onClose: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @State private var filter = Door.ActivityFilter.all

    var body: some View {
        let l = model.localizer
        let rows = session.door.activity.filter { Door.matches($0, filter) }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HPSegment(Door.ActivityFilter.allCases.map { HPSegmentOption($0, title: l.t("door.filter.\($0.rawValue)")) },
                              selection: $filter, label: l.t("door.activity"))
                        .accessibilityIdentifier("hp.door.activity.filter")
                    VStack(alignment: .leading, spacing: 6) {
                        if session.door.activity.isEmpty, !session.door.activityLoaded {
                            GreyRows(count: 8, minHeight: 58, surface: .group, sub: true).waits(l.t(session.door.activityNote))
                        } else if rows.isEmpty {
                            PoolCard {
                                Text(l.t(session.door.activity.isEmpty ? session.door.activityNote : "door.activityEmpty")).hpText(.subhead).foregroundStyle(.glas(.label2)).padding(16)
                            }
                            .environment(\.poolInWindow, true)
                        } else {
                            DoorActivityList(rows: rows, camera: camera, surface: .group)
                        }
                        PoolNote(l.t("door.activityFoot"))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .navigationTitle(l.t("door.activity"))
            .navigationSubtitle(name)
            .modifier(DoorWindowFrame(onClose: onClose))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hp.door.activityWindow")
        }
        .onChange(of: filter) { session.feel(.tick) }
    }
}

/// The bar of the page's windows: title in the middle, × on the left, the colour of a sheet.
struct DoorWindowFrame: ViewModifier {
    let onClose: () -> Void
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            .navigationBarTitleDisplayMode(.inline)
            .background(.glas(.sheetSolid))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close, action: onClose)
                        .tint(.primary)
                        .accessibilityLabel(model.localizer.t("common.close"))
                }
            }
    }
}
