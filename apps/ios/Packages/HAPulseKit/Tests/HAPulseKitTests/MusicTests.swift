import Foundation
import Testing
@testable import HAPulseKit

/// Music Assistant's answers against the web's parsers (`Fixtures/music.json`), the speakers against the home they were
/// made for: Sonos speakers that Home Assistant knows twice.
@Suite struct MusicTests {
    let g: JSONValue
    init() throws { g = try Golden.load("music", as: JSONValue.self) }

    // MARK: as the web

    /// The app also names the artists in the library, the web only in the search.
    private func check(_ items: [MusicAssistant.Item], _ want: JSONValue?, artists: Bool, _ at: String) {
        let web = want?.array ?? []
        #expect(items.count == web.count, "\(at)")
        for (a, b) in zip(items, web) {
            #expect(a.type == b["media_type"]?.string, "\(at)")
            #expect(a.uri == b["uri"]?.string, "\(at)")
            #expect(a.name == b["name"]?.string, "\(at)")
            #expect(a.image == b["image"]?.string, "\(at)")
            #expect(a.favorite == b["favorite"]?.bool, "\(at)")
            #expect(a.version == b["version"]?.string, "\(at)")
            if artists { #expect(a.subtitle == b["subtitle"]?.string, "\(at)") }
        }
    }

    @Test func libraryPagesAsTheWeb() throws {
        let cases = try #require(g["pages"]?.array)
        #expect(cases.count == 40)
        for (i, c) in cases.enumerated() {
            let kind = try #require(c["type"]?.string.flatMap(MusicAssistant.Kind.init))
            let page = MusicAssistant.page(c["input"], kind)
            check(page.items, c["out"]?["items"], artists: false, "page \(i)")
            #expect(Double(page.limit) == c["out"]?["limit"]?.number, "page \(i)")
            #expect(Double(page.offset) == c["out"]?["offset"]?.number, "page \(i)")
            #expect(page.type == c["out"]?["media_type"]?.string, "page \(i)")
        }
        let named = MusicAssistant.page(cases[5]["input"], .album).items.compactMap(\.subtitle)
        #expect(named == ["Drake, Yebba"])
    }

    @Test func searchAsTheWeb() throws {
        let cases = try #require(g["searches"]?.array)
        #expect(cases.count == 25)
        for (i, c) in cases.enumerated() {
            let kind = try #require(c["type"]?.string.flatMap(MusicAssistant.Kind.init))
            check(MusicAssistant.search(c["input"], kind), c["out"], artists: true, "search \(i)")
        }
    }

    @Test func queueAsTheWeb() throws {
        func same(_ a: MusicAssistant.QueueItem?, _ b: JSONValue?, _ at: String) {
            #expect((a == nil) == (b == nil || b == .null), "\(at)")
            #expect(a?.name == b?["name"]?.string, "\(at)")
            #expect(a?.artist == b?["artist"]?.string, "\(at)")
            #expect(a?.image == b?["image"]?.string, "\(at)")
        }
        for (i, c) in try #require(g["queues"]?.array).enumerated() {
            let q = MusicAssistant.queue(c["input"], "media_player.x"), out = c["out"]
            #expect((q == nil) == (out == nil || out == .null), "queue \(i)")
            guard let q, let out else { continue }
            #expect(q.queueId == out["queueId"]?.string, "queue \(i)")
            #expect(Double(q.count) == out["items"]?.number, "queue \(i)")
            #expect(q.shuffle == out["shuffle"]?.bool, "queue \(i)")
            #expect(q.repeats.rawValue == out["repeat"]?.string, "queue \(i)")
            #expect(q.position.map(Double.init) == out["position"]?.number, "queue \(i)")
            same(q.current, out["current"], "queue \(i)")
            same(q.next, out["next"], "queue \(i)")
            #expect(q.items == nil)
        }
    }

