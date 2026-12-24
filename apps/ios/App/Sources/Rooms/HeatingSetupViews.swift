import HAPulseKit
import HAPulseUI
import SwiftUI

/// The windows of a room's heating plan that outlive the card they were opened from: with the new plan the setup's card
/// goes, the window stays. The room's page shows them.
enum HeatingSheet: Identifiable {
    case setup(HeatingSetup.Room)
    /// the comfort times of the room with this area
    case times(String)

    var id: String {
        switch self {
        case .setup(let room): "setup.\(room.areaId)"
        case .times(let area): "times.\(area)"
        }
    }
}

/// Under a room's thermostats while no plan controls them (admins, web `HeatingSetupCard`): set one up, or say that this
/// room needs none; then the card stays small with the way back.
struct HeatingSetupCard: View {
    let room: HeatingSetup.Room
    let setUp: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @State private var busy = false

    var body: some View {
        let l = model.localizer
        HPCard {
            HStack(alignment: .top, spacing: 12) {
                HPIcon("lucide.calendar-clock", size: 20, strokeWidth: 1.75).foregroundStyle(.glas(.label2))
                    .frame(width: 36, height: 36)
                    .background(.glas(.fill), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(l.t(room.skipped ? "heatingSetup.skippedTitle" : "heatingSetup.title")).hpText(.headline)
                        .foregroundStyle(.glas(.label))
                    Text(l.t(room.skipped ? "heatingSetup.skippedText" : "heatingSetup.cardText")).hpText(.subhead)
                        .foregroundStyle(.glas(.label2))
                    // side by side, with large type one below the other
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { buttons(l) }
                        VStack(alignment: .leading, spacing: 8) { buttons(l) }
                    }
                    .padding(.top, 10)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .hpAnimation(HPMotion.smooth, value: room.skipped)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.heating.setup.card")
    }

    @ViewBuilder
    private func buttons(_ l: Localizer) -> some View {
        if room.skipped {
            button(l.t("heatingSetup.unskip"), "unskip") { skip(false) }
        } else {
            button(l.t("heatingSetup.action"), "open", prominent: true, action: setUp)
            button(l.t("heatingSetup.notNeeded"), "skip") { skip(true) }
        }
    }

    private func button(_ title: String, _ id: String, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).hpText(.subhead, weight: .semibold)
                .foregroundStyle(prominent ? AnyShapeStyle(.accentPart(.onProminent)) : AnyShapeStyle(.glas(.label)))
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 16)
                .frame(minHeight: 40)
                .background(prominent ? AnyShapeStyle(.accentPart(.prominent)) : AnyShapeStyle(.glas(.fill)), in: Capsule())
                // 44 to hit
                .contentShape(Rectangle().inset(by: -2))
        }
        .buttonStyle(HPPressButtonStyle())
        .disabled(busy)
        .accessibilityIdentifier("hp.heating.setup.\(id)")
    }

    /// Puts the label "Ohne Heizplan" on the thermostats, or takes it off.
    private func skip(_ on: Bool) {
        guard !busy else { return }
        busy = true
        Task {
            do {
                try await session.skipHeatingSetup(room.thermostats, on)
                session.feel(.tap)
            } catch {
                session.notify(HAError.refused(error) ? "energy.battery.notSaved" : "toast.notConnected")
            }
            busy = false
        }
    }
}

