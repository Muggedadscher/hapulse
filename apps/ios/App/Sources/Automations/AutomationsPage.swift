import SwiftUI
import HAPulseKit
import HAPulseUI

/// The automations page (web `pages/Automations.tsx` in Glas, rules in `Home/Automations.swift`): the last run, today's
/// runs by hour and four counts, the automations that ran last, then a list per category with a switch in every row; a tap
/// opens the automation's window. More than the web: the runs of the day with what started them, from Home Assistant's
/// logbook. An admin edits the page (`Shell/PageEditing.swift`).
struct AutomationsPage: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var filter = Automations.Filter()
    @State private var size = CGSize.zero
    @State private var showsAll = false
    @State private var editing = false
    @State private var searching = false

    var body: some View {
        let l = model.localizer
        PageScroll {
            content(l).hpAnimation(HPMotion.snappy, value: filter.isEmpty)
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .automationsFeed()
        .searchable(text: $filter.text, isPresented: $searching, placement: .page(sizeClass, typeSize),
                    prompt: l.t("automations.toolbar.searchPlaceholder"))
        .autocorrectionDisabled()
        .toolbar {
            if sizeClass != .compact, !editing {
                // "Bearbeiten" stands to the left: else the filter shares one surface with it and jumps when a filter fills it
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
            }
            if filter.hasChoice {
                // the filled button brings its own surface (see `FilledFilterFace`)
                ToolbarItem(placement: .topBarTrailing) { filterMenu(l) { FilledFilterFace() } }
                    .sharedBackgroundVisibility(.hidden)
            } else if !editing { // every card is shown then, there is nothing to choose
                ToolbarItem(placement: .topBarTrailing) {
                    filterMenu(l) {
                        Label(l.t("automations.toolbar.filterAria"), systemImage: "line.3.horizontal.decrease").foregroundStyle(.glas(.label))
                    }
                }
            }
        }
        .hpArrives(nav.automations.items != nil)
        .remembersPage("automations", complete: nav.automations.items != nil && filter.isEmpty && !editing && !searching)
        .pageEditButton($editing, available: canEdit, scope: "hp.automations")
        // editing shows every card, a search its results: starting the one ends the other
        .onChange(of: editing) { _, now in
            guard now else { return }
            filter = Automations.Filter()
            searching = false
            nav.closeWindows() // on the iPad an automation's window would stay beside the page, its switch in use
        }
        .onChange(of: filter.isEmpty) { _, empty in
            if !empty { editing = false }
        }
        .navigationDestination(isPresented: $showsAll) {
            AutomationActivityPage()
                .pageTitle(l.t("automations.activity.title"), pushed: true)
                .hpPageToolbar()
        }
        .hpRefreshable()
    }

    /// Not before the categories are known: they are the cards whose order is saved.
    private var canEdit: Bool { nav.automations.items != nil && session.registries != nil && session.automationCategoriesRead }

    // MARK: Content

    @ViewBuilder
    private func content(_ l: Localizer) -> some View {
        if let items = nav.automations.items {
            let words = AutomationWords(l, session, day: nav.automations.runs.day)
            let today = Dictionary(grouping: nav.automations.runs.runs ?? [], by: \.id)
            if filter.isEmpty {
                page(items, today, words)
            } else {
                results(Automations.matches(items, filter), today, words)
            }
        } else {
            PagePlaceholder(.automations, columns: maxColumns, wide: fitting(Automations.span(Automations.hero)) > 1)
        }
    }

    /// Columns as on the overview; taller than wide (iPad in portrait, beside an open window) at most two.
    private var maxColumns: Int { size.height > size.width ? 2 : .max }

    /// How many of `span` columns a card gets.
    private func fitting(_ span: Int) -> Int {
        guard !typeSize.isAccessibilitySize else { return 1 }
        return min(span, maxColumns, HomeGrid.columns(size.width - (sizeClass == .compact ? 32 : 40)))
    }

    private func page(_ items: [AutomationItem], _ today: [String: [AutomationRun]], _ words: AutomationWords) -> some View {
        let groups = Automations.groups(items, locale: words.locale)
        let c = session.settings
        let level = !editing && sizeClass == .regular && !typeSize.isAccessibilitySize
        // beside the groups the list grows with them
        let recent = Automations.recent(items, limit: level ? 12 : 5)
        let ids = Automations.sections(groups, order: c.strings("automationSectionOrder"), hidden: c.strings("hiddenAutomationSections"),
                                       mobileHidden: c.strings("mobileHiddenAutomationSections"), compact: sizeClass == .compact, editing: editing)
            // nothing ran yet: no empty card
            .filter { $0 != Automations.activity || !recent.isEmpty }
        let spans = ids.map { Automations.span($0) }
        let byId = Dictionary(uniqueKeysWithValues: groups.map { ($0.id, $0) })
        let flex = ids.map { id -> CardFlex in
            if id == Automations.activity { return .rows(least: min(3, recent.count), most: recent.count, spread: CardFlex.spread) }
            return byId[id].map { .stretch(CardFlex.spread * Double($0.items.count)) } ?? .fixed
        }
        return OverviewGrid(singleColumn: typeSize.isAccessibilitySize, maxColumns: maxColumns, spans: spans, flex: level ? flex : nil) {
            ForEach(ids, id: \.self) { id in
                let group = byId[id]
                // not `acts`: a disabled row is as pale as a hidden card, so rows and switches stop by themselves
                PageEditCard(.automations, id, shown: ids, editing: editing, scope: "hp.automations", name: group.map { words.group($0.category) }) {
                    if id == Automations.hero {
                        AutomationsTafelCard(summary: Automations.summary(items), wide: fitting(Automations.span(id)) > 1)
                    } else if id == Automations.activity {
                        activity(recent, today, words)
                    } else if let group {
                        AutomationGroupView(group: group, today: today, words: words)
                    }
                }
            }
            .reorderable()
        }
        .environment(\.hpLevel, level)
        .pageReorder(.automations, shown: ids, editing: editing, session: session)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.scene.page.automations")
    }

    /// The automations that ran last, each once, with what started it.
    private func activity(_ recent: [AutomationItem], _ today: [String: [AutomationRun]], _ words: AutomationWords) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HPCardHead(words.l.t("automations.activity.title"), link: words.l.t("automations.activity.all")) { showsAll = true }
                .padding(.horizontal, 4)
                .padding(.vertical, -4) // on one line with the groups' heads (36) in the next column
            HPRowsThatFit(least: min(3, recent.count), most: recent.count) { n in
                HPListGroup(separatorInset: 60, surface: .card) {
                    ForEach(recent.prefix(n)) { a in
                        let run = today[a.id]?.first
                        AutomationRunRow(id: a.id, name: a.name, trigger: run?.trigger,
                                         time: run == nil ? words.when(a.lastRun) : a.lastRun.map(words.time) ?? "", namesDay: run == nil, words: words)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.automations.activity")
    }

    @ViewBuilder
    private func results(_ found: [AutomationItem], _ today: [String: [AutomationRun]], _ words: AutomationWords) -> some View {
        if found.isEmpty {
            NoResults(text: words.l.t("automations.emptyFilter"), page: "automations", l: words.l) { filter = Automations.Filter() }
        } else {
            OverviewGrid(singleColumn: typeSize.isAccessibilitySize, maxColumns: maxColumns) {
                ForEach(Automations.groups(found, locale: words.locale)) { AutomationGroupView(group: $0, today: today, words: words) }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hp.automations.results")
        }
    }

    // MARK: Filter

    /// Room and category. With a choice made the button is filled with the accent (as on the devices page).
    private func filterMenu<Face: View>(_ l: Localizer, @ViewBuilder face: () -> Face) -> some View {
        let data = nav.automations
        let words = AutomationWords(l, session, day: nil)
        let groups = Automations.groups(data.items ?? [], locale: words.locale)
        return Menu {
            FilterChoice(title: l.t("devices.toolbar.room"), none: l.t("automations.toolbar.allRooms"), symbol: "door.left.hand.open",
                         options: data.rooms.map { ($0.id, $0.name) }, selection: $filter.room)
            FilterChoice(title: l.t("automations.toolbar.category"), none: l.t("automations.toolbar.allCategories"), symbol: "tag",
                         options: groups.map { ($0.category, words.group($0.category)) }, selection: $filter.category)
        } label: {
            face()
        }
        // in the text's colour like the back button: colour only says that a filter is on
        .tint(GlasStyle.glas(.label))
        .accessibilityLabel(Text(verbatim: l.t("automations.toolbar.filterAria")))
        .accessibilityIdentifier("hp.automations.filter")
    }
}

// MARK: - Tafel

/// The page's head (web `AutomationsTafel`): what ran last, the day's runs by hour, then the four counts.
private struct AutomationsTafelCard: View {
    let summary: Automations.Summary
    /// head and hours side by side, all four counts in one row (iPad)
    let wide: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav

    var body: some View {
        let words = AutomationWords(model.localizer, session, day: nav.automations.runs.day)
        HPCard {
            VStack(alignment: .leading, spacing: 14) {
                if wide {
                    HStack(alignment: .center, spacing: 28) {
                        head(words).frame(maxWidth: 330, alignment: .leading)
                        AutomationDay().frame(maxWidth: .infinity)
                    }
                } else {
                    head(words)
                    AutomationDay()
                }
                figures(words.l)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.automations.tafel")
    }

    private func head(_ words: AutomationWords) -> some View {
        HStack(spacing: 12) {
            HPIcon("lucide.workflow", size: 24, strokeWidth: 1.75)
                .foregroundStyle(.glas(.label2))
                .hpSymbolFrame(48)
                .background(.glas(.fill), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(words.l.t("automations.hero.lastRan")).hpText(.footnote).foregroundStyle(.glas(.label2))
                if let last = summary.last {
                    HPWordText(last.name, style: .title2).foregroundStyle(.glas(.label))
                }
                Text(verbatim: words.when(summary.last?.lastRun)).hpText(.subhead).foregroundStyle(.glas(.label2))
                    .hpCounting(words.when(summary.last?.lastRun))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hp.automations.last")
    }

    private func figures(_ l: Localizer) -> some View {
        let category = l.t("automations.hero.categoryLabel", ["count": .number(Double(summary.categories))])
        let items = [("total", "lucide.workflow", l.t("automations.title"), summary.total),
                     ("active", "lucide.circle-check", l.t("automations.hero.statActive"), summary.active),
                     ("disabled", "lucide.circle-x", l.t("automations.hero.statDisabled"), summary.disabled),
                     ("categories", "lucide.tag", category.prefix(1).uppercased() + category.dropFirst(), summary.categories)]
        // with the accessibility text sizes one per row, else the words are cut off
        let perRow = wide ? 4 : typeSize.isAccessibilitySize ? 1 : 2
        return VStack(spacing: 0) {
            ForEach(Array(stride(from: 0, to: items.count, by: perRow)), id: \.self) { start in
                HStack(spacing: 0) {
                    ForEach(start..<start + perRow, id: \.self) { i in
                        cell(items[i].1, items[i].2, l.number(Double(items[i].3)))
                            .overlay(alignment: .leading) {
                                if i > start { Rectangle().fill(.glas(.sep)).frame(width: 0.5) }
                            }
                            .accessibilityIdentifier("hp.automations.figure.\(items[i].0)")
                    }
                }
                .overlay(alignment: .top) { Rectangle().fill(.glas(.sep)).frame(height: 0.5).padding(.leading, 12) }
            }
        }
        .padding(.leading, -12)
    }

    private func cell(_ icon: String, _ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                HPIcon(icon, size: 14, strokeWidth: 2).accessibilityHidden(true)
                Text(label).lineLimit(1).minimumScaleFactor(0.7)
            }
            .hpText(.footnote, weight: .semibold).foregroundStyle(.glas(.label2))
            Text(verbatim: value).hpText(.title2).monospacedDigit().foregroundStyle(.glas(.label))
                .lineLimit(1).minimumScaleFactor(0.6)
                .hpCounting(value)
        }
        .padding(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 8))
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Today's runs of all automations: their number, a bar per hour; a chosen hour says how often and what ran most.
struct AutomationDay: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var hour: Int?

    var body: some View {
        let words = AutomationWords(model.localizer, session, day: nav.automations.runs.day), l = words.l
        let store = nav.automations.runs, runs = store.runs ?? []
        let hours = AutomationRuns.hours(runs, calendar: words.calendar)
        let blank = store.runs == nil && !store.failed
        let (left, right) = blank ? (l.t("entityDetail.today"), l.t("automations.day.ran", ["count": .number(88)])) // as wide as most
                                  : head(runs, hours, words, failed: store.runs == nil)
        VStack(alignment: .leading, spacing: 8) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                                                      : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
            layout {
                Text(verbatim: left).hpText(.footnote, weight: .semibold).foregroundStyle(.glas(.label2))
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(verbatim: right).hpText(.subhead, weight: .semibold)
                    .foregroundStyle(hour == nil ? AnyShapeStyle(.glas(.label)) : AnyShapeStyle(.accentPart(.accentInk)))
                    .hpCounting(right)
                    // on its own row it may wrap: kept on one line, "419-mal ausgeführt" pushes the page off the screen
                    .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
                    .valueToCome(blank)
            }
            .accessibilityHidden(true)
            HPHourBars(hours, selection: $hour, marks: words.marks.at, end: words.marks.end, label: l.t("automations.day.chartAria"),
                       valueText: blank ? l.t("common.loading") : "\(left), \(right)", blank: blank)
                .accessibilityIdentifier("hp.automations.day")
        }
        // the next day starts without a choice
        .onChange(of: store.day) { hour = nil }
    }

    private func head(_ runs: [AutomationRun], _ hours: [Int], _ words: AutomationWords, failed: Bool) -> (String, String) {
        let l = words.l
        guard let hour else {
            if failed { return (l.t("entityDetail.historyFailed"), "") }
            return (l.t("entityDetail.today"), l.t("automations.day.ran", ["count": .number(Double(runs.count))]))
        }
        let most = AutomationRuns.byHour(runs, calendar: words.calendar).first { $0.hour == hour }?.most
        let name = most.map { nav.automations.item($0.id)?.name ?? $0.id }
        let left = name.map { l.t("automations.day.most", ["hours": .text(words.hours(hour)), "name": .text($0)]) } ?? words.hours(hour)
        return (left, words.times(hours[hour]))
    }
}

// MARK: - Rows

/// A category's name with how many of its automations are on, then its rows.
private struct AutomationGroupView: View {
    let group: Automations.Group
    let today: [String: [AutomationRun]]
    let words: AutomationWords

    var body: some View {
        let l = words.l, active = group.active, total = group.items.count
        let note = active == total ? l.t("automations.category.active", ["count": .number(Double(active))])
            : l.t("automations.category.countAria", ["active": .number(Double(active)), "total": .number(Double(total))])
        VStack(alignment: .leading, spacing: 4) {
            DevicesHead(title: words.group(group.category), note: note)
            HPListGroup(surface: .card) {
                ForEach(group.items) { AutomationRow(item: $0, runs: today[$0.id] ?? [], words: words) }
            }
            // what just ran moves to the top, visibly
            .hpAnimation(HPMotion.snappy, value: group.items.map(\.id))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.automations.section.\(group.id)")
    }
}

/// An automation: name without its group's in front, when it ran last and how often today with a small bar per hour, its
/// switch. The switch acts at once, like the web's; it says on or off, so a second tap before the answer changes nothing.
private struct AutomationRow: View {
    let item: AutomationItem
    let runs: [AutomationRun]
    let words: AutomationWords
    /// The page is being edited.
    @Environment(\.hpCardLinksOff) private var inert
    @Environment(WindowNav.self) private var nav
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let l = words.l
        let selected = !nav.compact && nav.automationWindow == item.id
        let zoomID = "automation.\(item.id)"
        HStack(spacing: 8) {
            Button { if !inert { nav.showAutomation(item.id, from: zoomID) } } label: {
                VStack(alignment: .leading, spacing: 0) {
                    HPWordText(Automations.shortName(item.name, in: item.category), style: .body, lineLimit: 4,
                               smallest: typeSize.isAccessibilitySize ? 0.5 : 0.8)
                        .foregroundStyle(item.state == .on ? .glas(.label) : .glas(.label2))
                    sub(l)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(.plain)
            .hpPointer(.text)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("hp.automations.open.\(item.id)")
            AutomationSwitch(item: item)
                .padding(.trailing, -6) // the track on the row's edge, inside its hit area of 64
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 60)
        .hpFillsRow()
        .background { if selected { Rectangle().fill(.glas(.fill)) } }
        .hpZoomSource(zoomID)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.automations.row.\(item.id)")
    }

    @ViewBuilder
    private func sub(_ l: Localizer) -> some View {
        if item.running {
            Text(l.t("automations.row.running")).hpText(.footnote, weight: .semibold).foregroundStyle(.glas(.greenInk))
        } else if item.state == .unavailable {
            Text(l.t("entityState.unavailable")).hpText(.footnote).foregroundStyle(.glas(.label2))
        } else {
            let when = words.when(item.lastRun)
            let text = runs.count > 1 ? "\(when) · \(words.times(runs.count))" : when
            let line = Text(verbatim: text).hpText(.footnote).foregroundStyle(.glas(.label2)).hpCounting(text)
            if !runs.isEmpty, !typeSize.isAccessibilitySize {
                // the small bars only where the text keeps its one line beside them
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        line
                        HPHourSpark(AutomationRuns.hours(runs, calendar: words.calendar))
                    }
                    line
                }
            } else {
                line
            }
        }
    }
}

/// Turns an automation on or off (`automation.turn_on`/`turn_off`, like the web without a question).
struct AutomationSwitch: View {
    let item: AutomationItem
    /// The page is being edited.
    @Environment(\.hpCardLinksOff) private var inert
    @Environment(HomeSession.self) private var session

    var body: some View {
        Toggle(item.name, isOn: Binding(get: { item.state == .on }, set: { on in
            session.run([item.id], "automation", on ? "turn_on" : "turn_off", feel: .tap)
        }))
        .hpSwitch(showsLabel: false)
        .disabled(item.state == .unavailable || inert)
        .opacity(item.state == .unavailable ? 0.45 : 1)
        .accessibilityIdentifier("hp.automations.switch.\(item.id)")
    }
}

/// A run in a list: the symbol of what started it, the automation, how often and what started it, the time. A tap opens the
/// automation. (What started it is read here: its name comes from the entities, whose states change all the time.)
struct AutomationRunRow: View {
    let id: String
    let name: String
    let trigger: AutomationTrigger?
    var count = 1
    let time: String
    /// `time` names its day too ("Gestern, 23:56").
    var namesDay = false
    let words: AutomationWords
    var place = "activity"
    /// The page is being edited.
    @Environment(\.hpCardLinksOff) private var inert
    @Environment(WindowNav.self) private var nav
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // a time with its day, and every time at the accessibility text sizes, goes first in the second line: beside the
        // name it leaves a long word like "Bewegungsmeldung" too little room in a narrow column
        let below = namesDay || typeSize.isAccessibilitySize
        let zoomID = "\(place).\(id)"
        let sub = [below ? time : nil, count > 1 ? words.times(count) : nil, words.trigger(trigger)].compactMap { $0 }.joined(separator: " · ")
        Button { if !inert { nav.showAutomation(id, from: zoomID) } } label: {
            HPListRow(name, subtitle: sub.isEmpty ? nil : sub, icon: words.icon(trigger), minHeight: 60) {
                if !below {
                    Text(verbatim: time).hpText(.subhead).monospacedDigit().foregroundStyle(.glas(.label2)).fixedSize().hpCounting(time)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hpPointer(.row)
        .hpZoomSource(zoomID)
        .accessibilityIdentifier("hp.automations.run.\(zoomID)")
    }
}

// MARK: - All runs

/// "Alle": the day's bars, then hour by hour each automation once with how often it ran and what started it last.
struct AutomationActivityPage: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav

    var body: some View {
        let words = AutomationWords(model.localizer, session, day: nav.automations.runs.day)
        let hours = AutomationRuns.byHour(nav.automations.runs.runs ?? [], calendar: words.calendar)
        PageScroll(readableWidth: 700) {
            HPCard { AutomationDay() }
            // lazy: a busy day has rows for 24 hours
            LazyVStack(alignment: .leading, spacing: 20) {
                ForEach(hours) { h in
                    VStack(alignment: .leading, spacing: 4) {
                        DevicesHead(title: words.hour(h.hour), note: words.times(h.count))
                        HPListGroup(separatorInset: 60, surface: .card) {
                            ForEach(h.rows) { row in
                                AutomationRunRow(id: row.id, name: nav.automations.item(row.id)?.name ?? row.id, trigger: row.trigger,
                                                 count: row.count, time: words.time(row.last), words: words, place: "hour\(h.hour)")
                            }
                        }
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hp.automations.all")
        }
        .automationsFeed()
        .hpRefreshable()
    }
}
