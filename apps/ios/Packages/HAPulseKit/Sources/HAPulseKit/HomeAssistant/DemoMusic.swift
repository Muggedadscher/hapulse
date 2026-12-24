import Foundation

/// Music in the demo home: the web's demo library, a queue per player and what the player's services change (web
/// `applyMediaService`, `applyGroupingService`, `playMAMedia`). As in the web every demo player is Music Assistant's.
struct DemoMusic {
    typealias State = (state: String, attributes: JSONObject)

    private struct Queue {
        var items: [JSONObject]
        var index: Int
    }

    private let library: JSONValue
    private var queues: [String: Queue] = [:]
    private var made = 0

    init(library: JSONValue) { self.library = library }

    /// The web's demo has no pictures; the app draws one from the name (`MusicCover`).
    static func cover(_ name: String?) -> JSONValue { name.map { .string("demo-cover:" + $0) } ?? .null }

    /// The players' last report is of the demo's start, not of its fixed day, else every title would be over.
    static func started(_ entities: [String: JSONValue]) -> [String: JSONValue] {
        entities.mapValues { e in
            guard var o = e.object, var a = o["attributes"]?.object, let title = a["media_title"]?.string else { return e }
            a["entity_picture"] = cover(title)
            if a["media_position_updated_at"] != nil { a["media_position_updated_at"] = .string(ISO8601.string(Date())) }
            o["attributes"] = .object(a)
            return .object(o)
        }
    }

    static func assistant(_ registries: JSONValue) -> JSONValue {
        guard var r = registries.object else { return registries }
        r["entities"] = .array((r["entities"]?.array ?? []).map { e in
            guard var o = e.object, let id = o["entity_id"]?.string, id.hasPrefix("media_player.") else { return e }
            o["platform"] = .string(MusicAssistant.platform)
            o["config_entry_id"] = "demo"
            o["unique_id"] = .string("demo_" + id)
            return .object(o)
        })
        return .object(r)
    }

    // MARK: answers

    mutating func answer(_ service: String, _ targets: [String], _ data: JSONObject, _ states: [String: JSONValue]) -> JSONValue? {
        let limit = Int(data["limit"]?.number ?? 0), offset = Int(data["offset"]?.number ?? 0)
        switch service {
        case "get_library":
            let kind = data["media_type"]?.string ?? ""
            let found = items(kind, search: data["search"]?.string, favorite: data["favorite"]?.bool == true)
            return .object(["items": .array(Array(found.dropFirst(offset).prefix(limit))), "limit": .number(Double(limit)),
                            "offset": .number(Double(offset)), "order_by": "name", "media_type": .string(kind)])
        case "search":
            var out: JSONObject = [:]
            for kind in MusicAssistant.Kind.allCases {
                let asked = data["media_type"]?.array?.contains(.string(kind.rawValue)) ?? true
                out[kind.bucket] = .array(asked ? Array(items(kind.rawValue, search: data["name"]?.string, favorite: false).prefix(limit)) : [])
            }
            return .object(out)
        case "get_queue":
            guard let id = targets.first, let q = queue(id, states), !q.items.isEmpty else { return nil }
            func item(_ i: Int) -> JSONValue { q.items.indices.contains(i) ? .object(q.items[i]) : .null }
            var out: JSONObject = [
                "queue_id": .string(id), "active": true, "name": .string(id), "items": .number(Double(q.items.count)),
                "shuffle_enabled": states[id]?["attributes"]?["shuffle"] ?? false, "repeat_mode": states[id]?["attributes"]?["repeat"] ?? "off",
                "current_index": .number(Double(q.index)), "current_item": item(q.index), "next_item": item(q.index + 1),
            ]
            if limit > 0 { out["queue_items"] = .array(q.items.dropFirst(offset).prefix(limit).map(JSONValue.object)) }
            return .object([id: .object(out)])
        default: return .object([:])
        }
    }

    private func items(_ kind: String, search: String?, favorite: Bool) -> [JSONValue] {
        (library[kind]?.array ?? []).filter { v in
            if favorite, v["favorite"]?.bool != true { return false }
            guard let q = search?.lowercased(), !q.isEmpty else { return true }
            return v["name"]?.string?.lowercased().contains(q) == true
        }.map { v in
            guard var o = v.object else { return v }
            o["image"] = Self.cover(o["name"]?.string)
            return .object(o)
        }
    }

