import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit
import HAPulseKit
import HAPulseUI

/// The windows of the two-factor sign-in (Jannick, 2026-12-27; web `TwoFactorSheet`): the reminder with "Später", then
/// saving and entering the code, then "it is on". The setup itself lives in the session (`TwoFactorFlow`): the window can
/// close while the user is in "Passwords".
struct TwoFactorSheet: View {
    /// `ask`: the reminder; the hint and the settings begin with the `setup`
    enum Phase: String, Identifiable {
        case ask, setup, done
        var id: String { rawValue }
    }

    @State private var phase: Phase
    @State private var code = ""
    /// the QR code and the key are open
    @State private var other = false
    /// "Passwords" was opened from here: coming back, the code is next
    @State private var saved = false
    @FocusState private var typing: Bool
    @Environment(AppModel.self) private var model
    @Environment(AppController.self) private var app
    @Environment(HomeSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    init(start: Phase) { _phase = State(initialValue: start) }

    private var flow: TwoFactorFlow { session.twoFactor }
    /// The demo has no address of its own.
    /// "iPhone" or "iPad", for the texts that name the device
    private var deviceName: [String: I18nArg] { ["device": .text(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")] }
    private var host: String { app.isDemo ? "ha.example.org" : TwoFactor.host(app.address) }

    var body: some View {
        let l = model.localizer
        FittedSheet(title: l.t(phase == .ask ? "twoFactor.askTitle" : phase == .setup ? "twoFactor.setUp" : "twoFactor.doneTitle"), id: "hp.twofactor") {
            Group {
                switch phase {
                case .ask: ask(l)
                case .setup: steps(l)
                case .done: done(l)
                }
            }
            .navigationDestination(isPresented: $other) { TwoFactorKeyPage(account: account, host: host) }
        }
        .onAppear {
            flow.forgetProblem()
            if phase == .setup { begin() }
        }
        // a wrong or outdated code is not worth correcting digit by digit
        .onChange(of: flow.problem) { _, problem in
            guard let problem else { return }
            session.feel(.failure)
            if problem != .unreachable { code = "" }
        }
        .onChange(of: scenePhase) { _, now in
            guard now == .active, saved, phase == .setup, !other else { return }
            saved = false
            typing = true
        }
    }

    private var account: String { session.user?.name ?? "" }

    /// Not tied to the window: closed in between, the setup still arrives and is there the next time.
    private func begin() { Task { [flow = self.flow] in await flow.begin() } }

    // MARK: the reminder

    @ViewBuilder
    private func ask(_ l: Localizer) -> some View {
        VStack(spacing: 8) {
            Mark()
                .padding(.bottom, 8)
            Text(l.t("twoFactor.askHead")).hpText(.title2).foregroundStyle(.glas(.label))
                .accessibilityAddTraits(.isHeader)
            Text(l.t("twoFactor.askText")).hpText(.body).foregroundStyle(.glas(.label2))
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 340)
        .frame(maxWidth: .infinity)
        .padding(.top, 2)
        .padding(.bottom, 20)
        HPListGroup {
            HPListRow(l.t("twoFactor.askWhere", deviceName), icon: "lucide.key-round", minHeight: 52, bare: true)
            HPListRow(l.t("twoFactor.askWhen"), icon: "lucide.log-in", minHeight: 52, bare: true)
        }
        Text(l.t("twoFactor.askFoot")).hpText(.footnote).foregroundStyle(.glas(.label2))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16)
            .padding(.top, 8)
        WideButton(title: l.t("twoFactor.setUp")) {
            session.feel(.tap)
            begin()
            HPMotion.run(HPMotion.smooth) { phase = .setup }
        }
        .padding(.top, 20)
        .accessibilityIdentifier("hp.twofactor.setup")
        WideButton(title: l.t("twoFactor.later"), quiet: true) { dismiss() }
            .padding(.top, 10)
            .accessibilityIdentifier("hp.twofactor.later")
    }

    // MARK: saving and entering the code

    @ViewBuilder
    private func steps(_ l: Localizer) -> some View {
        heading(l.t("twoFactor.step1"), first: true)
        HPListGroup {
            Button { save() } label: {
                HStack(spacing: 12) {
                    HPIcon("lucide.key-round", size: 22, strokeWidth: 1.75).foregroundStyle(.glas(.label2)).frame(width: 32, height: 32)
                        .accessibilityHidden(true)
                    Text(l.t("twoFactor.save")).hpText(.headline).foregroundStyle(.accentPart(.accentInk))
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hpPointer(.row)
            .accessibilityIdentifier("hp.twofactor.save")
            Button { other = true } label: {
                HPListRow(l.t("twoFactor.otherApp"), minHeight: 52) {
                    HPIcon("lucide.chevron-right", size: 16, strokeWidth: 2).foregroundStyle(.glas(.label3))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .hpPointer(.row)
            .accessibilityIdentifier("hp.twofactor.other")
        }
        .disabled(flow.setup == nil)
        if !host.isEmpty { GroupFoot(l.t("twoFactor.pick", ["host": .text(host)])).padding(.top, 8) }
        if flow.problem == .expired { problem(l.t("twoFactor.expired")) }
        if flow.setup == nil, flow.problem == .unreachable {
            problem(l.t("twoFactor.unreachable"))
            WideButton(title: l.t("twoFactor.retry"), quiet: true) { begin() }
                .padding(.top, 10)
                .accessibilityIdentifier("hp.twofactor.retry")
        }

        heading(l.t("twoFactor.step2"))
        CodeField(code: $code, typing: $typing, wrong: flow.problem == .wrong, label: l.t("twoFactor.step2"))
        if flow.problem == .wrong { problem(l.t("twoFactor.wrong")) }
        if flow.setup != nil, flow.problem == .unreachable { problem(l.t("twoFactor.unreachable")) }
        GroupFoot(l.t("twoFactor.codeFoot")).padding(.top, 8)
        WideButton(title: l.t("twoFactor.turnOn"), busy: flow.busy && flow.setup != nil) { turnOn() }
            .disabled(flow.setup == nil || code.count != TwoFactor.digits)
            .padding(.top, 20)
            .accessibilityIdentifier("hp.twofactor.on")
    }

    private func heading(_ title: String, first: Bool = false) -> some View {
        Text(title).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label2))
            .padding(.horizontal, 16)
            .padding(.top, first ? 4 : 22)
            .padding(.bottom, 8)
            .accessibilityAddTraits(.isHeader)
    }

    private func problem(_ text: String) -> some View {
        NoteBox(text: text, problem: true).padding(.top, 10).accessibilityIdentifier("hp.twofactor.problem")
    }

    /// Hands the secret to "Passwords"; without that app the code is shown for another one.
    private func save() {
        guard let setup = flow.setup, let url = URL(string: TwoFactor.link(secret: setup.secret, account: account, host: host)) else { return }
        openURL(url) { accepted in
            if accepted { saved = true } else { other = true }
        }
    }

    private func turnOn() {
        typing = false
        Task {
            guard await flow.confirm(code) else { return }
            session.feel(.success)
            HPMotion.run(HPMotion.smooth) { phase = .done }
        }
    }

    // MARK: it is on

    @ViewBuilder
    private func done(_ l: Localizer) -> some View {
        VStack(spacing: 8) {
            Mark(done: true)
                .padding(.bottom, 8)
            Text(l.t("twoFactor.doneHead")).hpText(.title2).foregroundStyle(.glas(.label))
                .accessibilityAddTraits(.isHeader)
            Text(l.t("twoFactor.doneText", deviceName)).hpText(.body).foregroundStyle(.glas(.label2))
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 340)
        .frame(maxWidth: .infinity)
        .padding(.top, 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.twofactor.done")
        WideButton(title: l.t("twoFactor.finish")) { dismiss() }
            .padding(.top, 28)
            .accessibilityIdentifier("hp.twofactor.finish")
    }
}

/// The shield over the six places of the code, which light up one after the other; once it is on, the green check springs in.
private struct Mark: View {
    var done = false
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hpScene) private var scene

    var body: some View {
        let there = shown || reduceMotion || scene
        VStack(spacing: 12) {
            HPIcon(done ? "lucide.check" : "lucide.shield-check", size: done ? 38 : 42, strokeWidth: done ? 2.6 : 1.5)
                .foregroundStyle(.glas(done ? .green : .label2))
                .scaleEffect(!done || there ? 1 : 0.4)
                .frame(width: 84, height: 84)
                .background(.glas(done ? .greenSoft : .group), in: Circle())
                .hpAnimation(HPMotion.bouncy, value: there)
            if !done {
                HStack(spacing: 8) {
                    ForEach(0..<TwoFactor.digits, id: \.self) { i in
                        Circle().fill(.glas(.label3)).frame(width: 8, height: 8)
                            .opacity(there ? 1 : 0.25)
                            .scaleEffect(there ? 1 : 0.6)
                            .hpAnimation(HPMotion.snappy.delay(0.25 + Double(i) * 0.08), value: there)
                    }
                }
            }
        }
        .onAppear { shown = true }
        .accessibilityHidden(true)
    }
}

/// Six boxes with one real field over them, so the keyboard's suggestion, pasting and VoiceOver work.
private struct CodeField: View {
    @Binding var code: String
    var typing: FocusState<Bool>.Binding
    let wrong: Bool
    let label: String

    var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<TwoFactor.digits, id: \.self) { i in
                let digit = i < code.count ? String(code[code.index(code.startIndex, offsetBy: i)]) : ""
                Text(digit).hpText(.title1, weight: .semibold).monospacedDigit().foregroundStyle(.glas(.label))
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: 44, minHeight: 54, maxHeight: 54)
                    .background(.glas(.fill), in: box)
                    .overlay {
                        if wrong { box.strokeBorder(.glas(.red), lineWidth: 2) }
                        else if i == code.count { box.strokeBorder(.accentPart(.accentInk), lineWidth: 2) }
                    }
            }
        }
        .accessibilityHidden(true)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 14)
        .padding(.vertical, 18)
        .background(.glas(.group), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            TextField(label, text: $code, prompt: Text(verbatim: ""))
                .textContentType(.oneTimeCode)
                .keyboardType(.numberPad)
                .focused(typing)
                .foregroundStyle(.clear)
                .tint(.clear)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .accessibilityLabel(label)
                .accessibilityIdentifier("hp.twofactor.code")
        }
        .contentShape(Rectangle())
        .onTapGesture { typing.wrappedValue = true }
        .onChange(of: code) { _, new in
            let digits = TwoFactor.code(new)
            if digits != new { code = digits }
            // complete: the keyboard goes by itself. On the iPad the window slides down with it, away from under a tap on
            // "Einschalten", which then did nothing.
            if digits.count == TwoFactor.digits { typing.wrappedValue = false }
        }
    }

