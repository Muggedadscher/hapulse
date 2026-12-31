import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import HAPulseKit
import HAPulseUI

/// The code for the account, one step per page (Jannick, 31.12.2026: easy for people who are not at home with technology;
/// web `TwoFactorGuide`): the question with "Später", getting the code in "Passwords", inserting it with one tap, done.
/// "Klappt nicht?" on both steps leads to help. The setup itself lives in the session (`TwoFactorFlow`): the pages can
/// close while the user is in "Passwords". That the code has to be copied over stays on purpose: it proves that it is saved,
/// and nobody in the home can undo a lock-out.
struct TwoFactorGuide: View {
    /// `ask`: the daily question; the hint and the settings begin with the first step
    enum Start: String, Identifiable {
        case ask, setup
        var id: String { rawValue }
    }

    enum Step: Hashable {
        case get
        /// `other`: the code comes from another app, so it is typed
        case put(other: Bool)
        case help(other: Bool), noName, wrong(other: Bool), otherApp, done
    }

    let start: Start
    @State private var path: [Step] = []
    @State private var code = ""
    /// what was inserted is no code
    @State private var noCode = false
    @State private var copied = false
    @FocusState private var typing: Bool
    @Environment(AppModel.self) private var model
    @Environment(AppController.self) private var app
    @Environment(HomeSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.hpScene) private var scene

