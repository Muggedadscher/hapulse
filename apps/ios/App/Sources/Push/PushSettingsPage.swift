import HAPulseKit
import HAPulseUI
import SwiftUI

/// Settings → "Mitteilungen": what this person is told while HAPulse is closed, on all their devices. Only what this home
/// can report stands here; smoke, gas, water and alarm have no switch. Where iOS does not let the app notify, that comes
/// first and the rest is dimmed.
struct PushSettingsPage: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(DoorbellModel.self) private var doorbell
    @Environment(\.openURL) private var openURL
    @State private var ring = false
    @State private var busy = false
    private let center = PushCenter.shared

    var body: some View {
        let l = model.localizer
        let offers = PushOffers.of(session, doorbell, l)
        let denied = center.permission == .denied, failed = center.store.phase == .failed
        PageScroll(readableWidth: 700) {
            card(l, denied: denied, failed: failed)
            if !failed {
                Group {
                    choices(offers, l)
                    if !offers.dangers.isEmpty { danger(offers.dangers, l) }
                }
                .opacity(denied ? 0.45 : 1)
                .disabled(denied)
            }
        }
        .hpAnimation(HPMotion.smooth, value: center.permission)
        .task { await center.store.load(center.service(session)) }
        .navigationDestination(isPresented: $ring) {
            PushRingPage().pageTitle(l.t("notify.ring"), pushed: true).hpPageToolbar()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.settings.page.notifications")
    }

    // MARK: what stands in the way

    @ViewBuilder
    private func card(_ l: Localizer, denied: Bool, failed: Bool) -> some View {
        if denied {
            PushStateCard(icon: "lucide.bell-off", title: l.t("notify.denied.title"), note: l.t("notify.denied.note"), button: l.t("notify.denied.allow")) {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
            }
        } else if failed {
            PushStateCard(icon: "lucide.circle-alert", title: l.t("notify.failed.title"), note: l.t("notify.failed.note"), button: l.t("notify.retry"), busy: busy) {
                run { await center.store.load(center.service(session)) }
            }
        } else if center.permission == .unasked {
            PushStateCard(icon: "lucide.bell-ring", title: l.t("notify.unasked.title"), note: l.t("notify.unasked.note"), button: l.t("notify.unasked.allow"), busy: busy) {
                run { await center.ask() }
            }
        }
    }

    private func run(_ work: @escaping @MainActor () async -> Void) {
        guard !busy else { return }
        busy = true
        Task {
            await work()
            busy = false
        }
    }

    // MARK: what is told

    private func choices(_ offers: PushOffers, _ l: Localizer) -> some View {
        let p = center.store.prefs
        return VStack(alignment: .leading, spacing: 8) {
            HPListGroup(separatorInset: SettingLine.inset) {
                if offers.ring {
                    Button { ring = true } label: {
                        PushValueRow(icon: "lucide.bell-ring", title: l.t("notify.ring"), value: PushText.ring(p, l), chevron: true)
                    }
                    .buttonStyle(.plain)
                    .hpPointer(.row)
                    .accessibilityIdentifier("hp.notify.ring")
                }
                if offers.rain { row("rain", "lucide.grid-2x2", l.t("notify.rain"), l.t("notify.rain.note"), p.rain) { $0.rain = $1 } }
                if offers.waste { row("waste", "lucide.trash-2", l.t("notify.waste"), l.t("notify.waste.note"), p.waste) { $0.waste = $1 } }
                if !offers.cameras.isEmpty {
                    row("person", "lucide.video", l.t("notify.person"), PushText.person(offers.cameras, l), p.person) { $0.person = $1 }
                }
                if offers.live { live(p.live, l) }
                row("faults", "lucide.circle-alert", l.t("notify.faults"), l.t("notify.faults.note"), p.faults) { $0.faults = $1 }
            }
            PushFoot(l.t("notify.foot"))
        }
    }

    private func row(_ id: String, _ icon: String, _ title: String, _ note: String, _ on: Bool,
                     _ set: @escaping (inout Push.Prefs, Bool) -> Void) -> some View {
        SettingSwitchRow(title: title, subtitle: note, id: "hp.notify.\(id)", on: on) { new in
            center.store.change(center.service(session)) { set(&$0, new) }
        } lead: { SettingIcon(icon) }
    }

    /// iOS has a switch of its own for these, apart from the notifications'.
    private func live(_ on: Bool, _ l: Localizer) -> some View {
        let may = center.cards.enabled
        return row("live", "lucide.smartphone", l.t("notify.live"), l.t(may ? "notify.live.note" : "notify.live.denied"), on && may) { $0.live = $1 }
            .disabled(!may)
    }

    private func danger(_ kinds: [PushOffers.Danger], _ l: Localizer) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HPCardHead(l.t("notify.danger"), icon: "lucide.shield-alert")
                .accessibilityAddTraits(.isHeader)
            HPListGroup {
                PushValueRow(icon: "lucide.flame", title: PushText.dangers(kinds, l), value: l.t("notify.danger.always"))
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("hp.notify.danger")
            }
            SettingFoot(l.t("notify.danger.foot"))
        }
    }
}

