import Foundation

/// The doorbell ("Klingel"), port of core `doorbell.ts`: which entity reports a press, when a state change is a ring,
/// the rings of the last days from the history, what counts as missed, the quick replies and the camera of a door.
/// Times are milliseconds since 1970 like in the web.
public enum Doorbell {
    public static let autoCloseDefault = 120
    /// How far back a ring of an `event`/`button` entity may lie to count as "now" (state arriving late, reconnect).
    public static let freshMs: Int64 = 60_000
    /// Rings closer together than this are one ring (a binary sensor that flickers, a double press).
    public static let mergeMs: Int64 = 20_000
    /// How long back "missed" looks (Home Assistant keeps 10 days of history by default).
    public static let historyDays = 10

    public enum Domain: String, Sendable { case binarySensor = "binary_sensor", event, inputButton = "input_button", button }

    public static func domain(_ entityId: String) -> Domain? {
        Domain(rawValue: String(entityId.prefix { $0 != "." }))
    }

    /// A doorbell HAPulse found, before the admin's choice (core `FoundDoorbell`).
    public struct Found: Equatable, Sendable {
        public var entityId: String
        public var name: String
        public var area: String?
        public var cameraId: String?
        public var quickReplyEntity: String?
    }

    private static func notAState(_ s: String) -> Bool { s == "unavailable" || s == "unknown" || s.isEmpty }

    /// `Date.parse` of an `event`/`button` state, in ms; nil for no state or no date.
    static func stamp(_ state: String?) -> Int64? {
        guard let state, !notAState(state), let d = JSDate.parse(state) else { return nil }
        return ms(d)
    }

    /// Whole milliseconds like JavaScript's `Date` (the rest is cut off).
    public static func ms(_ d: Date) -> Int64 { Int64((d.timeIntervalSince1970 * 1000).rounded(.down)) }

    /// Did this state change start a ring? Its time, or nil (core `doorbellRingAt`).
    ///  - `binary_sensor`: off → on; not from `unavailable`/`unknown` and not on the first state seen.
    ///  - `event`, `input_button`, `button`: a new time that is fresh (at most `freshMs` before `now`).
    public static func ringAt(previous: HAEntity?, next: HAEntity?, now: Int64) -> Int64? {
        guard let previous, let next, let domain = domain(next.entityId) else { return nil }
        if domain == .binarySensor {
            guard previous.state == "off", next.state == "on" else { return nil }
            return next.lastChangedMs
        }
        guard next.state != previous.state, let t = stamp(next.state), now - t <= freshMs else { return nil }
        return t
    }

    /// Ring times (ascending, merged) from the minimal history of `history/history_during_period` (`s`, `lc`, `lu` in
    /// seconds); same rules as live (core `doorbellRingsFromHistory`).
    public static func rings(_ entityId: String, history rows: JSONValue?) -> [Int64] {
        guard let domain = domain(entityId) else { return [] }
        var rings: [Int64] = []
        var previous: String?
        for row in rows?.array ?? [] {
            guard let s = row["s"]?.string else { continue }
            let seconds = row["lc"]?.number ?? row["lu"]?.number
            if domain == .binarySensor {
                if previous == "off", s == "on", let seconds { rings.append(Int64((seconds * 1000).rounded())) }
            } else if s != previous, let t = stamp(s) {
                rings.append(t)
            }
            previous = s
        }
        return merge(rings.sorted())
    }

    /// Drops rings that follow the previous one within `mergeMs`. Input ascending.
    public static func merge(_ rings: [Int64]) -> [Int64] {
        var out: [Int64] = []
        for t in rings {
            if let last = out.last, t - last < mergeMs { continue }
            out.append(t)
        }
        return out
    }

    /// Rings after `seenAt` (0 = never looked), newest first.
    public static func missed(_ rings: [Int64], seenAt: Int64) -> [Int64] {
        rings.filter { $0 > seenAt }.sorted(by: >)
    }

    // MARK: finding the doorbells

    private static let nameHint = try! NSRegularExpression(
        pattern: "klingel|doorbell|besucher|visitor|türklingel|turklingel|sonnette|timbre|campanello|campainha|dörrklocka|ringklocka",
        options: [.caseInsensitive])
    private static let quickReplyHint = try! NSRegularExpression(
        pattern: "quick_reply|schnellantwort|quick reply|réponse rapide|risposta rapida|respuesta rápida|resposta rápida|snabbsvar",
        options: [.caseInsensitive])

