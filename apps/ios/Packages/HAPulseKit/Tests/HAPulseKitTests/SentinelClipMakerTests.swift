import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import SentinelKit

@MainActor
struct SentinelClipMakerTests {
    /// Answers in the order given per route; the last one stays.
    private actor Plugin: SentinelHTTP {
        private var answers: [String: [(Int, String)]] = [:]
        private(set) var asked: [String] = []
        func set(_ path: String, _ list: (Int, String)...) { answers[path] = list }

        func send(_ request: URLRequest) async throws -> (status: Int, contentType: String?, body: Data) {
            let path = request.url!.lastPathComponent
            asked.append(path)
            guard var list = answers[path], let first = list.first else { throw URLError(.cannotConnectToHost) }
            if list.count > 1 { list.removeFirst(); answers[path] = list }
            return (first.0, "application/json", Data(first.1.utf8))
        }
    }

    @MainActor private final class Clock { var now = 100_000_000.0 }
    private let plugin = Plugin(), clock = Clock()
    private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private static let started = #"{"id":"j1","from":1,"to":2,"filename":"Einfahrt.mp4","estBytes":9,"gaps":[]}"#

    /// Every wait for the next question takes `step` ms.
    private func make(step: Double = 700) -> SentinelClipMaker {
        SentinelClipMaker(client: SentinelClient(origin: "https://h", token: "t", http: plugin), camera: "33", folder: folder, now: { [clock] in clock.now }) { [clock] _ in
            await MainActor.run { clock.now += step }
            try Task.checkCancellation()
            await Task.yield()
        }
    }

    private func until(_ ok: () -> Bool) async {
        for _ in 0..<2000 where !ok() { try? await Task.sleep(for: .milliseconds(2)) }
        #expect(ok())
    }

    private func asked(_ path: String) async -> Int { await plugin.asked.count { $0 == path } }

