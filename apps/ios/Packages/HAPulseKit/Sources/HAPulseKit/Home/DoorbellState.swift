import Foundation
import Observation

extension Doorbell {
    /// A doorbell as the app uses it: what was found plus the admin's choice (core `DoorbellConfig`).
    public struct Config: Equatable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var area: String?
        public var entityId: String
        public var cameraId: String?
        public var quickReplyEntity: String?
        public var lockEntity: String?
        public var autoCloseSec: Int
        /// HAPulse plays its gong on wall displays, at `wallVolume` (0–100).
        public var wallSound = true
        public var wallVolume = 100
        /// HAPulse plays its gong on the other open devices (phones, computers), at their own volume.
        public var otherSound = true

        /// How loud this device plays the gong, 0 = not at all (web `doorbellGain`; core `doorbellGongGain` squares
        /// the volume so the slider feels even).
        public func gongGain(wallDisplay: Bool) -> Double {
            if wallDisplay {
                guard wallSound else { return 0 }
                let v = Double(min(100, max(0, wallVolume))) / 100
                return v * v
            }
            return otherSound ? 1 : 0
        }
    }

    /// One stored admin choice (core `DoorbellSetting`). The defaults are a doorbell without an entry: on, without a
    /// lock, the gong everywhere at full volume, no speakers.
    public struct Setting: Equatable, Sendable {
        public var entityId: String
        public var enabled = true
        public var lockEntity: String?
        public var wallSound = true
        public var wallVolume = 100
        public var otherSound = true
        /// The chime's tone before the admin switched it off, to give it back when it is switched on again.
        public var chimeTone: String?
        /// `media_player`s that play the gong when it rings (a Home Assistant automation, `DoorbellSpeakers`).
        public var speakers: [String] = []
        /// Their volume for the gong, 0–100.
        public var speakerVolume = 30

        public init(entityId: String) { self.entityId = entityId }

        /// Type-checked from a stored entry (core `sanitizeDoorbellSettings`); nil without a usable entity.
        init?(_ raw: JSONValue) {
            guard let o = raw.object, let entityId = o["entityId"]?.string, domain(entityId) != nil else { return nil }
            self.entityId = entityId
            enabled = o["enabled"] != .bool(false)
            lockEntity = o["lockEntity"]?.string.flatMap { $0.hasPrefix("lock.") ? $0 : nil }
            wallSound = o["wallSound"] != .bool(false)
            wallVolume = Self.volume(o["wallVolume"], 100)
            otherSound = o["otherSound"] != .bool(false)
            chimeTone = o["chimeTone"]?.string.flatMap { $0.isEmpty || $0 == "off" ? nil : $0 }
            for id in (o["speakers"]?.array ?? []).compactMap(\.string) where id.hasPrefix("media_player.") && !speakers.contains(id) { speakers.append(id) }
            speakerVolume = Self.volume(o["speakerVolume"], 30)
        }

        /// A number rounded into 0–100, anything else the default.
        private static func volume(_ v: JSONValue?, _ missing: Int) -> Int {
            guard let n = v?.number, n.isFinite else { return missing }
            return Int(min(100, max(0, n)).rounded())
        }

        var json: JSONValue {
            .object(["entityId": .string(entityId), "enabled": .bool(enabled), "lockEntity": lockEntity.map(JSONValue.string) ?? .null,
                     "wallSound": .bool(wallSound), "wallVolume": .number(Double(wallVolume)), "otherSound": .bool(otherSound),
                     "chimeTone": chimeTone.map(JSONValue.string) ?? .null, "speakers": .array(speakers.map(JSONValue.string)),
                     "speakerVolume": .number(Double(speakerVolume))])
        }
    }

    /// What the admin stores per found doorbell (GLOBAL `customization.doorbells`), type-checked
    /// (core `sanitizeDoorbellSettings`): entries without a usable entity are dropped, doubled ones keep the first.
    public static func settings(_ raw: JSONValue?) -> [Setting] {
        var seen: Set<String> = []
        return (raw?.array ?? []).compactMap(Setting.init).filter { seen.insert($0.entityId).inserted }
    }

    /// The admin's list with one doorbell changed, added when it had no entry yet (core `setDoorbellSetting`).
    static func setting(_ raw: JSONValue?, _ entityId: String, _ change: (inout Setting) -> Void) -> JSONValue {
        var list = settings(raw)
        let i = list.firstIndex { $0.entityId == entityId } ?? list.endIndex
        var next = i < list.endIndex ? list[i] : Setting(entityId: entityId)
        change(&next)
        next = Setting(next.json) ?? next // checked like what comes from outside
        if i < list.endIndex { list[i] = next } else { list.append(next) }
        // over what is stored: a newer HAPulse may keep more per doorbell than this app knows
        let stored = Dictionary((raw?.array ?? []).compactMap { e in e["entityId"]?.string.map { ($0, e.object ?? [:]) } }, uniquingKeysWith: { a, _ in a })
        return .array(list.map { s in .object((stored[s.entityId] ?? [:]).merging(s.json.object ?? [:]) { _, new in new }) })
    }

    /// The doorbells in use: the found ones the admin did not switch off, with their lock (core `resolveDoorbells`).
    public static func resolve(_ found: [Found], settings raw: JSONValue?) -> [Config] {
        let settings = Dictionary(settings(raw).map { ($0.entityId, $0) }, uniquingKeysWith: { a, _ in a })
        return found.compactMap { f in
            let s = settings[f.entityId]
            if s?.enabled == false { return nil }
            return Config(id: f.entityId, name: f.name, area: f.area, entityId: f.entityId, cameraId: f.cameraId,
                          quickReplyEntity: f.quickReplyEntity, lockEntity: s?.lockEntity ?? nil, autoCloseSec: autoCloseDefault,
                          wallSound: s?.wallSound ?? true, wallVolume: s?.wallVolume ?? 100, otherSound: s?.otherSound ?? true)
        }
    }
}