    static func matches(_ re: NSRegularExpression, _ s: String) -> Bool {
        re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    private static func displayName(_ e: HAEntity) -> String {
        let name = e.attributes["friendly_name"]?.string ?? ""
        return name.isEmpty ? e.entityId : name
    }

    /// 2 = a doorbell by its kind, 1 = by its name, 0 = none.
    private static func score(_ e: HAEntity, _ reg: EntityEntry?) -> Int {
        let d = domain(e.entityId)
        guard d == .binarySensor || d == .event else { return 0 }
        if let reg, reg.disabledBy != nil || reg.entityCategory != nil { return 0 }
        if reg?.translationKey == "visitor" || e.attributes["device_class"]?.string == "doorbell" { return 2 }
        // the name counts only without a device class: a door controller's "Klingeltaster" is the same door's press
        if truthy(e.attributes["device_class"]) { return 0 }
        return matches(nameHint, displayName(e)) || matches(nameHint, e.entityId) ? 1 : 0
    }

    /// The doorbells of this home, one per device (the surest entity wins), by name; each with the quick-reply select
    /// of its device and the Sentinel camera whose name matches (core `findDoorbells`). `entities` in the order the web
    /// keeps them (as Home Assistant sent them).
    public static func find(_ entities: [HAEntity], _ registries: Registries?, cameras: [(id: String, name: String)],
                            locale: Locale = .current) -> [Found] {
        let regOf = Dictionary(registries?.entities.map { ($0.entityId, $0) } ?? [], uniquingKeysWith: { _, b in b })
        let devOf = Dictionary(registries?.devices.map { ($0.id, $0) } ?? [], uniquingKeysWith: { _, b in b })
        let areaOf = Dictionary(registries?.areas.map { ($0.areaId, $0.name) } ?? [], uniquingKeysWith: { _, b in b })
        var best: [(key: String, e: HAEntity, score: Int)] = []
        for e in entities {
            let reg = regOf[e.entityId]
            let s = score(e, reg)
            guard s > 0 else { continue }
            let key = reg?.deviceId ?? e.entityId
            if let i = best.firstIndex(where: { $0.key == key }) {
                if s > best[i].score || (s == best[i].score && e.entityId < best[i].e.entityId) { best[i] = (key, e, s) }
            } else {
                best.append((key, e, s))
            }
        }
        var out: [Found] = []
        for (key, e, _) in best {
            let reg = regOf[e.entityId]
            let dev = reg?.deviceId.flatMap { devOf[$0] }
            let devName = (nonEmpty(dev?.nameByUser) ?? dev?.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let name = devName.isEmpty ? displayName(e) : devName
            let areaId = reg?.areaId ?? dev?.areaId
            var quickReply: String?
            if dev != nil {
                let selects = entities.filter { $0.entityId.hasPrefix("select.") && regOf[$0.entityId]?.deviceId == key }
                let byKey = selects.first { regOf[$0.entityId]?.translationKey == "play_quick_reply_message" }
                let byName = selects.first { matches(quickReplyHint, $0.entityId) && !$0.entityId.lowercased().contains("auto") }
                quickReply = (byKey ?? byName)?.entityId
            }
            out.append(Found(entityId: e.entityId, name: name, area: areaId.flatMap { areaOf[$0] },
                             cameraId: camera(for: name, cameras), quickReplyEntity: quickReply))
        }
        // stable like the web's sort: equal names keep their order
        return out.enumerated().sorted { a, b in
            let c = JSCompare.locale(a.element.name, b.element.name, locale)
            return c == .orderedSame ? a.offset < b.offset : c == .orderedAscending
        }.map(\.element)
    }

    /// JavaScript truthiness of an attribute.
    private static func truthy(_ v: JSONValue?) -> Bool {
        switch v {
        case nil, .null?: false
        case .bool(let b)?: b
        case .number(let n)?: n != 0 && !n.isNaN
        case .string(let s)?: !s.isEmpty
        default: true
        }
    }

    private static func nonEmpty(_ s: String?) -> String? { (s?.isEmpty ?? true) ? nil : s }

    /// The quick-reply messages a select offers (without "off" and empty entries).
    public static func quickReplyOptions(_ e: HAEntity?) -> [String] {
        (e?.attributes["options"]?.array ?? []).compactMap(\.string).filter { !$0.isEmpty && $0.lowercased() != "off" }
    }

    /// The camera whose name shares the most words with the doorbell's name (core `suggestDoorbellCamera`).
    public static func camera(for doorbellName: String, _ cameras: [(id: String, name: String)]) -> String? {
        func words(_ s: String) -> Set<String> {
            Set(s.lowercased().split { !($0.isLetter || $0.isNumber) }.map(String.init).filter { $0.utf16.count > 1 })
        }
        let want = words(doorbellName)
        var best: (id: String, score: Double)?
        for c in cameras {
            var score = Double(words(c.name).filter { want.contains($0) }.count)
            if matches(nameHint, c.name) { score += 0.5 }
            if score > 0, best == nil || score > best!.score { best = (c.id, score) }
        }
        return best?.id
    }

    /// The service behind "Öffnen": `lock.open` where the lock can open the door itself (feature OPEN = 1), else
    /// `lock.unlock` (core `doorbellOpenService`).
    public static func openService(_ lock: HAEntity?) -> String { openCall(lock).rawValue }

    /// `openService` as the lock service it names.
    public static func openCall(_ lock: HAEntity?) -> Locks.Service {
        lockOpens(lock) ? .open : .unlock
    }

    private static func lockOpens(_ lock: HAEntity?) -> Bool {
        let f: Double = switch lock?.attributes["supported_features"] {
        case .number(let n)?: n
        case .string(let s)?: s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0 : Double(s.trimmingCharacters(in: .whitespacesAndNewlines)) ?? .nan
        case .bool(let b)?: b ? 1 : 0
        default: 0
        }
        guard f.isFinite else { return false }
        // `f & 1` in JavaScript: the number cut to 32 bits first
        return Int64(f.rounded(.towardZero).truncatingRemainder(dividingBy: 4_294_967_296)) & 1 != 0
    }
}
