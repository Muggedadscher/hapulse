import HAPulseKit
import HAPulseUI
import SwiftUI

/// Settings → "Name und Farbe" (admins; web `NamePage` and the accent of `AppearancePage`): what the home is called, its
/// accent colour and its symbol. A choice holds at once, for everybody where the settings are shared; the small window on
/// top shows it.
struct SettingsLookPage: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var name = ""
    /// what the field showed before anybody typed: only a change made here is saved
    @State private var before = ""
    @FocusState private var typing: Bool

    /// The symbols, and nil for none.
    private static let symbols: [String?] = HomeManagement.symbols.map { $0 } + [nil]

    var body: some View {
        let l = model.localizer
        PageScroll(readableWidth: 700) {
            preview(l)
            ManageSection(l.t("manage.device.name"), icon: "lucide.type") { field(l) }
            ManageSection(l.t("settings.appearance.accent.label"), icon: "lucide.palette") { colors(l) }
            ManageSection(l.t("settings.appearance.appIcon.label"), icon: "lucide.shapes", foot: l.t("manage.name.foot")) { symbols(l) }
        }
        .scrollDismissesKeyboard(.interactively)
        .disabled(!session.canEditLayout)
        .onAppear { show(session.settings.appName) }
        .onChange(of: session.settings.appName) { _, now in
            if !typing || name == before { show(now) } // changed on another device
        }
        .onChange(of: typing) { _, now in
            if !now { save() }
        }
        .onDisappear { save() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.settings.page.look")
    }

    // MARK: the preview

    private var typed: String? { HomeManagement.homeName(name) }

    private func preview(_ l: Localizer) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            window
            Text(l.t(session.managed ? "manage.name.preview" : "manage.name.previewMine")).hpText(.subhead).foregroundStyle(.glas(.label))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background(.glas(.card), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    /// HAPulse in small: symbol and name, a chosen and another pill, a card.
    private var window: some View {
        let s = session.settings, shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                if !s.appIconHidden {
                    HPIcon(Self.glyph(AppBrand.iconId(s.appIcon, hidden: false)), size: 17, strokeWidth: 2.4)
                        .hpSymbolsFixed() // part of the small picture
                        .foregroundStyle(.accentPart(.accent))
                        .hpSymbolFade(AppBrand.iconId(s.appIcon, hidden: false))
                }
                Text(AppBrand.name(typed)).font(.system(size: 14, weight: .bold)).foregroundStyle(.glas(.label))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(height: 20)
            HStack(spacing: 5) {
                Capsule().fill(.accentPart(.accent)).frame(width: 44, height: 15)
                Capsule().fill(.glas(.fill)).frame(width: 44, height: 15)
            }
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.glas(.card)).frame(height: 46)
        }
        .padding(.horizontal, 12)
        .frame(width: 150, height: 112)
        .background(.glas(.bg), in: shape)
        .overlay { shape.strokeBorder(.glas(.sep), lineWidth: 0.5) }
        .hpAnimation(HPMotion.smooth, value: s.accentHue)
        .hpAnimation(HPMotion.snappy, value: s.appIconHidden)
        .accessibilityHidden(true)
    }

    // MARK: the name

    private func field(_ l: Localizer) -> some View {
        HPListGroup {
            HStack(spacing: 0) {
                TextField(l.t("manage.device.name"), text: $name, prompt: Text(verbatim: "HAPulse"))
                    .hpText(.body)
                    .foregroundStyle(.glas(.label))
                    .submitLabel(.done)
                    .focused($typing)
                    .onChange(of: name) { _, now in
                        if now.utf16.count > HomeManagement.nameLimit {
                            var cut = now
                            while cut.utf16.count > HomeManagement.nameLimit { cut.removeLast() }
                            name = cut
                        }
                    }
                    .padding(.vertical, 8)
                    .accessibilityIdentifier("hp.manage.look.name")
                if !name.isEmpty {
                    ClearButton(label: l.t("manage.device.clear")) {
                        name = ""
                        typing = true
                    }
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, name.isEmpty ? 16 : 4)
            .frame(minHeight: 52)
        }
    }

    private func show(_ stored: String?) {
        name = stored ?? ""
        before = name
    }

    private func save() {
        guard name != before else { return }
        // the web stores what is typed, also "" and a blank at the end: the same name is no change
        guard typed != HomeManagement.homeName(session.settings.appName ?? ""), session.canEditLayout else {
            return show(session.settings.appName)
        }
        let done = session.setAppName(name)
        session.feel(done ? .success : .failure)
        if done { before = name }
    }

    // MARK: the colour

    private func colors(_ l: Localizer) -> some View {
        let hue = session.settings.accentHue
        var all: [(id: String, hue: Double?)] = HomeManagement.accents
        // one of their own from the web's former slider
        if HomeManagement.accent(of: hue) == nil { all.append((id: "custom", hue: hue)) }
        return HStack(spacing: 0) {
            ForEach(all, id: \.id) { color in
                let on = color.hue == hue
                Button {
                    guard !on else { return }
                    session.feel(session.setAccent(color.hue) ? .tick : .failure)
                } label: {
                    Circle().fill(.accentPart(.accent))
                        .environment(\.glasAccentHue, color.hue)
                        .frame(width: 30, height: 30)
                        .background {
                            Circle().strokeBorder(.glas(.label), lineWidth: 2).frame(width: 40, height: 40)
                                .scaleEffect(on ? 1 : 0.75)
                                .opacity(on ? 1 : 0)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(HPPressButtonStyle(pointer: .circle))
                .accessibilityLabel(l.t("settings.accent.\(color.id)"))
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("hp.manage.look.color.\(color.id)")
            }
        }
        .hpAnimation(HPMotion.snappy, value: hue)
        .padding(.horizontal, 8)
        .padding(.vertical, 9)
        .background(.glas(.card), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(l.t("settings.appearance.accent.label"))
    }

    // MARK: the symbol

    private static func glyph(_ id: String) -> String { AppBrand.lucide(id) ?? "lucide.activity" }

    private func symbols(_ l: Localizer) -> some View {
        let s = session.settings
        let chosen: String? = s.appIconHidden ? nil : AppBrand.iconId(s.appIcon, hidden: false)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 5), spacing: 14) {
            ForEach(Self.symbols, id: \.self) { symbol in
                let on = symbol == chosen
                Button {
                    guard !on else { return }
                    session.feel(session.setAppSymbol(symbol) ? .tick : .failure)
                } label: {
                    HPIcon(symbol.map(Self.glyph) ?? "lucide.eye-off", size: 22, strokeWidth: 2)
                        .foregroundStyle(on ? AnyShapeStyle(.accentPart(.onProminent)) : AnyShapeStyle(.glas(.label2)))
                        .hpSymbolFrame(46)
                        .background(on ? AnyShapeStyle(.accentPart(.prominent)) : AnyShapeStyle(.glas(.fill)), in: Circle())
                        .scaleEffect(on ? 1.06 : 1)
                }
                .buttonStyle(HPPressButtonStyle(pointer: .circle))
                .accessibilityLabel(l.t("settings.appearance.appIcon.\(symbol ?? "none")"))
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("hp.manage.look.symbol.\(symbol ?? "none")")
            }
        }
        .hpAnimation(HPMotion.bouncy, value: chosen)
        .padding(.horizontal, 8)
        .padding(.vertical, 16)
        .background(.glas(.card), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(l.t("settings.appearance.appIcon.label"))
    }
}