    @Test("start, progress, file on the device; the plugin's copy goes, closing removes the device's")
    func theWholeWay() async throws {
        await plugin.set("export", (200, Self.started))
        await plugin.set("export-status", (200, #"{"id":"j1","state":"running","progress":0.5}"#), (200, #"{"id":"j1","state":"done","progress":1,"bytes":5}"#))
        await plugin.set("export-file", (200, "video"))
        await plugin.set("export-cancel", (200, "{}"))
        let m = make()
        m.start(playhead: nil, oldest: nil)
        m.moved(to: clock.now - 70_000)
        #expect(m.range == SentinelRange(from: clock.now - 70_000, to: clock.now - 10_000))
        m.create()
        #expect(m.busy && m.state == .starting)
        await until { if case .ready = m.state { true } else { false } }
        guard case .ready(let file, let size) = m.state else { return }
        #expect(file.lastPathComponent == "Einfahrt.mp4" && size == 5)
        #expect(try Data(contentsOf: file) == Data("video".utf8))
        await until { !m.busy }
        for _ in 0..<500 { if await asked("export-cancel") == 1 { break }; try await Task.sleep(for: .milliseconds(2)) }
        #expect(await asked("export-cancel") == 1)
        m.close()
        #expect(m.range == nil && m.state == .idle && !FileManager.default.fileExists(atPath: file.path))
    }

    @Test("closed while it runs or while it starts: the plugin stops the job")
    func closed() async throws {
        await plugin.set("export", (200, Self.started))
        await plugin.set("export-status", (200, #"{"id":"j1","state":"running","progress":0.1}"#))
        await plugin.set("export-cancel", (200, "{}"))
        let m = make()
        m.start(playhead: nil, oldest: nil)
        m.create()
        await until { if case .running = m.state { true } else { false } }
        m.close()
        #expect(m.state == .idle)
        m.start(playhead: nil, oldest: nil)
        m.create()
        m.close()
        for _ in 0..<500 { if await asked("export-cancel") >= 2 { break }; try await Task.sleep(for: .milliseconds(2)) }
        #expect(await asked("export-cancel") == 2)
        #expect(m.state == .idle && m.range == nil)
    }

    @Test("what the plugin refuses, with the number its text needs")
    func refused() async {
        let m = make()
        func answer(_ status: Int, _ body: String) async -> SentinelClipMaker.State {
            await plugin.set("export", (status, body))
            m.start(playhead: nil, oldest: nil)
            m.create()
            await until { !m.busy }
            return m.state
        }
        #expect(await answer(413, #"{"error":"too long","maxMs":1800000}"#) == .failed(.tooLong, number: 30))
        #expect(await answer(409, #"{"error":"stream change","at":123}"#) == .failed(.streamChange, number: 123))
        #expect(await answer(409, #"{"error":"stream change"}"#) == .failed(.failed, number: nil))
        #expect(await answer(429, #"{"error":"busy"}"#) == .failed(.busy, number: nil))
        #expect(await answer(200, "nonsense") == .failed(.failed, number: nil))
    }

    @Test("a lost answer is asked for again, a forgotten job or a minute of silence ends it")
    func lost() async {
        await plugin.set("export", (200, Self.started))
        await plugin.set("export-cancel", (200, "{}"))
        await plugin.set("export-status", (502, ""), (502, ""), (200, #"{"id":"j1","state":"done"}"#))
        await plugin.set("export-file", (404, #"{"error":"unknown export"}"#))
        var m = make()
        m.start(playhead: nil, oldest: nil)
        m.create()
        await until { !m.busy }
        #expect(m.state == .failed(.expired, number: nil))
        for (status, step, asks) in [(404, 700.0, 1), (502, 25_000.0, 3)] {
            await plugin.set("export-status", (status, ""))
            let before = await asked("export-status")
            m = make(step: step)
            m.start(playhead: nil, oldest: nil)
            m.create()
            await until { !m.busy }
            #expect(m.state == .failed(.failed, number: nil))
            #expect(await asked("export-status") - before == asks)
        }
    }

    @Test("begun at the picture with its end on the line; pulled back, it becomes the beginning")
    func begun() {
        let m = make()
        m.moved(to: 5)
        #expect(m.range == nil)
        m.start(playhead: 90_000_000, oldest: nil)
        #expect(m.range == SentinelRange(from: 90_000_000, to: 90_000_000) && m.line == 90_000_000 && m.edge == .to && m.untouched)
        m.moved(to: 90_075_000)
        #expect(m.range == SentinelRange(from: 90_000_000, to: 90_075_000) && m.edge == .to && !m.untouched)
        m.moved(to: 89_990_000)
        #expect(m.range == SentinelRange(from: 89_990_000, to: 90_000_000) && m.edge == .from && m.line == 89_990_000)
        // live and in the last seconds there is nothing ahead to pull to
        for playhead in [nil, clock.now - 15_000, clock.now - 3000] {
            m.start(playhead: playhead, oldest: nil)
            let at = min(playhead ?? .infinity, clock.now - 10_000)
            #expect(m.range == SentinelRange(from: at, to: at) && m.edge == .from)
        }
        m.start(playhead: 1000, oldest: 2000)
        #expect(m.range?.from == 2000)
    }

    @Test("the chosen edge follows the line and swaps when it passes the other")
    func edges() {
        let m = make()
        let at = m.start(with: SentinelEvent(id: "e", timestamp: 80_000_000, startTs: 79_998_000, endTs: 80_020_000, classes: ["person"]), oldest: nil)
        #expect(at == 79_993_000 && m.range == SentinelRange(from: 79_993_000, to: 80_025_000) && m.line == nil && m.edge == nil)
        m.moved(to: 5)
        #expect(m.range?.from == 79_993_000)
        m.choose(.from)
        #expect(m.line == 79_993_000 && m.untouched)
        m.moved(to: 79_995_000)
        #expect(m.range?.from == 79_995_000 && m.edge == .from && m.line == 79_995_000 && !m.untouched)
        m.moved(to: 80_040_000)
        #expect(m.range == SentinelRange(from: 80_025_000, to: 80_040_000) && m.edge == .to)
        // tapped again it stays
        m.choose(.to)
        #expect(m.edge == .to && m.line == 80_040_000)
    }
}