    /// What plays, two titles before it and the demo's titles after it, 14 in all as in the web's demo.
    private mutating func queue(_ id: String, _ states: [String: JSONValue]) -> Queue? {
        if let q = queues[id] { return q }
        let a = states[id]?["attributes"]
        guard let title = a?["media_title"]?.string else { return nil }
        let tracks = library["track"]?.array?.compactMap { $0["name"]?.string } ?? []
        guard !tracks.isEmpty else { return nil }
        let start = title.utf16.count % tracks.count
        let rest = (0..<13).map { tracks[(start + $0) % tracks.count] }
        let q = Queue(items: rest.suffix(2).map { entry($0) } + [entry(title, a?["media_artist"]?.string, a?["media_duration"]?.number)]
            + rest.prefix(11).map { entry($0) }, index: 2)
        queues[id] = q
        return q
    }

    /// The web's demo writes "Demo Library" under every title; here it is one of the library's artists.
    private func someArtist(_ title: String) -> String {
        let names = library["artist"]?.array?.compactMap { $0["name"]?.string } ?? []
        return names.isEmpty ? "Demo" : names[title.utf16.reduce(0) { $0 + Int($1) } % names.count]
    }

    private mutating func entry(_ name: String, _ artist: String? = nil, _ seconds: Double? = nil) -> JSONObject {
        made += 1
        return ["queue_item_id": .string("demo-\(made)"), "name": .string(name),
                "duration": .number(seconds ?? Double(150 + (name.utf16.count * 37) % 160)),
                "media_item": .object(["name": .string(name), "image": Self.cover(name), "artists": .array([.object(["name": .string(artist ?? someArtist(name))])])])]
    }

    // MARK: Music Assistant's own line

    /// a documentation address
    static let address = "http://192.0.2.9:8095"

    struct Refused: Error { let code: Int }

    mutating func server(_ command: String, _ args: JSONObject, _ states: [String: JSONValue]) throws(Refused) -> JSONValue {
        if command == "player_queues/all" { return .array([]) }
        guard let id = args["queue_id"]?.string, var q = queue(id, states) else { throw Refused(code: 3) }
        // as a real player it holds the next title while it plays
        let locked = min(q.index + (states[id]?["state"]?.string == "playing" ? 1 : 0), q.items.count - 1)
        func place(_ key: String) throws(Refused) -> Int {
            guard let at = q.items.firstIndex(where: { $0["queue_item_id"] == args[key] }) else { throw Refused(code: 3) }
            guard at > locked else { throw Refused(code: MusicServer.notEditable) }
            return at
        }
        switch command {
        case "player_queues/get":
            return .object(["queue_id": .string(id), "current_index": .number(Double(q.index)), "last_locked_index": .number(Double(locked))])
        case "player_queues/items":
            let limit = Int(args["limit"]?.number ?? 500), offset = Int(args["offset"]?.number ?? 0)
            return .array(q.items.dropFirst(offset).prefix(limit).map(JSONValue.object))
        case "player_queues/move_item":
            let from = try place("queue_item_id"), shift = Int(args["pos_shift"]?.number ?? 1)
            let to = shift == 0 ? locked + 1 : from + shift
            guard to > locked, to < q.items.count else { return .null }
            q.items.insert(q.items.remove(at: from), at: to)
        case "player_queues/delete_item":
            q.items.remove(at: try place("item_id_or_index"))
        default: throw Refused(code: 12)
        }
        queues[id] = q
        return .null
    }

    // MARK: changes

