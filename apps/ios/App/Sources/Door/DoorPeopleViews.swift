import SwiftUI
import HAPulseKit
import HAPulseUI

extension HomeSession {
    /// The people of the house with their fingers, the signed-in one first.
    func doorResidents(_ l: Localizer) -> [Door.Resident] {
        Door.residents(door.list, persons: entities.entities.values.filter { $0.entityId.hasPrefix("person.") },
                       hidden: Set(settings.hiddenEntities), user: user, locale: Locale(identifier: l.locale.rawValue))
    }

    func doorGuests(_ l: Localizer, now: Date = .now) -> [Door.Guest] {
        Door.guests(door.list, now: now.timeIntervalSince1970 * 1000, locale: Locale(identifier: l.locale.rawValue))
    }

    /// The fingers cannot be read: the door does not answer.
    var doorListFails: Bool { door.listFailed || Door.lockState(doorController.flatMap { entities[$0.lock] }) == .offline }

    /// No slot left in the finger sensor.
    var doorFull: Bool { door.list.map { $0.used >= $0.slots } ?? false }
}

// MARK: - The cards of the page

/// The people of the house and how many of their fingers open the door. Somebody else's row leads nowhere.
struct DoorFingersCard: View {
    let onPerson: (String) -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer, t = DoorText(l)
        let people = session.doorResidents(l)
        VStack(alignment: .leading, spacing: 6) {
            HPCardHead(l.t("door.fingers"), icon: "lucide.fingerprint-pattern")
            if session.door.list == nil, session.doorListFails {
                HPCard { DoorListNote() }
            } else if session.door.list == nil {
                GreyRows(count: 2, minHeight: 58, sub: true).waits(l.t("door.loading"))
            } else if !people.isEmpty {
                HPListGroup(separatorInset: 64, surface: .card) {
                    ForEach(people) { p in
                        let row = DoorListRow(title: p.me ? l.t("door.fp.you", ["name": .text(p.name)]) : p.name, sub: t.count(p.fingers.count),
                                              chevron: p.canEdit) { DoorLead(.person(p.name)) }
                        if p.canEdit {
                            Button { onPerson(p.id) } label: { row }
                                .buttonStyle(.plain)
                                .hpPointer(.row)
                                .hpZoomSource(DoorWindow.person(p.id).zoomID)
                                .accessibilityIdentifier("hp.door.person.\(p.id)")
                        } else {
                            row
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.door.fingers")
    }
}

/// The list could not be read.
private struct DoorListNote: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Text(model.localizer.t("door.fp.unreadable")).hpText(.subhead).foregroundStyle(.glas(.label2))
    }
}

/// The guests with the day their fingers stop, "Gast hinzufügen", and how full the sensor is.
struct DoorGuestsCard: View {
    let onGuest: (String) -> Void
    let onAdd: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer, t = DoorText(l)
        // the card above says why there is nothing yet
        if let list = session.door.list {
            TimelineView(.everyMinute) { context in
                let now = max(context.date, Date.now)
                let guests = session.doorGuests(l, now: now)
                VStack(alignment: .leading, spacing: 6) {
                    HPCardHead(l.t("door.guests"), icon: "lucide.users")
                    HPListGroup(separatorInset: 64, surface: .card) {
                        ForEach(guests) { g in
                            Button { onGuest(g.name) } label: {
                                DoorListRow(title: g.name, sub: t.until(g, now: now), subInk: g.expired ? .warnInk : .label2) { DoorLead(.person(g.name)) }
                            }
                            .buttonStyle(.plain)
                            .hpPointer(.row)
                            .hpZoomSource(DoorWindow.guest(g.name).zoomID)
                            .accessibilityIdentifier("hp.door.guest.\(g.name)")
                        }
                        Button(action: onAdd) { DoorAddRow(title: l.t("door.guest.add")) }
                            .buttonStyle(.plain)
                            .hpPointer(.row)
                            .disabled(session.doorFull)
                            .hpZoomSource(DoorWindow.addGuest.zoomID)
                            .accessibilityIdentifier("hp.door.addGuest")
                    }
                    // the list is older than the last change or question
                    if session.door.listFailed { DoorListNote() }
                    PoolNote((guests.isEmpty ? l.t("door.guest.empty") + " " : "")
                        + l.t("door.guest.slots", ["used": .number(Double(list.used)), "slots": .number(Double(list.slots))]))
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("hp.door.guests")
            }
        } else if !session.doorListFails {
            VStack(alignment: .leading, spacing: 6) {
                HPCardHead(l.t("door.guests"), icon: "lucide.users")
                GreyRows(count: 2, minHeight: 58, sub: true).waits(l.t("door.loading"))
            }
        }
    }
}

// MARK: - The window

/// Whose finger is enrolled: a resident by id, a guest by name with the end of the visit (Unix seconds, 0 = none).
struct DoorOwner: Equatable {
    let id: String
    let guest: Bool
    let until: Int
}

/// The window of a person of the house or a guest: their fingers, a finger's name, "Finger hinzufügen", and the circle
/// while a finger is enrolled. It is as high as what it shows. Closed while the sensor waits: called off there too
/// (`DoorPage`).
struct DoorPeopleWindow: View {
    enum Subject: Hashable { case resident(String), guest(String), new }
    enum Step: Hashable { case add, finger(Int) }
    enum Screen: Hashable { case root(Subject), step(Step), enroll }

    @State var subject: Subject
    let onClose: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @State private var path: [Step] = []
    /// a new guest, once name and end are chosen
    @State private var newGuest: DoorOwner?
    /// a change is on its way: a renamed guest is gone for a moment
    @State private var saving = false
    @State private var heights: [Screen: CGFloat] = [:]
    /// what the window measures now: kept until the next screen is measured, so its height changes once
    @State private var shown: CGFloat?
    @State private var pulled = false

    var body: some View {
        ZStack {
            if let e = session.door.enrolling {
                DoorEnrollView(enrolling: e, person: personName(e.person), you: isMe(e.person), height: height(.enroll), onClose: onClose,
                               onRetry: { Task { await session.startEnroll(person: e.person, finger: e.finger, until: e.until) } },
                               onMore: { more(e) })
                    .transition(.opacity)
            } else {
                NavigationStack(path: $path) {
                    root.navigationDestination(for: Step.self) { step in destination(step) }
                }
                .transition(.opacity)
            }
        }
        .background(.glas(.sheetSolid))
        .environment(\.poolInWindow, true)
        .hpAnimation(HPMotion.smooth, value: session.door.enrolling == nil)
        // as high as what it shows, unless the user has pulled it up
        .hpWindowHeight(heights[screen] ?? shown, pulled: $pulled)
        .onChange(of: heights[screen]) { _, new in if let new { shown = new } }
        .hpSheetSurface()
        // deleted, here or on another device
        .onChange(of: gone) { _, gone in if gone { onClose() } }
        .onChange(of: slots) { _, slots in
            path.removeAll { if case .finger(let slot) = $0 { !slots.contains(slot) } else { false } }
        }
    }

    // MARK: height

    private var screen: Screen { session.door.enrolling != nil ? .enroll : path.last.map(Screen.step) ?? .root(subject) }

    private func height(_ s: Screen) -> (CGFloat) -> Void {
        { new in if new > 0, abs(new - (heights[s] ?? 0)) > 1 { heights[s] = new } }
    }

    // MARK: whose

    private var resident: Door.Resident? {
        guard case .resident(let id) = subject else { return nil }
        return session.doorResidents(model.localizer).first { $0.id == id }
    }

    private var guest: Door.Guest? {
        guard case .guest(let name) = subject else { return nil }
        return session.doorGuests(model.localizer).first { $0.name == name }
    }

    private var fingers: [Door.StoredFinger] { resident?.fingers ?? guest?.fingers ?? [] }
    private var slots: Set<Int> { Set(fingers.map(\.slot)) }

    private var gone: Bool {
        guard session.door.list != nil, session.door.enrolling == nil, !saving else { return false }
        return switch subject {
        case .new: false
        case .resident: resident == nil
        case .guest: guest == nil
        }
    }

    private var owner: DoorOwner? {
        switch subject {
        case .new: newGuest
        case .resident(let id): DoorOwner(id: id, guest: false, until: 0)
        case .guest(let name): guest.map { DoorOwner(id: name, guest: true, until: $0.until.map { Int($0 / 1000) } ?? 0) } ?? newGuest
        }
    }

    private func personName(_ id: String) -> String { Door.personName(id, session.personNames) }
    private func isMe(_ id: String) -> Bool { session.doorResidents(model.localizer).contains { $0.id == id && $0.me } }

    // MARK: screens

    @ViewBuilder private var root: some View {
        switch subject {
        case .resident:
            if let resident { DoorPersonView(person: resident, height: height(.root(subject)), onClose: onClose) }
        case .guest:
            if let guest { DoorGuestView(guest: guest, saving: $saving, height: height(.root(subject)), onClose: onClose) }
        case .new:
            DoorNewGuestView(height: height(.root(subject)), onClose: onClose) { owner in
                newGuest = owner
                path = [.add]
            }
        }
    }

    @ViewBuilder private func destination(_ step: Step) -> some View {
        switch step {
        case .add:
            if let owner {
                DoorAddFingerView(owner: owner, person: personName(owner.id), taken: fingers.map(\.name), height: height(.step(step)))
            }
        case .finger(let slot):
            if let owner, let f = fingers.first(where: { $0.slot == slot }) {
                DoorFingerView(owner: owner, person: personName(owner.id), finger: f, others: fingers.filter { $0.slot != slot }.map(\.name),
                               saving: $saving, height: height(.step(step))) { path.removeAll() }
            }
        }
    }

    /// "Weiteren Finger anlernen": the choice again, for the same person; a new guest is one of the list by now.
    private func more(_ e: DoorStore.Enrolling) {
        saving = true
        Task {
            await session.closeEnroll()
            if subject == .new { subject = .guest(e.person) }
            path = [.add]
            saving = false
        }
    }
}

/// A screen of the window: its content scrolls, its height sizes the window.
private struct DoorScreen<Content: View>: View {
    let height: (CGFloat) -> Void
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) { content }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height + $0.contentInsets.top } action: { _, new in height(new) }
        .background(.glas(.sheetSolid))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The fingers of a list, each leading to its own screen, and "Finger hinzufügen".
private struct DoorFingerRows: View {
    let fingers: [Door.StoredFinger]
    /// an expired guest: first the visit is extended
    var canAdd = true
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer, t = DoorText(l)
        ForEach(fingers) { f in
            NavigationLink(value: DoorPeopleWindow.Step.finger(f.slot)) {
                DoorListRow(title: t.finger(f.name), sub: t.enrolled(f, now: .now), subInk: f.print ? .label2 : .warnInk) {
                    HPIcon("lucide.fingerprint-pattern", size: 22, strokeWidth: 1.8).foregroundStyle(.glas(.label2)).hpSymbolFrame(width: 36)
                }
            }
            .buttonStyle(.plain)
            .hpPointer(.row)
            .accessibilityIdentifier("hp.door.finger.\(f.slot)")
        }
        if canAdd {
            NavigationLink(value: DoorPeopleWindow.Step.add) { DoorAddRow(title: l.t("door.fp.add")) }
                .buttonStyle(.plain)
                .hpPointer(.row)
                .disabled(session.doorFull)
                .accessibilityIdentifier("hp.door.addFinger")
        }
    }
}

