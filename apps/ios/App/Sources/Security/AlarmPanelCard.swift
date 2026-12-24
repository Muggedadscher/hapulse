import SwiftUI
import HAPulseKit
import HAPulseUI

/// The alarm card (web `AlarmPanelCard` in Glas): the panel's state in a circle 56 (armed green, arming and entry delay
/// amber, triggered red with a red ring round the card), its name and state 22 bold, then the modes the panel offers in
/// two columns, 52 high; the active mode in `accentSoft` with an accent ring, "Unscharf" on a line of its own when it
/// would stand alone. A mode without a code is sent at once like the web; with a `code_format` the code pad opens.
struct AlarmPanelCard: View {
    let panel: HAEntity
    @Environment(\.poolInWindow) private var inWindow
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    /// The pad remembers which panel it was opened for: the page may show another (more severe) one meanwhile, and the
    /// code must not go there (web `pendingAction`).
    @State private var pad: AlarmCodeRequest?
    /// The call without a code that is on its way, so that a quick second tap does not send it twice. Every other mode
    /// stays open: disarming never waits for an answer.
    @State private var running: String?

    var body: some View {
        let l = model.localizer
        let state = panel.state
        let tone = Alarm.stateTone(state)
        let actions = Alarm.actions(panel)
        HPCard(surface: inWindow ? .group : .card) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    HPIcon(Alarm.stateIcon(state), size: 28, strokeWidth: 1.5)
                        .foregroundStyle(tone.ink)
                        .frame(width: 56, height: 56)
                        .background(tone.soft, in: Circle())
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(session.name(of: panel))
                            .hpText(.footnote).foregroundStyle(.glas(.label2)).lineLimit(1)
                        Text(EntityDisplay.label(l, session.stateTranslations, domain: "alarm_control_panel", state: state))
                            .hpText(.title2).foregroundStyle(.glas(.label))
                            .lineLimit(2).minimumScaleFactor(0.8)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("hp.securityPage.alarm_panel.state")
                // two columns; a mode alone in the last row ("Unscharf", always last) takes the row (web `nth-child(odd)`)
                Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                    ForEach(Array(stride(from: 0, to: actions.count, by: 2)), id: \.self) { i in
                        GridRow {
                            mode(actions[i], state: state, l)
                                .gridCellColumns(i + 1 < actions.count ? 1 : 2)
                            if i + 1 < actions.count { mode(actions[i + 1], state: state, l) }
                        }
                    }
                }
            }
        }
        .overlay {
            if tone == .triggered {
                RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.glas(.red), lineWidth: 2)
            }
        }
        .sheet(item: $pad) { request in
            // a late answer of an earlier pad must not close a newer one; the pad shows its notices itself
            AlarmCodePad(request: request) { if pad?.id == request.id { pad = nil } }.hpFeedback()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.securityPage.alarm_panel")
    }

    private func mode(_ action: Alarm.Action, state: String, _ l: Localizer) -> some View {
        let active = state == action.targetState
        let disabled = Alarm.isDisabled(state, action)
        return Button {
            if Alarm.needsCode(panel) {
                // a second quick tap must not replace the open pad
                guard pad == nil else { return }
                pad = AlarmCodeRequest(action: action, entityId: panel.entityId, name: session.name(of: panel))
            } else {
                switchTo(action)
            }
        } label: {
            Text(l.t(action.labelKey))
                .hpText(.subhead, weight: .semibold)
                .foregroundStyle(active ? AnyShapeStyle(.accentPart(.accentInk)) : AnyShapeStyle(.glas(.label)))
                .lineLimit(2)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .background(active ? AnyShapeStyle(.accentPart(.accentSoft)) : AnyShapeStyle(.glas(.fill)),
                            in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay {
                    if active {
                        RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.accentPart(.accent), lineWidth: 2)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(HPPressButtonStyle())
        .disabled(disabled)
        .opacity(disabled && !active ? 0.45 : 1)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("hp.securityPage.alarm.\(action.rawValue)")
    }

    private func switchTo(_ action: Alarm.Action) {
        let id = panel.entityId
        let call = "\(id) \(action.rawValue)"
        guard running != call else { return }
        running = call
        Task { @MainActor in
            // a refusal shows its notice (`HomeSession.call`)
            if (try? await session.call("alarm_control_panel", action.service, target: ["entity_id": .string(id)])) != nil {
                session.feel(.success)
            }
            if running == call { running = nil }
        }
    }
}

extension Alarm.StateTone {
    var ink: AnyShapeStyle {
        switch self {
        case .calm: AnyShapeStyle(.glas(.label2))
        case .armed: AnyShapeStyle(.glas(.greenInk))
        case .warning: AnyShapeStyle(.glas(.warnInk))
        case .triggered: AnyShapeStyle(.glas(.redInk))
        }
    }

    var soft: AnyShapeStyle {
        switch self {
        case .calm: AnyShapeStyle(.glas(.fill))
        case .armed: AnyShapeStyle(.glas(.greenSoft))
        case .warning: AnyShapeStyle(.glas(.warnSoft))
        case .triggered: AnyShapeStyle(.glas(.redSoft))
        }
    }
}

/// What the code pad is open for.
struct AlarmCodeRequest: Identifiable, Equatable {
    let id = UUID()
    let action: Alarm.Action
    let entityId: String
    let name: String
}

/// The alarm code (web `NumpadModal` in Glas): a window with the mode as its title that does not close by dragging;
/// "Gib deinen Alarmcode ein", up to 8 digits as dots, keys 76 round, delete and confirm beside the 0, "Abbrechen"
/// below. Home Assistant accepts → the pad closes; refuses (wrong code) → the dots shake and it starts over; no answer
/// (timeout, connection gone) → the pad closes, since the alarm may have switched: its state shows what happened. A
/// mode the panel cannot take any more (someone else switched it meanwhile) is not sent.
struct AlarmCodePad: View {
    let request: AlarmCodeRequest
    let onClose: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @State private var digits = ""
    @State private var sending = false
    @State private var shakes = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let l = model.localizer
        VStack(spacing: 0) {
            HPDetailHeader(title: l.t(request.action.labelKey), subtitle: request.name,
                           closeLabel: l.t("security.alarmPanel.numpad.cancel"), onClose: onClose)
            ScrollView {
                VStack(spacing: 0) {
                    Text(l.t("security.alarmPanel.numpad.subtitle")).hpText(.subhead).foregroundStyle(.glas(.label2))
                        .multilineTextAlignment(.center)
                    HStack(spacing: 14) {
                        ForEach(0..<max(4, digits.count), id: \.self) { i in
                            Circle()
                                .fill(i < digits.count ? AnyShapeStyle(.glas(.label)) : AnyShapeStyle(.clear))
                                .strokeBorder(i < digits.count ? AnyShapeStyle(.clear) : AnyShapeStyle(.glas(.label3)), lineWidth: 1.5)
                                .frame(width: 14, height: 14)
                        }
                    }
                    .frame(height: 16)
                    .modifier(Shake(amount: CGFloat(shakes)))
                    .animation(reduceMotion ? nil : .linear(duration: 0.4), value: shakes)
                    .padding(.top, 18)
                    .padding(.bottom, 20)
                    .accessibilityElement()
                    .accessibilityLabel(l.t("security.alarmPanel.numpad.digitsEntered", ["count": .number(Double(digits.count))]))
                    .accessibilityIdentifier("hp.alarmPad.dots")
                    Grid(horizontalSpacing: 22, verticalSpacing: 14) {
                        ForEach([["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"]], id: \.self) { row in
                            GridRow { ForEach(row, id: \.self) { d in digit(d) } }
                        }
                        GridRow {
                            key(label: l.t("security.alarmPanel.numpad.backspace"), id: "delete", filled: false) {
                                HPIcon("lucide.delete", size: 26, strokeWidth: 1.75)
                            } action: {
                                digits = String(digits.dropLast())
                            }
                            .disabled(digits.isEmpty)
                            digit("0")
                            key(label: l.t("security.alarmPanel.numpad.confirm"), id: "confirm", filled: true) {
                                HPIcon("lucide.check", size: 28, strokeWidth: 2.25)
                            } action: {
                                confirm()
                            }
                            .disabled(digits.isEmpty || sending)
                        }
                    }
                    Button(l.t("security.alarmPanel.numpad.cancel"), action: onClose)
                        .hpText(.body)
                        .foregroundStyle(.accentPart(.accentInk))
                        .frame(minHeight: 44)
                        .padding(.top, 14)
                        .accessibilityIdentifier("hp.alarmPad.cancel")
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .background(.glas(.card))
        .presentationDetents([.large])
        .interactiveDismissDisabled()
        .hpSheetSurface()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.alarmPad")
    }

    private func digit(_ d: String) -> some View {
        key(label: d, id: d, filled: true) {
            // the keys keep their circle: the digits grow with the text size up to xxxLarge, like the phone's keypad
            Text(verbatim: d).hpText(.keypad).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        } action: {
            if digits.count < 8 { digits += d }
        }
        .disabled(sending)
    }

    private func key<Face: View>(label: String, id: String, filled: Bool, @ViewBuilder content: () -> Face,
                                  action: @escaping () -> Void) -> some View {
        Button(action: action) {
            content()
                .foregroundStyle(id == "confirm" ? AnyShapeStyle(.accentPart(.onProminent)) : AnyShapeStyle(.glas(.label)))
                .frame(width: 76, height: 76)
                .background(id == "confirm" ? AnyShapeStyle(.accentPart(.prominent)) : filled ? AnyShapeStyle(.glas(.group)) : AnyShapeStyle(.clear),
                            in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(HPPressButtonStyle())
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityIdentifier("hp.alarmPad.key.\(id)")
    }

    private func confirm() {
        guard !digits.isEmpty, !sending else { return }
        let session = session
        guard let state = session.entities[request.entityId]?.state, !Alarm.isDisabled(state, request.action) else {
            session.feel(.failure)
            onClose()
            return
        }
        sending = true
        let code = digits
        Task { @MainActor in
            do {
                try await session.call("alarm_control_panel", request.action.service, data: ["code": .string(code)],
                                       target: ["entity_id": .string(request.entityId)])
                session.feel(.success)
                onClose()
            } catch {
                // the notice says why (`HomeSession.call`)
                session.feel(.failure)
                guard HAError.refused(error) else {
                    onClose()
                    return
                }
                // refused (wrong code): start over like the web's pad
                digits = ""
                sending = false
                shakes += 1
                UIAccessibility.post(notification: .announcement, argument: model.localizer.t("security.alarmPanel.numpad.subtitle"))
            }
        }
    }
}

/// A short side-to-side shake per step of `amount` (the web's `shake` on a wrong code).
private struct Shake: GeometryEffect {
    var amount: CGFloat
    var animatableData: CGFloat {
        get { amount }
        set { amount = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 8 * sin(amount * .pi * 4), y: 0))
    }
}