    /// What a call changes on the players it names (and on their groups).
    mutating func react(_ service: String, _ domain: String, _ targets: [String], _ data: JSONObject, _ states: [String: JSONValue]) -> [String: State] {
        guard domain == "media_player" || domain == MusicAssistant.platform else { return [:] }
        var out: [String: State] = [:]
        func now(_ id: String) -> State? {
            out[id] ?? states[id].flatMap { s in s["state"]?.string.map { ($0, s["attributes"]?.object ?? [:]) } }
        }
        for id in targets where id.hasPrefix("media_player.") {
            guard var s = now(id) else { continue }
            switch service {
            case "media_play", "media_pause", "media_play_pause":
                let play = service == "media_play" || (service == "media_play_pause" && s.state != "playing")
                Self.hold(&s)
                s.state = play ? "playing" : "paused"
            case "media_stop": s.state = "idle"
            case "media_next_track", "media_previous_track":
                guard var q = queue(id, states) else { continue }
                q.index = min(max(q.index + (service == "media_next_track" ? 1 : -1), 0), q.items.count - 1)
                queues[id] = q
                Self.show(q.items[q.index], &s)
            case "media_seek": if let at = data["seek_position"] { Self.set(&s, at) }
            case "volume_set": if let v = data["volume_level"] { s.attributes["volume_level"] = v }
            case "volume_mute": if let v = data["is_volume_muted"] { s.attributes["is_volume_muted"] = v }
            case "shuffle_set": if let v = data["shuffle"] { s.attributes["shuffle"] = v }
            case "repeat_set": if let v = data["repeat"] { s.attributes["repeat"] = v }
            case "select_source": if let v = data["source"] { s.attributes["source"] = v }
            case "join":
                let more = (data["group_members"]?.array ?? []).compactMap(\.string).filter { $0 != id }
                let old = Music.strings(s.attributes["group_members"])
                let group = (old.isEmpty ? [id] : old) + more.filter { !old.contains($0) }
                for g in group {
                    guard var o = g == id ? s : now(g) else { continue }
                    o.attributes["group_members"] = .array(group.map(JSONValue.string))
                    out[g] = o
                }
                continue
            case "unjoin":
                let rest = Music.strings(s.attributes["group_members"]).filter { $0 != id }
                for g in rest {
                    guard var o = now(g) else { continue }
                    o.attributes["group_members"] = .array(rest.count > 1 ? rest.map(JSONValue.string) : [])
                    out[g] = o
                }
                s.attributes["group_members"] = .array([])
            case "play_media":
                guard let uri = data["media_id"]?.string, let found = named(uri) else { continue }
                let new = entry(found.name, found.artist)
                var q = queue(id, states) ?? Queue(items: [], index: 0)
                switch data["enqueue"]?.string ?? "play" {
                case "next" where !q.items.isEmpty: q.items.insert(new, at: q.index + 1)
                case "add" where !q.items.isEmpty: q.items.append(new)
                case "replace", "next", "add": q = Queue(items: [new], index: 0); fallthrough
                default:
                    if q.items.first?["queue_item_id"] != new["queue_item_id"] {
                        q.index = q.items.isEmpty ? 0 : q.index + 1
                        q.items.insert(new, at: q.index)
                    }
                    s.state = "playing"
                    Self.show(new, &s)
                }
                queues[id] = q
            case "transfer_queue":
                guard let from = data["source_player"]?.string, from != id, var old = now(from), let q = queue(from, states) else { continue }
                Self.hold(&old)
                for k in Self.shown { s.attributes[k] = old.attributes[k]; old.attributes[k] = nil }
                s.state = data["auto_play"]?.bool == true ? "playing" : "paused"
                Self.set(&s, s.attributes["media_position"] ?? 0)
                old.state = "idle"
                out[from] = old
                queues[id] = q
                queues[from] = Queue(items: [], index: 0)
            default: continue
            }
            out[id] = s
        }
        return out
    }

    private static let shown = ["media_title", "media_artist", "media_album_name", "entity_picture", "media_duration", "media_position", "media_position_updated_at"]

    private func named(_ uri: String) -> (name: String, artist: String)? {
        for kind in MusicAssistant.Kind.allCases {
            if let v = library[kind.rawValue]?.array?.first(where: { $0["uri"]?.string == uri }), let name = v["name"]?.string {
                return (name, kind == .artist ? name : someArtist(name))
            }
        }
        return nil
    }

    private static func set(_ s: inout State, _ position: JSONValue) {
        s.attributes["media_position"] = position
        s.attributes["media_position_updated_at"] = .string(ISO8601.string(Date()))
    }

    /// Keeps the time played so far when the state changes.
    private static func hold(_ s: inout State) {
        guard s.attributes["media_duration"] != nil else { return }
        let e = HAEntity(entityId: "", state: s.state, attributes: s.attributes, context: [:], lastChangedMs: 0, lastUpdatedMs: 0)
        set(&s, .number(Music.position(e, now: Date())))
    }

    private static func show(_ item: JSONObject, _ s: inout State) {
        s.attributes["media_title"] = item["name"]
        s.attributes["media_artist"] = item["media_item"]?["artists"]?.array?.first?["name"]
        s.attributes["media_album_name"] = nil
        s.attributes["entity_picture"] = cover(item["name"]?.string)
        s.attributes["media_duration"] = item["duration"]
        set(&s, 0)
    }
}
