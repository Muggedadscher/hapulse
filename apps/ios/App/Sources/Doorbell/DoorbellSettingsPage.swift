import HAPulseKit
import HAPulseUI
import SentinelKit
import SwiftUI

/// Settings → "Klingel", only for admins (web `DoorbellSettings`): the doorbells HAPulse found in Home Assistant, each
/// with a switch and its door lock, then where it rings: the doorbell's own chime, wall displays, phones and computers,
/// speakers. Everything holds for everybody and is saved at once. "Probeklingeln" opens the ring window here only.
struct SettingsDoorbellPage: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(DoorbellModel.self) private var doorbell

    var body: some View {
        let l = model.localizer
        let found = doorbell.found(session, locale: Locale(identifier: l.locale.rawValue))
        let enabled = found.filter { session.doorbellSetting($0.entityId).enabled }
        PageScroll(readableWidth: 700) {
            if session.isAdmin {
                VStack(alignment: .leading, spacing: 8) {
                    HPListGroup(separatorInset: SettingLine.inset) {
                        if found.isEmpty {
                            HPListRow(l.t("doorbell.settings.noneFound"), icon: "lucide.bell-ring", minHeight: 52, bare: true)
                                .accessibilityIdentifier("hp.settings.doorbell.none")
                        }
                        ForEach(found, id: \.entityId) { f in
                            DoorbellFoundRow(found: f, client: doorbell.sentinel(session))
                            if session.doorbellSetting(f.entityId).enabled {
                                DoorbellLockRow(doorbell: f.entityId)
                            } else if let left = leftover(f.entityId) {
                                SpeakerStatusLine(status: left, off: true) {
                                    let setting = session.doorbellSetting(f.entityId)
                                    session.silenceDoorbell(speakerPlan(f, setting.speakers, setting.speakerVolume, l))
                                }
                                .padding(.vertical, 12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    SettingFoot(l.t("doorbell.settings.adminHint"))
                }
                ForEach(enabled, id: \.entityId) { f in
                    DoorbellSoundSection(found: f, many: enabled.count > 1)
                    DoorbellSpeakerSection(found: f, many: enabled.count > 1)
                }
                if !enabled.isEmpty { DoorbellTestCard() }
            }
        }
        .hpAnimation(HPMotion.smooth, value: enabled.map(\.entityId))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.settings.page.doorbell")
    }

    /// A doorbell that is off while its automation goes on ringing in Home Assistant: switched off by an older version,
    /// or its removal failed. This is the only place left that can say it.
    private func leftover(_ id: String) -> DoorbellSpeakers.Status? {
        switch session.doorbellSpeakers[id] {
        case .missing?, .failed?: session.doorbellSpeakers[id]
        default: nil
        }
    }
}

// MARK: - The doorbells

/// One found doorbell: its camera's picture, name and room, and whether it rings for everybody.
private struct DoorbellFoundRow: View {
    let found: Doorbell.Found
    let client: SentinelClient?
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer
        let sub = [found.area, found.cameraId == nil ? l.t("doorbell.settings.noCamera") : nil].compactMap { $0 }.joined(separator: " · ")
        SettingSwitchRow(title: found.name, subtitle: sub.isEmpty ? nil : sub, id: "hp.settings.doorbell.enabled",
                         on: session.doorbellSetting(found.entityId).enabled) { on in
            let setting = session.doorbellSetting(found.entityId)
            session.setDoorbell(on, speakerPlan(found, setting.speakers, setting.speakerVolume, l))
        } lead: {
            if let client, let camera = found.cameraId {
                RingThumb(client: client, camera: camera, at: nil, size: CGSize(width: 64, height: 48), radius: 12)
                    .padding(.leading, -4)
            } else {
                SettingIcon("lucide.bell-ring")
            }
        }
        // switched on, its speakers' section asks
        .task(id: session.doorbellSetting(found.entityId).enabled) {
            if !session.doorbellSetting(found.entityId).enabled { await session.checkDoorbellSpeakers(found.entityId) }
        }
    }
}

/// The lock "Öffnen" in the ring window opens: none, or one of the home's, in the menu of iOS.
private struct DoorbellLockRow: View {
    let doorbell: String
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer
        let lock = session.doorbellSetting(doorbell).lockEntity
        let all = session.entities.entities
        let locks = Doorbell.lockCandidates(all.keys.sorted().compactMap { all[$0] }, locale: Locale(identifier: l.locale.rawValue))
        // a stored lock that is gone now stands by its id, so it can be changed
        let gone = lock.flatMap { id in locks.contains { $0.entityId == id } ? nil : id }
        if !locks.isEmpty {
            HStack(spacing: 12) {
                SettingIcon("lucide.lock")
                Text(l.t("doorbell.settings.lock")).hpText(.body).foregroundStyle(.glas(.label))
                Spacer(minLength: 8)
                Menu {
                    Picker(l.t("doorbell.settings.lock"), selection: Binding(get: { lock }, set: { next in
                        guard next != lock else { return }
                        session.feel(.tap)
                        Task { await session.saveDoorbell(doorbell) { $0.lockEntity = next } }
                    })) {
                        Text(l.t("doorbell.settings.noLock")).tag(String?.none)
                        if let gone { Text(verbatim: gone).tag(String?.some(gone)) }
                        ForEach(locks, id: \.entityId) { Text(verbatim: $0.name).tag(String?.some($0.entityId)) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } label: {
                    HStack(spacing: 4) {
                        Text(verbatim: locks.first { $0.entityId == lock }?.name ?? lock ?? l.t("doorbell.settings.noLock"))
                            .hpText(.body).lineLimit(2).multilineTextAlignment(.trailing)
                        HPIcon("lucide.chevrons-up-down", size: 14, strokeWidth: 2).accessibilityHidden(true)
                    }
                    .foregroundStyle(.glas(.label2))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hpPointer(.text)
                .accessibilityLabel(l.t("doorbell.settings.lock"))
                .accessibilityValue(locks.first { $0.entityId == lock }?.name ?? lock ?? l.t("doorbell.settings.noLock"))
                .accessibilityIdentifier("hp.settings.doorbell.lock")
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
        }
    }
}

// MARK: - Where it rings

/// "Hier klingelt es": the doorbell's own chime (entities of Home Assistant, written straight there), the gong of
/// HAPulse on wall displays with a volume, and on phones and computers at their own.
private struct DoorbellSoundSection: View {
    let found: Doorbell.Found
    let many: Bool
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(DeviceMode.self) private var device

    var body: some View {
        let l = model.localizer
        let id = found.entityId
        let setting = session.doorbellSetting(id)
        let walls = l.t("doorbell.settings.walls")
        VStack(alignment: .leading, spacing: 8) {
            HPCardHead(many ? l.t("doorbell.settings.soundOf", ["name": .text(found.name)]) : l.t("doorbell.settings.sound"), icon: "lucide.volume-2")
            HPListGroup(separatorInset: SettingLine.inset) {
                if let chime = found.chime { chimeRow(chime, l) }
                VStack(spacing: 0) {
                    SettingSwitchRow(title: walls, id: "hp.settings.doorbell.walls", on: setting.wallSound) { on in
                        Task { await session.saveDoorbell(id) { $0.wallSound = on } }
                    } lead: { SettingIcon("lucide.monitor-smartphone") }
                    if setting.wallSound {
                        VolumeLine(value: Double(setting.wallVolume), range: 0...100, step: 5,
                                   label: l.t("doorbell.settings.volumeOf", ["name": .text(walls)]), id: "hp.settings.doorbell.wallVolume") { v in
                            Task { await session.saveDoorbell(id) { $0.wallVolume = Int(v) } }
                            // heard at once, as iOS does with its own volumes
                            DoorbellChime.play(gain: (v / 100) * (v / 100), wall: device.wallDisplay)
                        }
                    }
                }
                SettingSwitchRow(title: l.t("doorbell.settings.phones"), id: "hp.settings.doorbell.phones", on: setting.otherSound) { on in
                    Task { await session.saveDoorbell(id) { $0.otherSound = on } }
                } lead: { SettingIcon("lucide.smartphone") }
            }
            SettingFoot(l.t("doorbell.settings.soundHint"))
        }
        .hpAnimation(HPMotion.smooth, value: setting.wallSound)
        .hpAnimation(HPMotion.smooth, value: found.chime.flatMap { Doorbell.chimeTone(session.entities[$0.toneEntity]) } != nil)
    }

    private func chimeRow(_ chime: Doorbell.Chime, _ l: Localizer) -> some View {
        let state = session.entities[chime.toneEntity]
        let on = Doorbell.chimeTone(state) != nil
        let reached = state.map { $0.state != "unavailable" } ?? false
        let title = l.t("doorbell.settings.chime")
        return VStack(spacing: 0) {
            SettingSwitchRow(title: title, subtitle: reached ? chime.name : l.t("doorbell.settings.chimeUnavailable"),
                             id: "hp.settings.doorbell.chime", on: on) { on in
                Task { await session.setChime(on, chime, of: found.entityId) }
            } lead: { SettingIcon("lucide.bell") }
            .disabled(!reached)
            if on, let volume = Doorbell.chimeVolume(chime.volumeEntity.flatMap { session.entities[$0] }) {
                VolumeLine(value: volume.value, range: volume.min...volume.max, step: 1,
                           label: l.t("doorbell.settings.volumeOf", ["name": .text(title)]), id: "hp.settings.doorbell.chimeVolume") { v in
                    Task { await session.setChimeVolume(v, chime) }
                } extra: {
                    Button {
                        session.feel(.tap)
                        Task { await session.listenToChime(chime, of: found.entityId) }
                    } label: {
                        HPIcon("lucide.play", size: 16, strokeWidth: 2.2)
                            .foregroundStyle(.glas(.label))
                            .frame(width: 36, height: 36)
                            .background(.glas(.fill), in: Circle())
                            // 44 to touch without moving the line
                            .padding(4).contentShape(Circle()).padding(-4)
                    }
                    .buttonStyle(HPPressButtonStyle(pointer: .circle))
                    .accessibilityLabel(l.t("doorbell.settings.listen", ["name": .text(title)]))
                    .accessibilityIdentifier("hp.settings.doorbell.listen")
                }
            }
        }
    }
}

/// The automation in the words of this app's language.
@MainActor
private func speakerPlan(_ found: Doorbell.Found, _ speakers: [String], _ volume: Int, _ l: Localizer) -> DoorbellSpeakers.Plan {
    .init(doorbell: found.entityId, alias: l.t("doorbell.speakers.alias", ["name": .text(found.name)]),
          description: l.t("doorbell.speakers.description"), speakers: speakers, volume: volume)
}

/// The speakers that play the gong, by an automation in Home Assistant, so also when no HAPulse is open (web
/// `SpeakerRows`): a switch for each that can announce, one volume for all, and whether Home Assistant has it.
private struct DoorbellSpeakerSection: View {
    let found: Doorbell.Found
    let many: Bool
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer
        let id = found.entityId
        let setting = session.doorbellSetting(id)
        let all = session.entities.entities
        let speakers = DoorbellSpeakers.find(all.keys.sorted().compactMap { all[$0] }, session.registries, chosen: setting.speakers,
                                             locale: Locale(identifier: l.locale.rawValue))
        let title = l.t("doorbell.settings.speakers")
        if !speakers.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HPCardHead(many ? l.t("doorbell.settings.speakersOf", ["name": .text(found.name)]) : title, icon: "lucide.speaker")
                HPListGroup(separatorInset: SettingLine.inset) {
                    ForEach(speakers) { s in
                        VStack(spacing: 0) {
                            SettingSwitchRow(title: s.name, subtitle: words(s, l), id: "hp.settings.doorbell.speaker.\(s.id)",
                                             on: setting.speakers.contains(s.id)) { on in
                                let chosen = session.doorbellSetting(id).speakers.filter { $0 != s.id }
                                apply(on ? chosen + [s.id] : chosen, session.doorbellSetting(id).speakerVolume, l)
                            } lead: { SettingIcon("lucide.speaker") }
                            // one volume for all of them, below the last
                            if s.id == speakers.last?.id, !setting.speakers.isEmpty {
                                VolumeLine(value: Double(setting.speakerVolume), range: 5...100, step: 5,
                                           label: l.t("doorbell.settings.volumeOf", ["name": .text(title)]), id: "hp.settings.doorbell.speakerVolume") { v in
                                    apply(session.doorbellSetting(id).speakers, Int(v), l)
                                }
                            }
                        }
                    }
                }
                // no speaker is chosen, yet the automation is still there: the button removes it
                SpeakerStatusLine(status: session.doorbellSpeakers[id] ?? .idle, off: setting.speakers.isEmpty) {
                    apply(setting.speakers, setting.speakerVolume, l)
                }
            }
            .hpAnimation(HPMotion.smooth, value: setting.speakers.isEmpty)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hp.settings.doorbell.speakers")
            // again when another admin changes them
            .task(id: "\(id)|\(setting.speakers)|\(setting.speakerVolume)") { await session.checkDoorbellSpeakers(id) }
        }
    }

    private func words(_ s: DoorbellSpeakers.Speaker, _ l: Localizer) -> String? {
        guard s.available else { return l.t("doorbell.settings.chimeUnavailable") }
        let parts = [s.area, s.exactVolume ? nil : l.t("doorbell.settings.speakerOwnVolume")].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func apply(_ speakers: [String], _ volume: Int, _ l: Localizer) {
        session.setDoorbellSpeakers(speakerPlan(found, speakers, volume, l))
    }
}

/// Below the speakers: what they do, or whether Home Assistant has the automation of what is chosen. Missing or failed
/// it can be set up again. `off` = below a doorbell that is off while its automation goes on ringing.
private struct SpeakerStatusLine: View {
    let status: DoorbellSpeakers.Status
    var off = false
    let retry: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        let l = model.localizer
        let (text, again) = words(l)
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            sign
            VStack(alignment: .leading, spacing: 0) {
                Text(text).hpText(.footnote).foregroundStyle(.glas(.label2))
                    .accessibilityIdentifier("hp.settings.doorbell.speakerStatus")
                if again {
                    Button(l.t(off ? "glas.context.turnOff" : "doorbell.settings.speakersSetup"), action: retry)
                        .hpText(.footnote, weight: .semibold)
                        .foregroundStyle(.accentPart(.accentInk))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                        .buttonStyle(.plain)
                        .hpPointer(.text)
                        .accessibilityIdentifier("hp.settings.doorbell.setup")
                        // as high as a line of text, the touch area reaches beyond it
                        .padding(.vertical, -9)
                }
            }
        }
        .padding(.horizontal, 16)
        .hpAnimation(HPMotion.smooth, value: status)
        .onChange(of: status) { _, new in
            switch new {
            case .saved, .missing, .failed: AccessibilityNotification.Announcement(words(l).text).post()
            default: break
            }
        }
    }

    @ViewBuilder private var sign: some View {
        switch status {
        case .idle: EmptyView()
        case .checking, .saving: ProgressView().controlSize(.mini).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
        case .saved: DrawnCheck().alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
        case .missing, .failed:
            HPIcon("lucide.circle-alert", size: 18, strokeWidth: 2).foregroundStyle(.glas(.redInk))
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 3 }
                .accessibilityHidden(true)
        }
    }

    private func words(_ l: Localizer) -> (text: String, again: Bool) {
        let rings = l.t("doorbell.settings.soundOf", ["name": .text(l.t("doorbell.settings.speakers"))])
        return switch status {
        case .idle: (l.t("doorbell.settings.speakersHint"), false)
        case .checking: (l.t("doorbell.settings.speakersChecking"), false)
        case .saving: (l.t("doorbell.settings.speakersSaving"), false)
        case .saved: (l.t("doorbell.settings.speakersSaved"), false)
        case .missing: (off ? rings : l.t("doorbell.settings.speakersMissing"), true)
        // off, the reason alone would not say that the speakers go on ringing
        case .failed(let f): ((off ? rings + "\n" : "") + l.t("doorbell.settings.speakersProblem.\(f.problem.rawValue)") + (f.detail.isEmpty ? "" : " (\(f.detail))"), true)
        }
    }
}