/// The window "Heizplan einrichten" (web `HeatingSetupSheet`): which thermostats, which windows switch the heating off,
/// the two temperatures. Then the steps with a check each, and at the end the way to the times.
struct HeatingSetupSheet: View {
    let room: HeatingSetup.Room
    /// "Zeiten einstellen": the page opens them once this window has gone
    let openTimes: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hpScene) private var scene
    @State private var phase = Phase.form
    /// nil until the user chose: then the proposal holds
    @State private var thermostats: Set<String>?
    @State private var contacts: Set<String>?
    @State private var comfort: Double?
    @State private var eco: Double?
    /// what keeps the button off; nil while it is being looked up
    @State private var problems: [HeatingSetup.Problem]?
    /// how many steps are done, and how many of them the window has shown
    @State private var reached = 0
    @State private var shown = 0
    @State private var outcome: Outcome?
    @State private var runs = 0
    /// what the first try asked for: a second one, and what the end shows, must not start from what the plan has set since
    @State private var request: HeatingSetup.Request?

    private enum Phase { case form, running, failed, done }
    private enum Outcome: Equatable { case done, failed(HeatingSetup.Failure) }
    private struct Pace: Hashable {
        /// a second try counts anew, also when it ends like the first one
        var run: Int
        var reached: Int
        var ended: Bool
    }

    private static let steps = HeatingSetup.Step.allCases

    var body: some View {
        let l = model.localizer
        let connected = if case .connected = session.status { true } else { false }
        FittedSheet(title: l.t(phase == .done ? "heatingSetup.doneTitle" : "heatingSetup.title"), subtitle: room.name,
                    id: "hp.heating.setup", busy: phase == .running) {
            switch phase {
            case .form: form(l)
            case .running, .failed: progress(l)
            case .done: finished(l)
            }
        }
        .task(id: connected) {
            // offline says so by itself; back again it is worth another look
            problems = nil
            let found = await session.checkHeatingSetup(room.areaId)
            if !Task.isCancelled { problems = found }
        }
        .task(id: Pace(run: runs, reached: reached, ended: outcome != nil)) { await follow() }
    }

    // MARK: the form

    private func chosenThermostats() -> [String] {
        // an air conditioner is not chosen in advance: the plan would put it on heat
        let proposal = room.thermostats.filter { !HeatingSetup.canCool(session.entities[$0]) }
        let set = thermostats ?? Set(proposal)
        return room.thermostats.filter(set.contains)
    }

    private func offeredContacts() -> [HeatingSetup.Contact] {
        let ids = session.rooms.first { $0.id == room.areaId }?.entityIds ?? []
        return HeatingSetup.contacts(ids) { session.entities[$0] }
    }

    private func chosenContacts(_ offered: [HeatingSetup.Contact]) -> [String] {
        offered.filter { contacts?.contains($0.id) ?? $0.preselected }.map(\.id)
    }

    /// The proposal for the chosen thermostats, with what the user set.
    private func temps() -> HeatingSetup.Temps {
        var t = HeatingSetup.temps(chosenThermostats().compactMap { session.entities[$0] })
        if let comfort { t.comfort = HeatingSetup.snap(comfort, min: t.min, max: t.max, step: t.step) }
        if let eco { t.eco = HeatingSetup.snap(eco, min: t.min, max: t.max, step: t.step) }
        return t
    }

    @ViewBuilder
    private func form(_ l: Localizer) -> some View {
        let chosen = chosenThermostats(), offered = offeredContacts(), open = chosenContacts(offered), t = temps()
        heading(l.t(room.thermostats.count == 1 ? "heatingSetup.thermostat" : "heatingSetup.thermostats"), first: true)
        HPListGroup {
            ForEach(room.thermostats, id: \.self) { id in
                check(name(id), note: note(id, l), on: chosen.contains(id), id: id) {
                    thermostats = Set(chosen).symmetricDifference([id])
                }
            }
        }
        if chosen.isEmpty { GroupFoot(l.t("heatingSetup.pickThermostat"), ink: .redInk).padding(.top, 8) }
        heading(l.t("heatingSetup.offWhenOpen"))
        if offered.isEmpty {
            GroupFoot(l.t("heatingSetup.noContacts"))
        } else {
            HPListGroup {
                ForEach(offered) { contact in
                    check(name(contact.id), on: open.contains(contact.id), id: contact.id) {
                        contacts = Set(open).symmetricDifference([contact.id])
                    }
                }
            }
        }
        heading(l.t("heatingPlan.sheet.temperatures"))
        HPListGroup(separatorInset: 60) {
            temperature(.comfort, "lucide.sun", t.comfort, t, l) { comfort = $0 }
            temperature(.eco, "lucide.leaf", t.eco, t, l) { eco = $0 }
        }
        GroupFoot(l.t("heatingSetup.startTemp")).padding(.top, 8)
        Group {
            if let problem = problems?.first {
                NoteBox(text: text(problem, l), problem: true).accessibilityIdentifier("hp.heating.setup.problem")
            } else {
                NoteBox(text: l.t("heatingSetup.effectShort"))
            }
        }
        .padding(.top, 14)
        WideButton(title: l.t("heatingSetup.action")) { run() }
            .disabled(chosen.isEmpty || problems != [])
            .padding(.top, 16)
            .accessibilityIdentifier("hp.heating.setup.run")
    }

    private func heading(_ title: String, first: Bool = false) -> some View {
        Text(title).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label2))
            .padding(.horizontal, 16)
            .padding(.top, first ? 4 : 18)
            .padding(.bottom, 8)
            .accessibilityAddTraits(.isHeader)
    }

    private func name(_ id: String) -> String { session.entities[id].map { session.name(of: $0) } ?? id }

    private func note(_ id: String, _ l: Localizer) -> String? {
        let entity = session.entities[id]
        // what it is set to: the plan starts with it. Off or away it has nothing to say (web: the same)
        let target = entity.flatMap { ["off", "unavailable", "unknown"].contains($0.state) ? nil : $0.attributes["temperature"]?.number }
        let parts = [session.device(id)?.stateText(l, session), target.map { "\(HeatingText(l).temperature($0)) °C" },
                     HeatingSetup.canCool(entity) ? l.t("heatingSetup.cools") : nil]
        let text = parts.compactMap { $0 }.joined(separator: " · ")
        return text.isEmpty ? nil : text
    }

    /// A row with a check in front of nothing: on = part of the plan.
    private func check(_ title: String, note: String? = nil, on: Bool, id: String, toggle: @escaping () -> Void) -> some View {
        Button {
            toggle()
            session.feel(.tick)
        } label: {
            HPListRow(title, subtitle: note, minHeight: note == nil ? 52 : 60) {
                ZStack {
                    Circle().strokeBorder(.glas(.label3), lineWidth: 1.5).opacity(on ? 0 : 1)
                    Circle().fill(.accentPart(.accentInk)).scaleEffect(on ? 1 : 0.4).opacity(on ? 1 : 0)
                    HPIcon("lucide.check", size: 14, strokeWidth: 3).foregroundStyle(.accentPart(.onAccentInk)).opacity(on ? 1 : 0)
                }
                .frame(width: 24, height: 24)
                .hpAnimation(HPMotion.snappy, value: on)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hpPointer(.row)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("hp.heating.setup.\(id)")
    }

    private func temperature(_ phase: HeatingPlans.Phase, _ icon: String, _ value: Double, _ t: HeatingSetup.Temps, _ l: Localizer,
                             set: @escaping (Double) -> Void) -> some View {
        let text = HeatingText(l), name = text.phase(phase)
        return HPListRow(name, icon: icon, minHeight: 56, bare: true) {
            HPCapsuleStepper(value: Binding(get: { value }, set: { new in
                                 set(HeatingSetup.snap(new, min: t.min, max: t.max, step: t.step))
                                 session.feel(.tap)
                             }), step: t.step, range: t.min...max(t.max, t.min), label: name,
                             decreaseLabel: l.t("heatingPlan.sheet.lower", ["name": .text(name)]),
                             increaseLabel: l.t("heatingPlan.sheet.raise", ["name": .text(name)]),
                             valueText: { text.temperature($0) + "°" })
        }
        .accessibilityIdentifier("hp.heating.setup.\(phase.rawValue)")
    }

    private func text(_ problem: HeatingSetup.Problem, _ l: Localizer) -> String {
        switch problem {
        case .blueprint, .taken: l.t("heatingSetup.short.\(problem.rawValue)")
        case .saver, .denied, .offline: l.t("heatingSetup.problem.\(problem.rawValue)")
        }
    }

    // MARK: how it goes

    @ViewBuilder
    private func progress(_ l: Localizer) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(Self.steps.enumerated()), id: \.element) { i, step in
                row(l.t("heatingSetup.step.\(step.rawValue)"), i < shown ? .done : i > shown ? .waiting : phase == .failed ? .failed : .now)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.glas(.group), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .padding(.top, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.heating.setup.progress")
        if phase == .failed, case .failed(let failure) = outcome {
            NoteBox(text: failure.problem.map { text($0, l) } ?? l.t("heatingSetup.stepFailed.\(failure.step.rawValue)"), problem: true)
                .padding(.top, 14)
                .accessibilityIdentifier("hp.heating.setup.problem")
            WideButton(title: l.t("heatingSetup.again")) { run() }
                .padding(.top, 16)
                .accessibilityIdentifier("hp.heating.setup.again")
        } else {
            GroupFoot(l.t("heatingSetup.runFoot")).padding(.top, 8)
        }
    }

    private enum StepLook { case done, now, waiting, failed }

    private func row(_ title: String, _ look: StepLook) -> some View {
        HStack(spacing: 14) {
            ZStack {
                switch look {
                case .done:
                    Circle().fill(.glas(.green))
                    HPIcon("lucide.check", size: 16, strokeWidth: 3).foregroundStyle(.white)
                case .failed:
                    Circle().fill(.glas(.red))
                    HPIcon("lucide.x", size: 16, strokeWidth: 3).foregroundStyle(.white)
                case .now: Ring()
                case .waiting: Circle().fill(.glas(.fill))
                }
            }
            .frame(width: 26, height: 26)
            .id(look)
            .transition(.scale(scale: 0.5).combined(with: .opacity))
            .accessibilityHidden(true)
            Text(title).hpText(.body, weight: look == .now || look == .failed ? .semibold : nil)
                .foregroundStyle(.glas(look == .waiting ? .label3 : .label))
        }
        .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
        .hpAnimation(HPMotion.bouncy, value: look)
        .accessibilityElement(children: .combine)
        .accessibilityValue(look == .done ? "✓" : "")
        .accessibilityAddTraits(look == .now ? .updatesFrequently : [])
    }

    /// The step under way: a ring with a turning arc; it stands still with reduced motion.
    private struct Ring: View {
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.hpScene) private var scene

        var body: some View {
            TimelineView(.animation(paused: reduceMotion || scene)) { context in
                let turn = reduceMotion || scene ? 0 : context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9) / 0.9
                ZStack {
                    Circle().strokeBorder(.glas(.fill), lineWidth: 3)
                    Circle().inset(by: 1.5).trim(from: 0, to: 0.25)
                        .stroke(.accentPart(.accent), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(turn * 360 - 135))
                }
            }
        }
    }

    private func run() {
        guard phase != .running else { return }
        let request = phase == .failed ? request ?? newRequest() : newRequest()
        self.request = request
        outcome = nil
        reached = 0
        shown = 0
        runs += 1
        phase = .running
        session.feel(.tap)
        Task {
            do throws(HeatingSetup.Failure) {
                try await session.setUpHeating(request) { step in reached = Self.steps.firstIndex(of: step) ?? 0 }
                reached = Self.steps.count
                outcome = .done
            } catch {
                reached = Self.steps.firstIndex(of: error.step) ?? 0
                outcome = .failed(error)
            }
        }
    }

    private func newRequest() -> HeatingSetup.Request {
        let l = model.localizer, chosen = chosenThermostats(), text = HeatingText(l), word = session.stateWord(l)
        let prior = HeatingSetup.prior(chosen.compactMap { session.entities[$0] }).map { p in
            "\(p.name) \(word("climate", p.mode, nil))" + (p.temperature.map { " \(text.temperature($0)) °C" } ?? "")
        }
        return HeatingSetup.Request(areaId: room.areaId, roomName: room.name, thermostats: chosen,
                                           contacts: chosenContacts(offeredContacts()), temps: temps(),
                                           description: l.t("heatingSetup.description", ["room": .text(room.name), "prior": .text(prior.joined(separator: ", "))]))
    }

    /// Checks one step after the other, each long enough to be read; then what came of it.
    private func follow() async {
        guard phase == .running else { return }
        let paced = !reduceMotion && !scene
        while shown < reached {
            if paced {
                do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
            }
            shown += 1
        }
        guard let outcome else { return }
        if paced {
            do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
        }
        switch outcome {
        case .done:
            session.feel(.success)
            withAnimation(reduceMotion ? nil : HPMotion.smooth) { phase = .done }
        case .failed(let failure):
            session.feel(.failure)
            // nothing was begun: back to the form, which says what is missing
            if failure.step == .prepare, let problem = failure.problem {
                problems = [problem]
                phase = .form
            } else {
                phase = .failed
            }
        }
    }

    // MARK: done

    @ViewBuilder
    private func finished(_ l: Localizer) -> some View {
        let text = HeatingText(l)
        VStack(spacing: 3) {
            HPIcon("lucide.check", size: 34, strokeWidth: 2.6).foregroundStyle(.glas(.greenInk))
                .frame(width: 64, height: 64)
                .background(.glas(.greenSoft), in: Circle())
                .padding(.bottom, 9)
                .accessibilityHidden(true)
            Text("\(text.phase(.eco)) · \(text.temperature((request?.temps ?? temps()).eco)) °C").hpText(.title2).foregroundStyle(.glas(.label))
            Text(l.t("heatingSetup.doneText")).hpText(.subhead).foregroundStyle(.glas(.label2))
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 18)
        .padding(.top, 22)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity)
        .background(.glas(.group), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hp.heating.setup.done")
        WideButton(title: l.t("heatingSetup.setTimes")) {
            openTimes()
            dismiss()
        }
        .padding(.top, 16)
        .accessibilityIdentifier("hp.heating.setup.times")
        WideButton(title: l.t("heatingSetup.later"), quiet: true) { dismiss() }
            .padding(.top, 10)
            .accessibilityIdentifier("hp.heating.setup.later")
    }
}
