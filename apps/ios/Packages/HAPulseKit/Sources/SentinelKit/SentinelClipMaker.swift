import Foundation
import Observation

/// The clip mode of the camera page (web `CameraPage` clip state and `ClipBar`): the range with the edge that follows
/// the timeline's line, and the export as a job on the plugin until its file is on the device. A new range, closing or
/// leaving drops the job, also on the plugin.
@MainActor @Observable public final class SentinelClipMaker {
    public enum State: Equatable, Sendable {
        case idle
        case starting
        /// 0 … 1
        case running(Double)
        /// done on the plugin, on its way to the device
        case loading
        /// the file, its size in bytes
        case ready(URL, Double)
        /// `number` = minutes allowed (`tooLong`) or the moment the stream changes (`streamChange`)
        case failed(SentinelClipRules.ErrorKind, number: Double?)
    }

    /// nil = not in clip mode
    public private(set) var range: SentinelRange?
    /// The range was taken from an event that still runs.
    public private(set) var open = false
    /// The edge on the timeline's line.
    public private(set) var edge: SentinelClipRules.Edge?
    /// The edge on the line was not moved yet: time to say how.
    public private(set) var untouched = false
    public private(set) var state = State.idle
    /// The job as the plugin took it (gaps, a lowered end).
    public private(set) var job: SentinelExportStart?

    @ObservationIgnored private let client: SentinelClient
    @ObservationIgnored private let camera: String
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let now: @MainActor () -> Double
    @ObservationIgnored private let wait: @Sendable (Double) async throws -> Void
    @ObservationIgnored private var task: Task<Void, Never>?

    public init(client: SentinelClient, camera: String, folder: URL = .temporaryDirectory.appending(path: "clips"),
                now: @escaping @MainActor () -> Double = { Date().timeIntervalSince1970 * 1000 },
                wait: @escaping @Sendable (Double) async throws -> Void = { try await Task.sleep(for: .milliseconds($0)) }) {
        self.client = client
        self.camera = camera
        self.folder = folder
        self.now = now
        self.wait = wait
    }

    public var busy: Bool {
        switch state {
        case .starting, .running, .loading: true
        default: false
        }
    }

    // MARK: range

    /// The button: the clip begins at the picture and its end is on the line, to be pulled from there. At the live end
    /// nothing lies ahead: there it ends now, and its beginning is pulled.
    public func start(playhead: Double?, oldest: Double?) {
        let end = now() - SentinelClipRules.liveEdgeMs
        let at = max(min(playhead ?? end, end), oldest ?? -.infinity)
        drop()
        (range, open, line, untouched) = (SentinelRange(from: at, to: at), false, at, true)
        edge = end - at < SentinelClipRules.liveEdgeMs ? .from : .to
    }

    /// An event as a clip; the answer is where the video goes: the clip's start.
    public func start(with ev: SentinelEvent, oldest: Double?) -> Double {
        let r = SentinelClipRules.range(for: ev, now: now())
        take(SentinelClipRules.Proposal(range: SentinelClipRules.clamp(r.range, now: now(), oldest: oldest), open: r.open))
        return max(r.range.from, oldest ?? -.infinity)
    }

    private func take(_ p: SentinelClipRules.Proposal) {
        drop()
        (range, open, edge, line, untouched) = (p.range, p.open, nil, nil, false)
    }

    /// A tap on "Von" or "Bis": that edge goes onto the line and stays there until the other one is tapped (in the web a
    /// second tap lets it go, and pulling then changes nothing). Not while a clip is made.
    public func choose(_ e: SentinelClipRules.Edge) {
        guard let range, !busy else { return }
        (edge, line, untouched) = (e, e == .from ? range.from : range.to, true)
    }

    /// An edge to a time of its own (keys i and o).
    public func set(_ e: SentinelClipRules.Edge, to ts: Double) {
        guard let range, !busy else { return }
        drop()
        let new = SentinelClipRules.move(e, of: range, to: ts)
        (self.range, open, untouched) = (new.range, false, false)
        if edge != nil { (edge, line) = (new.edge, ts) }
    }

    /// Where the line has to be: at the active edge. nil = it follows the picture.
    public private(set) var line: Double?