/// A green check in a circle that draws itself, once Home Assistant has it.
private struct DrawnCheck: View {
    @State private var drawn: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var calm

    var body: some View {
        ZStack {
            Circle().trim(from: 0, to: drawn).rotation(.degrees(-90))
                .stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            Path { p in
                p.move(to: CGPoint(x: 5.6, y: 9))
                p.addLine(to: CGPoint(x: 8, y: 11.4))
                p.addLine(to: CGPoint(x: 12.4, y: 6.8))
            }
            .trim(from: 0, to: drawn)
            .stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 18, height: 18)
        .padding(0.75)
        .foregroundStyle(.glas(.greenInk))
        .accessibilityHidden(true)
        .onAppear { withAnimation(calm ? nil : .easeOut(duration: 0.6)) { drawn = 1 } }
    }
}

// MARK: - Trying it

/// "Probeklingeln": the ring window as it would come, only on this device; nothing goes to Home Assistant.
private struct DoorbellTestCard: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(DoorbellModel.self) private var doorbell
    @Environment(DeviceMode.self) private var device
    @Environment(\.accessibilityReduceMotion) private var calm
    @State private var swings = false

    var body: some View {
        let l = model.localizer
        HPListGroup {
            HStack(spacing: 12) {
                HPIcon("lucide.bell-ring", size: 22, strokeWidth: 1.75).hpSwing(swings)
                    .foregroundStyle(.glas(.label2)).frame(width: 32, height: 32)
                    .accessibilityHidden(true)
                SettingWords(title: l.t("doorbell.settings.test"), subtitle: l.t("doorbell.settings.testHint"))
                Spacer(minLength: 8)
                Button(action: ring) {
                    Text(l.t("doorbell.settings.testBtn")).hpText(.headline).foregroundStyle(.accentPart(.accentInk))
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hpPointer(.text)
                .disabled(swings)
                .accessibilityIdentifier("hp.settings.doorbell.test")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .frame(minHeight: 60)
        }
    }

    private func ring() {
        guard let d = doorbell.doorbells(session, locale: Locale(identifier: model.localizer.locale.rawValue)).first else { return }
        session.feel(.tap)
        swings = true
        Task {
            // the bell swings first, then the window comes
            if !calm { try? await Task.sleep(for: .seconds(0.6)) }
            swings = false
            doorbell.state.open(d.id, at: Doorbell.ms(Date()), test: true)
            DoorbellChime.play(gain: d.gongGain(wallDisplay: device.wallDisplay), wall: device.wallDisplay)
        }
    }
}

// MARK: - Rows

/// Where the words of a settings row start: after the symbol.
enum SettingLine { static let inset: CGFloat = 60 }

/// The plain line symbol of a settings row.
struct SettingIcon: View {
    let name: String
    init(_ name: String) { self.name = name }

    var body: some View {
        HPIcon(name, size: 22, strokeWidth: 1.75).foregroundStyle(.glas(.label2)).frame(width: 32, height: 32)
            .accessibilityHidden(true)
    }
}

struct SettingWords: View {
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HPWordText(title, style: .body, lineLimit: 10).foregroundStyle(.glas(.label))
            if let subtitle { Text(verbatim: subtitle).hpText(.footnote).foregroundStyle(.glas(.label2)) }
        }
    }
}

