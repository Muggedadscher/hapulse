import SwiftUI
import HAPulseKit
import HAPulseUI

/// The window behind the chip "Medien" (web `MediaModal`): the speakers in use, with their volume, then the others;
/// from there on to the page. The entities are read as on the page, so a speaker stands there once.
struct MediaWindowBody: View {
    @Environment(AppModel.self) private var app
    @Environment(AppController.self) private var home
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @State private var model = MusicModel()

    var body: some View {
        let l = app.localizer
        let look = MusicLook(session, model, base: home.isDemo ? nil : home.address)
        let active = Music.ordered(look.shown.filter(Music.isActive))
        let idle = look.shown.filter { !Music.isActive($0) && $0.available }
        VStack(alignment: .leading, spacing: 18) {
            if look.shown.isEmpty {
                ChipWindowEmpty(icon: "lucide.music-2", title: l.t("home.chipmodals.media.emptyTitle"),
                                text: l.t("home.chipmodals.media.emptyDescription"))
            } else {
                if !active.isEmpty { group(l.t("home.chipmodals.media.activeLabel"), active, look, l) }
                if !idle.isEmpty { group(l.t("home.chipmodals.media.idleLabel"), idle, look, l) }
                if session.nav.visible.contains(.music) {
                    HPListGroup {
                        Button {
                            nav.leaveChipWindow { nav.open(.music, compact: nav.compact, more: session.nav.more) }
                        } label: {
                            HPListRow(l.t("home.chipmodals.media.footerLink"), icon: "lucide.music", minHeight: 52) {
                                HPIcon("lucide.chevron-right", size: 18, strokeWidth: 2).foregroundStyle(.glas(.label3))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(HPPressButtonStyle(pointer: .row))
                        .accessibilityIdentifier("hp.media.openPage")
                    }
                }
            }
        }
    }

    private func group(_ title: String, _ speakers: [Music.Speaker], _ look: MusicLook, _ l: Localizer) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(verbatim: title).hpText(.subhead, weight: .semibold)
                Spacer(minLength: 0)
                Text(verbatim: l.number(Double(speakers.count), maxDecimals: 0)).hpText(.subhead)
            }
            .foregroundStyle(.glas(.label2))
            .padding(.horizontal, 4)
            .padding(.top, 6)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            HPListGroup(separatorInset: 74) {
                ForEach(speakers) { MusicSpeakerRow(speaker: $0, look: look, model: model, volume: true) }
            }
        }
    }
}
