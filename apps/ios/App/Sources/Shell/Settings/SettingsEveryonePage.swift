import CoreTransferable
import HAPulseKit
import HAPulseUI
import SwiftUI
import UniformTypeIdentifiers

/// Settings → "Einstellungen für alle" (admins; web `EveryonePage` and `BackupPage`): whether one admin's settings hold for
/// the whole home, what new users start with, and the settings as a file. The tokens are shared under "Verbindungen".
struct SettingsEveryonePage: View {
    @Environment(AppModel.self) private var model
    @Environment(WindowNav.self) private var nav
    @Environment(HomeSession.self) private var session
    @State private var asking = false
    /// what came of the last thing done, where the page itself does not show it
    @State private var note: Note?
    @State private var sharing = false
    @State private var picking = false
    /// a file comes from the window of iOS, which is still there
    @State private var picked = false
    @State private var request: BackupRequest?
    @State private var undoing = false

    private enum Note: Equatable {
        case otherAdmin, defaultsDone, defaultsFailed, badFile, nothing, partly, undone, notSaved

        var isProblem: Bool { self == .badFile || self == .notSaved || self == .partly }
        var isBackup: Bool { self != .otherAdmin && self != .defaultsDone && self != .defaultsFailed }
    }

    /// The window keeps it: a backup may move the settings between the tab bar and "Mehr", and this page with them.
    private var loaded: LoadedSettings? { nav.loadedSettings }