/// The footnote under a group of settings.
struct SettingFoot: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).hpText(.footnote).foregroundStyle(.glas(.label2)).padding(.horizontal, 16)
    }
}

/// A settings row with a switch: one element for VoiceOver, with its words.
struct SettingSwitchRow<Lead: View>: View {
    let title: String
    var subtitle: String?
    let id: String
    let on: Bool
    let change: (Bool) -> Void
    @ViewBuilder let lead: Lead
    @Environment(HomeSession.self) private var session

    var body: some View {
        Toggle(isOn: Binding(get: { on }, set: { new in
            session.feel(.tap)
            change(new)
        })) {
            HStack(spacing: 12) {
                lead
                SettingWords(title: title, subtitle: subtitle)
            }
        }
        .hpSwitch()
        // the switch's hit area is wider than its track
        .padding(.leading, 16).padding(.trailing, 9.5)
        .padding(.vertical, 6)
        .frame(minHeight: subtitle == nil ? 52 : 60)
        .accessibilityIdentifier(id)
    }
}

/// The volume of the switch above it, indented under its words: small speaker, the slider of iOS, large speaker whose
/// outer wave grows with it. Every step can be felt; sent once the finger lifts.
struct VolumeLine<Extra: View>: View {
    let value: Double
    let range: ClosedRange<Double>
    let step: Double
    let label: String
    let id: String
    let send: (Double) -> Void
    let extra: Extra
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    /// what the finger chose, until Home Assistant reports it
    @State private var held: Double?
    /// what was sent and is not reported yet
    @State private var sent: Double?
    @State private var dragging = false
    @State private var release: Task<Void, Never>?

