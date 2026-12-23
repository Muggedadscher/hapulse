import Foundation
import HAPulseKit

/// The storage card's forecast (`sentinelStorageForecast`, the maths of Sentinel's own status page).
public struct SentinelStorageForecast: Equatable, Sendable {
    public enum Status: String, Sendable { case unknown, unreachable, reachable, filling }

    /// days spanned by the archive
    public var spanDays: Double
    /// bytes per day (0 until an hour of footage exists)
    public var ratePerDay: Double
    /// free-space reserve, at most the disk size
    public var reserve: Double
    /// free bytes above the reserve
    public var usableFree: Double
    /// archive + usable free
    public var capacity: Double
    /// days the archive can grow to (0 = unknown)
    public var fitsDays: Double
    /// days until the reserve is reached (0 = unknown)
    public var fillsInDays: Double
    /// the disk is effectively full
    public var steady: Bool
    /// bytes used by something else
    public var other: Double
    public var status: Status

    public init(_ st: SentinelStats, now: Double) {
        spanDays = st.earliest.map { $0 == 0 ? 0 : max(0, (now - $0) / SentinelClock.dayMs) } ?? 0
        ratePerDay = spanDays >= 1.0 / 24 ? st.bytes / max(spanDays, 1.0 / 24) : 0
        reserve = min(st.minFreeBytes, st.diskTotal)
        usableFree = max(0, st.diskFree - reserve)
        capacity = st.bytes + usableFree
        fitsDays = ratePerDay != 0 ? capacity / ratePerDay : 0
        fillsInDays = ratePerDay != 0 ? usableFree / ratePerDay : 0
        steady = usableFree < 0.02 * st.diskTotal
        other = max(0, st.diskTotal - st.diskFree - st.bytes)
        if ratePerDay == 0 { status = .unknown }
        else if fitsDays < st.retentionDays * 0.95 { status = .unreachable }
        else if steady || spanDays >= st.retentionDays { status = .reachable }
        else { status = .filling }
    }
}

public enum SentinelText {
    /// Byte size in binary steps with the language's decimal separator (`sentinelHumanBytes`): "7,7" + "GB".
    public static func bytes(_ b: Double, locale: String) -> (value: String, unit: String) {
        guard b > 0 else { return ("0", "B") }
        let units = ["B", "KB", "MB", "GB", "TB"]
        let i = min(units.count - 1, max(0, Int((log(b) / log(1024)).rounded(.down))))
        let digits = i == 0 ? 0 : 1
        return (NumberFormat.format(b / pow(1024, Double(i)), locale: locale, maxDecimals: digits, minDecimals: digits), units[i])
    }

    /// "gerade eben", "vor 4 min", "vor 2 h", … (web `fmtRelative`).
    public static func relative(_ ts: Double, now: Double, _ l: Localizer) -> String {
        let s = max(0, (now - ts) / 1000)
        func n(_ per: Double) -> [String: I18nArg] { ["n": .number((s / per + 0.5).rounded(.down))] }
        if s < 60 { return l.t("nvr.time.justNow") }
        if s < 3600 { return l.t("nvr.time.minAgo", n(60)) }
        if s < 86_400 { return l.t("nvr.time.hAgo", n(3600)) }
        return l.t("nvr.time.dAgo", n(86_400))
    }

    /// "<1 Tag", "1 Tag", "12 Tage" (web `fmtDays`).
    public static func days(_ d: Double, _ l: Localizer) -> String {
        d < 1 ? l.t("nvr.time.lessThanDay") : l.t("nvr.time.days", ["count": .number((d + 0.5).rounded(.down))])
    }
}
