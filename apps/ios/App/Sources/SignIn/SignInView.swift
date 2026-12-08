import SwiftUI
import AuthenticationServices
import HAPulseKit
import HAPulseUI

/// Sign-in like the web's onboarding page: Home Assistant's own sign-in page (the password never reaches HAPulse),
/// the long-lived token as the advanced way, and the demo home.
struct SignInView: View {
    let app: AppController
    let localizer: Localizer
    @Environment(\.webAuthenticationSession) private var webAuth
    @State private var address = ""
    @State private var token = ""
    @State private var advanced = false

    private func t(_ key: String, _ vars: [String: I18nArg]? = nil) -> String { localizer.t(key, vars) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    HPLogo(size: 48)
                        .padding(.bottom, 6)
                    Text("HAPulse")
                        .hpText(.largeTitle)
                        .foregroundStyle(.glas(.label))
                        .accessibilityIdentifier("hp.scene.signin")
                    Text(t("onboarding.tagline"))
                        .hpText(.subhead)
                        .foregroundStyle(.glas(.label2))
                }
                .padding(.top, 40)

                HPCard {
                    VStack(alignment: .leading, spacing: 12) {
                        addressField(identifier: "hp.signin.url") { Task { await signIn() } }
                        if app.problemWay == .page, let problem = app.problem {
                            problemBox(problem)
                        }
                        Button {
                            Task { await signIn() }
                        } label: {
                            HStack(spacing: 8) {
                                if app.running == .page { ProgressView().tint(AccentStyle(.onProminent)) }
                                Text(app.running == .page ? t("onboarding.oauthSubmitLoading") : t("onboarding.oauthSubmit"))
                                    .hpText(.headline)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(.glassProminent)
                        // the app's accent, not the system blue (outside the frame nothing else tints it)
                        .tint(AccentStyle(.accent))
                        .disabled(app.busy)
                        .accessibilityIdentifier("hp.signin.submit")
                        hint(t("onboarding.oauthHint"))
                    }
                }

                DisclosureGroup(t("onboarding.advancedToggle"), isExpanded: $advanced) {
                    VStack(alignment: .leading, spacing: 12) {
                        // the same address as above: what is typed once is not typed again
                        addressField(identifier: "hp.signin.tokenurl") { Task { await signInWithToken() } }
                        VStack(alignment: .leading, spacing: 6) {
                            Text(t("onboarding.tokenLabel"))
                                .hpText(.footnote, weight: .semibold)
                                .foregroundStyle(.glas(.label2))
                            SecureField(t("onboarding.tokenPlaceholder"), text: $token)
                                .textContentType(.password)
                                .submitLabel(.go)
                                .onSubmit { Task { await signInWithToken() } }
                                .padding(12)
                                .background(.glas(.fill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .accessibilityLabel(t("onboarding.tokenLabel"))
                                .accessibilityIdentifier("hp.signin.token")
                        }
                        if app.problemWay == .token, let problem = app.problem {
                            problemBox(problem)
                        }
                        Button {
                            Task { await signInWithToken() }
                        } label: {
                            HStack(spacing: 8) {
                                if app.running == .token { ProgressView() }
                                Text(app.running == .token ? t("onboarding.tokenSubmitLoading") : t("onboarding.tokenSubmit"))
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glass)
                        .disabled(app.busy)
                        .accessibilityIdentifier("hp.signin.tokensubmit")
                        hint(t("onboarding.tokenHintApp"))
                    }
                    .padding(.top, 8)
                }
                .hpText(.subhead)
                .foregroundStyle(.glas(.label))
                .tint(AccentStyle(.accentInk))

                Text(t("onboarding.divider"))
                    .hpText(.footnote)
                    .foregroundStyle(.glas(.label2))
                    .frame(maxWidth: .infinity)

                Button {
                    Task { await app.startDemo() }
                } label: {
                    Text(t("onboarding.demoButton")).hpText(.headline)
                        .foregroundStyle(.accentPart(.accentInk))
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.glass)
                .disabled(app.busy)
                .accessibilityIdentifier("hp.signin.demo")
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(.glas(.bg))
        // a problem of the token way is visible only with its form open
        .onChange(of: app.problem, initial: true) { _, problem in
            if problem != nil, app.problemWay == .token { advanced = true }
        }
    }

    /// Label and field of the Home Assistant address (both forms show the same text).
    private func addressField(identifier: String, submit: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(t("onboarding.urlLabel"))
                .hpText(.footnote, weight: .semibold)
                .foregroundStyle(.glas(.label2))
            TextField(t("onboarding.urlPlaceholder"), text: $address)
                .textContentType(.URL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .onSubmit { if !app.busy { submit() } }
                .padding(12)
                .background(.glas(.fill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityLabel(t("onboarding.urlLabel"))
                .accessibilityIdentifier(identifier)
        }
    }

    /// A problem as the web shows it: a tinted surface inside its form.
    private func problemBox(_ problem: AppController.Problem) -> some View {
        Text(text(for: problem))
            .hpText(.footnote)
            .foregroundStyle(.glas(.redInk))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(.glas(.redSoft), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityIdentifier("hp.signin.problem")
    }

    private func hint(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            HPIcon("lucide.lock", size: 12, strokeWidth: 2).accessibilityHidden(true)
            Text(text).hpText(.caption1)
        }
        .foregroundStyle(.glas(.label2))
    }

    private func text(for problem: AppController.Problem) -> String {
        switch problem {
        case .missingURL: t("onboarding.errorMissingUrl")
        case .missingToken: t("onboarding.errorMissingToken")
        case .signInFailed: t("onboarding.signInFailed")
        case .tokenRejected: t("onboarding.tokenRejected")
        case .connection(let message): t("onboarding.connectionError", ["message": .text(message)])
        case .generic: t("onboarding.oauthGenericError")
        case .tokenGeneric: t("onboarding.tokenGenericError")
        }
    }

    private func signInWithToken() async {
        await app.signInWithToken(address: address, token: token)
    }

    private func signIn() async {
        guard let page = await app.beginSignIn(address: address) else { return }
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