    private var box: RoundedRectangle { RoundedRectangle(cornerRadius: 14, style: .continuous) }
}

/// "Andere App oder anderes Gerät": the QR code and the key.
private struct TwoFactorKeyPage: View {
    let account: String
    let host: String
    @State private var copied = false
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = model.localizer, secret = session.twoFactor.setup?.secret
        ScrollView {
            HPListGroup {
                VStack(spacing: 12) {
                    if let secret, let picture = Self.picture(TwoFactor.link(secret: secret, account: account, host: host, scheme: "otpauth")) {
                        Image(uiImage: picture).interpolation(.none).resizable().scaledToFit()
                            .frame(width: 176, height: 176)
                            .padding(12)
                            // black on white in the dark, too: cameras read nothing else reliably
                            .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .accessibilityLabel(l.t("twoFactor.qrAlt"))
                    }
                    Text(l.t("twoFactor.scanApp")).hpText(.subhead).foregroundStyle(.glas(.label2)).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 18)
                .padding(.top, 20)
                .padding(.bottom, 16)
                Button {
                    guard let secret else { return }
                    // gone from the clipboard after five minutes: it is as good as the code itself
                    UIPasteboard.general.setItems([[UIPasteboard.typeAutomatic: secret]], options: [.expirationDate: Date().addingTimeInterval(300)])
                    copied = true
                    session.feel(.success)
                } label: {
                    HPListRow(l.t(copied ? "twoFactor.copied" : "twoFactor.copyKey"), icon: copied ? "lucide.check" : "lucide.copy", minHeight: 52, bare: true)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hpPointer(.row)
                .disabled(secret == nil)
                .accessibilityIdentifier("hp.twofactor.copy")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(.glas(.sheetSolid))
        .navigationTitle(l.t("twoFactor.otherApp"))
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.twofactor.key")
    }

    private static func picture(_ link: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(link.utf8)
        filter.correctionLevel = "M"
        guard let image = filter.outputImage, let drawn = CIContext().createCGImage(image, from: image.extent) else { return nil }
        return UIImage(cgImage: drawn)
    }
}
