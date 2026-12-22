import SwiftUI
import HAPulseKit
import HAPulseUI

/// Connection banner (top) and notices of failed actions (bottom) over a window or a sheet, as in the web
/// (`.app-banner`, `Toaster`; look: styles/glas/feedback.css). A sheet covers its window, so sheets carry the layer
/// too (`hpFeedback()` on their content).
struct FeedbackLayer: ViewModifier {
    /// Space under the notices: over a window with a tab bar they sit above it (the web keeps 96 px there).
    var bottomInset: CGFloat = 12
    @Environment(HomeSession.self) private var session
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let l = model.localizer
        content
            .overlay(alignment: .top) {
                if session.reconnecting {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small).tint(GlasStyle(.warnInk))
                        Text(l.t("banner.reconnecting")).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label))
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 40)
                    .background(.glas(.bannerReconnecting), in: Capsule())
                    .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("hp.banner")
                }
            }
            .overlay(alignment: .bottom) {
                VStack(spacing: 8) {
                    ForEach(session.notices) { notice in
                        NoticeRow(text: l.t(notice.key, notice.vars.mapValues { .text($0) }),
                                  dismissLabel: l.t("toast.dismiss")) { session.dismissNotice(notice.id) }
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .frame(maxWidth: 560)
                .padding(.horizontal, 16)
                .padding(.bottom, bottomInset)
            }
            .animation(reduceMotion ? .easeInOut(duration: 0.2) : HPMotion.snappy, value: session.notices)
            .animation(reduceMotion ? .easeInOut(duration: 0.2) : HPMotion.snappy, value: session.reconnecting)
    }
}

/// One notice: the dark toast of the phone, the same in light and dark (GLAS-DESIGN §7.25).
private struct NoticeRow: View {
    let text: String
    let dismissLabel: String
    let dismiss: () -> Void
    @ScaledMetric(relativeTo: .subheadline) private var badge: CGFloat = 26

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 10) {
                Text(verbatim: "!")
                    .hpText(.subhead, weight: .bold)
                    .foregroundStyle(.glas(.onBadge))
                    .frame(width: min(badge, 40), height: min(badge, 40))
                    .background(.glas(.red), in: Circle())
                    .accessibilityHidden(true)
                Text(text).hpText(.subhead).foregroundStyle(.glas(.toastText))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 6)
            Button(action: dismiss) {
                HPIcon("lucide.x", size: 16, strokeWidth: 2)
                    .foregroundStyle(.glas(.toastText))
                    .frame(width: 40, height: 40)
                    .background(Color.white.opacity(0.14), in: Circle())
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .hpPointer(.circle)
            .accessibilityLabel(Text(dismissLabel))
        }
        .padding(.leading, 13)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
        .frame(minHeight: 52)
        .background(.glas(.toastBg), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 15, y: 10)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityIdentifier("hp.notice")
    }
}

extension View {
    /// Shows the connection banner and the notices over this view.
    func hpFeedback(bottomInset: CGFloat = 12) -> some View { modifier(FeedbackLayer(bottomInset: bottomInset)) }
}