/// A person of the house: their fingers.
private struct DoorPersonView: View {
    let person: Door.Resident
    let height: (CGFloat) -> Void
    let onClose: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        let l = model.localizer
        DoorScreen(height: height) {
            DoorGroup(foot: l.t("door.fp.foot"), inset: 64) { DoorFingerRows(fingers: person.fingers) }
        }
        .navigationTitle(person.name)
        .navigationSubtitle(DoorText(l).count(person.fingers.count))
        .modifier(DoorWindowFrame(onClose: onClose))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.door.personWindow")
    }
}

/// A field for a name, with what is wrong about it below.
private struct DoorNameField: View {
    let title: String
    let foot: String
    @Binding var text: String
    let problem: Door.NameProblem?
    let id: String
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label2))
                .padding(.horizontal, 16)
                .accessibilityHidden(true)
            HPListGroup {
                TextField(title, text: $text, prompt: Text(verbatim: ""))
                    .hpText(.body)
                    .foregroundStyle(.glas(.label))
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 52)
                    .accessibilityIdentifier(id)
            }
            if let wrong = problem.flatMap(DoorText(model.localizer).problem) {
                Text(wrong).hpText(.footnote).foregroundStyle(.glas(.warnInk))
                    .padding(.horizontal, 16)
                    .padding(.top, 2)
            } else {
                PoolNote(foot)
            }
        }
    }
}

