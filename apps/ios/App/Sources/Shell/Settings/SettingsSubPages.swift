import SwiftUI
import HAPulseKit
import HAPulseUI

/// Settings → "Assistent" (only the app): where the app asks the house assistant. An admin's browser notes HAPulse's
/// address in the admin settings; a device can enter another one (from outside, or without global management).
struct SettingsAssistantPage: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @AppStorage(AssistantAddress.key) private var assistantAddress = ""

    var body: some View {
        let l = model.localizer
        let noted = session.settings.hapulseURL
        PageScroll(readableWidth: 700) {
            VStack(alignment: .leading, spacing: 8) {
                HPListGroup {
                    HPListRow(l.t("assistant.address.label"), icon: "lucide.hash", bare: true) {
                        TextField(noted.isEmpty ? "https://" : noted, text: $assistantAddress)
                            .hpText(.subhead)
                            .multilineTextAlignment(.trailing)
                            .keyboardType(.URL)
                            .textContentType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.done)
                            .accessibilityLabel(l.t("assistant.address.label"))
                            .accessibilityIdentifier("hp.settings.assistantAddress")
                    }
                }
                Text(noted.isEmpty ? l.t("assistant.address.none") : l.t("assistant.address.fromAdmin", ["address": .text(noted)]))
                    .hpText(.footnote).foregroundStyle(.glas(.label2)).padding(.horizontal, 16)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.settings.page.assistant")
    }
}

/// Settings → "Über HAPulse" (web `AboutPage`): the version and where the source is.
struct SettingsAboutPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let l = model.localizer
        let info = Bundle.main.infoDictionary
        let version = (info?["CFBundleShortVersionString"] as? String) ?? "–"
        let build = (info?["CFBundleVersion"] as? String).map { " (\($0))" } ?? ""
        PageScroll(readableWidth: 700) {
            VStack(alignment: .leading, spacing: 8) {
                HPListGroup {
                    HStack(spacing: 12) {
                        HPLogo(size: 36)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("HAPulse").hpText(.headline).foregroundStyle(.glas(.label))
                            Text(l.t("settings.about.version", ["version": .text(version + build)]))
                                .hpText(.footnote).foregroundStyle(.glas(.label2))
                        }
                        Spacer(minLength: 8)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("hp.settings.about")
                    if let link = URL(string: "https://github.com/Muggedadscher/hapulse") {
                        Link(destination: link) {
                            HPListRow(l.t("settings.about.source"), subtitle: "github.com/Muggedadscher/hapulse",
                                      icon: "lucide.folder-git-2", bare: true) {
                                Image(systemName: "arrow.up.right").font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.glas(.label3))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .hpPointer(.row)
                    }
                }
                Text(l.t("settings.about.tagline")).hpText(.footnote).foregroundStyle(.glas(.label2)).padding(.horizontal, 16)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.settings.page.about")
    }
}
