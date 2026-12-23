import SwiftUI
import HAPulseKit
import HAPulseUI

/// How long the pump runs by hand (web `PumpManualModal`): the usual lengths, or in steps of five minutes, with the time
/// the run would end. It starts with the length of the last run. Refused → the window stays; closed while it starts →
/// what is not sent yet is not sent any more.
struct PoolStartWindow: View {
    let onClose: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    /// nil until the user chooses: the length Home Assistant holds
    @State private var chosen: Int?
    @State private var starting: Task<Void, Never>?
    /// the window is as high as what stands in it
    @State private var height: CGFloat = 0
    @State private var detent: PresentationDetent = .medium

    var body: some View {
        let l = model.localizer
        let text = PoolText(l)
        let minutes = chosen ?? session.pool?.manualMinutes ?? Pool.manualDefault
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(Pool.manualPresets, id: \.self) { preset in chip(preset, on: preset == minutes, text) }
                    }
                    TimelineView(.everyMinute) { context in
                        let now = max(context.date, Date.now)
                        PoolCard {
                            PoolLine(title: l.t("pool.times.caption"), detail: text.runsUntil(now.addingTimeInterval(Double(minutes) * 60), now: now)) {
                                HPCapsuleStepper(value: Binding(get: { Double(minutes) }, set: { choose(Int($0)) }), step: Double(Pool.manualStep),
                                                 range: Double(Pool.manualRange.lowerBound)...Double(Pool.manualRange.upperBound),
                                                 label: l.t("pool.times.caption"), decreaseLabel: l.t("pool.times.caption"), increaseLabel: l.t("pool.times.caption")) {
                                    text.length(Int($0))
                                }
                                .accessibilityIdentifier("hp.pool.start.length")
                            }
                        }
                    }
                    PoolWideButton(title: l.t("pool.manual.start"), icon: "lucide.play", prominent: true, busy: starting != nil) { start(minutes) }
                        .disabled(starting != nil || session.pool?.canStartManual != true)
                        .padding(.top, 2)
                        .accessibilityIdentifier("hp.pool.start.go")
                    if session.pool?.reachable == false { PoolNote(l.t("pool.manual.unreachable")) }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 24)
            }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height + $0.contentInsets.top } action: { _, new in
                guard new > 0, abs(new - height) > 1 else { return }
                let follow = height == 0 || detent == .height(height)
                height = new
                if follow { detent = .height(new) }
            }
            .navigationTitle(l.t("pool.manual.durationTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .background(.glas(.sheetSolid))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close, action: onClose)
                        .tint(.primary)
                        .accessibilityLabel(l.t("common.close"))
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hp.pool.startWindow")
        }
        .environment(\.poolInWindow, true)
        .presentationDetents(height > 0 ? [.height(height), .large] : [.medium, .large], selection: $detent)
        .hpSheetSurface()
        .onDisappear { starting?.cancel() }
    }

    private func chip(_ preset: Int, on: Bool, _ text: PoolText) -> some View {
        Button { choose(preset) } label: {
            Text(text.length(preset)).hpText(.callout, weight: .semibold)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(on ? AnyShapeStyle(.accentPart(.accentInk)) : AnyShapeStyle(.glas(.label)))
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(on ? AnyShapeStyle(.accentPart(.accentSoft)) : AnyShapeStyle(.glas(.group)), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(HPPressButtonStyle())
        .hpAnimation(HPMotion.snappy, value: on)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func choose(_ minutes: Int) {
        guard minutes != chosen else { return }
        chosen = minutes
        session.feel(.tick)
    }

    private func start(_ minutes: Int) {
        guard starting == nil else { return }
        starting = Task {
            defer { starting = nil }
            do {
                try await session.startPoolManual(minutes: minutes)
                session.feel(.success)
                onClose()
            } catch is CancellationError {
                // closed meanwhile, or the user chose something else: nothing to say
                if !Task.isCancelled { onClose() }
            } catch {
                // its notice stands over the window
            }
        }
    }
}