    var body: some View {
        let l = model.localizer
        PageScroll(readableWidth: 700) {
            if session.canSaveSettings || asking {
                everyone(l)
                list(l)
            } else {
                PagePlaceholder(.everyone)
            }
        }
        .hpArrives(session.canSaveSettings || asking)
        .hpAnimation(HPMotion.smooth, value: session.managed)
        .hpAnimation(HPMotion.smooth, value: note)
        .hpAnimation(HPMotion.smooth, value: loaded == nil)
        .sheet(isPresented: $asking) {
            ActivateSheet { note = $0 ? nil : .otherAdmin }
        }
        .sheet(item: $request) { request in
            BackupSheet(request: request) { backup, before in
                nav.loadedSettings = LoadedSettings(backup: backup, before: before)
                note = nil
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result { read(url) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.settings.page.everyone")
    }

    // MARK: for everybody

    @ViewBuilder
    private func everyone(_ l: Localizer) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            EveryoneHead(managed: session.managed)
            if note == .otherAdmin { GroupFoot(l.t("globalSettings.admin.exists")) }
        }
        if !session.managed {
            WideButton(title: l.t("manage.all.activate")) { asking = true }
                .accessibilityIdentifier("hp.manage.all.activate")
        }
    }

    /// What new users start with, and the settings as a file: rows as under "Verbindungen", what they mean below the title.
    private func list(_ l: Localizer) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HPListGroup(separatorInset: 52, surface: .card) {
                if session.managed {
                    Button { share() } label: {
                        SettingsRow(icon: "lucide.star", title: l.t("manage.all.defaults"),
                                    note: l.t(note == .defaultsDone ? "globalSettings.admin.defaultsDone" : "manage.all.defaultsSub")) {
                            if sharing {
                                ProgressView()
                            } else if note == .defaultsDone {
                                HPIcon("lucide.check", size: 20, strokeWidth: 2.4).foregroundStyle(.glas(.greenInk))
                                    .transition(.scale.combined(with: .opacity))
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .hpPointer(.row)
                    .disabled(sharing)
                    .accessibilityIdentifier("hp.manage.all.defaults")
                }
                ShareLink(item: BackupFile(settings: session.settings), preview: SharePreview(SettingsBackup.fileName)) {
                    SettingsRow(icon: "lucide.share", title: l.t("manage.backup.save"), note: l.t("manage.backup.saveSub")) { EmptyView() }
                }
                .buttonStyle(.plain)
                .hpPointer(.row)
                .accessibilityIdentifier("hp.manage.backup.save")
                Button { pick() } label: {
                    SettingsRow(icon: "lucide.folder-open", title: l.t("manage.backup.load"), note: l.t("manage.backup.loadSub")) { EmptyView() }
                }
                .buttonStyle(.plain)
                .hpPointer(.row)
                .accessibilityIdentifier("hp.manage.backup.load")
                if let loaded {
                    Button { undo(loaded) } label: {
                        SettingsRow(icon: "lucide.undo-2", title: l.t("manage.backup.undo"),
                                    note: l.t("manage.backup.undoSub", ["time": .text(DoorText(l).time(loaded.before))])) {
                            if undoing { ProgressView() }
                        }
                    }
                    .buttonStyle(.plain)
                    .hpPointer(.row)
                    .disabled(undoing)
                    .accessibilityIdentifier("hp.manage.backup.undo")
                }
            }
            if note == .defaultsFailed { GroupFoot(text(.defaultsFailed, l), ink: .redInk) }
            if let note = note ?? (loaded?.backup.complete == false ? .partly : nil), note.isBackup {
                GroupFoot(text(note, l), ink: note.isProblem ? .redInk : .greenInk)
                    .accessibilityIdentifier("hp.manage.backup.note")
            }
            GroupFoot((session.managed ? l.t("manage.all.foot") + " " : "") + l.t("manage.backup.foot"))
        }
    }

    private func share() {
        guard !sharing else { return }
        sharing = true
        note = nil
        Task {
            let done = await session.shareUserDefaults()
            session.feel(done ? .success : .failure)
            sharing = false
            note = done ? .defaultsDone : .defaultsFailed
        }
    }

    // MARK: backup

    private func text(_ note: Note, _ l: Localizer) -> String {
        switch note {
        case .otherAdmin: l.t("globalSettings.admin.exists")
        case .defaultsDone: l.t("globalSettings.admin.defaultsDone")
        case .badFile: l.t("manage.backup.bad")
        case .nothing: l.t("manage.backup.nothing")
        case .partly: l.t("manage.backup.partly")
        case .undone: l.t("manage.backup.undone")
        case .notSaved, .defaultsFailed: l.t("manage.backup.failed")
        }
    }

    private func pick() {
        note = nil
        if LaunchOptions.current.backup == "sample", let data = BackupRequest.sample(session.settings) {
            ask(data, name: SettingsBackup.fileName, saved: Calendar.current.date(byAdding: .day, value: -12, to: .now))
        } else {
            picking = true
        }
    }

    private func read(_ url: URL) {
        picked = true
        defer { picked = false }
        let mine = url.startAccessingSecurityScopedResource()
        defer { if mine { url.stopAccessingSecurityScopedResource() } }
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        // a huge file is none of ours: not even read
        guard values?.fileSize ?? 0 <= SettingsBackup.maxBytes, let data = try? Data(contentsOf: url) else {
            note = .badFile
            return
        }
        ask(data, name: url.lastPathComponent, saved: values?.contentModificationDate)
    }

    private func ask(_ data: Data, name: String, saved: Date?) {
        guard let file = try? SettingsBackup.read(data) else {
            note = .badFile
            session.feel(.failure)
            return
        }
        let change = SettingsBackup.change(file, current: session.settings)
        let differences = SettingsBackup.differences(change, current: session.settings)
        guard !change.isEmpty, !differences.isEmpty else {
            note = .nothing
            return
        }
        let next = BackupRequest(name: name, saved: saved, change: change, differences: differences)
        guard picked else {
            request = next
            return
        }
        // iOS still closes its file window: a window opened on top of it at once would be dropped
        picked = false
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            request = next
        }
    }

    private func undo(_ loaded: LoadedSettings) {
        guard !undoing else { return }
        undoing = true
        note = nil
        Task {
            let done = await session.undo(loaded.backup)
            session.feel(done ? .success : .failure)
            undoing = false
            if done { nav.loadedSettings = nil }
            note = done ? .undone : .notSaved
        }
    }
}

/// The settings as a file, written when it is shared.
private struct BackupFile: Transferable {
    let settings: SettingsState

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { try SettingsBackup.file($0.settings) }
            .suggestedFileName(SettingsBackup.fileName)
    }
}

// MARK: - The head

