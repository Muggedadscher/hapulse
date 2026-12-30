import SwiftUI
import AuthenticationServices
import HAPulseKit
import HAPulseUI

/// Sign-in, as iOS apps open: symbol, name, the home to choose (or its address) and one main button (Home Assistant's own
/// sign-in page, the password never reaches HAPulse); the long-lived token (a sheet) and the demo home are small text
/// buttons below.
struct SignInView: View {
    let app: AppController
    let localizer: Localizer
    @Environment(\.webAuthenticationSession) private var webAuth
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var address = ""
    /// "Andere Adresse" is chosen (its field stands below the homes)
    @State private var other = false
    /// the home chosen; nil = the first one
    @State private var chosen: String?
    @State private var tokenOpen = false

    private func t(_ key: String) -> String { localizer.t(key) }

    private var homes: [SignInHome] { app.homes ?? [] }
    private var home: SignInHome? { other ? nil : homes.first { $0.url == chosen } ?? homes.first }
    /// what the page signs in to
    private var target: String { home?.url ?? address }

    /// On the phone the buttons stand at the bottom edge, in the thumb's reach. On the iPad they belong to the column
    /// in the middle, and with the accessibility text sizes they scroll with it (they would fill the screen).
    private var pinned: Bool { sizeClass == .compact && !typeSize.isAccessibilitySize }

    var body: some View {
        ScrollView {
            VStack(spacing: 32) {
                VStack(spacing: 14) {
                    HPLogo(size: 76)
                    Text("HAPulse")
                        .hpText(.largeTitle)
                        .foregroundStyle(.glas(.label))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("hp.scene.signin")
                }
                VStack(spacing: 12) {
                    if app.homes == nil {
                        SignInField(label: t("onboarding.homesLabel")) {
                            ProgressView().frame(maxWidth: .infinity).accessibilityLabel(t("common.loading"))
                        }
                    } else if !homes.isEmpty {
                        SignInHomeList(homes: homes, home: home, localizer: localizer) { picked in
                            chosen = picked?.url
                            other = picked == nil
                            app.clearProblem()
                        }
                        .disabled(app.busy)
                    }
                    if app.homes != nil, home == nil {
                        SignInAddressField(localizer: localizer, address: $address, identifier: "hp.signin.url",
                                           labelled: homes.isEmpty) {
                            if !app.busy { Task { await signIn() } }
                        }
                    }
                    if app.problemWay == .page, let problem = app.problem {
                        SignInProblem(problem: problem, localizer: localizer)
                    }
                    Text(t("onboarding.oauthHint"))
                        .hpText(.footnote)
                        .foregroundStyle(.glas(.label2))
                        .multilineTextAlignment(.center)
                }
                if !pinned { actions }
            }
            .hpRowsMove(app.problemWay == .page ? app.problem : nil)
            .hpRowsMove(other) // the found homes (or the field) take the loader's place at once, a fade would lay one over the other
            .padding(.horizontal, 24)
            .padding(.vertical, 24)
            .frame(maxWidth: 440)
            .frame(maxWidth: .infinity)
        }
        // in the middle while it fits, from the top when it has to scroll
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if pinned { actions.padding(.horizontal, 24).padding(.bottom, 8) }
        }
        .background(.glas(.bg))
        .task { await app.loadHomes() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await app.loadHomes() } }
        }
        // a problem of the token way is visible only in its form
        .onChange(of: app.problem, initial: true) { _, problem in
            if problem != nil, app.problemWay == .token { tokenOpen = true }
        }
        .onChange(of: address) {
            app.clearProblem()
            // homes that arrive late do not take the place of an address being typed
            if homes.isEmpty { other = true }
        }
        .sheet(isPresented: $tokenOpen) {
            TokenSignIn(app: app, localizer: localizer, address: $address)
        }
    }

    private var actions: some View {
        VStack(spacing: 10) {
            Button {
                Task { await signIn() }
            } label: {
                SignInButtonLabel(text: t(app.running == .page ? "onboarding.oauthSubmitLoading" : "onboarding.oauthSubmit"),
                                  running: app.running == .page)
            }
            .disabled(app.homes == nil)
            .buttonStyle(.glassProminent)
            .tint(AccentStyle(.prominent)) // the app's accent, not the system blue (outside the frame nothing tints it)
            .buttonBorderShape(typeSize.isAccessibilitySize ? .roundedRectangle(radius: 28) : .capsule)
            .accessibilityIdentifier("hp.signin.submit")
            VStack(spacing: 0) {
                smallButton("onboarding.tokenSubmit", "hp.signin.tokenopen") {
                    if let home { address = home.url } // nobody types the address of a chosen home
                    tokenOpen = true
                }
                smallButton("onboarding.demoButton", "hp.signin.demo") { Task { await app.startDemo() } }
            }
        }
        .disabled(app.busy)
    }

    private func smallButton(_ key: String, _ identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t(key))
                .hpText(.subhead)
                .multilineTextAlignment(.center)
                .foregroundStyle(.accentPart(.accentInk))
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityIdentifier(identifier)
    }

    private func signIn() async {
        guard let page = await app.beginSignIn(address: target) else { return }
        do {
            let callback = try await webAuth.authenticate(using: page, callbackURLScheme: "hapulse", preferredBrowserSession: nil)
            await app.finishSignIn(callback: callback)
        } catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin {
            app.cancelSignIn()
        } catch {
            app.signInWindowFailed(error.localizedDescription)
        }
    }
}