/// The red row at the end of a window.
private struct DoorDeleteRow: View {
    let title: String
    let foot: String
    let busy: Bool
    let id: String
    let action: () -> Void

    var body: some View {
        DoorGroup(foot: foot) {
            Button(action: action) {
                HStack {
                    Text(title).hpText(.body).foregroundStyle(.glas(.redInk))
                    Spacer(minLength: 8)
                    if busy { ProgressView() }
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hpPointer(.row)
            .disabled(busy)
            .accessibilityIdentifier(id)
        }
    }
}

/// "✓": keeps what was changed; shown once there is something to keep.
private struct DoorSaveButton: ToolbarContent {
    let shown: Bool
    let enabled: Bool
    let label: String
    let action: () -> Void

    var body: some ToolbarContent {
        if shown {
            ToolbarItem(placement: .topBarTrailing) {
                SheetConfirmButton(action: action)
                    .disabled(!enabled)
                    .accessibilityLabel(label)
                    .accessibilityIdentifier("hp.door.save")
            }
            .sharedBackgroundVisibility(.hidden)
        }
    }
}

/// One finger: its name, when it was enrolled, "Finger löschen".
private struct DoorFingerView: View {
    let owner: DoorOwner
    let person: String
    let finger: Door.StoredFinger
    let others: [String]
    @Binding var saving: Bool
    let height: (CGFloat) -> Void
    let onDone: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    /// nil = as stored
    @State private var typed: String?
    @State private var asks = false

    var body: some View {
        let l = model.localizer, t = DoorText(l)
        let shown = t.finger(finger.name)
        // a finger's own word goes to the controller in the firmware's language
        let name = t.storedFinger(typed ?? shown)
        let problem = Door.nameProblem(name, taken: others, guest: false)
        let changed = typed != nil && name != finger.name
        DoorScreen(height: height) {
            DoorNameField(title: l.t("door.fp.name"), foot: l.t("door.fp.nameFoot"), text: Binding(get: { typed ?? shown }, set: { typed = $0 }),
                          problem: problem, id: "hp.door.finger.name")
            let use = session.door.use(of: finger, person: person, fingers: others + [finger.name])
            if finger.enrolledAt != nil || !finger.print || use != nil {
                HPListGroup {
                    if let at = finger.enrolledAt {
                        PoolLine(title: l.t("door.fp.enrolled")) {
                            Text(t.date(Date(timeIntervalSince1970: at / 1000), now: .now)).hpText(.body).foregroundStyle(.glas(.label2))
                        }
                    }
                    if let use {
                        PoolLine(title: l.t("door.fp.used")) {
                            Text(t.use(use, now: .now)).hpText(.body).foregroundStyle(.glas(.label2))
                        }
                        .accessibilityIdentifier("hp.door.finger.used")
                    }
                    if !finger.print {
                        Text(l.t("door.fp.noPrint")).hpText(.body).foregroundStyle(.glas(.warnInk))
                            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                            .padding(.horizontal, 16)
                    }
                }
            }
            DoorDeleteRow(title: l.t("door.fp.delete"), foot: l.t("door.fp.deleteFoot"), busy: saving, id: "hp.door.finger.delete") { asks = true }
        }
        .navigationTitle(shown)
        .navigationSubtitle(person)
        .toolbar {
            DoorSaveButton(shown: changed, enabled: problem == nil && !saving, label: l.t("heatingPlan.save")) {
                run { try await session.renameDoorFinger(owner.id, finger.name, to: name) }
            }
        }
        .sheet(isPresented: $asks) {
            QuestionSheet(title: l.t("door.fp.deleteTitle", ["finger": .text(shown)]), question: l.t("door.fp.deleteQuestion", ["name": .text(person)]),
                          confirm: l.t("door.delete")) {
                run { try await session.deleteDoorFinger(owner.id, finger.name) }
            }
            .hpFeedback()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.door.fingerWindow")
    }

    private func run(_ change: @escaping @MainActor () async throws -> Void) {
        guard !saving else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await change()
                session.feel(.success)
                onDone()
            } catch {
                // its notice stands over the window
                session.feel(.failure)
            }
        }
    }
}

/// Which finger is enrolled: the hand, the finger; those that already open are grey.
private struct DoorAddFingerView: View {
    let owner: DoorOwner
    let person: String
    /// as stored
    let taken: [String]
    let height: (CGFloat) -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @State private var hand = Door.Hand.right
    @State private var chosen: Door.Finger?
    @State private var starting = false

