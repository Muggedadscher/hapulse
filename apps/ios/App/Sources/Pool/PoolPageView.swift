import SwiftUI
import HAPulseKit
import HAPulseUI

/// The pool page (web `pages/Pool.tsx`, Glas): the pump with its mode, the daily filter time, the manual run, runtime
/// and consumption, the runtime of the last days, and for admins the controller itself. On the iPad two columns. What
/// the pump's automation goes by (battery, sun, schedule) is behind "Details" at the filter time, as in the web. Parts
/// whose entities a home does not have are left out.
///
/// Unlike the web it says so when the pump cannot be reached (there it counts as off), and locks what would not arrive.
struct PoolPageView: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(AppController.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var window: PoolWindow?

    var body: some View {
        let l = model.localizer
        TimelineView(.everyMinute) { context in
            let now = max(context.date, Date.now)
            PageScroll {
                if let pool = session.pool {
                    cards(pool, now)
                } else if session.loaded {
                    HPCard {
                        ChipWindowEmpty(icon: "lucide.waves", title: l.t("pool.notConfigured.title"), text: l.t("pool.notConfigured.desc"))
                    }
                } else {
                    PagePlaceholder(.pool)
                }
            }
        }
        .hpArrives(session.loaded)
        .remembersPage("pool", complete: session.pool != nil)
        .sheet(item: $window) { open in
            switch open {
            case .details: PoolDetailsWindow { window = nil }.hpZoomTarget(open.source).hpFeedback()
            case .start: PoolStartWindow { window = nil }.hpZoomTarget(open.source).hpFeedback()
            }
        }
        // a keyboard shortcut can change the page under the open sheet
        .onChange(of: nav.selection) { window = nil }
        .task(id: Request(day: PoolRuntimeStore.key(runtime), connected: connected)) {
            guard connected, runtime != nil else { return }
            await runtimes.load(session)
            if !Task.isCancelled, !app.isDemo, runtimes.phase != .failed { LastOverview.keep(poolChart: hasRun) }
        }
        .onChange(of: runtime) { runtimes.follow(runtime) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.poolPage")
    }

    private var runtime: HAEntity? { session.entities[Pool.ID.runtimeToday] }

    private var connected: Bool {
        if case .connected = session.status { true } else { false }
    }

    private struct Request: Equatable {
        let day: String
        let connected: Bool
    }

    private var runtimes: PoolRuntimeStore { session.poolRuntimes }
    private var hasRun: Bool { runtimes.days.contains { $0.value > 0 } }

    /// The days of the chart; before they are in, its place if it was there the last time. In the winter the pump rests for
    /// months: no empty chart then.
    private func chart(_ now: Date, wide: Bool) -> PoolChartCard? {
        if runtimes.phase == .ready, hasRun { return PoolChartCard(days: runtimes.days, now: now, wide: wide, blank: false) }
        guard runtimes.phase == .loading, app.isDemo || LastOverview.poolChart else { return nil }
        return PoolChartCard(days: PoolRuntimeStore.blank(now: now), now: now, wide: wide, blank: true)
    }

    @ViewBuilder
    private func cards(_ pool: PoolState, _ now: Date) -> some View {
        PoolTafel(pool: pool, choosing: window?.isStart == true) { window = .start(source: nil) }
        if sizeClass == .regular, !typeSize.isAccessibilitySize {
            // two columns that end on one line; what is a list gives its rows a little room
            let hasFilter = pool.target != nil || hasDetails(pool), rows = pool.figures.count
            let admin = 1 + (pool.bypass == nil ? 0 : 1) + (pool.canRestart == nil ? 0 : 1)
            OverviewGrid(maxColumns: 2, flex: (hasFilter ? [.fixed] : []) + [.fixed]
                + (rows > 0 ? [.stretch(CardFlex.spread * Double(rows))] : [])
                + (session.isAdmin ? [.stretch(CardFlex.spread * Double(admin))] : [])) {
                filter(pool, now)
                manual(pool)
                PoolFiguresCard(pool: pool)
                if session.isAdmin { PoolAdminCard(pool: pool) }
            }
            .environment(\.hpLevel, true)
            chart(now, wide: true)
        } else {
            filter(pool, now)
            manual(pool)
            PoolFiguresCard(pool: pool)
            chart(now, wide: false)
            if session.isAdmin { PoolAdminCard(pool: pool) }
        }
    }

    private func hasDetails(_ pool: PoolState) -> Bool { pool.battery != nil || pool.sun != nil || pool.schedule != nil }

    @ViewBuilder
    private func filter(_ pool: PoolState, _ now: Date) -> some View {
        if let target = pool.target {
            PoolFilterCard(pool: pool, target: target, now: now) { window = .details(source: PoolFilterCard.source) }
        } else if hasDetails(pool) {
            // without a daily target there is no card whose head could lead there
            Button { window = .details(source: PoolFilterCard.source) } label: {
                PoolCard { PoolRow(icon: "lucide.calendar-clock", title: model.localizer.t("pool.details.title"), chevron: true) }
            }
            .buttonStyle(HPPressButtonStyle(pointer: .tile))
            .hpZoomSource(PoolFilterCard.source)
        }
    }

    private func manual(_ pool: PoolState) -> some View {
        PoolManualCard(pool: pool) { window = .start(source: PoolManualCard.source) }
    }
}

/// The window the page holds open, and the place it grows out of.
enum PoolWindow: Identifiable, Equatable {
    case details(source: String?)
    case start(source: String?)

    var id: String { isStart ? "start" : "details" }
    var isStart: Bool { if case .start = self { true } else { false } }
    var source: String? {
        switch self { case .details(let s), .start(let s): s }
    }
}

/// The daily filter time (web `PoolTargetCard`): how much is done, when the pump has to start at the latest, the target
/// and until when.
struct PoolFilterCard: View {
    static let source = "pool.details"
    let pool: PoolState
    let target: PoolState.Target
    let now: Date
    let onDetails: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let l = model.localizer
        let text = PoolText(l)
        let status = target.status(now)
        let reached = status == .reached
        let details = pool.battery != nil || pool.sun != nil || pool.schedule != nil
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(spacing: 18))
        VStack(alignment: .leading, spacing: 6) {
            HPCardHead(l.t("pool.target.title"), icon: "lucide.hourglass", link: details ? l.t("pool.details.title") : nil,
                       action: details ? onDetails : nil)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("hp.pool.details")
            PoolCard {
                layout {
                    PoolGauge(fraction: target.fraction, size: 128, tone: reached ? .green : .teal) {
                        let done = l.number(target.runtime ?? 0)
                        (Text(verbatim: target.runtime == nil ? "—" : done) + Text(verbatim: target.runtime == nil ? "" : " h").font(.hp(.footnote)))
                            .hpText(.title2)
                            .monospacedDigit()
                            .foregroundStyle(reached ? HPTone.green.ink : pool.pump == .on ? HPTone.teal.ink : AnyShapeStyle(.glas(.label)))
                            .hpCounting(done)
                        Text(verbatim: "/ " + text.hours(target.hours)).hpText(.footnote).foregroundStyle(.glas(.label2))
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(l.t("pool.target.title"))
                    .accessibilityValue(text.progress(target) ?? "—")
                    .accessibilityIdentifier("hp.pool.target.ring")
                    VStack(alignment: .leading, spacing: 6) {
                        PoolChipLabel(text: text.status(status), ok: reached)
                        if let line = pool.targetLine(now) {
                            Text(text.line(line)).hpText(.footnote).foregroundStyle(.glas(.label2))
                        }
                        Text(l.t("pool.target.goal")).hpText(.footnote).foregroundStyle(.glas(.label2))
                            .padding(.top, 4)
                            .accessibilityHidden(true)
                        PoolStepper(value: target.hours, range: PoolStepper.range(target.range.min, target.range.max), label: l.t("pool.target.goal"),
                                    text: { text.hours($0) }, next: { target.range.next($0, up: $1, grid: true) }) { session.setPoolTarget($0) }
                            .accessibilityIdentifier("hp.pool.target.goal")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(16)
                if let finishBy = target.finishBy {
                    PoolHairline()
                    PoolLine(title: l.t("pool.target.finishBy")) {
                        PoolStepper(value: Double(finishBy), range: Double(Pool.finishRange.lowerBound)...Double(Pool.finishRange.upperBound),
                                    label: l.t("pool.target.finishBy"), text: { text.time(minutes: Int($0)) },
                                    next: { Pool.shiftFinishBy(Int($0), later: $1).map(Double.init) }) { session.setPoolFinishBy(Int($0)) }
                            .accessibilityIdentifier("hp.pool.target.finishBy")
                    }
                }
            }
            .hpZoomSource(Self.source)
            PoolNote(text.note(pool))
        }
    }
}

/// The manual run (web `ManualTimerCard`): what is left of it with "Stop", or the button that starts one; below the
/// length of a run started by Siri or the button at the pump.
struct PoolManualCard: View {
    static let source = "pool.start"
    let pool: PoolState
    let onStart: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer
        let text = PoolText(l)
        let running = pool.timer.state != .idle
        VStack(alignment: .leading, spacing: 6) {
            HPCardHead(l.t("pool.manual.title"), icon: "lucide.timer")
            PoolCard {
                Group {
                    if running {
                        countdown(l, text).transition(.opacity.combined(with: .scale(scale: 0.96)))
                    } else {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(l.t("pool.manual.idle")).hpText(.body).foregroundStyle(.glas(.label2))
                            PoolWideButton(title: l.t("pool.manual.startTitle"), icon: "lucide.play", action: onStart)
                                .hpZoomSource(Self.source)
                                .disabled(!pool.canStartManual)
                                .accessibilityIdentifier("hp.pool.start")
                        }
                        .transition(.opacity)
                    }
                }
                .padding(16)
                if let siri = pool.siriMinutes {
                    PoolHairline()
                    PoolLine(title: l.t("pool.manual.siriLabel"), detail: l.t("pool.manual.siriDesc")) {
                        PoolStepper(value: Double(siri), range: Double(Pool.manualRange.lowerBound)...Double(Pool.manualRange.upperBound),
                                    label: l.t("pool.manual.siriLabel"), text: { text.duration(Int($0)) },
                                    next: { Pool.nextManual(Int($0), up: $1).map(Double.init) }) { session.setPoolSiriMinutes(Int($0)) }
                            .accessibilityIdentifier("hp.pool.siri")
                    }
                }
            }
            .hpAnimation(HPMotion.smooth, value: running)
            if !pool.reachable { PoolNote(l.t("pool.manual.unreachable")) }
        }
    }

    private func countdown(_ l: Localizer, _ text: PoolText) -> some View {
        VStack(spacing: 12) {
            // a paused timer stands still
            TimelineView(.periodic(from: .now, by: pool.timer.state == .active ? 1 : 60)) { context in
                let left = text.countdown(pool.timer.remaining(context.date))
                PoolGauge(fraction: pool.timer.fraction(context.date), size: 148, follow: .linear(duration: 1)) {
                    Text(verbatim: left.value).hpText(.title1, weight: .semibold)
                        .monospacedDigit()
                        .foregroundStyle(HPTone.teal.ink)
                        .hpCounting(left.value)
                    Text(left.unit).hpText(.footnote).foregroundStyle(.glas(.label2))
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(l.t("pool.manual.title"))
                .accessibilityValue("\(left.value) \(left.unit)")
                .accessibilityIdentifier("hp.pool.timer")
            }
            if let end = pool.timer.finishesAt {
                Text(text.runsUntil(end, now: .now)).hpText(.body).foregroundStyle(.glas(.label2))
            }
            PoolWideButton(title: l.t("pool.manual.stop"), icon: "lucide.square") { session.stopPoolManual() }
                // a timer started past the mode has no mode to go back from
                .disabled(pool.mode.option(.auto) == nil || pool.mode.tone != .manual)
                .accessibilityIdentifier("hp.pool.stop")
        }
        .frame(maxWidth: .infinity)
    }
}

/// Runtime and consumption (web `PoolDataCard`): each opens its history.
struct PoolFiguresCard: View {
    let pool: PoolState
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav

    var body: some View {
        let l = model.localizer
        if !pool.figures.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HPCardHead(l.t("pool.data.title"), icon: "lucide.zap")
                PoolCard(rows: true) {
                    ForEach(pool.figures) { figure in
                        let row = PoolRow(icon: figure.id == Pool.ID.runtimeToday ? "lucide.clock" : "lucide.zap", title: l.t(figure.key),
                                          value: value(figure, l), chevron: figure.numeric)
                            .hpFillsRow()
                        VStack(alignment: .leading, spacing: 0) {
                            if figure.id != pool.figures.first?.id { PoolHairline(inset: 50) }
                            if figure.numeric {
                                Button { nav.showDetail(figure.id, from: "pool.\(figure.id)") } label: { row.contentShape(Rectangle()) }
                                    .buttonStyle(.plain)
                                    .hpPointer(.row)
                                    .hpZoomSource("pool.\(figure.id)")
                                    .accessibilityIdentifier("hp.pool.figure.\(figure.key)")
                            } else {
                                row
                            }
                        }
                    }
                }
            }
        }
    }

    private func value(_ figure: PoolState.Figure, _ l: Localizer) -> String {
        EntityDisplay.formatState(figure.entity, locale: l.locale.rawValue, label: session.stateWord(l))
    }
}