/// The doorbell on this device (web `doorbellStore.ts`): the ring window that is open, the rings known this session
/// (history of the last days and live), and up to when they have been seen here (kept on the device, never synced; a
/// fresh install starts now, so it does not report the last 10 days as missed).
@MainActor
@Observable
public final class DoorbellState {
    public struct Ring: Equatable, Sendable {
        public var doorbellId: String
        /// the first ring of this window (ms)
        public var at: Int64
        /// the newest ring while the window is open
        public var lastAt: Int64
        public var count: Int
        /// "Probeklingeln": only this device, never counted as a ring
        public var test: Bool
    }

    public private(set) var ring: Ring?
    /// Ring times per doorbell id, ascending.
    public private(set) var rings: [String: [Int64]] = [:]
    /// The list "Es hat geklingelt" is open.
    public var historyOpen = false
    public private(set) var seenAt: Int64

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var loaded: Set<String> = []
    static let seenKey = "hp.doorbell.seenAt"

    public init(defaults: UserDefaults = .standard, now: Date = .now) {
        self.defaults = defaults
        if let v = defaults.object(forKey: Self.seenKey) as? NSNumber {
            seenAt = v.int64Value
        } else {
            seenAt = Doorbell.ms(now)
            defaults.set(NSNumber(value: seenAt), forKey: Self.seenKey)
        }
    }

    /// A ring happened (counted for "missed").
    public func record(_ doorbellId: String, at: Int64) {
        rings[doorbellId] = Doorbell.merge(((rings[doorbellId] ?? []) + [at]).sorted())
    }

    /// The ring window came from a notification: the person has answered already. `open`: with "Öffnen".
    public struct Answer: Equatable, Sendable {
        public var open: Bool
        /// every tap is a new one
        public let id = UUID()
    }

    /// Until the window has taken it (`takeAnswer`).
    public private(set) var answer: Answer?

