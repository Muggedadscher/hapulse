import SwiftUI
import HAPulseKit
import HAPulseUI

/// A change the assistant proposed (web `components/assistant/ProposalCard.tsx`). The service runs the call only
/// after "Freigeben"; the card shows the call as it would run and the state before it. A message to the person who looks
/// after the house (`kind == .message`) shows its words instead and goes out after "Senden".
struct ProposalCard: View {
    let proposal: Assistant.Proposal
    let problem: Assistant.Problem?
    let onDecide: (Bool) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var details = false

    /// The texts of a message are its own: it is sent, not approved.
    private func text(_ key: String, _ l: Localizer, _ vars: [String: I18nArg]? = nil) -> String {
        l.t((proposal.kind == .message ? "assistant.message." : "assistant.proposal.") + key, vars)
    }

    private var icon: (String, AnyShapeStyle) {
        switch proposal.status {
        case .done: ("checkmark.circle", AnyShapeStyle(.glas(.greenInk)))
        case .failed: ("xmark.circle", AnyShapeStyle(.glas(.redInk)))
        case .rejected, .expired: ("nosign", AnyShapeStyle(.glas(.label2)))
        case .pending, .running: (proposal.kind == .message ? "paperplane" : "wrench.adjustable", AnyShapeStyle(.accentPart(.accentInk)))
        }
    }

    static func pretty(_ v: JSONValue) -> String {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? e.encode(v)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    /// "until 10:11": the time the proposal can still be approved, in the app's language.
    private func until(_ l: Localizer) -> String? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let plain = ISO8601DateFormatter()
        guard let date = f.date(from: proposal.expiresAt) ?? plain.date(from: proposal.expiresAt) else { return nil }
        return date.formatted(Date.FormatStyle(locale: Locale(identifier: l.locale.rawValue)).hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits))
    }

    var body: some View {
        let l = model.localizer
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: icon.0).font(.system(.body, weight: .medium))
                    .foregroundStyle(icon.1)
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.bounce, value: reduceMotion ? false : proposal.status == .done)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(text("label", l)).hpText(.caption1, weight: .semibold).foregroundStyle(.glas(.label2))
                    Text(proposal.title).hpText(.headline).foregroundStyle(.glas(.label))
                }
            }
            if let words = proposal.messageText {
                Text(words).hpText(.body).foregroundStyle(.glas(.label))
                    .textSelection(.enabled)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.glas(.fill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityIdentifier("hp.assistant.message.text")
            } else {
                callDetails(l)
            }

            if proposal.status == .pending {
                Group {
                    Label(until(l).map { text("until", l, ["time": .text($0)]) } ?? text("waiting", l),
                          systemImage: "clock")
                        .hpText(.footnote).foregroundStyle(.glas(.label2))
                    if let problem {
                        Text(l.t("assistant.problem.\(problem.rawValue)")).hpText(.footnote).foregroundStyle(.glas(.redInk))
                            .accessibilityIdentifier("hp.assistant.proposal.problem")
                    }
                    HStack(spacing: 10) {
                        Button(l.t("assistant.proposal.reject")) { onDecide(false) }
                            .buttonStyle(.bordered)
                            .foregroundStyle(.glas(.label)) // the tint on its own soft fill is below 4.5:1
                            .accessibilityIdentifier("hp.assistant.proposal.reject")
                        Button(text("approve", l)) { onDecide(true) }
                            .buttonStyle(.borderedProminent)
                            .tint(AccentStyle(.accentInk))
                            .foregroundStyle(.accentPart(.onAccentInk)) // white is not readable on the light orange of the dark
                            .accessibilityIdentifier("hp.assistant.proposal.approve")
                    }
                    .controlSize(.large)
                }
                .transition(HPMotion.swap)
            } else {
                Group {
                    if proposal.status == .running {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(text("running", l))
                        }
                    } else if proposal.status == .failed {
                        Text(text("failed", l, ["error": .text(proposal.error ?? "")]))
                    } else {
                        Text(text(proposal.status.rawValue, l))
                    }
                }
                .hpText(.subhead).foregroundStyle(proposal.status == .failed ? .glas(.redInk) : .glas(.label2))
                .accessibilityIdentifier("hp.assistant.proposal.state")
                .transition(HPMotion.swap)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.glas(.card2), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.assistant.proposal")
    }

    /// The call as it would run and the state before it.
    private func callDetails(_ l: Localizer) -> some View {
        DisclosureGroup(isExpanded: $details) {
            VStack(alignment: .leading, spacing: 6) {
                Text(l.t("assistant.proposal.call")).hpText(.caption1, weight: .semibold).foregroundStyle(.glas(.label2))
                code(Self.pretty(.object(["tool": .string(proposal.tool)].merging(proposal.call) { a, _ in a })))
                if proposal.before != .null {
                    Text(l.t("assistant.proposal.before")).hpText(.caption1, weight: .semibold).foregroundStyle(.glas(.label2))
                    code(Self.pretty(proposal.before))
                }
            }
            .padding(.top, 6)
        } label: {
            Text(l.t("assistant.proposal.details")).hpText(.subhead).foregroundStyle(.glas(.label2))
        }
        .tint(GlasStyle.glas(.label2))
    }

    private func code(_ text: String) -> some View {
        ScrollView(.horizontal) {
            Text(text).font(.system(.footnote, design: .monospaced)).foregroundStyle(.glas(.label))
                .textSelection(.enabled)
                .padding(10)
        }
        .background(.glas(.fill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
