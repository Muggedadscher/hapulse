import Foundation
import HAPulseKit
import Observation

/// What the overview "NVR" shows of a Sentinel (web `nvr/store.ts`): cameras, the latest events, the figures and the
/// events per hour. One store for all pages that show some of it. Old data stays on screen while an answer is missing;
/// without any, or when the access is gone (401, 403), the page says what is wrong.
@MainActor
@Observable
public final class SentinelOverviewStore {
    public enum Phase: Equatable, Sendable { case loading, ready, failed }

    public private(set) var phase: Phase = .loading
    public private(set) var cameras: [SentinelCamera] = []
    public private(set) var recent: [SentinelRecentEvent] = []
    public private(set) var stats: SentinelStats?
    public private(set) var histogram: [Int] = []
    /// The HTTP status of the last failed answer (0 = unreachable), nil after a good one.
    public private(set) var errorStatus: Int?
    /// the Sentinel the data belongs to
    @ObservationIgnored private var key: String?

    public init() {}

    /// The data on screen is not the newest.
    public var stale: Bool { phase == .ready && errorStatus != nil }

    /// One round. Another Sentinel starts from nothing; an answer that comes after the change is dropped, as is one that
    /// comes after the task was cancelled.
    public func refresh(_ client: SentinelClient) async {
        let mine = client.base + "|" + client.token
        if key != mine {
            key = mine
            phase = .loading
            cameras = []
            recent = []
            stats = nil
            histogram = []
            errorStatus = nil
        }
        do {
            async let c = client.cameras()
            async let r = client.recentEvents()
            async let s = client.stats()
            // optional (older servers have none): its failure must not empty everything else
            async let h = try? client.histogram()
            let (cams, events, figures, hours) = try await (c, r, s, h)
            guard key == mine, !Task.isCancelled else { return }
            if cameras != cams { cameras = cams }
            if recent != events { recent = events }
            if stats != figures { stats = figures }
            let buckets = hours?.buckets ?? []
            if histogram != buckets { histogram = buckets }
            errorStatus = nil
            phase = .ready
        } catch {
            guard key == mine, !Task.isCancelled, !(error is CancellationError) else { return }
            let status = (error as? SentinelHTTPError)?.status ?? 0
            errorStatus = status
            // old cameras must not pose as current once the access is gone
            if stats == nil || status == 401 || status == 403 {
                phase = .failed
                cameras = []
                recent = []
                stats = nil
                histogram = []
            }
        }
    }

    /// Refreshes at once and then every `seconds` until the task ends.
    public func run(_ client: SentinelClient, every seconds: Double = 10) async {
        while !Task.isCancelled {
            await refresh(client)
            try? await Task.sleep(for: .seconds(seconds))
        }
    }
}

/// The head of the overview (web `Hero`): the state in words and its tone, then four figures.
public struct SentinelTafel: Equatable, Sendable {
    public enum Tone: Sendable { case none, ok, warn, danger }

    public struct Figure: Equatable, Sendable, Identifiable {
        public let id: String
        public let icon: String
        public let label: String
        public let value: String
        public let unit: String?
        public let tone: Tone
    }

    /// The problems, each on its own (a line breaks between them), or the one good sentence.
    public let parts: [String]
    public let tone: Tone
    public let figures: [Figure]

    public init(cameras: [SentinelCamera], stats: SentinelStats, now: Double, _ l: Localizer) {
        let locale = l.locale.rawValue
        let stalled = cameras.count { $0.recordingState == .stalled }
        let online = cameras.count { $0.online || $0.recordingState == .stalled }
        let offline = max(0, stats.cameras - online)
        var problems: [String] = []
        if offline > 0 { problems.append(l.t("nvr.hero.offline", ["count": .number(Double(offline))])) }
        if stalled > 0 { problems.append(l.t("nvr.hero.stalled", ["count": .number(Double(stalled))])) }
        if stats.storageOk == false { problems = [l.t("nvr.hero.storageProblem")] }
        tone = problems.isEmpty ? .ok : .danger
        parts = problems.isEmpty ? [l.t("nvr.hero.allOnline")] : problems

        func count(_ n: Int) -> String { NumberFormat.format(Double(n), locale: locale, maxDecimals: 0, minDecimals: 0) }
        let forecast = SentinelStorageForecast(stats, now: now)
        let used = SentinelText.bytes(stats.bytes, locale: locale)
        // "14 Tage": the number large, the word small; anything else ("<1 Tag") stays whole
        let kept = forecast.spanDays == 0 ? "–" : SentinelText.days(forecast.spanDays, l)
        let split = kept.split(separator: " ", maxSplits: 1)
        let parted = split.count == 2 && split[0].allSatisfy(\.isNumber)
        figures = [
            Figure(id: "events", icon: "lucide.zap", label: l.t("nvr.hero.eventsToday"), value: count(stats.eventsToday), unit: nil, tone: .none),
            Figure(id: "recording", icon: "lucide.circle-dot", label: l.t("nvr.hero.recording"), value: "\(count(stats.recording))/\(count(stats.cameras))", unit: nil, tone: .none),
            Figure(id: "storage", icon: "lucide.hard-drive", label: l.t("nvr.hero.storageUsed"), value: used.value, unit: used.unit, tone: .none),
            Figure(id: "retention", icon: "lucide.calendar-clock", label: l.t("nvr.hero.retention"), value: parted ? String(split[0]) : kept,
                   unit: parted ? String(split[1]) : nil, tone: forecast.status == .unreachable ? .warn : .none),
        ]
    }
}