    init(value: Double, range: ClosedRange<Double>, step: Double, label: String, id: String, send: @escaping (Double) -> Void,
         @ViewBuilder extra: () -> Extra) {
        self.value = value
        self.range = range
        self.step = step
        self.label = label
        self.id = id
        self.send = send
        self.extra = extra()
    }

    private var shown: Double { min(range.upperBound, max(range.lowerBound, held ?? value)) }
    private var part: Double { (shown - range.lowerBound) / (range.upperBound - range.lowerBound) }

    var body: some View {
        HStack(spacing: 12) {
            HPIcon("lucide.volume-1", size: 19, strokeWidth: 2).accessibilityHidden(true)
            // no `step`: with one, iOS draws a tick for every stop under the track
            Slider(value: Binding(get: { shown }, set: { choose($0) }), in: range) { Text(label) } onEditingChanged: { on in
                dragging = on
                if !on { commit() }
            }
            .tint(GlasStyle(.label2))
            .accessibilityValue(spoken)
            .accessibilityAdjustableAction { way in
                choose(shown + (way == .increment ? step : -step))
                commit()
            }
            .accessibilityIdentifier(id)
            ZStack {
                HPIcon("lucide.volume-2", size: 19, strokeWidth: 2).opacity(0.3 + 0.7 * part)
                HPIcon("lucide.volume-1", size: 19, strokeWidth: 2)
            }
            .accessibilityHidden(true)
            extra
        }
        .foregroundStyle(.glas(.label2))
        .padding(.leading, SettingLine.inset).padding(.trailing, 16)
        .frame(minHeight: 46)
        .padding(.bottom, 4)
        .onChange(of: value) { _, new in
            // an earlier choice reported late does not move the slider back
            if !dragging, sent == nil || new == sent { settle() }
        }
        .transition(.opacity)
    }

    private var spoken: String {
        range.upperBound == 100 ? "\(model.localizer.number(shown, maxDecimals: 0)) %"
            : "\(model.localizer.number(shown, maxDecimals: 0)) / \(model.localizer.number(range.upperBound, maxDecimals: 0))"
    }

    private func choose(_ v: Double) {
        let next = min(range.upperBound, max(range.lowerBound, range.lowerBound + ((v - range.lowerBound) / step).rounded() * step))
        guard next != shown else { return }
        held = next
        session.feel(.tick)
    }

    private func commit() {
        guard let v = held, v != sent ?? value else { return }
        sent = v
        send(v)
        release?.cancel()
        // refused, or no answer: back to what Home Assistant has
        release = Task {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { settle() }
        }
    }

    private func settle() {
        sent = nil
        if !dragging { held = nil }
    }
}

extension VolumeLine where Extra == EmptyView {
    init(value: Double, range: ClosedRange<Double>, step: Double, label: String, id: String, send: @escaping (Double) -> Void) {
        self.init(value: value, range: range, step: step, label: label, id: id, send: send) { EmptyView() }
    }
}
