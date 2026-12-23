import HAPulseKit
import HAPulseUI
import SentinelKit
import SwiftUI

/// The window "NVR-Verbindung" (web `NvrSetup`): the address of the house's Scrypted and either the access token or a
/// Scrypted account, a test whose result stands in its own row, ✓ saves. Who the settings apply to stands below.
struct NvrSetupSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var form: SentinelSetupForm
    @State private var notSaved = false
    @FocusState private var focus: Field?
    private let startAddress: String
    private let startToken: String

    private enum Field { case address, token, user, password }

    init(address: String, token: String) {
        startAddress = address
        startToken = token
        _form = State(initialValue: SentinelSetupForm(address: address, token: token, http: NvrAccess.http))
    }

    private var changed: Bool {
        form.address != startAddress || form.token != startToken || !form.user.isEmpty || !form.password.isEmpty
    }

    var body: some View {
        let l = model.localizer
        NavigationStack {
            Form {
                Section {
                    row(l.t("glas.nvr.setup.address")) {
                        TextField(l.t("glas.nvr.setup.address"), text: $form.address, prompt: Text(verbatim: "https://nvr.example.com"))
                            .keyboardType(.URL)
                            .textContentType(.URL)
                            .focused($focus, equals: .address)
                            .submitLabel(.next)
                            .onSubmit { focus = form.mode == .token ? .token : .user }
                            .accessibilityIdentifier("hp.nvr.setup.address")
                    }
                } footer: {
                    Text(l.t("glas.nvr.setup.addressHint"))
                }
                Section {
                    HPSegment([HPSegmentOption(.token, title: l.t("nvr.setup.authToken")), HPSegmentOption(.login, title: l.t("nvr.setup.authLogin"))],
                              selection: $form.mode)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                Section {
                    if form.mode == .token {
                        row(l.t("glas.nvr.setup.token")) {
                            SecureField(l.t("glas.nvr.setup.token"), text: $form.token)
                                .textContentType(.password)
                                .focused($focus, equals: .token)
                                .submitLabel(.done)
                                .accessibilityIdentifier("hp.nvr.setup.token")
                        }
                    } else {
                        row(l.t("nvr.setup.userLabel")) {
                            TextField(l.t("nvr.setup.userLabel"), text: $form.user)
                                .textContentType(.username)
                                .focused($focus, equals: .user)
                                .submitLabel(.next)
                                .onSubmit { focus = .password }
                                .accessibilityIdentifier("hp.nvr.setup.user")
                        }
                        row(l.t("nvr.setup.passwordLabel")) {
                            SecureField(l.t("nvr.setup.passwordLabel"), text: $form.password)
                                .textContentType(.password)
                                .focused($focus, equals: .password)
                                .submitLabel(.done)
                                .accessibilityIdentifier("hp.nvr.setup.password")
                        }
                    }
                } footer: {
                    Text(l.t(form.mode == .token ? "glas.nvr.setup.tokenHint" : "glas.nvr.setup.accountHint"))
                }
                Section {
                    test(l)
                } footer: {
                    if let problem = notSaved ? l.t("glas.nvr.setup.notSaved") : form.problem(l) {
                        Text(problem).foregroundStyle(.glas(.redInk)).accessibilityIdentifier("hp.nvr.setup.problem")
                    } else {
                        Text(stored(l))
                    }
                }
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .scrollDismissesKeyboard(.interactively)
            .disabled(form.saving)
            .navigationTitle(l.t("nvr.setup.modalTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                        .disabled(form.saving)
                        .tint(.primary)
                        .accessibilityLabel(l.t("common.close"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    SheetConfirmButton { save() }
                        .disabled(!form.complete || form.busy)
                        .accessibilityLabel(l.t("nvr.setup.save"))
                        .accessibilityIdentifier("hp.nvr.setup.save")
                }
                .sharedBackgroundVisibility(.hidden)
            }
        }
        .onChange(of: [form.address, form.token, form.user, form.password, form.mode.rawValue]) { notSaved = false }
        // a swipe down would drop what was typed, and while ✓ runs it would not take back what is sent
        .interactiveDismissDisabled(changed || form.saving)
        .presentationDetents([.large])
        .hpSheetSurface()
    }

    /// The name in front of its field, as in the lists of iOS; above it with the accessibility text sizes.
    private func row(_ name: String, @ViewBuilder field: () -> some View) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            Text(name).frame(minWidth: 96, alignment: .leading).accessibilityHidden(true) // the field says it
            field()
        }
    }

    private func test(_ l: Localizer) -> some View {
        let ok = if case .ok = form.probe { true } else { false }
        return Button {
            focus = nil
            notSaved = false
            Task {
                await form.test()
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
                } else if let verdict = form.verdict(l) {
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
        .accessibilityIdentifier("hp.nvr.setup.test")
    }

    /// Who gets what is saved here.
    private func stored(_ l: Localizer) -> String {
        if session.sharesTokens { return l.t("glas.nvr.setup.storedShared") }
        return l.t(session.managed ? "glas.nvr.setup.storedManaged" : "glas.nvr.setup.storedDevice")
    }

    private func save() {
        focus = nil
        notSaved = false
        Task {
            switch await form.save({ await session.saveSentinel(address: $0, token: $1) }) {
            case .saved:
                session.feel(.success)
                dismiss()
            case .notSaved:
                notSaved = true
                session.feel(.failure)
            case .refused: session.feel(.failure)
            case .dropped: break
            }
        }
    }
}

/// The window "Kameras den Räumen zuordnen" (web `NvrCameraRoomsModal`): every camera with its picture and its room,
/// rooms by the cameras' names for those without one; ✓ saves what changed.
struct NvrRoomsSheet: View {
    let client: SentinelClient
    let cameras: [SentinelCamera]
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var draft: SentinelRoomDraft
    @State private var saving = false
    private let areas: [(id: String, name: String)]

    init(client: SentinelClient, cameras: [SentinelCamera], session: HomeSession) {
        self.client = client
        self.cameras = cameras
        areas = Rooms.ordered(session.rooms, roomOrder: session.settings.strings("roomOrder"), hiddenRooms: []).map { ($0.id, $0.name) }
        _draft = State(initialValue: SentinelRoomDraft(stored: SentinelRooms.assigned(session.settings.customization), areas: areas))
    }

    var body: some View {
        let l = model.localizer
        NavigationStack {
            Form {
                if cameras.isEmpty {
                    Text(l.t("cameraSource.rooms.empty")).foregroundStyle(.glas(.label2))
                } else {
                    Section {
                        ForEach(cameras) { row($0, l) }
                    } footer: {
                        Text(l.t("cameraSource.rooms.desc"))
                    }
                    Section {
                        Button {
                            session.feel(draft.suggest(cameras) ? .success : .tap)
                        } label: {
                            HStack(spacing: 12) {
                                HPIcon("lucide.wand-sparkles", size: 20, strokeWidth: 1.75).accessibilityHidden(true)
                                Text(l.t("cameraSource.rooms.suggest"))
                            }
                        }
                        .disabled(cameras.allSatisfy { draft.room($0.id) != nil })
                        .accessibilityIdentifier("hp.nvr.rooms.suggest")
                    } footer: {
                        Text(l.t("glas.nvr.rooms.suggestHint"))
                    }
                }
            }
            .disabled(saving)
            .navigationTitle(l.t("cameraSource.rooms.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                        .disabled(saving)
                        .tint(.primary)
                        .accessibilityLabel(l.t("common.close"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    SheetConfirmButton { save() }
                        .disabled(draft.changes.isEmpty || saving)
                        .accessibilityLabel(l.t("cameraSource.rooms.save"))
                        .accessibilityIdentifier("hp.nvr.rooms.save")
                }
                .sharedBackgroundVisibility(.hidden)
            }
        }
        .interactiveDismissDisabled(!draft.changes.isEmpty || saving)
        .presentationDetents([.large])
        .hpSheetSurface()
        .hpFeedback() // "not saved" shows in this window
    }

    private func row(_ camera: SentinelCamera, _ l: Localizer) -> some View {
        Picker(selection: Binding(get: { draft.room(camera.id) }, set: { draft.choose($0, for: camera.id) })) {
            Text(l.t("cameraSource.rooms.none")).tag(String?.none)
            ForEach(areas, id: \.id) { Text(verbatim: $0.name).tag(String?.some($0.id)) }
        } label: {
            HStack(spacing: 12) {
                NvrStill(client: client, camera: camera, every: 30)
                    .frame(width: 60, height: 42)
                    .clipShape(.rect(cornerRadius: 8, style: .continuous))
                Text(verbatim: camera.name).lineLimit(2)
            }
        }
        .pickerStyle(.menu)
        .tint(.secondary)
        .accessibilityLabel(l.t("cameraSource.rooms.selectAria", ["name": .text(camera.name)]))
        .accessibilityIdentifier("hp.nvr.rooms.\(camera.id)")
    }

    private func save() {
        saving = true
        Task {
            let done = await session.saveCameraRooms(draft.changes)
            saving = false
            if done {
                session.feel(.success)
                dismiss()
            }
        }
    }
}
