import SwiftUI
import HAPulseKit
import HAPulseUI

/// One page of a guided setup (sign-in, the code for the account; Jannick, 31.12.2026: for people who are not at home with
/// technology, too). One thing to do per page, in large type, and one orange button that stands at the same place on every
/// page: below it is always room for a second one. On the iPad the page is a column in the middle of the window. With the
/// accessibility text sizes the buttons scroll with the page, they would fill the screen.
struct GuidePage<Mark: View, Content: View, Main: View, Second: View>: View {
    let title: String
    /// identifier of the title: what tells the UI tests which page this is
    let id: String
    var lead: String?
    /// "Schritt 1 von 2"
    var step: String?
    /// the sky of the overview, on the first and the last page
    var sky = false
    @ViewBuilder var mark: () -> Mark
    @ViewBuilder var content: () -> Content
    @ViewBuilder var main: () -> Main
    @ViewBuilder var second: () -> Second
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize

    /// A page with a mark is a greeting: in the middle. The others are read, from the left.
    private var centred: Bool { Mark.self != EmptyView.self }
    private var pinned: Bool { !typeSize.isAccessibilitySize }

    var body: some View {
        ScrollView {
            VStack(alignment: centred ? .center : .leading, spacing: 0) {
                if centred {
                    mark()
                        .padding(.top, 48)
                        .padding(.bottom, 26)
                }
                Text(title).hpText(.largeTitle).foregroundStyle(.glas(.label))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier(id)
                if let lead {
                    GuideText(lead).hpText(.title3, weight: .regular).foregroundStyle(.glas(.label2))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 12)
                }
                content()
                if !pinned { buttons.padding(.top, 32) }
            }
            .multilineTextAlignment(centred ? .center : .leading)
            .frame(maxWidth: .infinity, alignment: centred ? .center : .leading)
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaBar(edge: .bottom, spacing: 0) {
            if pinned { buttons.padding(.horizontal, 24).padding(.bottom, 8) }
        }
        .frame(maxWidth: sizeClass == .regular ? 528 : .infinity, maxHeight: sizeClass == .regular ? 720 : .infinity)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .containerBackground(for: .navigation) {
            if sky { SkyGround(part: DayPart(Date.now)) } else { Rectangle().fill(.glas(.bg)).ignoresSafeArea() }
        }
        .navigationTitle(title)
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            // the title stands large on the page itself
            ToolbarItem(placement: .principal) {
                Text(step ?? "").hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label2))
                    .accessibilityHidden(step == nil)
            }
        }
    }

    private var buttons: some View {
        VStack(spacing: 10) {
            main().frame(maxWidth: .infinity, minHeight: 50)
            second().frame(maxWidth: .infinity, minHeight: 50)
        }
        // An empty place (`Color.clear`) takes every height it is offered: the bar then covered the whole page (31.12.2026).
        .fixedSize(horizontal: false, vertical: true)
    }
}

extension GuidePage where Mark == EmptyView {
    init(title: String, id: String, lead: String? = nil, step: String? = nil, @ViewBuilder content: @escaping () -> Content,
         @ViewBuilder main: @escaping () -> Main, @ViewBuilder second: @escaping () -> Second) {
        self.init(title: title, id: id, lead: lead, step: step, sky: false, mark: { EmptyView() }, content: content, main: main, second: second)
    }
}

extension View {
    /// Once the page has finished sliding in (`onAppear` comes at the start of it). A keyboard that opens during the slide leaves
    /// the button bar behind it (iPhone, 31.12.2026).
    func onPageStands(_ action: @escaping () -> Void) -> some View {
        background(PageStands(action: action).frame(width: 0, height: 0).accessibilityHidden(true))
    }
}

private struct PageStands: UIViewControllerRepresentable {
    let action: () -> Void

    final class Controller: UIViewController {
        var action: () -> Void = {}
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            action()
        }
    }

    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) { controller.action = action }
}

/// A text with **strong** words, as the locales mark them.
struct GuideText: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        if let s = try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            Text(s)
        } else {
            Text(text)
        }
    }
}

/// What to do, one after the other: "1 Tippe auf …", with what it looks like there below it.
struct GuideSteps: View {
    struct Step {
        var text: String
        var sample: AnyView?
        init(_ text: String) { self.text = text }
        init(_ text: String, @ViewBuilder sample: () -> some View) {
            self.text = text
            self.sample = AnyView(sample())
        }
    }

    let steps: [Step]
    init(_ steps: Step...) { self.steps = steps }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach(steps.indices, id: \.self) { i in
                HStack(alignment: .top, spacing: 16) {
                    Text(verbatim: "\(i + 1)").hpText(.headline).foregroundStyle(.glas(.label))
                        .hpSymbolFrame(36)
                        .background(.glas(.card), in: Circle())
                        .padding(.top, -5)
                    VStack(alignment: .leading, spacing: 8) {
                        GuideText(steps[i].text).hpText(.title3, weight: .regular).foregroundStyle(.glas(.label))
                            .fixedSize(horizontal: false, vertical: true)
                        if let sample = steps[i].sample {
                            sample
                                .hpText(.callout)
                                .foregroundStyle(.glas(.label))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(.glas(.fill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .accessibilityHidden(true)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.top, 22)
    }
}

/// A calm sentence below the steps.
struct GuideNote: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        GuideText(text).hpText(.body).foregroundStyle(.glas(.label2))
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The second way on a page, as text in the accent.
struct GuideLink: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).hpText(.body).multilineTextAlignment(.center).foregroundStyle(.accentPart(.accentInk))
                .frame(maxWidth: .infinity, minHeight: 50)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
    }
}

/// The circle at the head of a page: the shield, and the green check that springs in once it is done.
struct GuideMark: View {
    let icon: String
    var done = false
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hpScene) private var scene

    var body: some View {
        let there = shown || reduceMotion || scene
        HPIcon(icon, size: 46, strokeWidth: done ? 2.6 : 1.6)
            .foregroundStyle(.glas(done ? .green : .label2))
            .scaleEffect(!done || there ? 1 : 0.4)
            .frame(width: 104, height: 104)
            .background(.glas(done ? .greenSoft : .card), in: Circle())
            .hpSymbolsFixed()
            .hpAnimation(HPMotion.bouncy, value: there)
            .onAppear { shown = true }
            .accessibilityHidden(true)
    }
}

/// Rows that lead on, on one card.
struct GuideRows: View {
    struct Row {
        var title: String
        var icon: String?
        var id: String
        var action: () -> Void
    }

    let rows: [Row]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { i in
                if i > 0 { HPSeparator(leading: 16) }
                Button(action: rows[i].action) {
                    HPListRow(rows[i].title, icon: rows[i].icon, minHeight: 56, bare: true) {
                        HPIcon("lucide.chevron-right", size: 16, strokeWidth: 2).foregroundStyle(.glas(.label3))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hpPointer(.row)
                .accessibilityIdentifier(rows[i].id)
            }
        }
        .background(.glas(.card), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.top, 20)
    }
}