    /// Shows the ring window for a notification that was tapped; one that is open for this door stays as it is.
    public func answer(_ doorbellId: String, at: Int64, open: Bool) {
        if ring?.doorbellId != doorbellId || ring?.test == true {
            ring = Ring(doorbellId: doorbellId, at: at, lastAt: at, count: 1, test: false)
        }
        answer = Answer(open: open)
    }

    public func takeAnswer() -> Answer? {
        defer { answer = nil }
        return answer
    }

    /// Shows the ring window, or counts up the open one of the same door. false: it shows this very ring already (a
    /// tapped notification was quicker than Home Assistant).
    @discardableResult
    public func open(_ doorbellId: String, at: Int64, test: Bool = false) -> Bool {
        if var cur = ring, cur.doorbellId == doorbellId {
            if !test, !cur.test, abs(at - cur.lastAt) < 2000 { return false }
            cur.lastAt = at
            cur.count += 1
            cur.test = cur.test && test
            ring = cur
            return true
        }
        ring = Ring(doorbellId: doorbellId, at: at, lastAt: at, count: 1, test: test)
        return true
    }

    public func close() {
        ring = nil
        answer = nil
    }

    /// The history's rings; live rings that came before the answer stay.
    public func setRings(_ doorbellId: String, _ list: [Int64]) {
        rings[doorbellId] = Doorbell.merge((list + (rings[doorbellId] ?? [])).sorted())
    }

    /// Rings up to `at` (default now) count as seen on this device.
    public func markSeen(_ at: Int64? = nil, now: Date = .now) {
        seenAt = max(seenAt, at ?? Doorbell.ms(now))
        defaults.set(NSNumber(value: seenAt), forKey: Self.seenKey)
    }

    /// Rings not seen here yet, newest first; the rings of the window open right now are being seen (web `missedList`).
    public func missed(_ doorbells: [Doorbell.Config]) -> [(at: Int64, doorbell: Doorbell.Config)] {
        var out: [(at: Int64, doorbell: Doorbell.Config)] = []
        for d in doorbells {
            let showing = ring.flatMap { $0.doorbellId == d.id && !$0.test ? $0.at : nil } ?? .max
            for at in Doorbell.missed(rings[d.id] ?? [], seenAt: seenAt) where at < showing { out.append((at, d)) }
        }
        return out.sorted { $0.at > $1.at }
    }

    /// All known rings, newest first.
    public func all(_ doorbells: [Doorbell.Config]) -> [(at: Int64, doorbell: Doorbell.Config)] {
        doorbells.flatMap { d in (rings[d.id] ?? []).map { (at: $0, doorbell: d) } }.sorted { $0.at > $1.at }
    }

    /// Each doorbell's rings of the last `Doorbell.historyDays`, once per entity and session (web `useDoorbellHistory`).
    public func loadHistory(_ session: HomeSession, _ doorbells: [Doorbell.Config], now: Date = .now) async {
        let start = now.addingTimeInterval(-Double(Doorbell.historyDays) * 86_400)
        for d in doorbells {
            let key = "\(d.id)=\(d.entityId)"
            guard !loaded.contains(key) else { continue }
            loaded.insert(key)
            do {
                let rows = try await session.rawHistory(d.entityId, start: start)
                setRings(d.id, Doorbell.rings(d.entityId, history: rows))
            } catch {
                loaded.remove(key)
            }
        }
    }
}

extension HomeSession {
    /// An entity's states in the minimal shape (`s`, `lc`, `lu`), every change (web `fetchSensorHistory`).
    func rawHistory(_ id: String, start: Date) async throws -> JSONValue? {
        let res = try await client.command([
            "type": "history/history_during_period", "start_time": .string(ISO8601.string(start)),
            "entity_ids": .array([.string(id)]), "minimal_response": true, "no_attributes": true,
            "significant_changes_only": false,
        ])
        return res[id]
    }
}
