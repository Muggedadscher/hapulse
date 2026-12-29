import SwiftUI
import HAPulseKit
import HAPulseUI

/// The weather under the home's name (web `WeatherLine`): sky, temperature, condition and the next change ("Regen ab
/// 21 Uhr"); a tap opens the weather window. Nothing without a weather entity.
struct WeatherLine: View {
    let now: Date
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(\.dynamicTypeSize) private var typeSize

    private struct Source: Equatable {
        var id: String?
        var connected: Bool
    }

    private var source: Source {
        let connected = if case .connected = session.status { true } else { false }
        return Source(id: session.weatherEntity?.entityId, connected: connected)
    }

    var body: some View {
        let l = model.localizer
        Group {
            if let e = session.weatherEntity {
                let text = WeatherText(l, session.stateTranslations)
                let temperature = text.temperature(e)
                // not "Sunny" for a moment before Home Assistant's words are in
                let condition = session.stateWordsAsked ? text.condition(e.state) : nil
                let next = text.next(e, nav.forecast.hourly, now: now)
                Button { nav.show(.weather, from: "weather") } label: {
                    HStack(spacing: 7) {
                        HPIcon("lucide." + Weather.icon(e.state), size: 20, strokeWidth: 1.75)
                            .foregroundStyle(.glas(.label2))
                            .hpSymbolFade(Weather.icon(e.state))
                        words(temperature, [condition, next].compactMap { $0 })
                            .hpText(.body).foregroundStyle(.glas(.label2))
                            .lineLimit(typeSize.isAccessibilitySize ? 3 : 1).minimumScaleFactor(0.85)
                            .multilineTextAlignment(.leading)
                        HPIcon("lucide.chevron-right", size: 16, strokeWidth: 2.25).foregroundStyle(.glas(.label3))
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .hpPointer(.text)
                .hpWindowSource("weather")
                .accessibilityLabel(l.t("nav.weatherGlance.ariaLabel", [
                    "condition": .text(condition ?? ""), "tempPart": .text(([temperature, next].compactMap { $0 }).map { ", " + $0 }.joined()),
                ]))
                .accessibilityIdentifier("hp.weather.line")
            }
        }
        // as long as the overview stands there, also under its window
        .task(id: source) {
            guard source.connected, let id = source.id else { return }
            await nav.forecast.follow(session, id)
        }
    }

    private func words(_ temperature: String?, _ rest: [String]) -> Text {
        let rest = rest.joined(separator: " · ")
        guard let temperature else { return Text(verbatim: rest) }
        return Text("\(Text(verbatim: temperature).fontWeight(.semibold).foregroundStyle(.glas(.label))) · \(rest)")
    }
}

/// The weather window (web `WeatherModal` in Glas): now with a sentence about what comes, the next 24 hours as a curve,
/// the days as bars in one span, the sun's way and what else the source measures. An admin chooses the source in "⋯".
struct WeatherWindow: View {
    let onClose: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(HomeSession.self) private var session
    @Environment(WindowNav.self) private var nav
    @Environment(\.hpWideWindow) private var wide
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let l = model.localizer
        let e = session.weatherEntity
        let home = HomeName.title(entities: session.entities.domain("zone"), appName: session.settings.appName)
        VStack(spacing: 0) {
            HPDetailHeader(title: l.t("home.chipmodals.weather.title"), subtitle: home, closeLabel: l.t("common.close"), onClose: onClose) {
                if session.canEditLayout, session.weatherSources.count > 1 { sourceMenu(e, l) }
            }
            .accessibilityIdentifier("hp.scene.weather")
            ScrollView {
                Group {
                    if let e {
                        TimelineView(.everyMinute) { context in content(e, now: max(context.date, Date.now), l) }
                    } else {
                        ChipWindowEmpty(icon: "lucide.cloud-sun", title: l.t("home.chipmodals.weather.emptyTitle"),
                                        text: l.t("home.chipmodals.weather.emptyDescription"))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .background(.glas(.sheetSolid))
        .presentationDetents([.large])
        .presentationSizing(.page)
        .presentationDragIndicator(wide ? .automatic : .visible)
        .hpSheetSurface()
    }

    /// The home's weather sources, the one in use with a check mark; choosing one sets it for everybody.
    private func sourceMenu(_ current: HAEntity?, _ l: Localizer) -> some View {
        Menu {
            Picker(l.t("glas.weather.sourceTitle"), selection: Binding(get: { current?.entityId ?? "" }, set: { id in
                if id != current?.entityId, session.setWeatherSource(id) { session.feel(.tick) }
            })) {
                ForEach(session.weatherSources, id: \.entityId) { Text(verbatim: session.name(of: $0)).tag($0.entityId) }
            }
            .pickerStyle(.inline)
        } label: {
            HPHeadSymbol("lucide.ellipsis")
        }
        .buttonStyle(.plain)
        .tint(GlasStyle.glas(.label))
        .hpPointer(.circle)
        .accessibilityLabel(l.t("nav.more"))
        .accessibilityIdentifier("hp.weather.more")
    }

    private func content(_ e: HAEntity, now: Date, _ l: Localizer) -> some View {
        let text = WeatherText(l, session.stateTranslations)
        let hourly = Weather.hours(nav.forecast.hourly, from: now)
        let days = Weather.days(nav.forecast.daily, from: now, calendar: .current)
        let sun = Weather.Sun(session.entities["sun.sun"], now: now, calendar: .current)
        return VStack(spacing: 10) {
            WeatherNow(entity: e, text: text, today: days.first { Calendar.current.isDate($0.date, inSameDayAs: now) },
                       sentence: text.sentence(e, nav.forecast.hourly, nav.forecast.daily, now: now))
            if hourly.count > 1 { hours(hourly, e, text, now: now, l) }
            if !days.isEmpty { WeatherDays(days: days, entity: e, text: text, now: now) }
            if let sun { WeatherSun(sun: sun, text: text, now: now) }
            tiles(text.tiles(e), l)
            Text(l.t("glas.weather.source", ["name": .text(session.name(of: e)),
                                             "time": .text(text.clock(e.lastUpdated))]))
                .hpText(.footnote).foregroundStyle(.glas(.label2))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
                .padding(.top, 2)
                .accessibilityIdentifier("hp.weather.source")
        }
    }

    private func hours(_ list: [Weather.Entry], _ e: HAEntity, _ text: WeatherText, now: Date, _ l: Localizer) -> some View {
        WeatherCard(icon: "lucide.clock", title: l.t("glas.weather.hourly"), inset: 0) {
            HPWeatherHours(list.map { h in
                let running = h.date <= now
                let time = running ? l.t("glas.weather.now") : text.hour(h.date)
                let amount = text.amount(h.precipitation, e)
                let degrees = text.degrees(h.temperature)
                return HPWeatherHour(id: h.date, time: running ? time : text.shortHour(h.date), icon: "lucide." + Weather.icon(h.condition),
                                     amount: amount, temperature: h.temperature, text: degrees,
                                     spoken: [time, h.condition.map(text.condition), degrees, amount].compactMap { $0 }.joined(separator: ", "))
            })
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.weather.hours")
    }

    private func tiles(_ tiles: [WeatherText.Tile], _ l: Localizer) -> some View {
        let columns = typeSize.isAccessibilitySize ? 1 : wide ? 4 : 2
        return Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            ForEach(Array(stride(from: 0, to: tiles.count, by: columns)), id: \.self) { start in
                GridRow {
                    ForEach(tiles[start..<min(start + columns, tiles.count)]) { WeatherTile(tile: $0) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.weather.tiles")
    }
}

/// A card of the weather window: its label small on top, then the content up to `inset` from the edges.
private struct WeatherCard<Content: View>: View {
    let icon: String
    let title: String
    var note: String?
    var inset: CGFloat = 16
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                HPIcon(icon, size: 14, strokeWidth: 2)
                Text(verbatim: title).hpText(.footnote, weight: .semibold)
                Spacer(minLength: 8)
                if let note { Text(verbatim: note).hpText(.footnote) }
            }
            .foregroundStyle(.glas(.label2))
            .padding(.horizontal, 16)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            content.padding(.horizontal, inset)
        }
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.glas(.group), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

/// Now, large: temperature, condition, today's span, and what comes.
private struct WeatherNow: View {
    let entity: HAEntity
    let text: WeatherText
    let today: Weather.Entry?
    let sentence: String?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            if let v = entity.attributes["temperature"]?.number {
                let degrees = text.degrees(v)
                Text(verbatim: degrees).hpText(.weatherHero).foregroundStyle(.glas(.label)).hpCounting(degrees)
            }
            Text(verbatim: text.condition(entity.state)).hpText(.title3).foregroundStyle(.glas(.label))
            if let highLow = text.highLow(today) {
                Text(verbatim: highLow).hpText(.subhead).foregroundStyle(.glas(.label2)).padding(.top, 2)
            }
            if let sentence {
                Text(verbatim: sentence).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label)).padding(.top, 12)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EdgeInsets(top: 18, leading: 18, bottom: 16, trailing: 18))
        .background(alignment: .topTrailing) {
            HPIcon("lucide." + Weather.icon(entity.state), size: 104, strokeWidth: 1.1)
                .foregroundStyle(.glas(.label2)).opacity(0.55)
                .padding(14)
                .accessibilityHidden(true)
        }
        .background {
            shape.fill(.glas(.card))
            shape.fill(.glas(.blueSoft)).mask { LinearGradient(colors: [.black, .black.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing) }
        }
        .clipShape(shape)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hp.weather.now")
    }
}

/// The days, each with its low and high as a bar in the span of all of them; today's has a mark for now.
private struct WeatherDays: View {
    let days: [Weather.Entry]
    let entity: HAEntity
    let text: WeatherText
    let now: Date
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var dayWidth: CGFloat = 52
    @ScaledMetric(relativeTo: .body) private var degreesWidth: CGFloat = 30
    @ScaledMetric(relativeTo: .footnote) private var amountWidth: CGFloat = 50

    var body: some View {
        let l = model.localizer
        let bars = Weather.bars(days, current: entity.attributes["temperature"]?.number)
        WeatherCard(icon: "lucide.calendar-days", title: l.t("glas.weather.days", ["count": .number(Double(days.count))])) {
            VStack(spacing: 0) {
                ForEach(Array(days.enumerated()), id: \.element.date) { i, d in
                    if i > 0 { Rectangle().fill(.glas(.sep)).frame(height: 0.5) }
                    row(d, bars[i], delay: Double(i) * 0.04)
                }
            }
            .padding(.bottom, -10) // the rows bring their own room
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.weather.days")
    }

    private func row(_ d: Weather.Entry, _ bar: Weather.Bar?, delay: Double) -> some View {
        let today = Calendar.current.isDate(d.date, inSameDayAs: now)
        let amount = text.amount(d.precipitation, entity)
        // more than a few drops
        let wet = (d.precipitation ?? 0) > 1
        let large = typeSize.isAccessibilitySize
        let spoken = [text.day(d.date, now: now), d.condition.map(text.condition), amount, text.highLow(d) ?? text.degrees(d.temperature)]
        return HStack(spacing: 10) {
            Text(verbatim: text.day(d.date, now: now)).hpText(.body, weight: today ? .semibold : nil).foregroundStyle(.glas(.label))
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(width: large ? nil : dayWidth, alignment: .leading)
            HPIcon("lucide." + Weather.icon(d.condition), size: 21, strokeWidth: 1.75)
                .foregroundStyle(.glas(wet ? .blueInk : .label2)).hpSymbolFrame(width: 24)
            if large {
                Spacer(minLength: 4)
            } else {
                Text(verbatim: amount ?? "").hpText(.caption1, weight: .semibold).foregroundStyle(.glas(.blueInk))
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .frame(width: amountWidth, alignment: .leading)
            }
            Text(verbatim: d.low.map(text.degrees) ?? "").hpText(.body).foregroundStyle(.glas(.label2)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(width: large ? nil : degreesWidth, alignment: .trailing)
            if !large {
                Group {
                    if let bar { HPTemperatureBar(from: bar.from, to: bar.to, now: bar.now, delay: delay) } else { Color.clear.frame(height: 6) }
                }
                .frame(maxWidth: .infinity)
            }
            Text(verbatim: text.degrees(d.temperature)).hpText(.body, weight: .semibold).foregroundStyle(.glas(.label)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(width: large ? nil : degreesWidth, alignment: .trailing)
        }
        .frame(minHeight: 46)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken.compactMap { $0 }.joined(separator: ", "))
    }
}

/// The sun's way today, with the daylight that is left.
private struct WeatherSun: View {
    let sun: Weather.Sun
    let text: WeatherText
    let now: Date
    @Environment(AppModel.self) private var model

    var body: some View {
        let l = model.localizer
        let start = Calendar.current.startOfDay(for: now)
        let day = (Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)).timeIntervalSince(start)
        func share(_ d: Date) -> Double { d.timeIntervalSince(start) / day }
        return WeatherCard(icon: "lucide.sunset", title: l.t("glas.weather.sun"), note: text.daylight(sun, now: now)) {
            VStack(spacing: 6) {
                HPSunArc(rise: share(sun.rise), set: share(sun.set), now: share(now)).accessibilityHidden(true)
                HStack {
                    time("lucide.sunrise", sun.rise, l.t("glas.weather.sunrise"), leading: true)
                    Spacer(minLength: 12)
                    time("lucide.sunset", sun.set, l.t("glas.weather.sunset"), leading: false)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.weather.sun")
    }

    private func time(_ icon: String, _ d: Date, _ name: String, leading: Bool) -> some View {
        let symbol = HPIcon(icon, size: 16, strokeWidth: 1.75).foregroundStyle(.glas(.label2))
        return HStack(spacing: 6) {
            if leading { symbol }
            Text(verbatim: text.clock(d)).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label)).monospacedDigit()
            if !leading { symbol }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(text.clock(d))")
    }
}

/// One figure of the source: its name, the value, and for wind and UV index a picture.
private struct WeatherTile: View {
    let tile: WeatherText.Tile
    @Environment(AppModel.self) private var model

    var body: some View {
        let l = model.localizer
        let wind = tile.kind == .wind
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                HPIcon(tile.icon, size: 14, strokeWidth: 2)
                Text(verbatim: tile.title).hpText(.footnote, weight: .semibold).lineLimit(2)
            }
            .foregroundStyle(.glas(.label2))
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    value(wind)
                    if wind, let unit = tile.unit { Text(verbatim: unit).hpText(.footnote).foregroundStyle(.glas(.label2)) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if wind, let bearing = tile.number {
                    HPCompass(bearing: bearing, letters: ["n", "e", "s", "w"].map { l.t("glas.weather.compass.\($0)") })
                        .accessibilityHidden(true)
                }
            }
            .padding(.top, 8)
            Spacer(minLength: 6)
            if tile.kind == .uvIndex, let index = tile.number { HPUVScale(index).accessibilityHidden(true).padding(.bottom, 8) }
            if let note = tile.note { Text(verbatim: note).hpText(.footnote).foregroundStyle(.glas(.label2)) }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, minHeight: 128, maxHeight: .infinity, alignment: .topLeading)
        .background(.glas(.group), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func value(_ wind: Bool) -> some View {
        let number = Text(verbatim: tile.value).font(.hp(.title1)).fontWeight(.semibold).foregroundStyle(.glas(.label))
        let whole = if !wind, let unit = tile.unit {
            Text("\(number) \(Text(verbatim: unit).font(.hp(.subhead)).fontWeight(.semibold).foregroundStyle(.glas(.label2)))")
        } else {
            number
        }
        return whole.lineLimit(1).minimumScaleFactor(0.6)
    }
}