/// The way with a long-lived access token: address (what is typed on the page stands here too) and token.
private struct TokenSignIn: View {
    let app: AppController
    let localizer: Localizer
    @Binding var address: String
    @State private var token = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    private func t(_ key: String) -> String { localizer.t(key) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    SignInAddressField(localizer: localizer, address: $address, identifier: "hp.signin.tokenurl", submit: submit)
                    SignInField(label: t("onboarding.tokenLabel")) {
                        SecureField(t("onboarding.tokenPlaceholder"), text: $token)
                            .textContentType(.password)
                            .submitLabel(.go)
                            .onSubmit(submit)
                            .accessibilityLabel(t("onboarding.tokenLabel"))
                            .accessibilityIdentifier("hp.signin.token")
                    }
                    if app.problemWay == .token, let problem = app.problem {
                        SignInProblem(problem: problem, localizer: localizer)
                    }
                    Button(action: submit) {
                        SignInButtonLabel(text: t(app.running == .token ? "onboarding.tokenSubmitLoading" : "onboarding.tokenSubmit"),
                                          running: app.running == .token)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(AccentStyle(.prominent))
                    .buttonBorderShape(typeSize.isAccessibilitySize ? .roundedRectangle(radius: 28) : .capsule)
                    .accessibilityIdentifier("hp.signin.tokensubmit")
                    .padding(.top, 8)
                    Text(t("onboarding.tokenHintApp"))
                        .hpText(.footnote)
                        .foregroundStyle(.glas(.label2))
                        .multilineTextAlignment(.center)
                }
                .disabled(app.busy)
                .hpRowsMove(app.problemWay == .token ? app.problem : nil)
                .padding(24)
                .onChange(of: token) { app.clearProblem() }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .containerBackground(.glas(.bg), for: .navigation)
            .navigationTitle(t("onboarding.tokenLabel"))
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(t("common.close"), systemImage: "xmark") { dismiss() }
                        .disabled(app.busy)
                }
            }
        }
        .interactiveDismissDisabled(app.busy)
    }

    private func submit() {
        guard !app.busy else { return }
        Task { await app.signInWithToken(address: address, token: token) }
    }
}

/// The homes to choose from, as iOS lists a choice: a check mark on the chosen one, "Andere Adresse" last (`nil`).
private struct SignInHomeList: View {
    let homes: [SignInHome]
    let home: SignInHome?
    let localizer: Localizer
    let pick: (SignInHome?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(localizer.t("onboarding.homesLabel"))
                .hpText(.footnote, weight: .semibold)
                .foregroundStyle(.glas(.label2))
                .padding(.leading, 16)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(homes) { h in
                    row(h.name, icon: "lucide.house", on: h == home, id: "hp.signin.home") { pick(h) }
                    HPSeparator(leading: 60)
                }
                row(localizer.t("onboarding.otherAddress"), icon: "lucide.link", on: home == nil, id: "hp.signin.other") { pick(nil) }
            }
            .background(.glas(.card), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .sensoryFeedback(.selection, trigger: home)
    }

    private func row(_ title: String, icon: String, on: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HPListRow(title, icon: icon, minHeight: 50, bare: true) {
                HPIcon("lucide.check", size: 20, strokeWidth: 2.5)
                    .foregroundStyle(.accentPart(.accentInk))
                    .opacity(on ? 1 : 0)
                    .hpStateFade(on)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hpPointer(.row)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(id)
    }
}

private struct SignInAddressField: View {
    let localizer: Localizer
    @Binding var address: String
    let identifier: String
    /// without: it stands below the row that names it
    var labelled = true
    let submit: () -> Void

    var body: some View {
        SignInField(label: labelled ? localizer.t("onboarding.urlLabel") : nil) {
            TextField(localizer.t("onboarding.urlPlaceholder"), text: $address)
                .textContentType(.URL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .onSubmit(submit)
                .accessibilityLabel(localizer.t("onboarding.urlLabel"))
                .accessibilityIdentifier(identifier)
        }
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

private struct SignInButtonLabel: View {
    let text: String
    let running: Bool

    var body: some View {
        HStack(spacing: 8) {
            if running { ProgressView().tint(AccentStyle(.onProminent)) }
            // dark on the orange, as the web and the logo have it (white had too little contrast)
            Text(text).hpText(.headline).foregroundStyle(.accentPart(.onProminent))
        }
        .hpStateFade(running)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }
}

/// A problem as the web shows it: a tinted surface inside its form.
private struct SignInProblem: View {
    let problem: AppController.Problem
    let localizer: Localizer

    var body: some View {
        VStack(spacing: 4) {
            Text(text)
                .hpText(.footnote)
                .foregroundStyle(.glas(.redInk))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(.glas(.redSoft), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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