    @Test func foundAsTheWeb() throws {
        for (i, c) in try #require(g["found"]?.array).enumerated() {
            let info = MusicAssistant.find(Registries(areas: .array([]), devices: .array([]), entities: c["entities"] ?? .null))
            #expect(info?.configEntryId == c["out"]?["configEntryId"]?.string, "home \(i)")
            #expect(info?.playerIds ?? [] == (c["out"]?["playerIds"]?.array ?? []).compactMap(\.string), "home \(i)")
        }
    }

    /// The titles of a queue, as Home Assistant 2026.12 gives them with `limit`.
    @Test func queueWithTitles() {
        let answer: JSONValue = ["media_player.x": ["queue_id": "q", "items": 2, "current_index": 0, "queue_items": [
            ["queue_item_id": "a", "name": "Papi's Home", "duration": 178, "media_item": ["name": "Papi's Home", "artists": [["name": "Drake"]]]],
            ["queue_item_id": "b", "name": "Radio", "duration": .null, "media_item": .null],
        ]]]
        let q = MusicAssistant.queue(answer, "media_player.x")
        #expect(q?.items == [
            .init(queueItemId: "a", name: "Papi's Home", artist: "Drake", image: nil, seconds: 178),
            .init(queueItemId: "b", name: "Radio", artist: nil, image: nil, seconds: nil),
        ])
    }

    // MARK: speakers

    static let sonos = 4 | 8 | 16 | 32 | 2 | 2048 | 32768 | 262_144 | 524_288

    static func player(_ id: String, _ state: String, _ attrs: JSONObject = [:], features: Int = sonos) -> HAEntity {
        var a = attrs
        a["supported_features"] = .number(Double(features))
        a["friendly_name"] = a["friendly_name"] ?? .string(id)
        return HAEntity(entityId: "media_player." + id, state: state, attributes: a, context: [:], lastChangedMs: 0, lastUpdatedMs: 0)
    }

    /// `ma`: also through Music Assistant; the two carry the same unique id.
    static func registries(_ list: [(id: String, platform: String, unique: String?)]) -> Registries {
        Registries(areas: .array([]), devices: .array([]), entities: .array(list.map { e in
            .object(["entity_id": .string("media_player." + e.id), "platform": .string(e.platform),
                     "unique_id": e.unique.map(JSONValue.string) ?? .null, "config_entry_id": "E"])
        }))
    }

    static func room(_ id: String, _ players: [String]) -> Room {
        let ids = players.map { "media_player." + $0 }
        return Room(id: id, name: id, icon: nil, picture: nil, entityIds: ids, domains: ["media_player": ids], domainOrder: ["media_player"])
    }

    static func build(_ players: [HAEntity], _ list: [(id: String, platform: String, unique: String?)], rooms: [Room] = [], hidden: Set<String> = []) -> [Music.Speaker] {
        Music.speakers(Dictionary(uniqueKeysWithValues: players.map { ($0.entityId, $0) }), registries(list), rooms: rooms,
                       hidden: Set(hidden.map { "media_player." + $0 }))
    }

    static let twice: [(id: String, platform: String, unique: String?)] = [
        ("kuche", "music_assistant", "R1"), ("sonos_kueche", "sonos", "R1"), ("bad", "music_assistant", "R2"), ("sonos_bad", "sonos", "R2"),
        ("bad_2", "music_assistant", "up1"), ("tv", "cast", "R9"), ("plex", "plex", nil), ("plex_2", "plex", ""),
    ]

    static func kitchen(ma: String, sonos: String, _ maAttrs: JSONObject = [:], _ sonosAttrs: JSONObject = [:], hidden: Set<String> = []) -> Music.Speaker {
        build([player("kuche", ma, maAttrs), player("sonos_kueche", sonos, sonosAttrs)], twice, hidden: hidden)[0]
    }

    @Test func aSpeakerKnownTwiceIsOne() {
        let all = Self.build(["kuche", "sonos_kueche", "bad", "sonos_bad", "bad_2", "tv", "plex", "plex_2"].map { Self.player($0, "idle") }, Self.twice)
        #expect(all.map { $0.members.map(\.id) } == [
            ["media_player.bad", "media_player.sonos_bad"], ["media_player.bad_2"], ["media_player.kuche", "media_player.sonos_kueche"],
            ["media_player.plex"], ["media_player.plex_2"], ["media_player.tv"],
        ])
        // the same id at two other integrations says nothing: only Music Assistant takes ids over
        let other = Self.build([Self.player("a", "idle"), Self.player("b", "idle")], [("a", "cast", "1"), ("b", "plex", "1")])
        #expect(other.count == 2)
        // without registries every player stands for itself
        #expect(Music.speakers(["media_player.a": Self.player("a", "idle")], nil, rooms: [], hidden: []).count == 1)
    }

    @Test func theEntityThatPlaysLeads() {
        #expect(Self.kitchen(ma: "playing", sonos: "playing").lead.id == "media_player.kuche")
        #expect(Self.kitchen(ma: "idle", sonos: "playing").lead.id == "media_player.sonos_kueche")
        #expect(Self.kitchen(ma: "paused", sonos: "idle").lead.id == "media_player.kuche")
        #expect(Self.kitchen(ma: "unavailable", sonos: "idle").lead.id == "media_player.sonos_kueche")
        #expect(!Self.kitchen(ma: "unavailable", sonos: "unavailable").available)
        // name and id stay whoever leads
        let s = Self.kitchen(ma: "idle", sonos: "playing", ["friendly_name": "Küche"], ["friendly_name": "Sonos Küche"])
        #expect((s.id, s.name) == ("media_player.kuche", "Küche"))
    }

    @Test func hiddenEntities() {
        let one = Self.kitchen(ma: "playing", sonos: "playing", ["friendly_name": "Küche"], ["friendly_name": "Sonos Küche"], hidden: ["kuche"])
        #expect(!one.hidden)
        #expect(one.lead.id == "media_player.sonos_kueche")
        #expect(one.name == "Sonos Küche")
        #expect(one.assistant?.id == "media_player.kuche") // the library still plays there
        #expect(Self.kitchen(ma: "playing", sonos: "playing", hidden: ["kuche", "sonos_kueche"]).hidden)
    }

    @Test func sourcesOfBoth() {
        let s = Self.kitchen(ma: "playing", sonos: "playing", ["source_list": ["Music Assistant Queue", "TV"], "source": "Music Assistant Queue"],
                             ["source_list": ["TV", "Weihnachten"]])
        #expect(s.sources == [
            .init(name: "TV", entityId: "media_player.sonos_kueche"), .init(name: "Weihnachten", entityId: "media_player.sonos_kueche"),
            .init(name: "Music Assistant Queue", entityId: "media_player.kuche"),
        ])
        #expect(s.offersSource)
        let queueOnly = Self.kitchen(ma: "playing", sonos: "unavailable", ["source_list": ["Music Assistant Queue"], "source": "Music Assistant Queue"],
                                     ["source_list": ["TV"]])
        #expect(!queueOnly.offersSource)
        let unable = Self.build([Self.player("tv", "playing", ["source_list": ["HDMI"]], features: 4)], Self.twice)[0]
        #expect(!unable.offersSource)
    }

    @Test func headShowsMusicBeforeTelevision() {
        let tv: JSONObject = ["source": "TV", "media_title": "TV Audio"]
        let players = [Self.player("a", "playing", tv), Self.player("b", "paused"), Self.player("c", "playing"), Self.player("d", "unavailable")]
        let all = Self.build(players, [])
        #expect(Music.head(all, chosen: nil)?.id == "media_player.c")
        #expect(Music.head(all, chosen: "media_player.b")?.id == "media_player.b")
        #expect(Music.head(all, chosen: "media_player.gone")?.id == "media_player.c")
        #expect(Music.head(Self.build([players[0], players[1]], []), chosen: nil)?.id == "media_player.a")
        #expect(Music.head(Self.build([players[3], players[1]], []), chosen: nil)?.id == "media_player.b")
        #expect(Music.head(Self.build([players[3], Self.player("e", "idle")], []), chosen: nil)?.id == "media_player.e")
        // between two titles it stays in the head
        #expect(Music.head(Self.build([Self.player("a", "paused"), Self.player("b", "buffering")], []), chosen: nil)?.id == "media_player.b")
        #expect(Music.head([], chosen: nil) == nil)
        // chosen by either of its two entities
        #expect(Music.head([Self.kitchen(ma: "idle", sonos: "idle")], chosen: "media_player.sonos_kueche") != nil)
        #expect(Music.ordered(all).map(\.id) == ["a", "c", "b", "d"].map { "media_player." + $0 })
        // the one used last counts only while nothing plays or pauses and it answers
        let quiet = Self.build([Self.player("e", "idle"), Self.player("f", "idle"), players[3]], [])
        #expect(Music.head(quiet, chosen: nil, remembered: "media_player.f")?.id == "media_player.f")
        #expect(Music.head(quiet, chosen: nil, remembered: "media_player.d")?.id == "media_player.e")
        #expect(Music.head(all, chosen: nil, remembered: "media_player.b")?.id == "media_player.c")
    }

    @Test func ownNames() {
        func name(_ hidden: Set<String>, _ own: [String: String]) -> String {
            Music.speakers(["media_player.kuche": Self.player("kuche", "idle"), "media_player.sonos_kueche": Self.player("sonos_kueche", "idle")],
                           Self.registries(Self.twice), rooms: [], hidden: hidden, ownName: { own[$0] })[0].name
        }
        #expect(name([], [:]) == "kuche")
        #expect(name([], ["media_player.sonos_kueche": "Meine Küche"]) == "Meine Küche")
        #expect(name(["media_player.kuche"], ["media_player.sonos_kueche": "B", "media_player.kuche": "A"]) == "B")
    }

    @Test func words() {
        let l = Localizer(locale: .de)
        let rooms = [Self.room("Wohnzimmer", ["a", "b"])]
        func line(_ state: String, _ attrs: JSONObject = [:], id: String = "a") -> String {
            Music.line(Self.build([Self.player(id, state, attrs)], [], rooms: rooms)[0], l)
        }
        let song: JSONObject = ["media_title": "Skyline", "media_artist": "3robi"]
        #expect(line("playing", song) == "Skyline · 3robi")
        #expect(line("playing") == "Spielt")
        #expect(line("playing", ["source": "TV", "media_title": "TV Audio"]) == "TV")
        #expect(line("paused", song) == "Pausiert · Skyline · 3robi")
        #expect(line("idle", song) == "Bereit")
        #expect(line("off") == "Aus")
        #expect(line("unavailable") == "Nicht erreichbar")
        #expect(line("idle", id: "z") == "Ohne Raum · Bereit")
        func zone(_ a: (String, JSONObject), _ b: (String, JSONObject)) -> String {
            Music.line(Music.zones(Self.build([Self.player("a", a.0, a.1), Self.player("b", b.0, b.1)], [], rooms: rooms), rooms: rooms)[0], l)
        }
        #expect(zone(("idle", [:]), ("playing", song)) == "Skyline")
        #expect(zone(("playing", ["media_title": "Anders"]), ("playing", song)) == "2 spielen")
        #expect(zone(("playing", ["source": "TV", "media_title": "TV Audio"]), ("idle", [:])) == "TV")
        #expect(zone(("idle", [:]), ("paused", song)) == "Pausiert")
        #expect(Music.isActive(Self.build([Self.player("a", "on")], [])[0]))
        #expect(!Music.isActive(Self.build([Self.player("a", "idle")], [])[0]))
    }

    @Test func hiddenCards() {
        let all = Set(Music.Section.allCases)
        #expect(Music.sections(hidden: [], mobileHidden: ["queue"], compact: false) == all)
        #expect(Music.sections(hidden: ["zones"], mobileHidden: ["queue"], compact: true) == all.subtracting([.zones, .queue]))
        #expect(Music.sections(hidden: ["zones"], mobileHidden: ["queue"], compact: true, editing: true) == all)
    }

    @Test func theBackdropKeepsTextReadable() {
        func grey(_ cover: Double, dark: Bool) -> Double {
            let a = Music.backdropOpacity(darkest: cover, lightest: cover, dark: dark)
            return (dark ? 0.11 : 1) * (1 - a) + cover * a
        }
        for i in 0...10 {
            #expect(grey(Double(i) / 10, dark: false) >= 0.7499)
            #expect(grey(Double(i) / 10, dark: true) <= 0.3301)
        }
        #expect(Music.backdropOpacity(darkest: 0.6, lightest: 0.6, dark: false) == 0.34)
        #expect(Music.backdropOpacity(darkest: 0.2, lightest: 0.3, dark: true) == 0.5)
        #expect(Music.backdropOpacity(darkest: 0, lightest: .nan, dark: true) == 0.5)
    }

    @Test func theLibrarysPlayer() {
        func all(_ kuche: String, _ bad: String) -> [Music.Speaker] {
            Self.build([Self.player("kuche", kuche), Self.player("bad", bad), Self.player("tv", "playing")], Self.twice)
        }
        #expect(Music.target(all("idle", "idle"), remembered: "media_player.kuche")?.id == "media_player.kuche")
        #expect(Music.target(all("idle", "idle"), remembered: nil)?.id == "media_player.bad")
        #expect(Music.target(all("playing", "idle"), remembered: nil)?.id == "media_player.kuche")
        #expect(Music.target(all("playing", "idle"), remembered: "media_player.bad")?.id == "media_player.bad")
        // a remembered player that does not answer plays nothing
        #expect(Music.target(all("unavailable", "idle"), remembered: "media_player.kuche")?.id == "media_player.bad")
        #expect(Music.target(all("unavailable", "unavailable"), remembered: "media_player.kuche")?.id == "media_player.kuche")
        #expect(Music.target(Self.build([Self.player("tv", "playing")], Self.twice), remembered: nil) == nil)
    }

    @Test func zones() {
        let rooms = [Self.room("wohnen", ["tv", "plex"]), Self.room("kueche", ["kuche", "sonos_kueche"]), Self.room("alt", ["plex_2"]), Self.room("leer", [])]
        let all = Self.build([
            Self.player("kuche", "playing", ["volume_level": 0.2, "media_title": "Skyline"]), Self.player("sonos_kueche", "playing", ["volume_level": 0.2]),
            Self.player("tv", "playing", ["volume_level": 0.6, "media_title": "A"]), Self.player("plex", "playing", ["volume_level": 0.2, "media_title": "B"]),
            Self.player("plex_2", "unavailable"),
        ], Self.twice, rooms: rooms)
        let zones = Music.zones(all, rooms: rooms)
        #expect(zones.map(\.roomId) == ["wohnen", "kueche"])
        #expect(zones[0].playing.count == 2)
        #expect(abs(zones[0].volume - 0.4) < 1e-9)
        #expect(zones[0].title == nil)
        #expect(zones[1].playing.count == 1) // counted once, not twice
        #expect(zones[1].title == "Skyline")
        // one volume for the room: one call per speaker, the quiet one stays the quieter one (0.2 and 0.6, together 0.4)
        #expect(MusicCall.volume(zones[1], 0.3) == [MusicCall("volume_set", "media_player.kuche", ["volume_level": 0.3])])
        func levels(_ v: Double) -> [Double] { MusicCall.volume(zones[0], v).map { (($0.data["volume_level"]?.number ?? -1) * 1000).rounded() / 1000 } }
        #expect(MusicCall.volume(zones[0], 0.3).map(\.entityId) == ["media_player.plex", "media_player.tv"])
        #expect(levels(0.3) == [0.15, 0.45])
        #expect(levels(0.4) == [0.2, 0.6])
        #expect(levels(0.7) == [0.6, 0.8])
        #expect(levels(1) == [1, 1] && levels(0) == [0, 0] && levels(.nan) == [])
    }

    @Test func aMutedRoom() {
        func zone(_ a: Bool, _ b: Bool, features: Int = MusicTests.sonos) -> Music.Zone {
            let players = [Self.player("tv", "playing", ["volume_level": 0.6, "is_volume_muted": .bool(a)]),
                           Self.player("plex", "playing", ["volume_level": 0.2, "is_volume_muted": .bool(b)], features: features)]
            let rooms = [Self.room("r", ["tv", "plex"])]
            return Music.zones(Self.build(players, [], rooms: rooms), rooms: rooms)[0]
        }
        #expect(zone(true, true).muted && zone(true, true).volume == 0)
        // the muted one of two does not count and is left alone
        #expect(!zone(true, false).muted && abs(zone(true, false).volume - 0.2) < 1e-9)
        #expect(MusicCall.toggleMute(zone(true, false)).map(\.data) == [["is_volume_muted": true], ["is_volume_muted": true]])
        #expect(MusicCall.toggleMute(zone(true, true)).map(\.data) == [["is_volume_muted": false], ["is_volume_muted": false]])
        #expect(MusicCall.turn(zone(true, false), to: 0.1).map(\.entityId) == ["media_player.plex"])
        #expect(MusicCall.turn(zone(true, true), to: 0.1).map(\.service) == ["volume_set", "volume_set", "volume_mute", "volume_mute"])
        #expect(MusicCall.rows(MusicCall.turn(zone(true, true), to: 0.1)).map { $0.map(\.service) } == [["volume_set", "volume_mute"], ["volume_set", "volume_mute"]])
        #expect(MusicCall.rows([]).isEmpty)
        #expect(MusicCall.turn(zone(true, true), to: 0).map(\.service) == ["volume_set", "volume_set"])
        #expect(MusicCall.turn(zone(true, true).speakers[0], to: 0.1).last?.data == ["is_volume_muted": false])
        #expect(MusicCall.turn(zone(true, true, features: 0).speakers[0], to: .nan).isEmpty)
        // one without a mute keeps sounding and is not asked
        #expect(MusicCall.toggleMute(zone(false, false, features: 4)).map(\.entityId) == ["media_player.tv"])
        // a player without volume is left alone
        #expect(MusicCall.volume(zone(false, false, features: 1), 0.5).map(\.entityId) == ["media_player.tv"])
    }

    @Test func companionsOfTheSameIntegration() {
        func home(_ ma: String, _ sonos: String, members: JSONValue = []) -> [Music.Speaker] {
            Self.build([
                Self.player("kuche", ma, ["group_members": members]), Self.player("sonos_kueche", sonos, ["group_members": ["media_player.sonos_kueche"]]),
                Self.player("bad", "idle"), Self.player("sonos_bad", "idle"), Self.player("bad_2", "unavailable"),
                Self.player("tv", "idle"), Self.player("plex", "idle", features: 4),
            ], Self.twice, hidden: ["bad", "sonos_bad"])
        }
        func of(_ all: [Music.Speaker]) -> [Music.Companion] { Music.companions(all.first { $0.id == "media_player.kuche" }!, all) }
        // hidden speakers too, as in the web; not the television of another integration, not what does not answer
        #expect(of(home("playing", "playing")).map(\.entityId) == ["media_player.bad"])
        // a Sonos favourite plays without Music Assistant: Sonos groups with Sonos
        #expect(of(home("idle", "playing")).map(\.entityId) == ["media_player.sonos_bad"])
        let joined = of(home("playing", "playing", members: ["media_player.kuche", "media_player.bad"]))
        #expect(joined.map(\.joined) == [true])
        let kitchen = Self.kitchen(ma: "playing", sonos: "playing")
        // a speaker that only follows takes others in through the group's leader, which both integrations name first
        func led(_ members: [String]) -> String {
            Music.leader(Self.build([Self.player("kuche", "playing", ["group_members": .array(members.map(JSONValue.string))])], [])[0])
        }
        #expect(led(["media_player.bad", "media_player.kuche"]) == "media_player.bad")
        #expect(led([]) == "media_player.kuche" && led(["media_player.kuche"]) == "media_player.kuche")
        #expect(led(["media_player.x", "media_player.y"]) == "media_player.kuche")
        #expect(MusicCall.toggle(joined[0], with: kitchen) == MusicCall("unjoin", "media_player.bad"))
        #expect(MusicCall.toggle(of(home("playing", "playing"))[0], with: kitchen)
                == MusicCall("join", "media_player.kuche", ["group_members": ["media_player.bad"]]))
    }

    // MARK: calls

    @Test func callsGoToTheEntityThatPlays() {
        let s = Self.kitchen(ma: "idle", sonos: "playing", [:], ["shuffle": true, "repeat": "all", "volume_level": 0.2])
        let id = "media_player.sonos_kueche"
        #expect(MusicCall.playPause(s) == MusicCall("media_pause", id))
        #expect(MusicCall.playPause(Self.kitchen(ma: "paused", sonos: "idle")) == MusicCall("media_play", "media_player.kuche"))
        #expect(MusicCall.next(s) == MusicCall("media_next_track", id))
        #expect(MusicCall.previous(s) == MusicCall("media_previous_track", id))
        #expect(MusicCall.toggleShuffle(s) == MusicCall("shuffle_set", id, ["shuffle": false]))
        #expect(MusicCall.nextRepeat(s) == MusicCall("repeat_set", id, ["repeat": "one"]))
        #expect(MusicCall.seek(s, to: -3) == MusicCall("media_seek", id, ["seek_position": 0]))
        #expect(MusicCall.toggleMute(s) == MusicCall("volume_mute", id, ["is_volume_muted": true]))
        // never outside 0…1, never without the feature, never a broken number
        #expect(MusicCall.volume(s, 7)?.data == ["volume_level": 1])
        #expect(MusicCall.volume(s, -1)?.data == ["volume_level": 0])
        #expect(MusicCall.volume(s, .nan) == nil)
        #expect(MusicCall.volume(Self.build([Self.player("tv", "playing", features: 1)], [])[0], 0.5) == nil)
        // the library plays through Music Assistant whoever leads
        let item = MusicAssistant.Item(type: "album", uri: "spotify://album/1", name: "Eins")
        #expect(MusicCall.play(item, on: s, .next) == MusicCall("play_media", "media_player.kuche",
            ["media_id": "spotify://album/1", "media_type": "album", "enqueue": "next"], domain: "music_assistant"))
        #expect(MusicCall.play(item, on: Self.build([Self.player("tv", "idle")], Self.twice)[0]) == nil)
        let bad = Self.build([Self.player("bad", "idle")], Self.twice)[0]
        #expect(MusicCall.move(s, to: bad) == MusicCall("transfer_queue", "media_player.bad",
            ["source_player": "media_player.kuche", "auto_play": true], domain: "music_assistant"))
        // paused music moves paused
        #expect(MusicCall.move(Self.build([Self.player("kuche", "paused")], Self.twice)[0], to: bad)?.data["auto_play"] == false)
        #expect(MusicCall.move(s, to: s) == nil)
    }

    @Test func positionAndTime() {
        let now = ISO8601.parse("2026-12-22T20:00:10Z")!
        func at(_ state: String, _ position: JSONValue?, since: String? = "2026-12-22T20:00:00.123456+00:00", length: Double? = 200) -> Double {
            var a: JSONObject = [:]
            a["media_position"] = position
            a["media_position_updated_at"] = since.map(JSONValue.string)
            a["media_duration"] = length.map(JSONValue.number)
            return Music.position(Self.player("x", state, a), now: now)
        }
        #expect(abs(at("playing", 60) - 69.877) < 0.002)
        #expect(at("paused", 60) == 60)
        #expect(at("playing", 60, since: nil) == 60)
        #expect(at("playing", 199) == 200)
        #expect(at("playing", nil) == 0)
        #expect(at("playing", 60, length: nil) == 0) // as in the web: no length, no bar
        #expect([0, 7.9, 65, 599, 3600, 3729, -1, .nan, .infinity].map(Music.time) == ["0:00", "0:07", "1:05", "9:59", "1:00:00", "1:02:09", "0:00", "0:00", "0:00"])
        #expect(Music.remaining(107, of: 175) == "−1:08")
        #expect(Music.remaining(180, of: 175) == "−0:00")
    }
}

