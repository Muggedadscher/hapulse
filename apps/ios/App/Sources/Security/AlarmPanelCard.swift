import SwiftUI
import HAPulseKit
import HAPulseUI

/// An alarm panel: its modes as one list (symbol, name, a tick at the one that is on), as high in the window behind the
/// alarm chip as on the security page. The row that stands out glides along: grey while disarmed, green while armed; as
/// long as the panel arms, waits for the code or has gone off, disarming is the one prominent row. Above it the state,
/// where nothing else says it. A mode without a code is sent at once like the web; with a `code_format` the code pad opens.
struct AlarmPanelCard: View {
    let panel: HAEntity
    let place: Place
    /// What the code pad is open for. It belongs to the page or window (`alarmCodePad`), not to the card: the card may show
    /// another (more severe) panel meanwhile, or be laid out anew when the window changes its width, and the pad stays
    /// open for the panel it was opened for (web `pendingAction`).
    @Binding var pad: AlarmCodeRequest?
    @Environment(\.poolInWindow) private var inWindow
    @Environment(\.hpLevel) private var level
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    /// The call without a code that is on its way, so that a quick second tap does not send it twice. Every other mode
    /// stays open: disarming never waits for an answer.
    @State private var running: String?
    @Namespace private var rows

    enum Place: Equatable {
        /// the window's only panel: a big shield with the state below it
        case alone
        /// one of several in the window: its name and state in a line
        case named
        /// the security page: the tafel at its top has the state; `named` with several panels, since the page shows the
        /// most severe one and may change to another
        case page(named: Bool)
    }

    var body: some View {
        let l = model.localizer
        let state = panel.state
        let actions = Alarm.actions(panel)
        let marked = Alarm.marked(state, actions)
        VStack(alignment: .leading, spacing: place == .alone ? 20 : 10) {
            head(state, ticked: marked?.targetState == state, l)
            // on the page its rows share the room the grid gives the card
            (level ? AnyLayout(HPSpreadRows()) : AnyLayout(VStackLayout(spacing: 0))) {
                ForEach(Array(actions.enumerated()), id: \.element) { i, action in
                    mode(action, marked: action == marked, state: state, l)
                        .overlay(alignment: .top) {
                            // the row that stands out has no lines
                            if i > 0, action != marked, actions[i - 1] != marked {
                                HPSeparator(leading: 50).padding(.trailing, -8)
                            }
                        }
                }
            }
            .padding(6)
            .background(.glas(inWindow ? .group : .card), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .hpAnimation(HPMotion.snappy, value: state)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.securityPage.alarm_panel")
    }

    @ViewBuilder
    private func head(_ state: String, ticked: Bool, _ l: Localizer) -> some View {
        let tone = Alarm.stateTone(state)
        let words = EntityDisplay.label(l, session.stateTranslations, domain: "alarm_control_panel", state: state)
        let name = session.name(of: panel)
        // green and grey are said by the words; amber and red also colour them
        let ink = tone == .warning || tone == .triggered ? tone.ink : nil
        switch place {
        case .alone:
            VStack(spacing: 10) {
                shield(state, tone, circle: 84, icon: 42, strokeWidth: 1.5)
                Text(words).hpText(.title2).foregroundStyle(tone == .triggered ? tone.ink : AnyShapeStyle(.glas(.label)))
                    .multilineTextAlignment(.center)
                    .hpCounting(words)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(name), \(words)")
            .accessibilityIdentifier("hp.securityPage.alarm_panel.state")
        case .named:
            HStack(spacing: 12) {
                shield(state, tone, circle: 40, icon: 21, strokeWidth: 1.75)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: name).hpText(.headline).foregroundStyle(.glas(.label)).lineLimit(2)
                    Text(words).hpText(.subhead).foregroundStyle(ink ?? AnyShapeStyle(.glas(.label2))).hpCounting(words)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("hp.securityPage.alarm_panel.state")
        case .page(let named):
            // the tick says the state; what has none is said here, too, should the tafel be hidden
            SecurityHead(icon: "lucide.shield", title: named ? name : l.t("home.chipmodals.alarm.title"), count: ticked ? nil : words,
                         countStyle: ink ?? AnyShapeStyle(.glas(.label2)))
        }
    }

    private func shield(_ state: String, _ tone: Alarm.StateTone, circle: CGFloat, icon: CGFloat, strokeWidth: CGFloat) -> some View {
        HPIcon(Alarm.stateIcon(state), size: icon, strokeWidth: strokeWidth)
            .foregroundStyle(tone.ink)
            .id(Alarm.stateIcon(state))
            .transition(.scale(scale: 0.6).combined(with: .opacity))
            .hpBreathe(tone == .warning || tone == .triggered)
            .hpSymbolFrame(circle)
            .background(tone.soft, in: Circle())
            .background {
                if tone == .triggered { Circle().fill(tone.soft).opacity(0.55).padding(-circle * 0.11) }
            }
            .hpAnimation(HPMotion.bouncy, value: state)
            .accessibilityHidden(true)
    }

    private func mode(_ action: Alarm.Action, marked: Bool, state: String, _ l: Localizer) -> some View {
        let active = state == action.targetState
        let disabled = Alarm.isDisabled(state, action)
        let urged = marked && !active
        let ink = urged ? AnyShapeStyle(.accentPart(.onProminent)) : active && action != .disarm ? AnyShapeStyle(.glas(.greenInk)) : AnyShapeStyle(.glas(.label))
        return Button {
            if Alarm.needsCode(panel) {
                // a second quick tap must not replace the open pad
                guard pad == nil else { return }
                pad = AlarmCodeRequest(action: action, entityId: panel.entityId, name: session.name(of: panel))
            } else {
                switchTo(action)
            }
        } label: {
            HStack(spacing: 14) {
                HPIcon(action.icon, size: 22, strokeWidth: 1.75).hpSymbolFrame(22)
                    .foregroundStyle(marked ? ink : AnyShapeStyle(.glas(.label2)))
                Text(l.t(action.labelKey))
                    .hpText(.body, weight: marked ? .semibold : nil)
                    .foregroundStyle(ink)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if active { HPIcon("lucide.check", size: 20, strokeWidth: 2.25).foregroundStyle(ink).transition(.opacity) }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 52)
            .hpFillsRow()
            .background {
                if marked {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(urged ? AnyShapeStyle(.accentPart(.prominent)) : action == .disarm ? AnyShapeStyle(.glas(.fill)) : AnyShapeStyle(.glas(.greenSoft)))
                        .matchedGeometryEffect(id: "marked", in: rows)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(HPPressButtonStyle(pointer: .row))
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

extension View {
    /// Shows the code pad for the mode set in `request`.
    func alarmCodePad(_ request: Binding<AlarmCodeRequest?>) -> some View {
        sheet(item: request) { r in
            // a late answer of an earlier pad must not close a newer one; the pad shows its notices itself
            AlarmCodePad(request: r) { if request.wrappedValue?.id == r.id { request.wrappedValue = nil } }.hpFeedback()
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