/// HAPulse and who lives in the home, drawn like the connections (`LinksDrawing`): lines run to everybody while one
/// admin's settings hold for all, else everybody stands alone. Below it what it means and who changed it last.
private struct EveryoneHead: View {
    let managed: Bool
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hpScene) private var scene
    /// how many of the lines are drawn
    @State private var drawn = 0

    /// The people of the home, at most four; without any the one who is signed in.
    private var people: [(id: String, name: String)] {
        let persons = session.entities.domain("person").values.sorted { $0.entityId < $1.entityId }
        guard !persons.isEmpty else { return [("me", session.user?.name ?? "")] }
        return persons.prefix(4).map { ($0.entityId, $0.friendlyName ?? $0.entityId) }
    }

    var body: some View {
        let l = model.localizer, people = people
        VStack(spacing: 2) {
            LinksDrawing<String>(nodes: people.enumerated().map { i, person in
                .init(id: person.id, face: .person(UserAvatar.initial(of: person.name)), name: person.name,
                      link: managed ? .line(drawn: i < drawn) : .dotted)
            })
            Text(l.t(managed ? "manage.all.on" : "manage.all.off")).hpText(.title2).foregroundStyle(.glas(.label))
                .padding(.top, 12)
                .accessibilityAddTraits(.isHeader)
            if let line = line(l) { Text(line).hpText(.subhead).foregroundStyle(.glas(.label2)) }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 16)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity)
        .background(.glas(.card), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.manage.all.head")
        .task(id: managed ? people.count : 0) { await draw(managed ? people.count : 0) }
    }

    /// One line after the other, at once with "Reduce Motion".
    private func draw(_ count: Int) async {
        drawn = min(drawn, count)
        guard !reduceMotion, !scene else {
            drawn = count
            return
        }
        while drawn < count {
            do { try await Task.sleep(for: .milliseconds(drawn == 0 ? 300 : 160)) } catch { return }
            drawn += 1
        }
    }

    private func line(_ l: Localizer) -> String? {
        guard managed else { return l.t("manage.all.offText") }
        guard let info = session.management, let changed = info.changed, !info.changedBy.isEmpty else { return nil }
        return l.t("manage.all.changed", ["date": .text(DoorText(l).picture(changed, now: .now)), "name": .text(info.changedBy)])
    }
}

// MARK: - The windows

/// "Für alle übernehmen?": what everybody shares from then on, what stays one's own, and that there is no way back.
private struct ActivateSheet: View {
    /// true: these settings hold now; false: another admin was faster
    let done: (Bool) -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @State private var failed = false

    var body: some View {
        let l = model.localizer
        FittedSheet(title: l.t("globalSettings.confirm.title"), id: "hp.manage.activate", busy: busy) {
            HPListGroup(separatorInset: 60) {
                HPListRow(l.t("manage.all.same"), subtitle: l.t("manage.all.sameList"), icon: "lucide.users", minHeight: 60, bare: true)
                HPListRow(l.t("manage.all.own"), subtitle: l.t("manage.all.ownList"), icon: "lucide.user", minHeight: 60, bare: true)
            }
            NoteBox(text: l.t(failed ? "globalSettings.admin.failed" : "manage.all.warn"), problem: failed).padding(.top, 14)
            WideButton(title: l.t("globalSettings.confirm.ok"), busy: busy) { activate() }
                .padding(.top, 16)
                .accessibilityIdentifier("hp.manage.activate.ok")
        }
    }

    private func activate() {
        guard !busy else { return }
        busy = true
        failed = false
        Task {
            let outcome = await session.activateManagement()
            busy = false
            session.feel(outcome == .activated ? .success : .failure)
            if outcome == .failed {
                failed = true
            } else {
                done(outcome == .activated)
                dismiss()
            }
        }
    }
}

/// A file somebody chose, and what loading it would change.
private struct BackupRequest: Identifiable {
    let id = UUID()
    let name: String
    let saved: Date?
    let change: SettingsBackup.Change
    let differences: [SettingsBackup.Difference]