/// Library, queue and players of the demo, through the same client as a real Home Assistant.
@MainActor
@Suite(.serialized)
struct MusicServiceTests {
    func demo() async throws -> (DemoHA, HomeSession, MusicAssistant.Info) {
        let ha = DemoHA(home: try DemoHome.load())
        var o = HAClient.Options()
        o.pingInterval = .seconds(3600)
        let s = HomeSession(client: try HAClient(baseURL: URL(string: "https://demo.invalid")!, transport: ha, token: { DemoHA.token }, options: o))
        await s.start()
        try await eventuallyMain("loaded") { s.loaded && s.registries != nil }
        return (ha, s, try #require(s.musicAssistant))
    }

    func speaker(_ s: HomeSession, _ id: String) throws -> Music.Speaker { try #require(s.musicSpeakers().first { $0.id == "media_player." + id }) }

    /// The app's demo is the translated home; it once came without the library, and so without a queue.
    @Test func theAppsDemoHasMusic() async throws {
        let s = try HomeSession.demo(.de)
        await s.start()
        try await eventuallyMain("loaded") { s.loaded && s.registries != nil }
        let info = try #require(s.musicAssistant)
        for kind in [MusicAssistant.Kind.playlist, .album, .artist, .track, .radio] {
            #expect(try await !s.musicLibrary(info, kind).items.isEmpty, "\(kind)")
        }
        // the television plays, so it is in the page's head
        let head = try #require(Music.head(s.musicSpeakers(), chosen: nil, remembered: nil))
        #expect(head.lead.isAssistant && !head.isTV && head.isTelevision)
        #expect(s.musicSpeakers().filter(\.isTelevision).count == 1)
        #expect(try await s.musicUpNext(head.lead.id, count: 8)?.titles.isEmpty == false)
        await s.stop()
    }

    @Test func library() async throws {
        let (_, s, info) = try await demo()
        #expect(info.playerIds.count == 3)
        let first = try await s.musicLibrary(info, .playlist, limit: 5)
        #expect(first.items.map(\.name) == ["Morning Coffee", "Deep Focus", "Friday Night", "Sunday Slowdown", "Workout Mix"])
        let rest = try await s.musicLibrary(info, .playlist, limit: 10, offset: 5)
        #expect(rest.items.count == 7 && rest.offset == 5)
        #expect(try await s.musicLibrary(info, .album, favorite: true).items.count == 2)
        #expect(try await s.musicLibrary(info, .track, search: "low").items.map(\.name) == ["Low Tide"])
        let found = try await s.musicSearch(info, "paper")
        #expect(found[.album]?.map(\.name) == ["Paper Planes"])
        #expect(found[.artist]?.map(\.name) == ["The Paper Kites"])
        #expect(found[.playlist]?.isEmpty == true)
        await s.stop()
    }

    @Test func queueAndPlaying() async throws {
        let (_, s, info) = try await demo()
        let id = "media_player.bedroom_speaker"
        let q = try #require(try await s.musicQueue(id, titles: 4, offset: 2))
        #expect((q.count, q.position, q.current?.name) == (14, 3, "Midnight Rain"))
        #expect(q.items?.count == 4)
        #expect(q.items?.first?.name == "Midnight Rain")
        #expect(q.items?[1].name == q.next?.name)
        #expect(try await s.musicQueue(id)?.items == nil)
        #expect(try await s.musicQueue("media_player.kitchen_speaker") == nil) // nothing in it
        // a playlist next, then on to it
        let item = try #require(try await s.musicLibrary(info, .playlist).items.first)
        try await s.music(try #require(MusicCall.play(item, on: speaker(s, "bedroom_speaker"), .next)))
        #expect(try await s.musicQueue(id)?.next?.name == "Morning Coffee")
        try await s.music(.next(speaker(s, "bedroom_speaker")))
        try await eventuallyMain("title") { (try? speaker(s, "bedroom_speaker").title) == "Morning Coffee" }
        // moved to the kitchen: it plays there and not here
        try await s.music(.playPause(speaker(s, "bedroom_speaker")))
        try await eventuallyMain("plays") { (try? speaker(s, "bedroom_speaker").isPlaying) == true }
        try await s.music(try #require(MusicCall.move(speaker(s, "bedroom_speaker"), to: speaker(s, "kitchen_speaker"))))
        try await eventuallyMain("moved") { (try? speaker(s, "kitchen_speaker").isPlaying) == true }
        #expect(try speaker(s, "kitchen_speaker").title == "Morning Coffee")
        #expect(try speaker(s, "bedroom_speaker").title == nil)
        #expect(try await s.musicQueue(id) == nil)
        #expect(try await s.musicQueue("media_player.kitchen_speaker")?.count == 15)
        await s.stop()
    }

    @Test func playingAtOnceAndReplacing() async throws {
        let (_, s, info) = try await demo()
        let item = try #require(try await s.musicLibrary(info, .album).items.first)
        try await s.music(try #require(MusicCall.play(item, on: speaker(s, "kitchen_speaker"))))
        try await eventuallyMain("plays") { (try? speaker(s, "kitchen_speaker").isPlaying) == true }
        #expect(try speaker(s, "kitchen_speaker").title == item.name)
        try await s.music(try #require(MusicCall.play(item, on: speaker(s, "bedroom_speaker"), .replace)))
        #expect(try await s.musicQueue("media_player.bedroom_speaker")?.count == 1)
        await s.stop()
    }

    @Test func groups() async throws {
        let (_, s, _) = try await demo()
        func companions() throws -> [Music.Companion] { try Music.companions(speaker(s, "bedroom_speaker"), s.musicSpeakers()) }
        #expect(try companions().map(\.entityId) == ["media_player.kitchen_speaker"]) // the television cannot group
        try await s.music(.toggle(companions()[0], with: speaker(s, "bedroom_speaker")))
        try await eventuallyMain("joined") { (try? companions().first?.joined) == true }
        try await s.music(.toggle(companions()[0], with: speaker(s, "bedroom_speaker")))
        try await eventuallyMain("left") { (try? companions().first?.joined) == false }
        await s.stop()
    }

    @Test func upNext() async throws {
        let (_, s, _) = try await demo()
        let up = try #require(try await s.musicUpNext("media_player.bedroom_speaker", count: 3))
        #expect(up.queue.count == 14 && up.queue.position == 3)
        #expect(up.titles.count == 3)
        #expect(up.titles.first?.name == up.queue.next?.name)
        #expect(up.titles.allSatisfy { $0.seconds != nil && $0.image != nil })
        #expect(try await s.musicUpNext("media_player.kitchen_speaker", count: 3) == nil) // nothing plays there
        await s.stop()
    }

    /// The player used last is the user's own setting, in both documents.
    @Test func rememberedPlayer() {
        var user: JSONObject = ["favorites": ["a"]], snap: JSONObject = ["customization": ["x": 1]]
        SettingsWrite.apply(.init(libraryPlayerId: "media_player.a"), toUser: &user)
        SettingsWrite.apply(.init(libraryPlayerId: "media_player.a"), toSnapshot: &snap)
        #expect(user["libraryPlayerId"] == "media_player.a" && user["favorites"] == ["a"])
        #expect(snap["customization"] == ["x": 1, "libraryPlayerId": "media_player.a"])
    }

    /// What reaches Home Assistant, word for word.
    @Test func callsAsSent() async throws {
        let (ha, s, _) = try await demo()
        try await s.music(try #require(MusicCall.volume(speaker(s, "bedroom_speaker"), 0.25)))
        let call = try #require(await ha.calls.last)
        #expect(call["domain"] == "media_player")
        #expect(call["service"] == "volume_set")
        #expect(call["target"] == ["entity_id": "media_player.bedroom_speaker"])
        #expect(call["service_data"] == ["volume_level": 0.25])
        try await eventuallyMain("volume") { (try? speaker(s, "bedroom_speaker").level) == 0.25 }
        await s.stop()
    }

    /// A paused film goes on where it stopped, and a seek counts from there.
    @Test func positionThroughPauseAndSeek() async throws {
        let (_, s, _) = try await demo()
        func now() throws -> Double { try Music.position(speaker(s, "living_room_tv").lead.entity, now: Date()) }
        #expect(abs(try now() - 2400) < 30)
        try await s.music(.playPause(speaker(s, "living_room_tv")))
        try await eventuallyMain("paused") { (try? speaker(s, "living_room_tv").isPaused) == true }
        #expect(abs(try now() - 2400) < 30)
        try await s.music(.seek(speaker(s, "living_room_tv"), to: 60))
        try await eventuallyMain("sought") { (try? now()) == 60 }
        await s.stop()
    }

    @Test func playersStandInEvenRows() {
        #expect(Music.evenRows(3, most: 4) == [0..<3])
        #expect(Music.evenRows(5, most: 4) == [0..<3, 3..<5])
        #expect(Music.evenRows(8, most: 3) == [0..<3, 3..<6, 6..<8])
        #expect(Music.evenRows(0, most: 3).isEmpty)
        #expect(Music.evenRows(2, most: 0) == [0..<1, 1..<2])
    }
}
