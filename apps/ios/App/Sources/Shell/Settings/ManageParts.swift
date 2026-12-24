import HAPulseKit
import HAPulseUI
import SwiftUI

/// The words below a group of the management pages.
struct GroupFoot: View {
    let text: String
    var ink: GlasColor = .label2

    init(_ text: String, ink: GlasColor = .label2) {
        self.text = text
        self.ink = ink
    }

    var body: some View {
        Text(text).hpText(.footnote).foregroundStyle(.glas(ink)).padding(.horizontal, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A group of the management pages: its title with a symbol, its content, the words below.
struct ManageSection<Content: View>: View {
    let title: String
    let icon: String
    let foot: String?
    let content: Content

    init(_ title: String, icon: String, foot: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.foot = foot
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HPCardHead(title, icon: icon).accessibilityAddTraits(.isHeader)
            content
            if let foot { GroupFoot(foot) }
        }
    }
}

extension View {
    /// The surface of a list whose rows bring their own separators (`ManageRow`): `HPListGroup` takes its rows apart, so they
    /// could neither be dragged nor made only when they are seen.
    func manageSurface() -> some View {
        background(.glas(.group), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// A row of the rooms' and devices' lists: symbol, name, a line below it, and what stands at its end. A tap on all but
/// the end opens it.
struct ManageRow<Trailing: View>: View {
    let icon: String
    let title: String
    var note: String?
    /// hidden in HAPulse: still legible, but faded
    var faded = false
    /// the first of its list: no separator above
    var first = false
    var open: (() -> Void)?
    @ViewBuilder let trailing: () -> Trailing
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 4) {
            if let open {
                Button(action: open) { words.contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .hpPointer(.row)
            } else {
                words
            }
            trailing()
        }
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .frame(minHeight: note == nil ? 52 : 60)
        .overlay(alignment: .top) {
            if !first { Rectangle().fill(.glas(.sep)).frame(height: 0.5).padding(.leading, 60).accessibilityHidden(true) }
        }
        .contentShape(Rectangle())
    }

    private var words: some View {
        HStack(spacing: 12) {
            HPIcon(icon, size: 22, strokeWidth: 1.75).foregroundStyle(.glas(.label2)).frame(width: 32, height: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                HPWordText(title, style: .body, lineLimit: 4, smallest: typeSize.isAccessibilitySize ? 0.5 : 0.8)
                    .foregroundStyle(.glas(.label))
                if let note { Text(note).hpText(.footnote).foregroundStyle(.glas(.label2)) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 4)
        }
        .padding(.vertical, 6)
        .opacity(faded ? 0.42 : 1)
        .accessibilityElement(children: .combine)
    }
}

/// A row that does something at once, in the accent's ink ("Sicherung speichern").
struct ActionRow<Trailing: View>: View {
    let title: String
    let icon: String
    var note: String?
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 12) {
            HPIcon(icon, size: 22, strokeWidth: 1.75).frame(width: 32, height: 32).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                HPWordText(title, style: .body, lineLimit: 4)
                if let note { Text(note).hpText(.footnote).foregroundStyle(.glas(.label2)) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            trailing()
        }
        .foregroundStyle(.accentPart(.accentInk))
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(minHeight: note == nil ? 52 : 60)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

extension ActionRow where Trailing == EmptyView {
    init(title: String, icon: String, note: String? = nil) {
        self.init(title: title, icon: icon, note: note) { EmptyView() }
    }
}

/// A box that says what follows, or (red) what went wrong.
struct NoteBox: View {
    let text: String
    var problem = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            HPIcon(problem ? "lucide.circle-alert" : "lucide.info", size: 20, strokeWidth: 2)
                .foregroundStyle(problem ? AnyShapeStyle(.glas(.red)) : AnyShapeStyle(.accentPart(.accentInk)))
                .padding(.top, 1)
                .accessibilityHidden(true)
            Text(text).hpText(.subhead).foregroundStyle(.glas(.label))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 13)
        .background(problem ? AnyShapeStyle(.glas(.redSoft)) : AnyShapeStyle(.accentPart(.accentSoft)),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// The one button of a window, as wide as it: the accent, or quiet grey for the way out.
struct WideButton: View {
    let title: String
    var quiet = false
    var busy = false
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            ZStack {
                Text(title).hpText(.headline).multilineTextAlignment(.center).opacity(busy ? 0 : 1)
                if busy { ProgressView() }
            }
            .foregroundStyle(quiet ? AnyShapeStyle(.glas(.label)) : AnyShapeStyle(.accentPart(.onProminent)))
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(quiet ? AnyShapeStyle(.glas(.fill)) : AnyShapeStyle(.accentPart(.prominent)), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(HPPressButtonStyle())
        .opacity(enabled || busy ? 1 : 0.4)
        .allowsHitTesting(!busy)
    }
}

/// A window as high as what stands in it: × left, the title with a line below it, ✓ right where it has one.
struct FittedSheet<Content: View>: View {
    struct Confirm {
        var label: String
        var enabled = true
        var action: () -> Void
    }

    let title: String
    var subtitle: String?
    let id: String
    /// something is on its way: the window stays
    var busy = false
    /// a swipe down would lose what was typed; × still closes
    var held = false
    var confirm: Confirm?
    @ViewBuilder let content: () -> Content
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var height: CGFloat = 0

    var body: some View {
        let l = model.localizer
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { content() }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 20)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height + $0.contentInsets.top } action: { _, new in
                if new > 0, abs(new - height) > 1 { height = new }
            }
            .navigationTitle(title)
            .navigationSubtitle(subtitle ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .background(.glas(.sheetSolid))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                        .disabled(busy)
                        .tint(.primary)
                        .accessibilityLabel(l.t("common.close"))
                }
                if let confirm {
                    ToolbarItem(placement: .topBarTrailing) {
                        SheetConfirmButton(action: confirm.action)
                            .disabled(!confirm.enabled || busy)
                            .accessibilityLabel(confirm.label)
                            .accessibilityIdentifier("\(id).save")
                    }
                    .sharedBackgroundVisibility(.hidden)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(id)
        }
        .interactiveDismissDisabled(busy || held)
        .hpWindowHeight(height > 0 ? height : 420)
        .hpSheetSurface()
        .hpFeedback() // the sheet covers its window: a refused save shows here
    }
}

/// The filled star of a favourite, in the accent's ink.
struct FavoriteStar: View {
    let size: CGFloat

    var body: some View {
        ZStack {
            IconShape("lucide.star").fill(.accentPart(.accentInk))
            IconShape("lucide.star").stroke(.accentPart(.accentInk), style: StrokeStyle(lineWidth: size / 12, lineJoin: .round))
        }
        .frame(width: size, height: size)
    }
}