/// "Klingel": whether a ring is told, with a picture, with which sound, and which of the doorbell's own quick replies
/// stand in the notification.
struct PushRingPage: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(DoorbellModel.self) private var doorbell
    private let center = PushCenter.shared

    var body: some View {
        let l = model.localizer
        let p = center.store.prefs
        let replies = PushText.replies(options, off: p.ringRepliesOff)
        PageScroll(readableWidth: 700) {
            VStack(alignment: .leading, spacing: 8) {
                HPListGroup(separatorInset: SettingLine.inset) {
                    SettingSwitchRow(title: l.t("notify.ring.on"), id: "hp.notify.ring.on", on: p.ring) { on in
                        change { $0.ring = on }
                    } lead: { SettingIcon("lucide.bell-ring") }
                    if p.ring {
                        SettingSwitchRow(title: l.t("notify.ring.picture"), id: "hp.notify.ring.picture", on: p.ringPicture) { on in
                            change { $0.ringPicture = on }
                        } lead: { SettingIcon("lucide.image") }
                        sound(p.ringSound, l)
                    }
                }
                PushFoot(p.ring && p.ringSound == .gong ? l.t("notify.ring.sound.foot") : nil)
            }
            if p.ring, !replies.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HPCardHead(l.t("notify.ring.replies"), icon: "lucide.message-square-text")
                        .accessibilityAddTraits(.isHeader)
                    HPListGroup(separatorInset: SettingLine.inset) {
                        ForEach(Array(replies.enumerated()), id: \.element.text) { i, reply in
                            SettingSwitchRow(title: reply.text, id: "hp.notify.reply.\(i)", on: reply.on) { on in
                                let options = options
                                change { $0.ringRepliesOff = PushText.setReply(reply.text, on: on, options: options, off: $0.ringRepliesOff) }
                            } lead: { SettingIcon(PushWords.isParcel(reply.text) ? "lucide.package" : "lucide.message-square-text") }
                        }
                    }
                    SettingFoot(l.t("notify.ring.replies.foot"))
                }
            }
        }
        .hpAnimation(HPMotion.smooth, value: p.ring)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.notify.ring.page")
    }

    /// Of all doorbells, each reply once.
    private var options: [String] {
        var seen: Set<String> = []
        return doorbell.doorbells(session, locale: Locale(identifier: model.localizer.locale.rawValue))
            .flatMap { Doorbell.quickReplyOptions($0.quickReplyEntity.flatMap { session.entities[$0] }) }
            .filter { seen.insert($0).inserted }
    }

    private func change(_ edit: (inout Push.Prefs) -> Void) { center.store.change(center.service(session), edit) }

    /// The menu of iOS, as for the lock on the doorbell's own page; the gong is heard once it is chosen.
    private func sound(_ now: Push.Sound, _ l: Localizer) -> some View {
        let value = l.t("notify.ring.sound.\(now.rawValue)")
        return HStack(spacing: 12) {
            SettingIcon("lucide.volume-2")
            Text(l.t("notify.ring.sound")).hpText(.body).foregroundStyle(.glas(.label))
            Spacer(minLength: 8)
            Menu {
                Picker(l.t("notify.ring.sound"), selection: Binding(get: { now }, set: { next in
                    guard next != now else { return }
                    session.feel(.tap)
                    change { $0.ringSound = next }
                    if next == .gong { DoorbellChime.play() }
                })) {
                    ForEach(Push.Sound.allCases, id: \.self) { Text(l.t("notify.ring.sound.\($0.rawValue)")).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                HStack(spacing: 4) {
                    Text(value).hpText(.body)
                    HPIcon("lucide.chevrons-up-down", size: 14, strokeWidth: 2).accessibilityHidden(true)
                }
                .foregroundStyle(.glas(.label2))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hpPointer(.text)
            .accessibilityLabel(l.t("notify.ring.sound"))
            .accessibilityValue(value)
            .accessibilityIdentifier("hp.notify.ring.sound")
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
    }
}

// MARK: - Parts

/// The group's footnote; when the newest change was not saved, that instead.
private struct PushFoot: View {
    let text: String?
    init(_ text: String?) { self.text = text }
    @Environment(AppModel.self) private var model

    var body: some View {
        let failed = PushCenter.shared.store.saveFailed, l = model.localizer
        VStack(spacing: 0) {
            if failed {
                Text(l.t("notify.saveFailed")).hpText(.footnote).foregroundStyle(.glas(.redInk)).padding(.horizontal, 16)
                    .accessibilityIdentifier("hp.notify.saveFailed")
            } else if let text {
                SettingFoot(text)
            }
        }
        .onChange(of: failed) { if failed { AccessibilityNotification.Announcement(l.t("notify.saveFailed")).post() } }
    }
}

/// A row that says something: symbol, name, the value at its end, and a chevron where it leads on. At the accessibility
/// text sizes the value stands below the name.
struct PushValueRow: View {
    let icon: String
    let title: String
    let value: String
    var warns = false
    var chevron = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let below = typeSize.isAccessibilitySize
        HStack(spacing: 12) {
            SettingIcon(icon)
            VStack(alignment: .leading, spacing: 1) {
                HPWordText(title, style: .body, lineLimit: 10).foregroundStyle(.glas(.label))
                if below { words }
            }
            // no spacer: its two gaps would break "Rauch, Wasser und Alarm" into two lines
            .frame(maxWidth: .infinity, alignment: .leading)
            if !below { words.multilineTextAlignment(.trailing) }
            if chevron { RowChevron() }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }

    private var words: some View {
        Text(verbatim: value).hpText(.body).foregroundStyle(.glas(warns ? .warnInk : .label2)).contentTransition(.opacity)
    }
}

/// What stands in the way of the notifications, with the one button that helps.
private struct PushStateCard: View {
    let icon: String
    let title: String
    let note: String
    let button: String
    var busy = false
    let action: () -> Void

    var body: some View {
        HPCard {
            HStack(alignment: .top, spacing: 12) {
                SettingIcon(icon)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).hpText(.headline).foregroundStyle(.glas(.label)).accessibilityAddTraits(.isHeader)
                    Text(note).hpText(.subhead).foregroundStyle(.glas(.label2))
                    Button(action: action) {
                        Text(button).hpText(.subhead, weight: .semibold)
                            .foregroundStyle(.accentPart(.onProminent))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 6)
                            .frame(minHeight: 38)
                            .background(.accentPart(.prominent), in: Capsule())
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(HPPressButtonStyle())
                    .disabled(busy)
                    .padding(.top, 6)
                    .accessibilityIdentifier("hp.notify.state.button")
                }
                .padding(.top, 5)
                Spacer(minLength: 0)
            }
        }
        .transition(.opacity)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.notify.state")
    }
}