    private var flow: TwoFactorFlow { session.twoFactor }
    private var device: [String: I18nArg] { ["device": .text(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")] }
    private var account: String { session.user?.name ?? "" }
    /// The demo has no address of its own.
    private var host: String { app.isDemo ? "ha.example.org" : TwoFactor.host(app.address) }
    private func t(_ key: String, _ args: [String: I18nArg] = [:]) -> String { model.localizer.t(key, args) }

    var body: some View {
        NavigationStack(path: $path) {
            Group { if start == .ask { ask } else { get } }
                .navigationDestination(for: Step.self) { step in
                    switch step {
                    case .get: get
                    case .put(let other): put(other)
                    case .help(let other): help(other)
                    case .noName: noName
                    case .wrong(let other): wrong(other)
                    case .otherApp: otherApp
                    case .done: done
                    }
                }
        }
        .tint(AccentStyle(.accentInk))
        .onAppear {
            flow.forgetProblem()
            if start == .setup { begin() }
        }
        .onChange(of: path) { noCode = false }
        // a wrong or outdated code is not worth correcting digit by digit
        .onChange(of: flow.problem) { _, problem in
            guard let problem else { return }
            session.feel(.failure)
            if problem != .unreachable { code = "" }
            // a new setup: the code saved before is worth nothing, so back to getting one
            if problem == .expired { HPMotion.run(HPMotion.smooth) { path = start == .ask ? [.get] : [] } }
        }
    }

    /// Not tied to the pages: closed in between, the setup still arrives and is there the next time.
    private func begin() { Task { [flow = self.flow] in await flow.begin() } }

    /// Back to the step where the code goes in, from any page of the help.
    private func toPut(other: Bool) { path = (start == .ask ? [.get] : []) + [.put(other: other)] }

    // MARK: the question

    private var ask: some View {
        GuidePage(title: t("twoFactor.askHead"), id: "hp.twofactor.ask", lead: t("twoFactor.askText", device)) {
            GuideMark(icon: "lucide.shield-check")
        } content: {
            GuideNote(t("twoFactor.askNote")).padding(.top, 20)
        } main: {
            WideButton(title: t("twoFactor.start")) {
                session.feel(.tap)
                begin()
                path = [.get]
            }
            .accessibilityIdentifier("hp.twofactor.setup")
        } second: {
            WideButton(title: t("twoFactor.later"), quiet: true) { dismiss() }
                .accessibilityIdentifier("hp.twofactor.later")
        }
    }

    // MARK: 1. getting the code

    private func step(_ n: Int) -> String { t("twoFactor.step", ["step": .number(Double(n)), "steps": .number(2)]) }

    private var get: some View {
        GuidePage(title: t("twoFactor.getTitle"), id: "hp.twofactor.get", lead: t("twoFactor.getText"), step: step(1)) {
            if flow.problem == .expired { problem(t("twoFactor.expired")) }
            if flow.setup == nil, flow.problem == .unreachable { problem(t("twoFactor.unreachable")) }
            GuideSteps(
                .init(t("twoFactor.getName")) {
                    HStack(spacing: 10) {
                        HPIcon("lucide.key-round", size: 16, strokeWidth: 1.75).foregroundStyle(.glas(.label2))
                        Text(account)
                    }
                },
                .init(t("twoFactor.getCopy")) {
                    HStack(spacing: 60) {
                        Text(t("twoFactor.codeWord"))
                        Text(verbatim: "173\u{00a0}936").monospacedDigit().foregroundStyle(.glas(.label2))
                    }
                },
                .init(t("twoFactor.getBack")) {
                    HStack(spacing: 5) {
                        Image(systemName: "arrowtriangle.backward.fill").imageScale(.small)
                        Text(verbatim: "HAPulse")
                    }
                })
            GuideNote(t("twoFactor.getFirst")).padding(.top, 20)
        } main: {
            if flow.setup == nil, flow.problem == .unreachable {
                WideButton(title: t("twoFactor.retry")) { begin() }
                    .accessibilityIdentifier("hp.twofactor.retry")
            } else {
                WideButton(title: t("twoFactor.openPasswords"), busy: flow.setup == nil) { openPasswords() }
                    .accessibilityIdentifier("hp.twofactor.open")
            }
        } second: {
            helpLink(other: false)
        }
        .toolbar {
            if start == .setup {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                        .tint(.primary)
                        .accessibilityLabel(t("common.close"))
                        .accessibilityIdentifier("hp.twofactor.close")
                }
            }
        }
    }

    /// Hands the secret to "Passwords"; coming back, the code is next. Without that app the key is shown for another one. The
    /// screenshot scenes stay here. (Not waiting for the return: with windows side by side on the iPad there is none.)
    private func openPasswords() {
        guard let setup = flow.setup, let url = URL(string: TwoFactor.link(secret: setup.secret, account: account, host: host)) else { return }
        guard !scene else { return path.append(.put(other: false)) }
        openURL(url) { accepted in
            path.append(accepted ? .put(other: false) : .otherApp)
        }
    }

    private func helpLink(other: Bool) -> some View {
        GuideLink(title: t("twoFactor.help")) { path.append(.help(other: other)) }
            .accessibilityIdentifier("hp.twofactor.help")
    }

    private func problem(_ text: String) -> some View {
        NoteBox(text: text, problem: true).padding(.top, 16).accessibilityIdentifier("hp.twofactor.problem")
    }

    // MARK: 2. inserting it

    private func put(_ other: Bool) -> some View {
        let busy = flow.busy && flow.setup != nil
        return GuidePage(title: t(other ? "twoFactor.typeTitle" : "twoFactor.putTitle"), id: "hp.twofactor.put",
                         lead: t(other ? "twoFactor.typeTextApp" : "twoFactor.putText"), step: step(2)) {
            CodeField(code: $code, typing: $typing, wrong: flow.problem == .wrong, label: t("twoFactor.typeTitle"))
                .disabled(busy)
                .padding(.top, 24)
            if noCode { problem(t(other ? "twoFactor.noCodeApp" : "twoFactor.noCode")) }
            if flow.problem == .wrong { problem(t("twoFactor.wrong")) }
            if flow.problem == .unreachable { problem(t("twoFactor.unreachable")) }
        } main: {
            if busy {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(t("twoFactor.turningOn")).hpText(.body).foregroundStyle(.glas(.label2))
                }
                .frame(maxWidth: .infinity, minHeight: 50)
                .accessibilityElement(children: .combine)
            } else if flow.problem == .unreachable, code.count == TwoFactor.digits {
                WideButton(title: t("twoFactor.retry")) { turnOn() }
                    .accessibilityIdentifier("hp.twofactor.retry")
            } else {
                PasteCodeButton { insert($0) }
                    .accessibilityIdentifier("hp.twofactor.paste")
            }
        } second: {
            helpLink(other: other).disabled(busy)
        }
        .hpRowsMove(noCode)
        .hpRowsMove(flow.problem)
        .navigationBarBackButtonHidden(busy)
        .onPageStands { if other { typing = true } }
        .onChange(of: code) { _, new in
            if !new.isEmpty {
                noCode = false
                flow.forgetProblem()
            }
            if new.count == TwoFactor.digits { turnOn() }
        }
    }

    /// Exactly six digits are a code ("482 913"); anything else that was copied would fill in wrong ones.
    private func insert(_ text: String) {
        let digits = text.filter { !$0.isWhitespace && $0 != "-" }
        guard digits.count == TwoFactor.digits, TwoFactor.code(digits) == digits else {
            session.feel(.failure)
            code = ""
            flow.forgetProblem()
            typing = false // the message needs the room of the keyboard
            noCode = true
            return
        }
        if code == digits { turnOn() } else { code = digits }
    }

    private func turnOn() {
        typing = false
        Task {
            guard await flow.confirm(code) else { return }
            session.feel(.success)
            path.append(.done)
        }
    }

    // MARK: help

    private func help(_ other: Bool) -> some View {
        GuidePage(title: t("twoFactor.helpTitle"), id: "hp.twofactor.helppage") {
            GuideRows(rows: [
                .init(title: t("twoFactor.helpNoName"), id: "hp.twofactor.noname") { path.append(.noName) },
                .init(title: t("twoFactor.helpWrong"), id: "hp.twofactor.wrong") { path.append(.wrong(other: other)) },
                .init(title: t("twoFactor.helpOther"), id: "hp.twofactor.other") { path.append(.otherApp) },
            ])
            GuideNote(t("twoFactor.helpNote")).padding(.top, 18)
        } main: {
            WideButton(title: t("twoFactor.helpLater"), quiet: true) { dismiss() }
                .accessibilityIdentifier("hp.twofactor.helplater")
        } second: {
            Color.clear.accessibilityHidden(true)
        }
    }

    private var noName: some View {
        GuidePage(title: t("twoFactor.noNameTitle"), id: "hp.twofactor.nonamepage", lead: t("twoFactor.noNameText", device)) {
        } main: {
            WideButton(title: t("twoFactor.signInAgain")) {
                if let user = session.user { TwoFactorReminder().askAgain(user) }
                dismiss()
                Task { await app.signOut() }
            }
            .accessibilityIdentifier("hp.twofactor.signinagain")
        } second: {
            Color.clear.accessibilityHidden(true)
        }
    }

    private func wrong(_ other: Bool) -> some View {
        GuidePage(title: t("twoFactor.wrongTitle"), id: "hp.twofactor.wrongpage", lead: t(other ? "twoFactor.wrongTextApp" : "twoFactor.wrongText")) {
        } main: {
            WideButton(title: t(other ? "twoFactor.typeTitle" : "twoFactor.putTitle")) { toPut(other: other) }
                .accessibilityIdentifier("hp.twofactor.toput")
        } second: {
            Color.clear.accessibilityHidden(true)
        }
    }

    /// The QR code and the key, for any other app or a second device.
    private var otherApp: some View {
        let secret = flow.setup?.secret
        return GuidePage(title: t("twoFactor.otherTitle"), id: "hp.twofactor.key", lead: t("twoFactor.otherText")) {
            VStack(spacing: 0) {
                if let secret, let picture = Self.picture(TwoFactor.link(secret: secret, account: account, host: host, scheme: "otpauth")) {
                    Image(uiImage: picture).interpolation(.none).resizable().scaledToFit()
                        .frame(width: 176, height: 176)
                        .padding(12)
                        // black on white in the dark, too: cameras read nothing else reliably
                        .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .accessibilityLabel(t("twoFactor.qrAlt"))
                        .padding(.vertical, 18)
                    HPSeparator(leading: 16)
                }
                Button {
                    guard let secret else { return }
                    // gone from the clipboard after five minutes: it is as good as the code itself
                    UIPasteboard.general.setItems([[UIPasteboard.typeAutomatic: secret]], options: [.expirationDate: Date().addingTimeInterval(300)])
                    copied = true
                    session.feel(.success)
                } label: {
                    HPListRow(t(copied ? "twoFactor.copied" : "twoFactor.copyKey"), icon: copied ? "lucide.check" : "lucide.copy", minHeight: 56, bare: true)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hpPointer(.row)
                .disabled(secret == nil)
                .accessibilityIdentifier("hp.twofactor.copy")
            }
            .frame(maxWidth: .infinity)
            .background(.glas(.card), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(.top, 20)
        } main: {
            WideButton(title: t("onboarding.next")) { toPut(other: true) }
                .disabled(secret == nil)
                .accessibilityIdentifier("hp.twofactor.keynext")
        } second: {
            Color.clear.accessibilityHidden(true)
        }
    }

    // MARK: done

    private var done: some View {
        GuidePage(title: t("twoFactor.doneHead"), id: "hp.twofactor.done", lead: t("twoFactor.doneText", device), sky: true) {
            GuideMark(icon: "lucide.check", done: true)
        } content: {
        } main: {
            WideButton(title: t("twoFactor.finish")) { dismiss() }
                .accessibilityIdentifier("hp.twofactor.finish")
        } second: {
            Color.clear.accessibilityHidden(true)
        }
        .navigationBarBackButtonHidden()
    }

    private static func picture(_ link: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(link.utf8)
        filter.correctionLevel = "M"
        guard let image = filter.outputImage, let drawn = CIContext().createCGImage(image, from: image.extent) else { return nil }
        return UIImage(cgImage: drawn)
    }
}

/// iOS's own paste button ("Einsetzen"): one tap, and iOS does not ask again. UIKit's, because SwiftUI's `PasteButton`
/// takes no text colour and no width; here it is the page's main button, orange with dark text like every other.
private struct PasteCodeButton: UIViewRepresentable {
    let onText: (String) -> Void

    func makeUIView(context: Context) -> PasteCodeView { PasteCodeView() }

    func updateUIView(_ view: PasteCodeView, context: Context) {
        view.onText = onText
        view.show(fill: UIColor(AccentStyle(.prominent).resolve(in: context.environment)),
                  ink: UIColor(AccentStyle(.onProminent).resolve(in: context.environment)))
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: PasteCodeView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 320, height: max(50, uiView.fitting))
    }
}

private final class PasteCodeView: UIView {
    var onText: (String) -> Void = { _ in }
    private var control: UIPasteControl?
    private var colours: [UIColor] = []

    var fitting: CGFloat { control?.intrinsicContentSize.height ?? 50 }

    override init(frame: CGRect) {
        super.init(frame: frame)
        pasteConfiguration = UIPasteConfiguration(acceptableTypeIdentifiers: [UTType.plainText.identifier])
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not from a nib") }

    /// Its colours are fixed when it is made: another accent or appearance makes a new one.
    func show(fill: UIColor, ink: UIColor) {
        guard colours != [fill, ink] else { return }
        colours = [fill, ink]
        control?.removeFromSuperview()
        let look = UIPasteControl.Configuration()
        look.baseBackgroundColor = fill
        look.baseForegroundColor = ink
        look.cornerStyle = .capsule
        look.displayMode = .iconAndLabel
        let new = UIPasteControl(configuration: look)
        new.target = self
        new.accessibilityIdentifier = "hp.twofactor.paste"
        new.frame = bounds
        new.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(new)
        control = new
        invalidateIntrinsicContentSize()
    }

    override func paste(itemProviders: [NSItemProvider]) {
        guard let item = itemProviders.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else { return onText("") }
        _ = item.loadObject(ofClass: NSString.self) { text, _ in
            let found = text as? String ?? ""
            Task { @MainActor [weak self] in self?.onText(found) }
        }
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
                Text(digit).contentTransition(.numericText()).hpText(.title1, weight: .semibold).monospacedDigit().foregroundStyle(.glas(.label))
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
        .hpAnimation(HPMotion.snappy, value: code)
        .background(.glas(.card), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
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
                .background(NumberPadInPlace().accessibilityHidden(true))
        }
        .contentShape(Rectangle())
        .onTapGesture { typing.wrappedValue = true }
        .onChange(of: code) { _, new in
            let digits = TwoFactor.code(new)
            if digits != new { code = digits }
            // complete: the keyboard goes by itself, the page switches it on
            if digits.count == TwoFactor.digits { typing.wrappedValue = false }
        }
    }

    private var box: RoundedRectangle { RoundedRectangle(cornerRadius: 14, style: .continuous) }
}

/// Keeps the digits in the keyboard's place. Since iPadOS 26 the iPad may show them in a small window over the field first: it
/// lay on the title, and "Einsetzen" took no tap before it was gone (31.12.2026). SwiftUI has no word for it (iOS 27.2), so this finds
/// the text field behind `TextField`; without one everything stays as the system does it.
private struct NumberPadInPlace: UIViewRepresentable {
    func makeUIView(context: Context) -> Finder { Finder() }
    func updateUIView(_ view: Finder, context: Context) { view.setNeedsLayout() }

    final class Finder: UIView {
        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not from a nib") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            // the field may join the page after this view
            Task { [weak self] in self?.apply() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            apply()
        }

        private func apply() {
            guard window != nil else { return }
            var above = superview
            while let view = above {
                if let field = Self.field(in: view) {
                    field.allowsNumberPadPopover = false
                    return
                }
                above = view.superview
            }
        }

        private static func field(in view: UIView) -> UITextField? {
            if let field = view as? UITextField { return field }
            for part in view.subviews {
                if let field = field(in: part) { return field }
            }
            return nil
        }
    }
}