    /// The finger moved the timeline: the active edge follows, and becomes the other one when it passes it.
    public func moved(to ts: Double) {
        guard let edge, let range, ts != line else { return }
        let new = SentinelClipRules.move(edge, of: range, to: ts)
        if new.range != range { drop() }
        (self.range, self.edge, open, line, untouched) = (new.range, new.edge, false, ts, false)
    }

    public func close() {
        drop()
        (range, edge, line, open, untouched) = (nil, nil, nil, false, false)
    }

    /// Forgets the job and its file, here and on the plugin.
    private func drop() {
        task?.cancel()
        task = nil
        if busy, let job { Task { [client] in await client.cancelExport(job.id) } }
        if case .ready(let file, _) = state { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        job = nil
        state = .idle
    }

    // MARK: export

    public func cancel() { drop() }

    public func create() {
        guard let range, !busy else { return }
        drop()
        (edge, line, untouched) = (nil, nil, false)
        state = .starting
        task = Task { await make(range) }
    }

    private func make(_ range: SentinelRange) async {
        do {
            // not cut short when the page closes meanwhile: the plugin's answer names the job to stop
            let start = try await Task { [client, camera] in try await client.startExport(camera: camera, range: range) }.value
            guard !Task.isCancelled else {
                await client.cancelExport(start.id)
                return
            }
            job = start
            state = .running(0)
            guard let done = try await finished(start) else { return }
            state = .loading
            let file = try await load(start, name: done.filename ?? start.filename)
            guard !Task.isCancelled else {
                try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
                return
            }
            let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.doubleValue
            state = .ready(file, size ?? done.bytes ?? start.estBytes ?? 0)
            // the plugin's copy is not needed any more
            await client.cancelExport(start.id)
        } catch {
            guard !Task.isCancelled else { return }
            fail(error)
        }
    }

    /// Asks until the job has ended; nil = cancelled. A lost answer is asked for again, for a minute at most.
    private func finished(_ start: SentinelExportStart) async throws -> SentinelExportStatus? {
        var heard = now()
        while true {
            try await wait(SentinelClipRules.pollMs)
            let status: SentinelExportStatus
            do { status = try await client.exportStatus(start.id) } catch let e as SentinelHTTPError {
                try Task.checkCancellation()
                let lost = now() - heard > SentinelClipRules.pollGiveUpMs
                guard lost || [401, 403, 404].contains(e.status) else { continue }
                if e.status != 404 { await client.cancelExport(start.id) }
                throw Failure()
            }
            try Task.checkCancellation()
            heard = now()
            switch status.state {
            case .running: state = .running(min(1, max(0, status.progress ?? 0)))
            case .done: return status
            case .failed: throw Failure()
            case .cancelled:
                state = .idle
                return nil
            }
        }
    }

    private struct Failure: Error {}

    /// Into a folder of its own, so the file keeps the name the plugin gave it.
    private func load(_ start: SentinelExportStart, name: String) async throws -> URL {
        let own = folder.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
        // a name, not a path
        let safe = name.replacing("/", with: "-")
        let file = own.appending(path: safe.isEmpty || safe.hasPrefix(".") ? "clip.mp4" : safe)
        do {
            try await client.download(client.exportFileURL(start.id), to: file)
            return file
        } catch {
            try? FileManager.default.removeItem(at: own)
            // the file is gone after a quarter of an hour
            if let e = error as? SentinelHTTPError, e.status == 404 { throw SentinelHTTPError(status: 404, path: e.path, code: "unknown export") }
            throw error
        }
    }

    private func fail(_ error: any Error) {
        guard let e = error as? SentinelHTTPError else {
            state = .failed(.failed, number: nil)
            return
        }
        var kind = SentinelClipRules.ErrorKind(status: e.status, code: e.code), number: Double?
        switch kind {
        case .tooLong: number = ((e.body?["maxMs"]?.number ?? SentinelClipRules.maxMs) / 60_000).rounded()
        case .streamChange:
            number = e.body?["at"]?.number
            // the text needs the time
            if number == nil { kind = .failed }
        default: break
        }
        state = .failed(kind, number: number)
    }
}
