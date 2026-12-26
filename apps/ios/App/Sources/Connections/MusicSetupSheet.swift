import HAPulseKit
import HAPulseUI
import SwiftUI

/// The window "Eigener Server": address and token of a Music Assistant that does not run in Home Assistant, built like the
/// one for Sentinel (`NvrSetupSheet`): a test whose result stands in its own row, ✓ saves. A saved one can be removed.
struct MusicSetupSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(AppController.self) private var app
    @Environment(HomeSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var form = MusicSetupForm()
    @State private var filled = false
    @State private var typed = false
    @State private var notSaved = false
    @State private var removing = false
    @State private var asking = false
    @FocusState private var focus: Field?

    private enum Field { case address, token }

    private var busy: Bool { form.saving || removing }

    var body: some View {
        let l = model.localizer
        NavigationStack {
            Form {
                Section {
                    row(l.t("glas.nvr.setup.address")) {
                        TextField(l.t("glas.nvr.setup.address"), text: $form.address, prompt: Text(verbatim: "http://192.0.2.10:8095"))
                            .keyboardType(.URL)
                            .textContentType(.URL)
                            .focused($focus, equals: .address)
                            .submitLabel(.next)
                            .onSubmit { focus = .token }
                            .accessibilityIdentifier("hp.music.setup.address")
                    }
                } footer: {
                    Text(l.t("connections.own.addressHint"))
                }
                Section {
                    row(l.t("glas.nvr.setup.token")) {
                        SecureField(l.t("glas.nvr.setup.token"), text: $form.token)
                            .textContentType(.password)
                            .focused($focus, equals: .token)
                            .submitLabel(.done)
                            .accessibilityIdentifier("hp.music.setup.token")
                    }
                } footer: {
                    Text(l.t("connections.own.tokenHint"))
                }
                Section {
                    test(l)
                } footer: {
                    if let problem = problem(l) {
                        Text(problem).foregroundStyle(.glas(.redInk)).accessibilityIdentifier("hp.music.setup.problem")
                    } else {
                        Text(l.t(session.sharesTokens ? "glas.nvr.setup.storedShared"
                            : session.managed ? "glas.nvr.setup.storedManaged" : "glas.nvr.setup.storedDevice"))
                    }
                }
                // also one whose token only another device has
                if session.settings.customization["maServerUrl"]?.string?.isEmpty == false {
                    Section {
                        Button(l.t("connections.own.remove"), role: .destructive) { asking = true }
                            .foregroundStyle(.glas(.redInk))
                            .accessibilityIdentifier("hp.music.setup.remove")
                            .confirmationDialog(l.t("connections.own.remove"), isPresented: $asking, titleVisibility: .visible) {
                                Button(l.t("connections.own.remove"), role: .destructive) { remove() }
                            } message: {
                                Text(l.t("connections.own.removeHint"))
                            }
                    }
                }
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .scrollDismissesKeyboard(.interactively)
            .disabled(busy)
            .navigationTitle(l.t("connections.ownServer"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                        .disabled(busy)
                        .tint(.primary)
                        .accessibilityLabel(l.t("common.close"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    SheetConfirmButton { save() }
                        .disabled(!form.complete || form.busy || removing)
                        .accessibilityLabel(l.t("nvr.setup.save"))
                        .accessibilityIdentifier("hp.music.setup.save")
                }
                .sharedBackgroundVisibility(.hidden)
            }
        }
        .onAppear { fill() }
        .onChange(of: [form.address, form.token]) {
            if filled { typed = true }
            notSaved = false
        }
        .interactiveDismissDisabled(typed || busy)
        .presentationDetents([.large])
        .hpSheetSurface()
    }

    /// What is saved, else the usual address beside Home Assistant.
    private func fill() {
        guard !filled else { return }
        let c = session.settings.customization
        form.address = c["maServerUrl"]?.string.flatMap { $0.isEmpty ? nil : $0 } ?? MusicSetupForm.suggestion(homeAssistant: app.address)
        form.token = c["maToken"]?.string ?? ""
        Task { filled = true } // after the change this makes has been seen
    }

    private func row(_ name: String, @ViewBuilder field: () -> some View) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            Text(name).frame(minWidth: 96, alignment: .leading).accessibilityHidden(true) // the field says it
            field()
        }
    }

    private func test(_ l: Localizer) -> some View {
        let ok = form.probe == .ok
        return Button {
            focus = nil
            notSaved = false
            Task {
                await form.test(session.musicServer)
                switch form.probe {
                case .ok: session.feel(.success)
                case .failed: session.feel(.failure)
                case .idle, .busy: break
                }
            }
        } label: {
            HStack(spacing: 12) {
                Text(l.t("nvr.setup.test"))
                Spacer(minLength: 0)
                if form.probe == .busy {
                    ProgressView()
                } else if let verdict = verdict(l) {
                    HStack(spacing: 6) {
                        HPIcon(ok ? "lucide.circle-check" : "lucide.circle-x", size: 17, strokeWidth: 2).accessibilityHidden(true)
                        Text(verdict).fontWeight(.semibold)
                    }
                    .foregroundStyle(.glas(ok ? .greenInk : .redInk))
                    .transition(.opacity)
                }
            }
            .hpAnimation(HPMotion.snappy, value: form.probe)
        }
        .disabled(!form.complete || form.busy)
        .accessibilityIdentifier("hp.music.setup.test")
    }

    private func verdict(_ l: Localizer) -> String? {
        switch form.probe {
        case .idle, .busy: nil
        case .ok: l.t("connections.connected")
        case .failed(.tokenRefused): l.t("glas.nvr.setup.refused")
        case .failed(.refused): l.t("glas.nvr.setup.failed")
        case .failed: l.t("glas.nvr.setup.noAnswer")
        }
    }

    private func problem(_ l: Localizer) -> String? {
        if notSaved { return l.t("glas.nvr.setup.notSaved") }
        return switch form.probe {
        case .failed(.tokenRefused): l.t("connections.own.refused")
        case .failed(.unreachable), .failed(.noAnswer), .failed(.absent): l.t("connections.own.noAnswer")
        default: nil
        }
    }

    private func save() {
        guard !busy, !form.busy else { return }
        focus = nil
        notSaved = false
        Task { finish(await form.save { await session.saveMusic(address: $0, token: $1) }) }
    }

    private func remove() {
        guard !busy, !form.busy else { return }
        focus = nil
        notSaved = false
        removing = true
        Task {
            finish(await session.removeMusic())
            removing = false
        }
    }

    private func finish(_ done: Bool) {
        session.feel(done ? .success : .failure)
        if done { dismiss() } else { notSaved = true }
    }
}
