import SwiftUI
import AuthenticationServices
import HAPulseKit
import HAPulseUI

/// The way in, one step per page (Jannick, 31.12.2026: easy for people who are not at home with technology): a greeting
/// with the home already chosen, then what iOS and Home Assistant's own sign-in page are about to ask (the password never
/// reaches HAPulse). Address, long-lived token and demo home stand behind "Ich möchte zu einem anderen Zuhause".
struct SignInView: View {
    enum Step: Hashable { case elsewhere, address, token, how }

    let app: AppController
    let localizer: Localizer
    @Environment(\.webAuthenticationSession) private var webAuth
    @Environment(\.scenePhase) private var scenePhase
    @State private var path: [Step] = []
    /// the last address typed here comes back after signing out
    @State private var address = LaunchOptions.current.scene == nil ? UserDefaults.standard.string(forKey: SignInView.addressKey) ?? "" : ""
    /// the home chosen; nil = the first one
    @State private var chosen: String?
    /// signing in with the typed address, not with the chosen home
    @State private var typed = false
    /// Home Assistant's page is through, the app connects: nobody should think it is asking for the sign-in again
    @State private var finishing = false

    private static let addressKey = "hp.signin.address"

    private func t(_ key: String) -> String { localizer.t(key) }

    private var homes: [SignInHome] { app.homes ?? [] }
    private var home: SignInHome? { homes.first { $0.url == chosen } ?? homes.first }
    private var device: [String: I18nArg] { ["device": .text(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")] }

    var body: some View {
        NavigationStack(path: $path) {
            welcome
                .navigationDestination(for: Step.self) { step in
                    switch step {
                    case .elsewhere: elsewhere
                    case .address: addressPage
                    case .token: TokenSignIn(app: app, localizer: localizer, address: $address)
                    case .how: how
                    }
                }
        }
        .tint(AccentStyle(.accentInk))
        .overlay {
            if finishing { BootLoading(label: t("onboarding.finishingSignIn")).transition(.opacity) }
        }
        .hpAnimation(HPMotion.state, value: finishing)
        .task { await app.loadHomes() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await app.loadHomes() } }
        }
        // what went wrong on one page is not said on the next
        .onChange(of: path) { app.clearProblem() }
        .onChange(of: address) { app.clearProblem() }
        .sensoryFeedback(trigger: app.problem) { _, new in new == nil ? nil : .error }
    }

    // MARK: the pages

    private var welcome: some View {
        GuidePage(title: t("onboarding.welcome"), id: "hp.scene.signin", lead: t("onboarding.welcomeText"), sky: true) {
            HPLogo(size: 104)
        } content: {
            VStack(spacing: 12) {
                if app.homes == nil {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 56).accessibilityLabel(t("common.loading"))
                } else if !homes.isEmpty {
                    SignInHomeList(homes: homes, home: home, localizer: localizer) { chosen = $0.url }
                }
                // here also what became of a saved token at the start
                if let problem = app.problem { SignInProblem(problem: problem, localizer: localizer) }
            }
            .padding(.top, 30)
        } main: {
            WideButton(title: t("onboarding.next")) {
                typed = homes.isEmpty
                path = [typed ? .address : .how]
            }
            .disabled(app.homes == nil || app.busy)
            .accessibilityIdentifier("hp.signin.next")
        } second: {
            GuideLink(title: t(homes.isEmpty ? "onboarding.moreWays" : "onboarding.elsewhere")) { path = [.elsewhere] }
                .disabled(app.busy)
                .accessibilityIdentifier("hp.signin.other")
        }
    }

    private var elsewhere: some View {
        GuidePage(title: t(homes.isEmpty ? "onboarding.moreWays" : "onboarding.elsewhereTitle"), id: "hp.signin.elsewhere") {
            GuideRows(rows: [
                .init(title: t("onboarding.typeAddress"), icon: "lucide.link", id: "hp.signin.addressopen") { path.append(.address) },
                .init(title: t("onboarding.tokenSubmit"), icon: "lucide.key-round", id: "hp.signin.tokenopen") {
                    if address.isEmpty, let home { address = home.url } // nobody types the address of a known home
                    path.append(.token)
                },
                .init(title: t("onboarding.tryDemo"), icon: "lucide.house", id: "hp.signin.demo") { Task { await app.startDemo() } },
            ])
            .disabled(app.busy)
            GuideNote(t("onboarding.addressNote")).padding(.top, 18)
            problem.padding(.top, 18)
        } main: {
            Color.clear.accessibilityHidden(true)
        } second: {
            Color.clear.accessibilityHidden(true)
        }
    }

