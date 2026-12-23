import SwiftUI
import HAPulseKit
import HAPulseUI

/// The pool chip's window (web `PoolModal`): the pump with its mode, what matters now in short lines, and the way to
/// the page.
struct PoolWindowBody: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @State private var choosing = false

    var body: some View {
        let l = model.localizer
        let text = PoolText(l)
        VStack(alignment: .leading, spacing: 14) {
            if let pool = session.pool {
                PoolTafel(pool: pool, choosing: choosing) { choosing = true }
                TimelineView(.periodic(from: .now, by: pool.timer.state == .active ? 1 : 60)) { context in
                    let lines = lines(pool, max(context.date, .now), l, text)
                    if !lines.isEmpty {
                        PoolCard {
                            ForEach(lines) { line in
                                if line.id != lines.first?.id { PoolHairline(inset: 50) }
                                PoolRow(icon: line.icon, title: line.title, value: line.value, valueTone: line.tone)
                            }
                        }
                    }
                }
            } else {
                ChipWindowEmpty(icon: "lucide.waves", title: l.t("pool.notConfigured.title"), text: l.t("pool.notConfigured.desc"))
            }
            Button {
                nav.leaveChipWindow { nav.open(.pool, compact: nav.compact, more: session.nav.more) }
            } label: {
                PoolCard { PoolRow(icon: "lucide.waves", title: l.t("home.chipmodals.pool.footerLink"), chevron: true) }
            }
            .buttonStyle(HPPressButtonStyle(pointer: .tile))
            .accessibilityIdentifier("hp.pool.openPage")
        }
        .sheet(isPresented: $choosing) {
            PoolStartWindow { choosing = false }.hpFeedback()
        }
    }

    private struct Line: Identifiable {
        let id: String
        let icon: String
        let title: String
        let value: String
        var tone: HPTone?
    }

    private func lines(_ pool: PoolState, _ now: Date, _ l: Localizer, _ text: PoolText) -> [Line] {
        var out: [Line] = []
        if let target = pool.target, let progress = text.progress(target) {
            out.append(Line(id: "target", icon: "lucide.hourglass", title: l.t("pool.target.title"), value: progress,
                            tone: target.status(now) == .reached ? .green : nil))
        }
        if let battery = pool.battery {
            out.append(Line(id: "battery", icon: "lucide.battery-full", title: l.t("pool.battery.glance"), value: text.percent(battery.soc)))
        }
        if pool.timer.state != .idle {
            out.append(Line(id: "timer", icon: "lucide.timer", title: l.t("pool.manual.remaining"), value: text.clock(pool.timer.remaining(now)), tone: .teal))
        }
        return out
    }
}