/// How long the pump ran on each of the last days (web `PoolChartCard`); a touched day stands above the columns.
struct PoolChartCard: View {
    let days: [Pool.DayRuntime]
    let now: Date
    let wide: Bool
    /// The days' names stand there, their values are still to come.
    let blank: Bool
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    /// today until another day is touched
    @State private var chosen: Date?

    var body: some View {
        let l = model.localizer
        let text = PoolText(l)
        let index = days.firstIndex { $0.start == chosen } ?? days.count - 1
        if days.indices.contains(index) {
            let day = days[index]
            // a day Home Assistant knows nothing about is not one without a run
            let value = blank ? "8:00" : day.hasData ? text.runtime(day.value) : "—"
            HPSection(HPCardHead(l.t("pool.chart.title"), icon: "lucide.chart-column")) {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(text.day(day, now: now)).hpText(.footnote).foregroundStyle(.glas(.label2))
                        (Text(verbatim: value).foregroundStyle(.glas(.label))
                         + Text(verbatim: " h").font(.hp(.headline)).foregroundStyle(.glas(.label2)))
                            .hpText(.figure)
                            .monospacedDigit()
                            .hpCounting(value)
                            .valueToCome(blank)
                    }
                    .accessibilityHidden(true)
                    HPColumnChart(days.map { .init(value: $0.value, label: text.dayShort($0)) },
                                  selected: Binding(get: { index }, set: { chosen = days.indices.contains($0) ? days[$0].start : nil }),
                                  tone: .teal, height: wide ? 130 : 112, spacing: wide ? 16 : 7, label: l.t("pool.chart.title"),
                                  valueText: blank ? l.t("common.loading") : "\(text.day(day, now: now)): \(value) h", blank: blank) { session.feel(.tick) }
                        .allowsHitTesting(!blank)
                        .accessibilityIdentifier("hp.pool.chart")
                }
            }
        }
    }
}