extension SentinelStats {
    /// Figures as wide as most, for the places of those still to come.
    public static func usual(cameras: Int, now: Double) -> SentinelStats {
        SentinelStats(cameras: cameras, recording: cameras, eventsToday: 88, segments: 88_888, bytes: 400e9, earliest: now - 14 * 86_400_000,
                      retentionDays: 14, diskFree: 500e9, diskTotal: 1000e9, minFreeBytes: 50e9)
    }
}

/// What is wrong with the cameras, as the cards on the overview and the security page say it (web `NvrHomeCard`): the
/// cameras without a picture, then the recordings that hang; empty = nothing.
public enum SentinelProblems {
    public static func parts(_ cameras: [SentinelCamera], _ l: Localizer) -> [String] {
        [("nvr.hero.offline", SentinelCamera.RecordingState.offline), ("nvr.hero.stalled", .stalled)].compactMap { key, state in
            let n = cameras.count { $0.recordingState == state }
            return n == 0 ? nil : l.t(key, ["count": .number(Double(n))])
        }
    }
}

extension SentinelCamera {
    /// "Live", "Offline", "Aufnahme hängt"; nil while recording is off (web `GlassCameras`).
    public func stateText(_ l: Localizer) -> String? {
        switch recordingState {
        case .ok: l.t("nvr.cameras.live")
        case .offline: l.t("nvr.cameras.offline")
        case .stalled: l.t("nvr.cameras.stalled")
        case .off: nil
        }
    }

    /// On a small tile only what is wrong, in one word: "Offline", "Hängt".
    public func shortProblem(_ l: Localizer) -> String? {
        switch recordingState {
        case .offline: l.t("nvr.cameras.offline")
        case .stalled: l.t("glas.nvr.stalledShort")
        case .ok, .off: nil
        }
    }

    /// "7 heute"
    public func eventsText(_ l: Localizer) -> String { l.t("nvr.cameras.eventsToday", ["count": .number(Double(eventsToday))]) }

    /// "7 heute · vor 4 min"
    public func todayText(now: Double, _ l: Localizer) -> String {
        [eventsText(l),
         lastEventTs.flatMap { $0 > 0 ? SentinelText.relative($0, now: now, l) : nil }].compactMap(\.self).joined(separator: " · ")
    }
}

extension SentinelText {
    /// The day in front of a time where "HH:MM" alone is ambiguous (web `fmtDayPrefix`): nil on the viewer's today (and
    /// for a clock running a bit ahead), the language's word for yesterday, else a short date ("3.10.", "10/3").
    public static func dayPrefix(_ ts: Double, now: Double, locale: Locale, calendar: Calendar = .current) -> String? {
        let day = calendar.startOfDay(for: Date(timeIntervalSince1970: ts / 1000))
        let today = calendar.startOfDay(for: Date(timeIntervalSince1970: now / 1000))
        guard day < today else { return nil }
        if calendar.date(byAdding: .day, value: -1, to: today) == day {
            var style = Date.RelativeFormatStyle(presentation: .named, unitsStyle: .wide)
            style.locale = locale
            style.calendar = calendar
            // a calendar day, not 24 hours: after the 23-hour day of spring that would be the day before yesterday
            return (calendar.date(byAdding: .day, value: -1, to: .now) ?? .now).formatted(style)
        }
        return day.formatted(Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).day().month(.defaultDigits))
    }

    /// What the storage card says below its rows (web `StorageCard`).
    public static func storageNote(_ st: SentinelStats, _ fc: SentinelStorageForecast, _ l: Localizer) -> String {
        let fits: I18nArg = .text(days(fc.fitsDays, l))
        switch fc.status {
        case .unreachable:
            let note = l.t("nvr.storage.note.unreachable", ["target": .number(st.retentionDays), "fits": fits])
            return fc.steady ? note : note + " " + l.t("nvr.storage.note.fullIn", ["days": .text(days(fc.fillsInDays, l))])
        case .reachable:
            return l.t(fc.spanDays >= st.retentionDays ? "nvr.storage.note.reachableAge" : "nvr.storage.note.reachableEvict", ["fits": fits])
        case .filling:
            return l.t("nvr.storage.note.filling", ["fillsIn": .text(days(fc.fillsInDays, l)), "fits": fits])
        case .unknown:
            return l.t("nvr.storage.note.unknown")
        }
    }

    /// Why there is nothing to show (web `NvrOverviewPage` `errorText`).
    public static func problem(_ status: Int, _ l: Localizer) -> String {
        switch status {
        case 401: l.t("nvr.error.unauthorized")
        case 0: l.t("glas.nvr.unreachableApp")
        default: l.t("nvr.error.http", ["status": .number(Double(status))])
        }
    }
}