    private var addressPage: some View {
        GuidePage(title: t("onboarding.typeAddress"), id: "hp.signin.addresspage") {
            SignInAddressField(localizer: localizer, address: $address, identifier: "hp.signin.url", labelled: false, focused: true, submit: toHow)
                .padding(.top, 20)
            problem.padding(.top, 12)
            GuideNote(t("onboarding.addressNote")).padding(.top, 18)
        } main: {
            WideButton(title: t("onboarding.next"), action: toHow)
                .accessibilityIdentifier("hp.signin.addressnext")
        } second: {
            Color.clear.accessibilityHidden(true)
        }
        .hpRowsMove(app.problem)
    }

    private func toHow() {
        guard app.accepts(address: address) else { return }
        typed = true
        path.append(.how)
    }

    private var how: some View {
        GuidePage(title: t("onboarding.howTitle"), id: "hp.signin.how") {
            // above the steps: it is what the page is about now
            problem.padding(.top, 16)
            GuideSteps(.init(localizer.t("onboarding.howAsk", device)), .init(t("onboarding.howName")), .init(localizer.t("onboarding.howSave", device)))
            GuideNote(t("onboarding.howBox")).padding(.top, 22)
            GuideNote(t("onboarding.howWho")).padding(.top, 12)
        } main: {
            WideButton(title: t("onboarding.signInNow"), busy: app.running == .page) { Task { await signIn() } }
                .accessibilityIdentifier("hp.signin.submit")
        } second: {
            Color.clear.accessibilityHidden(true)
        }
        .hpRowsMove(app.problem)
        .navigationBarBackButtonHidden(app.running == .page)
    }

    @ViewBuilder
    private var problem: some View {
        if app.problemWay == .page, let problem = app.problem {
            SignInProblem(problem: problem, localizer: localizer)
        }
    }

    private func signIn() async {
        let target = typed ? address : home?.url ?? address
        guard let page = await app.beginSignIn(address: target) else { return }
        if typed, LaunchOptions.current.scene == nil { UserDefaults.standard.set(address, forKey: Self.addressKey) }
        do {
            let callback = try await webAuth.authenticate(using: page, callbackURLScheme: "hapulse", preferredBrowserSession: nil)
            finishing = true
            await app.finishSignIn(callback: callback)
            finishing = false
        } catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin {
            app.cancelSignIn()
        } catch {
            app.signInWindowFailed(error.localizedDescription)
        }
    }
}

/// The way with a long-lived access token: address (what is typed on its page stands here too) and token.
private struct TokenSignIn: View {
    let app: AppController
    let localizer: Localizer
    @Binding var address: String
    @State private var token = ""

    private func t(_ key: String) -> String { localizer.t(key) }

    var body: some View {
        GuidePage(title: t("onboarding.tokenSubmit"), id: "hp.signin.tokenpage") {
            VStack(spacing: 16) {
                if app.problemWay == .token, let problem = app.problem {
                    SignInProblem(problem: problem, localizer: localizer)
                }
                SignInAddressField(localizer: localizer, address: $address, identifier: "hp.signin.tokenurl", submit: submit)
                SignInField(label: t("onboarding.tokenLabel")) {
                    SecureField(t("onboarding.tokenPlaceholder"), text: $token)
                        .textContentType(.password)
                        .submitLabel(.go)
                        .onSubmit(submit)
                        .accessibilityLabel(t("onboarding.tokenLabel"))
                        .accessibilityIdentifier("hp.signin.token")
                }
                GuideNote(t("onboarding.tokenHintApp"))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .disabled(app.busy)
            .padding(.top, 20)
        } main: {
            WideButton(title: t("onboarding.signInNow"), busy: app.running == .token, action: submit)
                .accessibilityIdentifier("hp.signin.tokensubmit")
        } second: {
            Color.clear.accessibilityHidden(true)
        }
        .hpRowsMove(app.problem)
        .onChange(of: token) { app.clearProblem() }
        .navigationBarBackButtonHidden(app.running == .token)
    }

    private func submit() {
        guard !app.busy else { return }
        Task { await app.signInWithToken(address: address, token: token) }
    }
}

/// The homes to choose from, as iOS lists a choice: a check mark on the chosen one.
private struct SignInHomeList: View {
    let homes: [SignInHome]
    let home: SignInHome?
    let localizer: Localizer
    let pick: (SignInHome) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(homes) { h in
                if h != homes.first { HPSeparator(leading: 60) }
                Button { pick(h) } label: {
                    HPListRow(h.name, icon: "lucide.house", minHeight: 56, bare: true) {
                        HPIcon("lucide.check", size: 20, strokeWidth: 2.5)
                            .foregroundStyle(.accentPart(.accentInk))
                            .opacity(h == home ? 1 : 0)
                            .hpStateFade(h == home)
                            .accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hpPointer(.row)
                .accessibilityAddTraits(h == home ? .isSelected : [])
                .accessibilityIdentifier("hp.signin.home")
            }
        }
        .multilineTextAlignment(.leading)
        .background(.glas(.card), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(localizer.t("onboarding.homesLabel"))
        .sensoryFeedback(.selection, trigger: home)
    }
}

private struct SignInAddressField: View {
    let localizer: Localizer
    @Binding var address: String
    let identifier: String
    /// without: the page's title names it
    var labelled = true
    /// the keyboard comes with the page
    var focused = false
    let submit: () -> Void
    @FocusState private var typing: Bool