/// The controller itself, past mode and schedule (web `PoolAdminCard`), for admins only.
struct PoolAdminCard: View {
    let pool: PoolState
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @State private var asking = false

    var body: some View {
        let l = model.localizer
        VStack(alignment: .leading, spacing: 6) {
            HPCardHead(l.t("pool.admin.title"), icon: "lucide.shield-check")
            PoolCard(rows: true) {
                row("lucide.power", l.t("pool.admin.pump"), pool.pump, "hp.pool.admin.pump") { session.setPoolPump(on: $0) }
                if let bypass = pool.bypass {
                    VStack(alignment: .leading, spacing: 0) {
                        PoolHairline(inset: 50)
                        row("lucide.unplug", l.t("pool.admin.bypass"), bypass, "hp.pool.admin.bypass") { session.setPoolBypass(on: $0) }
                    }
                }
                if let canRestart = pool.canRestart {
                    VStack(alignment: .leading, spacing: 0) {
                        PoolHairline(inset: 50)
                        Button { asking = true } label: {
                            HStack(spacing: 12) {
                                HPIcon("lucide.rotate-ccw", size: 22, strokeWidth: 1.75)
                                Text(l.t("pool.admin.restart")).hpText(.body)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .foregroundStyle(.glas(canRestart ? .redInk : .label3))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .frame(minHeight: 52)
                            .hpFillsRow()
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .hpPointer(.row)
                        .disabled(!canRestart)
                        .accessibilityIdentifier("hp.pool.admin.restart")
                    }
                }
            }
        }
        .alert(l.t("pool.admin.restart"), isPresented: $asking) {
            Button(l.t("glas.sheet.cancel"), role: .cancel) {}
            Button(l.t("glas.pool.restartAction"), role: .destructive) { session.restartPoolController() }
        } message: {
            Text(l.t("pool.admin.restartConfirm"))
        }
    }

    private func row(_ icon: String, _ title: String, _ power: Pool.Power, _ id: String, _ set: @escaping @MainActor (Bool) -> Void) -> some View {
        let reachable = power != .unreachable
        return HStack(spacing: 12) {
            HPIcon(icon, size: 22, strokeWidth: 1.75).foregroundStyle(.glas(reachable ? .label2 : .label3))
            Toggle(title, isOn: Binding(get: { power == .on }, set: { set($0) }))
                .hpSwitch()
                .hpText(.body)
                .foregroundStyle(.glas(reachable ? .label : .label3))
                .disabled(!reachable)
                .accessibilityIdentifier(id)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
        .hpFillsRow()
    }
}
