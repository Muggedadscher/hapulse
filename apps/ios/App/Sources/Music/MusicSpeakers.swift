import SwiftUI
import HAPulseKit
import HAPulseUI

/// "Zonen" (web `ZonesCard`): every room with a speaker as a tile: what plays there, and one volume for all that play
/// in it. A tap brings the room's speaker into the head.
struct MusicZones: View {
    let look: MusicLook
    let model: MusicModel
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.hpLevel) private var level

    var body: some View {
        let l = app.localizer
        let zones = look.zones
        VStack(alignment: .leading, spacing: 6) {
            MusicSectionHead(l.t("music.zones.title"), count: l.t("music.zones.count", [
                "active": .number(Double(zones.filter { !$0.playing.isEmpty }.count)), "total": .number(Double(zones.count)),
            ]))
            if zones.isEmpty { MusicNote(text: l.t("music.zones.empty")) } // only in edit mode
            if level, !typeSize.isAccessibilitySize {
                // two in a row, a last one by itself over both; the rows share what the page's grid adds
                HPSpreadRows {
                    ForEach(Array(stride(from: 0, to: zones.count, by: 2)), id: \.self) { i in
                        HStack(spacing: 10) {
                            ForEach(zones[i..<min(i + 2, zones.count)]) { MusicZoneTile(zone: $0, look: look, model: model).hpFillsRow() }
                        }
                        .padding(.top, i == 0 ? 0 : 10)
                    }
                }
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 10) {
                    ForEach(zones) { zone in MusicZoneTile(zone: zone, look: look, model: model) }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.musicPage.zones")
    }
}

private struct MusicZoneTile: View {
    let zone: Music.Zone
    let look: MusicLook
    let model: MusicModel
    @Environment(AppModel.self) private var app
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = app.localizer
        let name = look.rooms.first { $0.id == zone.roomId }?.name ?? zone.roomId
        VStack(alignment: .leading, spacing: 6) {
            Button {
                if let first = zone.speakers.first {
                    session.feel(.tap)
                    model.choose(first, session)
                }
            } label: {
                HStack(spacing: 10) {
                    // a television shows the room, not itself: the tile stands for the room
                    if let first = zone.speakers.first {
                        MusicSpeakerPicture(speaker: first, icon: look.roomIcon(zone.roomId), base: look.base, side: 40)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: name).hpText(.subhead, weight: .semibold).foregroundStyle(.glas(.label))
                            .lineLimit(1).minimumScaleFactor(0.8)
                        Text(verbatim: Music.line(zone, l)).hpText(.footnote).foregroundStyle(.glas(.label2)).lineLimit(2)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(HPPressButtonStyle(pointer: .row))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("hp.music.zone.\(zone.roomId)")
            if !zone.audible.isEmpty {
                let room: [String: I18nArg] = ["room": .text(name)]
                MusicVolumeLine(volume: zone.volume, muted: zone.muted,
                                onMute: zone.mutable.isEmpty ? nil : { model.send(MusicCall.toggleMute(zone), session) },
                                label: l.t("music.zones.roomVolume", room),
                                muteLabel: l.t(zone.muted ? "music.zones.unmuteRoom" : "music.zones.muteRoom", room),
                                id: "hp.music.zone.volume.\(zone.roomId)") {
                    model.send(MusicCall.turn(zone, to: $0), session, feel: false)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hpFillsRow()
        .background(.glas(.card), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

/// "Player" (web `OtherPlayersCard`): every other speaker that answers; a tap brings it into the head. Those that do
/// not answer stand behind one row, not between the others.
struct MusicPlayers: View {
    let look: MusicLook
    let model: MusicModel
    /// The width of a card that is a row of the page: the players stand side by side in it, as many as fit.
    var across: CGFloat?
    let openUnreachable: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = app.localizer
        let players = look.players
        let gone = look.unreachable.count
        VStack(alignment: .leading, spacing: 6) {
            MusicSectionHead(l.t("music.players.title"), count: players.isEmpty ? nil : l.number(Double(players.count), maxDecimals: 0))
            if players.isEmpty, gone == 0 {
                MusicNote(text: l.t("music.players.empty")) // only in edit mode
            } else {
                if let across {
                    let cells = players.map(Optional.some) + (gone > 0 ? [nil] : [])
                    let rows = Music.evenRows(cells.count, most: max(1, Int(across / 300)))
                    HPListGroup(separatorInset: 0, separatorGrows: false) {
                        ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                            HStack(spacing: 0) {
                                ForEach(row, id: \.self) { i in
                                    if i > row.lowerBound { Rectangle().fill(.glas(.sep)).frame(width: 0.5) }
                                    Group {
                                        if let s = cells[i] { player(s) } else { unreachable(gone, l) }
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } else {
                    HPListGroup(separatorInset: 74) {
                        ForEach(players) { player($0) }
                        if gone > 0 { unreachable(gone, l) }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hp.musicPage.players")
    }

    private func player(_ s: Music.Speaker) -> some View {
        MusicSpeakerRow(speaker: s, look: look, model: model) {
            session.feel(.tap)
            model.choose(s, session)
        }
    }

    private func unreachable(_ gone: Int, _ l: Localizer) -> some View {
        Button(action: openUnreachable) {
            HStack(spacing: 14) {
                HPIcon("lucide.unplug", size: 20, strokeWidth: 1.75).foregroundStyle(.glas(.label2)).hpSymbolFrame(width: 44)
                Text(l.t("music.state.unreachable")).hpText(.body).foregroundStyle(.glas(.label))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(verbatim: l.number(Double(gone), maxDecimals: 0)).hpText(.body).foregroundStyle(.glas(.label2))
                HPIcon("lucide.chevron-right", size: 18, strokeWidth: 2).foregroundStyle(.glas(.label3))
            }
            .padding(.leading, 16)
            .padding(.trailing, 14)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(HPPressButtonStyle(pointer: .row))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("hp.musicPage.unreachable")
    }
}

/// The speakers Home Assistant knows but cannot reach, with their rooms.
struct MusicUnreachableSheet: View {
    let look: MusicLook
    let onClose: () -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        let l = app.localizer
        VStack(spacing: 0) {
            HPDetailHeader(title: l.t("music.state.unreachable"), closeLabel: l.t("common.close"), onClose: onClose)
                .accessibilityIdentifier("hp.music.unreachable")
            ScrollView {
                HPListGroup(separatorInset: 60) {
                    ForEach(look.unreachable) { s in
                        HPListRow(s.name, subtitle: look.roomName(s) ?? l.t("music.noRoom"), icon: look.icon(s), minHeight: 56)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .background(.glas(.sheetSolid))
        .presentationDetents([.medium, .large])
        .hpSheetSurface()
    }
}

/// "Wo soll es spielen?" (web `SpeakerGroupMenu` and the queue's transfer menu in one, as Apple's AirPlay window): who
/// plays together, each with its volume, and where the music can move to. While nothing plays it chooses the speaker.
struct MusicPlaceSheet: View {
    let look: MusicLook
    let model: MusicModel
    let onClose: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(HomeSession.self) private var session

    var body: some View {
        let l = app.localizer
        VStack(spacing: 0) {
            HPDetailHeader(title: l.t("music.place.title"), closeLabel: l.t("common.close"), onClose: onClose)
                .accessibilityIdentifier("hp.music.places")
            ScrollView {
                if let head = look.head {
                    let companions = Music.companions(head, look.all).filter { !$0.speaker.hidden || $0.joined }
                    let moves = Self.moves(head, look, companions)
                    VStack(alignment: .leading, spacing: 14) {
                        if !companions.isEmpty { together(head, companions, l) }
                        if !moves.isEmpty { move(head, moves, l) }
                        // with neither, or while nothing plays: which speaker the page is about
                        let others = look.players
                        if moves.isEmpty, !others.isEmpty { choose(others, l) }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
            }
        }
        .background(.glas(.sheetSolid))
        .presentationDetents([.medium, .large])
        .hpSheetSurface()
    }

    /// Where the queue can go: only Music Assistant's own, while it is what plays or pauses, and not to a speaker that
    /// plays along anyway.
    private static func moves(_ head: Music.Speaker, _ look: MusicLook, _ companions: [Music.Companion]) -> [Music.Speaker] {
        guard head.lead.isAssistant, !head.isTV, head.title != nil, head.isPlaying || head.isPaused else { return [] }
        let along = Set(companions.filter(\.joined).map(\.speaker.id))
        return look.shown.filter { $0.assistant?.available == true && !along.contains($0.id) && MusicCall.move(head, to: $0) != nil }
    }

    private func together(_ head: Music.Speaker, _ companions: [Music.Companion], _ l: Localizer) -> some View {
        let joined = companions.filter(\.joined).count
        let leads = Music.leader(head) == head.lead.id
        return VStack(alignment: .leading, spacing: 6) {
            MusicSectionHead(l.t("music.place.together"),
                             count: joined > 0 ? l.t("music.place.count", ["count": .number(Double(joined + 1))]) : nil)
            HPListGroup(separatorInset: 74) {
                row(head, on: true, text: joined == 0 ? Music.line(head, l) : l.t(leads ? "music.place.leads" : "music.place.joined"), l, toggle: nil)
                ForEach(companions) { c in
                    row(c.speaker, on: c.joined, text: c.joined ? l.t("music.place.joined") : Music.line(c.speaker, l), l) {
                        model.send(.toggle(c, with: head), session)
                    }
                }
            }
        }
    }

    private func row(_ s: Music.Speaker, on: Bool, text: String, _ l: Localizer, toggle: (() -> Void)?) -> some View {
        VStack(spacing: 4) {
            Button { toggle?() } label: {
                HStack(spacing: 14) {
                    MusicSpeakerPicture(speaker: s, icon: look.icon(s), base: look.base)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: s.name).hpText(.body, weight: .semibold).foregroundStyle(.glas(.label)).lineLimit(2)
                        Text(verbatim: text).hpText(.footnote).foregroundStyle(.glas(.label2)).lineLimit(2)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    MusicCheck(on: on)
                }
                .frame(minHeight: 46)
                .contentShape(Rectangle())
            }
            .buttonStyle(HPPressButtonStyle(pointer: .row))
            .disabled(toggle == nil)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(on ? .isSelected : [])
            .accessibilityIdentifier("hp.music.place.\(s.id)")
            if on, s.canVolume {
                MusicSpeakerVolume(speaker: s, model: model, id: "hp.music.place.volume.\(s.id)")
                    .padding(.leading, 58)
            }
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 16)
    }

    private func move(_ head: Music.Speaker, _ to: [Music.Speaker], _ l: Localizer) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            MusicSectionHead(l.t("music.place.move"), count: nil)
            HPListGroup(separatorInset: 52) {
                ForEach(to) { s in
                    plainRow(s, trailing: "lucide.arrow-right", id: "hp.music.move.\(s.id)") {
                        onClose()
                        model.move(from: head, to: s, session, l)
                    }
                }
            }
            Text(l.t("music.place.moveHint")).hpText(.footnote).foregroundStyle(.glas(.label2)).padding(.horizontal, 16)
        }
    }

    private func choose(_ others: [Music.Speaker], _ l: Localizer) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            MusicSectionHead(l.t("music.place.choose"), count: nil)
            HPListGroup(separatorInset: 52) {
                ForEach(others) { s in
                    plainRow(s, trailing: "lucide.chevron-right", id: "hp.music.choose.\(s.id)") {
                        session.feel(.tap)
                        onClose()
                        model.choose(s, session)
                    }
                }
            }
        }
    }

    private func plainRow(_ s: Music.Speaker, trailing: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                HPIcon(look.icon(s), size: 20, strokeWidth: 1.75).foregroundStyle(.glas(.label2)).hpSymbolFrame(width: 22)
                Text(verbatim: s.name).hpText(.body).foregroundStyle(.glas(.label)).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HPIcon(trailing, size: 18, strokeWidth: 2).foregroundStyle(.glas(.label2))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(HPPressButtonStyle(pointer: .row))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }
}

/// The round check mark of a choice with several answers.
private struct MusicCheck: View {
    let on: Bool

    var body: some View {
        ZStack {
            Circle().strokeBorder(.glas(.label3), lineWidth: 1.5).opacity(on ? 0 : 1)
            Circle().fill(.accentPart(.accentInk)).opacity(on ? 1 : 0)
            HPIcon("lucide.check", size: 15, strokeWidth: 3).foregroundStyle(.accentPart(.onAccentInk)).opacity(on ? 1 : 0)
        }
        .hpSymbolFrame(26)
        .hpAnimation(HPMotion.snappy, value: on)
        .accessibilityHidden(true)
    }
}