    /// A made-up older backup of these settings, for the pictures (`-hp-backup sample`): another order, fewer hidden, blue.
    static func sample(_ settings: SettingsState) -> Data? {
        guard let data = try? SettingsBackup.file(settings), var file = try? SettingsBackup.read(data) else { return nil }
        var c = file["customization"]?.object ?? [:]
        c["roomOrder"] = .array(["bedroom", "kitchen", "living_room"].map(JSONValue.string))
        c["hiddenEntities"] = .array((c["hiddenEntities"]?.array ?? []) + ["light.garden", "switch.garden_pump"].map(JSONValue.string))
        c["entityOverrides"] = .object(["light.floor_lamp": .object(["name": .string("Leselampe")])])
        file["customization"] = .object(c)
        file["accentHue"] = .number(211)
        return try? JSONEncoder().encode(JSONValue.object(file))
    }
}

/// "Sicherung laden?": what changes, line by line, before anything does.
private struct BackupSheet: View {
    let request: BackupRequest
    let done: (HomeSession.LoadedBackup, Date) -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @State private var failed = false

    var body: some View {
        let l = model.localizer
        let all = session.managed
        FittedSheet(title: l.t("manage.backup.ask"),
                    subtitle: [request.name, request.saved.map { DoorText(l).date($0, now: .now) }].compactMap { $0 }.joined(separator: " · "),
                    id: "hp.manage.load", busy: busy) {
            HPListGroup(separatorInset: 60) {
                ForEach(request.differences, id: \.kind) { row($0, l) }
            }
            GroupFoot(l.t(all ? "manage.backup.footAll" : "manage.backup.footMine")).padding(.top, 8)
            if failed { NoteBox(text: l.t("manage.backup.failed"), problem: true).padding(.top, 14) }
            WideButton(title: l.t(all ? "manage.backup.loadAll" : "manage.backup.loadMine"), busy: busy) { load() }
                .padding(.top, 16)
                .accessibilityIdentifier("hp.manage.load.ok")
        }
    }

    private func row(_ d: SettingsBackup.Difference, _ l: Localizer) -> some View {
        HPListRow(l.t("manage.diff.\(d.kind.rawValue)"), icon: icon(d.kind), minHeight: 52, bare: true) {
            switch d.detail {
            case .changed: after(l.t(d.kind == .rooms ? "manage.diff.order" : "manage.diff.changed"))
            case .count(let a, let b): change(l.number(Double(a)), l.number(Double(b)), l)
            case .hue(let a, let b): change(color(a, l), color(b, l), l)
            case .text(let a, let b): change(AppBrand.name(a), AppBrand.name(b), l)
            }
        }
    }

    private func change(_ from: String, _ to: String, _ l: Localizer) -> some View {
        Text("\(Text(verbatim: "\(from) → ").foregroundStyle(.glas(.label2)))\(after(to))").hpText(.subhead)
            .multilineTextAlignment(.trailing)
            .accessibilityLabel(l.t("manage.diff.fromTo", ["from": .text(from), "to": .text(to)]))
    }

    private func after(_ text: String) -> Text {
        Text(verbatim: text).font(.subheadline).fontWeight(.semibold).foregroundStyle(.glas(.label))
    }

    private func color(_ hue: Double?, _ l: Localizer) -> String {
        l.t("settings.accent.\(HomeManagement.accent(of: hue) ?? "custom")")
    }

    private func icon(_ kind: SettingsBackup.Kind) -> String {
        switch kind {
        case .rooms: "lucide.layout-grid"
        case .hidden: "lucide.eye-off"
        case .names: "lucide.pencil"
        case .color: "lucide.palette"
        case .homeName: "lucide.type"
        case .symbol: "lucide.shapes"
        case .layout: "lucide.panel-bottom"
        case .rest: "lucide.sliders-horizontal"
        case .favorites: "lucide.star"
        }
    }

    private func load() {
        guard !busy else { return }
        busy = true
        failed = false
        let before = Date.now
        Task {
            let backup = await session.load(request.change)
            busy = false
            session.feel(backup?.complete == true ? .success : .failure)
            if let backup {
                done(backup, before)
                dismiss()
            } else {
                failed = true
            }
        }
    }
}
