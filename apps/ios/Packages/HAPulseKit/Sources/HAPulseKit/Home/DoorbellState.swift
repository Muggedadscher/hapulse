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

    /// One stored admin choice (core `DoorbellSetting`, the fields the app uses).
    public struct Setting: Equatable, Sendable {
        public var entityId: String
        public var enabled: Bool
        public var lockEntity: String?
        public var wallSound: Bool
        public var wallVolume: Int
        public var otherSound: Bool
    }

    /// What the admin stores per found doorbell (GLOBAL `customization.doorbells`), type-checked
    /// (core `sanitizeDoorbellSettings`): entries without a usable entity are dropped, doubled ones keep the first.
    public static func settings(_ raw: JSONValue?) -> [Setting] {
        var out: [Setting] = []
        var seen: Set<String> = []
        for item in raw?.array ?? [] {
            guard let o = item.object else { continue }
            let entityId = o["entityId"]?.string ?? ""
            guard domain(entityId) != nil, !seen.contains(entityId) else { continue }
            seen.insert(entityId)
            let lock = o["lockEntity"]?.string.flatMap { $0.hasPrefix("lock.") ? $0 : nil }
            // core `volume`: a number rounded into 0–100, anything else the default 100
            let volume = o["wallVolume"]?.number.flatMap { $0.isFinite ? Int(min(100, max(0, $0)).rounded()) : nil } ?? 100
            out.append(Setting(entityId: entityId, enabled: o["enabled"] != .bool(false), lockEntity: lock,
                               wallSound: o["wallSound"] != .bool(false), wallVolume: volume,
                               otherSound: o["otherSound"] != .bool(false)))
        }
        return out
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

    /// Shows the ring window, or counts up the open one of the same door.
    public func open(_ doorbellId: String, at: Int64, test: Bool = false) {
        if var cur = ring, cur.doorbellId == doorbellId {
            cur.lastAt = at
            cur.count += 1
            cur.test = cur.test && test
            ring = cur
            return
        }
        ring = Ring(doorbellId: doorbellId, at: at, lastAt: at, count: 1, test: test)
    }

    public func close() { ring = nil }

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
