import SwiftUI
import HAPulseKit
import HAPulseUI

/// The detail of a device in the inspector (iPad) or sheet (iPhone): head, state, switch and brightness, the day's
/// on/off history. Stage 2 shows the frame; the full detail with real history follows with the HA client.
struct DeviceDetail: View {
    let device: ShellDevice
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(AppController.self) private var app
    @Environment(WindowNav.self) private var nav
    /// The level while the finger is on the slider; committed to the model on release.
    @State private var dragLevel: Double?
    /// Gives the slider back to the device's state if Home Assistant does not answer.
    @State private var holdTask: Task<Void, Never>?
    /// The finger is on the slider: a report from Home Assistant does not move it then.
    @State private var dragging = false
    /// A change without a finger (VoiceOver, the slider settling after release) is sent once it rests.
    @State private var settleTask: Task<Void, Never>?
    /// The level sent last: the same value is not sent twice (web: sent only when it changed).
    @State private var sentLevel: Double?

    var body: some View {
        let l = model.localizer
        let d = device
        ScrollView {
            VStack(spacing: 0) {
                // one head: symbol, name, state with the time of the last change, room, switch. A scene or button has no
                // state (it is the time it last ran); what only measures shows its value large below
                let switches = EntityDisplay.isToggleable(d.domain)
                TimelineView(.everyMinute) { context in
                    let when = session.entities[d.id].map { e in
                        // the demo home: the last change of the day shown below
                        let since = app.isDemo && switches ? demoDay.last?.start ?? e.lastChanged : e.lastChanged
                        return ChipWindows.relativeTime(l, since: since, now: max(context.date, Date.now))
                    }
                    VStack(spacing: 0) {
                        HPDetailHeader(icon: d.icon, title: d.shortName,
                                       // the slider beside its title says the percent
                                       subtitle: switches ? [d.stateText(l, session, withLevel: !d.dimmable), when].compactMap { $0 }.joined(separator: " · ") : d.room,
                                       caption: switches ? d.room : nil, tone: d.isOn ? d.tone : nil,
                                       closeLabel: l.t("common.close"), onClose: { nav.detailID = nil }) {
                            if switches {
                                Toggle(d.name, isOn: Binding(get: { d.isOn }, set: { _ in session.toggle(d.id) }))
                                    .hpSwitch(showsLabel: false)
                                    .disabled(!d.canSwitch)
                                    .accessibilityIdentifier("hp.detail.switch")
                            }
                        }
                        .accessibilityIdentifier("hp.scene.sheet")
                        if !switches, !ShellDevice.runnable.contains(d.domain) {
                            HPDetailValue(d.stateText(l, session), when: when)
                                .padding(.horizontal, 16)
                                .padding(.bottom, 12)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 24) {
                    if d.dimmable {
                        // the slider of iOS (thumb, track, VoiceOver steps) with the percent beside the title
                        let level = dragLevel ?? d.level ?? 0
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(l.t("cards.light.brightness")).hpText(.title3).foregroundStyle(.glas(.label))
                                Spacer(minLength: 8)
                                let percent = l.number(level, maxDecimals: 0) + " %"
                                Text(percent)
                                    .hpText(.title3).monospacedDigit().foregroundStyle(.glas(.label2))
                                    // under the finger the number follows at once, else it counts
                                    .hpCounting(percent, animates: dragLevel == nil)
                                    .accessibilityHidden(true)
                            }
                            Slider(value: Binding(get: { level }, set: { v in
                                       dragLevel = v.rounded()
                                       // without a finger (VoiceOver's adjust, the thumb settling after release):
                                       // send when the value rests, not on every frame (iOS 27.2 called this ~15×)
                                       if !dragging { settle(d.id) }
                                   }),
                                   // no `step`: with one, iOS 27 draws a tick for every percent under the track
                                   in: 0...100) {
                                Text(l.t("cards.light.brightness"))
                            } onEditingChanged: { editing in
                                dragging = editing
                                if !editing { settle(d.id, after: .zero) }
                            }
                            .tint(HPTone.yellow.fill)
                            .accessibilityValue(l.number(level, maxDecimals: 0) + " %")
                            .accessibilityIdentifier("hp.detail.brightness")
                        }
                    }
                    // the day's history needs Home Assistant's history API (detail stage); until then only the demo
                    // shows a fixed day, a real device shows none rather than a made-up one
                    if app.isDemo, switches {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(l.t("entityDetail.activity")).hpText(.title3).foregroundStyle(.glas(.label))
                                .accessibilityAddTraits(.isHeader)
                            HPOnOffBar(segments: demoDay, onLabel: l.t("cards.sensor.on"), tone: d.tone, locale: Locale(identifier: l.locale.rawValue))
                            ActivityList(segments: demoDay, tone: d.tone)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .background(.glas(.card))
        .onChange(of: device.level) {
            sentLevel = nil
            guard !dragging else { return }
            holdTask?.cancel()
            dragLevel = nil
        }
    }

    /// Sends the level when the finger leaves the slider; the slider keeps it until Home Assistant reports it (at
    /// most 4 s).
    private func settle(_ id: String, after delay: Duration = .milliseconds(400)) {
        settleTask?.cancel()
        settleTask = Task {
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled, !dragging, let dragLevel else { return }
            commit(id, dragLevel)
        }
    }

    private func commit(_ id: String, _ value: Double) {
        let value = value.rounded()
        guard value != sentLevel, value != device.level?.rounded() else { return }
        sentLevel = value
        session.setLevel(id, value)
        holdTask?.cancel()
        holdTask = Task {
            try? await Task.sleep(for: .seconds(4))
            // no answer: the slider goes back and the same value may be sent again
            if !Task.isCancelled { dragLevel = nil; sentLevel = nil }
        }
    }

    /// A fixed day of the demo home.
    private static let demoNow = (try? DemoHome.load().now) ?? .now

    private var demoDay: [HPOnOffSegment] {
        let end = Date.now
        let start = end.addingTimeInterval(-24 * 3600)
        func at(_ h: Double) -> Date { start.addingTimeInterval(h * 3600) }
        // what the user switches here comes after the demo's own fixed clock: one more change at the end
        let switched = session.entities[device.id].flatMap { $0.lastChanged > Self.demoNow ? $0.lastChanged : nil }
        let wasOn = switched == nil ? device.isOn : !device.isOn
        var day = [HPOnOffSegment(start: at(0), end: at(7), state: .off),
                   HPOnOffSegment(start: at(7), end: at(8.5), state: .on),
                   HPOnOffSegment(start: at(8.5), end: at(18), state: .off)]
        let last = switched ?? end
        if wasOn {
            day.append(HPOnOffSegment(start: at(18), end: last, state: .on))
        } else {
            day += [HPOnOffSegment(start: at(18), end: at(23), state: .on), HPOnOffSegment(start: at(23), end: last, state: .off)]
        }
        if let switched { day.append(HPOnOffSegment(start: switched, end: end, state: device.isOn ? .on : .off)) }
        return day
    }
}

/// The last changes under the on/off bar, newest first (web `ActivityList`): per day a title ("Heute · 9. Dezember
/// 2026"), per change a dot, the state and the time; six, the rest behind "show more".
struct ActivityList: View {
    let segments: [HPOnOffSegment]
    let tone: HPTone
    @Environment(AppModel.self) private var model
    @State private var expanded = false

    private static let collapsed = 6

    /// The changes by day; the first stretch is no change, it only started with the shown time.
    private func days(_ calendar: Calendar) -> [(day: Date, rows: [HPOnOffSegment])] {
        var last: HPOnOffSegment.State?
        var changes: [HPOnOffSegment] = []
        for s in segments {
            if let last, last != s.state { changes.append(s) }
            last = s.state
        }
        let shown = Array(changes.reversed().prefix(expanded ? changes.count : Self.collapsed))
        var out: [(day: Date, rows: [HPOnOffSegment])] = []
        for s in shown {
            let day = calendar.startOfDay(for: s.start)
            if out.last?.day == day { out[out.count - 1].rows.append(s) } else { out.append((day, [s])) }
        }
        return out
    }

    private var count: Int { zip(segments, segments.dropFirst()).filter { $0.state != $1.state }.count }

    var body: some View {
        let l = model.localizer
        let locale = Locale(identifier: l.locale.rawValue)
        let calendar = Calendar.current
        VStack(alignment: .leading, spacing: 12) {
            if count == 0 {
                Text(l.t("entityDetail.activityEmpty")).hpText(.subhead).foregroundStyle(.glas(.label2))
            }
            ForEach(days(calendar), id: \.day) { group in
                VStack(alignment: .leading, spacing: 6) {
                    Text(title(group.day, l, locale, calendar)).hpText(.footnote, weight: .semibold).foregroundStyle(.glas(.label2))
                        .accessibilityAddTraits(.isHeader)
                    VStack(spacing: 0) {
                        ForEach(Array(group.rows.enumerated()), id: \.element.id) { i, s in
                            if i > 0 { Divider().padding(.leading, 20) }
                            row(s, l, locale)
                        }
                    }
                }
            }
            if count > Self.collapsed {
                Button(l.t(expanded ? "entityDetail.showLess" : "entityDetail.showMore")) { expanded.toggle() }
                    .hpText(.subhead, weight: .semibold)
                    .foregroundStyle(.accentPart(.accentInk))
                    .frame(minHeight: 44)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.detail.activity")
    }

    private func row(_ s: HPOnOffSegment, _ l: Localizer, _ locale: Locale) -> some View {
        HStack(spacing: 12) {
            Circle().fill(s.state == .on ? tone.fill : AnyShapeStyle(.glas(.fill2))).frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text(word(s.state, l)).hpText(.body).foregroundStyle(.glas(.label))
            Spacer(minLength: 8)
            Text(s.start.formatted(.dateTime.hour().minute().locale(locale))).hpText(.subhead).foregroundStyle(.glas(.label2))
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    private func word(_ state: HPOnOffSegment.State, _ l: Localizer) -> String {
        switch state {
        case .on: l.t("cards.sensor.on")
        case .off: l.t("cards.sensor.off")
        case .unavailable: l.t("entityState.unavailable")
        }
    }

    private func title(_ day: Date, _ l: Localizer, _ locale: Locale, _ calendar: Calendar) -> String {
        let date = day.formatted(.dateTime.day().month(.wide).year().locale(locale))
        if calendar.isDateInToday(day) { return "\(l.t("entityDetail.today")) · \(date)" }
        if calendar.isDateInYesterday(day) { return "\(l.t("entityDetail.yesterday")) · \(date)" }
        return date
    }
}