    var body: some View {
        let l = model.localizer
        let known = Set(taken.compactMap(Door.fingerKey))
        // the index finger first: it is the one people use
        let free = [Door.Finger.index, .thumb, .middle, .ring, .little].filter { !known.contains("\($0.rawValue)_\(hand.rawValue)") }
        let finger = chosen.flatMap { free.contains($0) ? $0 : nil } ?? free.first
        DoorScreen(height: height) {
            HPSegment([HPSegmentOption(Door.Hand.left, title: l.t("door.fp.handLeft")), HPSegmentOption(Door.Hand.right, title: l.t("door.fp.handRight"))],
                      selection: $hand, label: l.t("door.fp.which"))
                .accessibilityIdentifier("hp.door.hand")
            DoorGroup(title: l.t("door.fp.which")) {
                ForEach(Door.Finger.allCases) { f in
                    let on = f == finger, there = !free.contains(f)
                    Button {
                        guard f != finger else { return }
                        chosen = f
                        session.feel(.tick)
                    } label: {
                        HStack(spacing: 12) {
                            Text(l.t("door.fp.finger.\(f.rawValue)")).hpText(.body).foregroundStyle(.glas(there ? .label2 : .label))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if there { Text(l.t("door.fp.already")).hpText(.subhead).foregroundStyle(.glas(.label2)) }
                            if on { HPIcon("lucide.check", size: 20, strokeWidth: 2.4).foregroundStyle(.accentPart(.accentInk)) }
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .hpPointer(.row)
                    .disabled(there)
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("hp.door.choose.\(f.rawValue)")
                }
            }
            DoorButton(title: l.t("door.fp.next"), busy: starting) {
                guard let finger, !starting else { return }
                starting = true
                Task {
                    await session.startEnroll(person: owner.id, finger: Door.stored(finger, hand), until: owner.until)
                    starting = false
                }
            }
            .disabled(finger == nil || starting)
            .accessibilityIdentifier("hp.door.enroll")
        }
        .onChange(of: hand) { session.feel(.tick) }
        .navigationTitle(l.t("door.fp.add"))
        .navigationSubtitle(person)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.door.addFingerWindow")
    }
}

// MARK: - Enrolling

/// What the sensor at the door waits for: the circle fills with every touch, as the ring at the sensor does, each step
/// can be felt. Green when the finger is stored.
private struct DoorEnrollView: View {
    @Environment(DeviceMode.self) private var device
    let enrolling: DoorStore.Enrolling
    let person: String
    let you: Bool
    let height: (CGFloat) -> Void
    let onClose: () -> Void
    let onRetry: () -> Void
    let onMore: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let l = model.localizer, t = DoorText(l)
        let e = enrolling.state
        let words = t.enroll(e, finger: enrolling.finger, person: person, you: you)
        NavigationStack {
            DoorScreen(height: height) {
                VStack(spacing: 0) {
                    circle(e).padding(.top, 14).padding(.bottom, 22)
                    Text(words.title).hpText(.title2).foregroundStyle(.glas(.label)).multilineTextAlignment(.center)
                    Text(words.text).hpText(.callout).foregroundStyle(.glas(.label2)).multilineTextAlignment(.center)
                        // the words change, the window does not jump
                        .frame(minHeight: typeSize.isAccessibilitySize ? nil : 66, alignment: .top)
                        .padding(.top, 4)
                        .padding(.horizontal, 8)
                    foot(e, l).padding(.top, 12)
                }
                .frame(maxWidth: .infinity)
                .contentTransition(.opacity)
                .hpAnimation(HPMotion.smooth, value: e.step)
            }
            .navigationTitle(t.finger(enrolling.finger))
            .navigationSubtitle(person)
            .modifier(DoorWindowFrame(onClose: onClose))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hp.door.enrollWindow")
        }
        // who stands at the door looks at the sensor, not at the phone
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = device.wallDisplay }
        .onChange(of: words.title) { _, new in AccessibilityNotification.Announcement("\(new). \(words.text)").post() }
    }

