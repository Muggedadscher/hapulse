import HAPulseKit
import HAPulseUI
import SwiftUI

/// The head of the connections page: HAPulse above, below it what it is connected to. One after the other the lines draw
/// themselves to what answers and a check springs up there; what is missing keeps a dotted line. With "Reduce Motion"
/// everything stands there at once.
struct ConnectionsHead: View {
    let states: [Connections.Part: Connections.State]
    let shared: Bool
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hpScene) private var scene
    /// The parts whose line is drawn.
    @State private var drawn: Set<Connections.Part> = []

    private var shown: [Connections.Part] { Connections.shown(states) }
    private var on: [Connections.Part] { shown.filter { Connections.isOn(states[$0]) } }
    private var still: Bool { reduceMotion || scene }

    var body: some View {
        let l = model.localizer
        let connecting = !still && !Set(on).isSubset(of: drawn)
        let head = Connections.head(connecting ? states.merging([on[0]: .checking]) { $1 } : states, shared: shared, l)
        VStack(spacing: 2) {
            LinksDrawing(nodes: nodes(l))
            Group {
                Text(head.title).hpText(.title2).foregroundStyle(.glas(.label))
                    .padding(.top, 12)
                    .id(head.title)
                Text(head.note).hpText(.subhead).foregroundStyle(.glas(.label2))
                    .id(head.note)
            }
            .transition(.opacity)
        }
        .multilineTextAlignment(.center)
        .hpAnimation(HPMotion.smooth, value: head.title + head.note)
        .padding(.horizontal, 16)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity)
        .background(.glas(.card), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hp.connections.head")
        .task(id: on) { await draw() }
    }

    private func draw() async {
        let on = on
        guard !still else {
            drawn = Set(on)
            return
        }
        drawn.formIntersection(on)
        let new = on.filter { !drawn.contains($0) }
        guard !new.isEmpty else { return }
        do {
            for part in new {
                try await Task.sleep(for: .milliseconds(drawn.isEmpty ? 450 : 380))
                drawn.insert(part)
            }
            // the last check has sprung up
            try await Task.sleep(for: .milliseconds(500))
        } catch { return }
        if on == shown { session.feel(.success) }
    }

    private func nodes(_ l: Localizer) -> [LinksDrawing<Connections.Part>.Node] {
        shown.map { part in
            let state = states[part] ?? .checking
            return .init(id: part, face: .icon(part.icon, off: state == .missing || state == .failed), name: part.title(l),
                         link: Connections.isOn(state) ? .line(drawn: drawn.contains(part)) : state == .checking ? .none : .dotted)
        }
    }
}