    var body: some View {
        SignInField(label: labelled ? localizer.t("onboarding.urlLabel") : nil) {
            TextField(localizer.t("onboarding.urlPlaceholder"), text: $address)
                .textContentType(.URL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .focused($typing)
                .onSubmit(submit)
                .accessibilityLabel(localizer.t("onboarding.urlLabel"))
                .accessibilityIdentifier(identifier)
        }
        .onPageStands { if focused { typing = true } }
    }
}

/// A field with its label above, on the surface of a card.
private struct SignInField<Field: View>: View {
    let label: String?
    @ViewBuilder let field: Field

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let label {
                Text(label)
                    .hpText(.footnote, weight: .semibold)
                    .foregroundStyle(.glas(.label2))
                    .padding(.leading, 16)
                    .accessibilityHidden(true) // the field says it
            }
            field
                .tint(AccentStyle(.accentInk))
                .padding(.horizontal, 16)
                .frame(minHeight: 50)
                .background(.glas(.card), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }
}

/// A problem as the web shows it: a tinted surface inside its form.
private struct SignInProblem: View {
    let problem: AppController.Problem
    let localizer: Localizer

    var body: some View {
        VStack(spacing: 4) {
            Text(text)
                .hpText(.subhead)
                .foregroundStyle(.glas(.redInk))
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(.glas(.redSoft), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                // The tint lies on the card's colour: on the page itself the text would stay below 4.5:1 (GLAS-DESIGN 2.5).
                .background(.glas(.card), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .accessibilityIdentifier("hp.signin.problem")
            // only iOS can switch it on again: it asks once
            if problem == .localNetwork {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                } label: {
                    Text(localizer.t("onboarding.openIOSSettings"))
                        .hpText(.subhead)
                        .foregroundStyle(.accentPart(.accentInk))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("hp.signin.iossettings")
            }
        }
    }

    private var text: String {
        switch problem {
        case .missingURL: localizer.t("onboarding.errorMissingUrl")
        case .missingToken: localizer.t("onboarding.errorMissingToken")
        case .signInFailed: localizer.t("onboarding.signInFailed")
        case .tokenRejected: localizer.t("onboarding.tokenRejected")
        case .connection(let message): localizer.t("onboarding.connectionError", ["message": .text(message)])
        case .localNetwork: localizer.t("onboarding.localNetworkDenied")
        case .storedUnreadable: localizer.t("onboarding.savedSignInUnreadable")
        case .generic: localizer.t("onboarding.oauthGenericError")
        case .tokenGeneric: localizer.t("onboarding.tokenGenericError")
        }
    }
}

/// The loading screen: the mark, a spinner and what is happening (web `DashboardBootLoading`).
struct BootLoading: View {
    let label: String

    var body: some View {
        VStack(spacing: 16) {
            HPLogo(size: 40)
            ProgressView()
            Text(label).hpText(.subhead).foregroundStyle(.glas(.label2))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.glas(.bg))
        .accessibilityElement(children: .combine)
    }
}