    private func circle(_ e: Door.Enroll) -> some View {
        let done = e.step == .done, failed = e.step == .failed
        return ZStack {
            Circle().stroke(track(e), lineWidth: 5)
            Circle().trim(from: 0, to: failed ? 0 : done ? 1 : e.progress)
                .stroke(done ? HPTone.green.fill : AnyShapeStyle(.accentPart(.prominent)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .hpAnimation(HPMotion.smooth, value: e.progress)
            if done {
                Circle().fill(HPTone.green.fill)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                HPIcon("lucide.check", size: 84, strokeWidth: 2).foregroundStyle(HPTone.green.glyph)
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
            } else if failed {
                HPIcon(e.reason == .timeout ? "lucide.clock" : "lucide.circle-alert", size: 72, strokeWidth: 1.5).foregroundStyle(.glas(.yellowInk))
                    .transition(.opacity)
            } else {
                HPIcon("lucide.fingerprint-pattern", size: 84, strokeWidth: 1.3).foregroundStyle(.glas(.label))
                    // it waits for the finger
                    .hpBreathe(e.step == .touch || e.step == .again)
                    .transition(.opacity)
            }
        }
        .frame(width: 172, height: 172)
        .hpAnimation(HPMotion.bouncy, value: e.step)
        .accessibilityElement()
        .accessibilityLabel(Text(verbatim: DoorText(model.localizer).finger(enrolling.finger)))
        .accessibilityValue(Text(e.progress, format: .percent.precision(.fractionLength(0))))
        .accessibilityIdentifier("hp.door.circle")
    }

    private func track(_ e: Door.Enroll) -> AnyShapeStyle { e.ended ? AnyShapeStyle(.glas(.fill)) : AnyShapeStyle(.accentPart(.accentSoft)) }

    @ViewBuilder private func foot(_ e: Door.Enroll, _ l: Localizer) -> some View {
        switch e.step {
        case .done:
            VStack(spacing: 8) {
                DoorButton(title: l.t("glas.edit.done"), action: onClose).accessibilityIdentifier("hp.door.enroll.done")
                DoorButton(title: l.t("door.enroll.more"), look: .quiet, action: onMore).accessibilityIdentifier("hp.door.enroll.more")
            }
        case .failed:
            VStack(spacing: 8) {
                DoorButton(title: l.t("door.enroll.retry"), action: onRetry).accessibilityIdentifier("hp.door.enroll.retry")
                DoorButton(title: l.t("glas.sheet.cancel"), look: .quiet, action: onClose).accessibilityIdentifier("hp.door.enroll.cancel")
            }
        default:
            TimelineView(.periodic(from: enrolling.since, by: 1)) { context in
                let left = Door.enrollLeft(since: enrolling.since, now: max(context.date, .now))
                let text = l.t("door.enroll.left", ["count": .number(Double(left))])
                HStack(spacing: 6) {
                    HPIcon("lucide.clock", size: 16)
                    Text(text).hpText(.subhead).monospacedDigit().hpCounting(text)
                }
                .foregroundStyle(.glas(.label2))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: - Guests

/// How long a guest may open, as the controller takes it.
private struct DoorEnd: Equatable {
    var forever: Bool
    var day: Date

    /// The days to choose from: today to ten years on (the controller's number ends in 2038).
    static var days: ClosedRange<Date> {
        let today = Calendar.current.startOfDay(for: .now)
        return today...(Calendar.current.date(byAdding: .year, value: 10, to: today) ?? today)
    }

    init(_ until: Double?, now: Date) {
        forever = until == nil
        // an end that is over: a week from today is offered
        let end = until.map { Date(timeIntervalSince1970: $0 / 1000) }
        day = end.flatMap { $0 > now ? $0 : nil } ?? Calendar.current.date(byAdding: .day, value: 7, to: now) ?? now
    }

    func until(now: Date) -> Int { Door.until(forever ? .never : .date, now: now, date: day) }
}

/// A guest: the name, the last day the door opens, the fingers, "Gast löschen".
private struct DoorGuestView: View {
    let guest: Door.Guest
    @Binding var saving: Bool
    let height: (CGFloat) -> Void
    let onClose: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @State private var name: String
    @State private var end: DoorEnd
    private let stored: DoorEnd
    /// "Verlängern" was tapped
    @State private var extending = false
    @State private var asks = false

    init(guest: Door.Guest, saving: Binding<Bool>, height: @escaping (CGFloat) -> Void, onClose: @escaping () -> Void) {
        self.guest = guest
        _saving = saving
        self.height = height
        self.onClose = onClose
        let end = DoorEnd(guest.until, now: .now)
        stored = end
        _name = State(initialValue: guest.name)
        _end = State(initialValue: end)
    }

    var body: some View {
        let l = model.localizer, t = DoorText(l)
        let typed = Door.tidyName(name)
        // the name it already has is fine, even if a resident is called the same
        let problem = typed == guest.name ? nil : Door.nameProblem(typed, taken: DoorNewGuestView.names(session, l, but: guest.name), guest: true)
        let newEnd = extending || end.forever != stored.forever || (!end.forever && !Calendar.current.isDate(end.day, inSameDayAs: stored.day))
        let changed = typed != guest.name || newEnd
        DoorScreen(height: height) {
            DoorNameField(title: l.t("door.fp.name"), foot: l.t("door.guest.nameFoot"), text: $name, problem: problem, id: "hp.door.guest.name")
            if guest.expired, !extending {
                DoorGroup(title: l.t("door.guest.may")) {
                    PoolLine(title: l.t("door.guest.expired"),
                             detail: guest.until.map { l.t("door.guest.on", ["date": .text(t.date(Date(timeIntervalSince1970: $0 / 1000), now: .now))]) }) {
                        Button {
                            session.feel(.tick)
                            extending = true
                        } label: {
                            Text(l.t("door.guest.extend")).hpText(.body, weight: .semibold).foregroundStyle(.accentPart(.accentInk))
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("hp.door.guest.extend")
                    }
                }
            } else {
                DoorGroup(title: l.t("door.guest.may"), foot: l.t("door.guest.termFoot")) {
                    if !end.forever {
                        PoolLine(title: l.t("door.guest.untilLabel")) {
                            DatePicker(l.t("door.guest.untilLabel"), selection: $end.day, in: DoorEnd.days, displayedComponents: .date)
                                .labelsHidden()
                                .environment(\.locale, Locale(identifier: l.locale.rawValue))
                                .accessibilityIdentifier("hp.door.guest.day")
                        }
                    }
                    Toggle(l.t("door.guest.term.never"), isOn: $end.forever)
                        .hpSwitch()
                        .hpText(.body)
                        .foregroundStyle(.glas(.label))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .frame(minHeight: 52)
                        .accessibilityIdentifier("hp.door.guest.forever")
                }
            }
            DoorGroup(title: l.t("door.fp.group"), inset: 64) { DoorFingerRows(fingers: guest.fingers, canAdd: !guest.expired) }
            DoorDeleteRow(title: l.t("door.guest.delete"), foot: l.t("door.guest.deleteFoot"), busy: saving, id: "hp.door.guest.delete") { asks = true }
        }
        .hpAnimation(HPMotion.smooth, value: extending)
        .hpAnimation(HPMotion.smooth, value: end.forever)
        .onChange(of: end) { session.feel(.tick) }
        .navigationTitle(guest.name)
        .navigationSubtitle(l.t("door.act.guest"))
        .modifier(DoorWindowFrame(onClose: onClose))
        .toolbar {
            DoorSaveButton(shown: changed, enabled: problem == nil && !saving, label: l.t("heatingPlan.save")) {
                let until = newEnd ? end.until(now: .now) : nil
                run {
                    // the end first, under the name the controller knows
                    if let until { try await session.setDoorGuestEnd(guest.name, until) }
                    if typed != guest.name { try await session.renameDoorGuest(guest.name, to: typed) }
                } then: { onClose() }
            }
        }
        .sheet(isPresented: $asks) {
            QuestionSheet(title: l.t("door.guest.deleteTitle", ["name": .text(guest.name)]),
                          question: l.t("door.guest.deleteQuestion", ["count": .number(Double(guest.fingers.count))]), confirm: l.t("door.delete")) {
                run { try await session.deleteDoorGuest(guest.name) } then: { onClose() }
            }
            .hpFeedback()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.door.guestWindow")
    }

    private func run(_ change: @escaping @MainActor () async throws -> Void, then: @escaping @MainActor () -> Void) {
        guard !saving else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await change()
                session.feel(.success)
                then()
            } catch {
                // its notice stands over the window
                session.feel(.failure)
            }
        }
    }
}

/// A new guest: the name and how long, then the finger. Nothing is stored before the finger is.
private struct DoorNewGuestView: View {
    let height: (CGFloat) -> Void
    let onClose: () -> Void
    let onNext: (DoorOwner) -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @State private var name = ""
    @State private var term = Door.Term.date
    @State private var day = Calendar.current.date(byAdding: .day, value: 14, to: .now) ?? .now
    @FocusState private var writes: Bool

    /// Names the controller or the home already has.
    static func names(_ session: HomeSession, _ l: Localizer, but own: String? = nil) -> [String] {
        session.doorGuests(l).map(\.name).filter { $0 != own } + session.doorResidents(l).map(\.name)
    }

    var body: some View {
        let l = model.localizer
        let typed = Door.tidyName(name)
        let problem = Door.nameProblem(typed, taken: Self.names(session, l), guest: true)
        DoorScreen(height: height) {
            DoorNameField(title: l.t("door.fp.name"), foot: l.t("door.guest.nameFoot"), text: $name, problem: problem, id: "hp.door.guest.name")
                .focused($writes)
            DoorGroup(title: l.t("door.guest.may"), foot: l.t("door.guest.termFoot")) {
                ForEach(Door.Term.allCases, id: \.self) { t in row(t, l) }
            }
            DoorButton(title: l.t("door.guest.toFinger")) {
                writes = false
                onNext(DoorOwner(id: typed, guest: true, until: Door.until(term, now: .now, date: day)))
            }
            .disabled(problem != nil)
            .accessibilityIdentifier("hp.door.guest.next")
        }
        .navigationTitle(l.t("door.guest.add"))
        .modifier(DoorWindowFrame(onClose: onClose))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.door.newGuestWindow")
    }

    private func row(_ t: Door.Term, _ l: Localizer) -> some View {
        let on = t == term
        return HStack(spacing: 8) {
            Button { choose(t) } label: {
                Text(l.t("door.guest.term.\(t.rawValue)")).hpText(.body).foregroundStyle(.glas(.label))
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityIdentifier("hp.door.term.\(t.rawValue)")
            if t == .date {
                DatePicker(l.t("door.guest.term.date"), selection: Binding(get: { day }, set: { day = $0; choose(.date) }),
                           in: DoorEnd.days, displayedComponents: .date)
                    .labelsHidden()
                    .environment(\.locale, Locale(identifier: l.locale.rawValue))
                    .accessibilityIdentifier("hp.door.guest.day")
            }
            if on { HPIcon("lucide.check", size: 20, strokeWidth: 2.4).foregroundStyle(.accentPart(.accentInk)).accessibilityHidden(true) }
        }
        .padding(.horizontal, 16)
        .hpPointer(.row)
    }

    private func choose(_ t: Door.Term) {
        guard t != term else { return }
        term = t
        session.feel(.tick)
    }
}
