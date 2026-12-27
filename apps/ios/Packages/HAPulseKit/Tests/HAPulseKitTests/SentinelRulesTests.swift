import Foundation
import Testing
@testable import HAPulseKit
@testable import SentinelKit

/// The camera page's rules against `@sentinel-nvr/web` (`Fixtures/sentinelRules.json`).
struct SentinelRulesTests {
    let g: JSONValue
    init() throws { g = try Golden.load("sentinelRules", as: JSONValue.self) }

    private func cases(_ key: String) throws -> [JSONValue] {
        let a = try #require(g[key]?.array)
        try #require(!a.isEmpty)
        return a
    }

    private func decode<T: Decodable>(_ v: JSONValue?, as: T.Type = T.self) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONEncoder().encode(#require(v)))
    }

    private func range(_ v: JSONValue?) throws -> SentinelRange {
        SentinelRange(from: try #require(v?["from"]?.number), to: try #require(v?["to"]?.number))
    }

    @Test func constants() throws {
        let c = try #require(g["constants"])
        typealias R = SentinelClipRules
        for (key, value) in [
            ("maxMs", R.maxMs), ("padMs", R.padMs), ("leadMs", R.leadMs), ("liveEdgeMs", R.liveEdgeMs),
            ("gapMs", R.gapMs), ("pollMs", R.pollMs), ("pollGiveUpMs", R.pollGiveUpMs), ("gapSnapMs", SentinelClips.gapSnapMs),
            ("minSpanMs", sentinelMinSpanMs), ("deadPolls", Double(SentinelRelay.deadPolls)), ("retries", Double(SentinelRelay.retries)),
            ("swapMs", SentinelStills.swapMs), ("markCapMs", SentinelStills.markCapMs), ("liftFrames", Double(SentinelStills.liftFrames)),
            ("liftFadeMs", SentinelStills.liftFadeMs), ("stillCapMs", SentinelStills.capMs),
        ] { #expect(c[key]?.number == value, "\(key)") }
        #expect(c["priority"]?.array?.compactMap(\.string) == SentinelEventClass.priority.map(\.rawValue))
        #expect(Set(SentinelEventClass.priority) == Set(SentinelEventClass.allCases))
        #expect(c["group"] == [.number(SentinelEventGroup.gap), .number(SentinelEventGroup.fill), .number(SentinelEventGroup.minStep)])
    }

    @Test func eventClassesSpanAndStart() throws {
        for c in try cases("events") {
            let ev: SentinelEvent = try decode(c["ev"]), now = try #require(c["now"]?.number)
            #expect(ev.knownClasses.map(\.rawValue) == c["classes"]?.array?.compactMap(\.string))
            #expect(ev.mainClass.rawValue == c["main"]?.string)
            // the filter knows no "truck": unknown classes are `motion` on both sides
            let off = Set(c["off"]?.array?.compactMap { $0.string.flatMap(SentinelEventClass.init(rawValue:)) } ?? [])
            #expect(ev.hidden(off: off) == c["hidden"]?.bool)
            let span = ev.span(now: now).map { JSONValue.object(["start": .number($0.start), "end": .number($0.end), "open": .bool($0.open)]) }
            #expect(span ?? .null == c["span"], "\(ev)")
            #expect(ev.playTs == c["play"]?.number)
            let clip = SentinelClipRules.range(for: ev, now: now)
            #expect(try clip.range == range(c["clip"]) && clip.open == c["clip"]?["open"]?.bool)
            // the short form of the overview answers the same
            let short = SentinelRecentEvent(camera: "1", cameraName: "x", ts: ev.timestamp, startTs: ev.startTs, endTs: ev.endTs, open: ev.open, classes: ev.classes, score: 0)
            #expect(short.playTs == ev.playTs && short.span(now: now) == ev.span(now: now) && short.knownClasses == ev.knownClasses)
        }
        for c in try cases("durations") { #expect(SentinelEvents.duration(c["ms"]!.number!) == c["out"]?.string) }
    }

    @Test func countsAndLabels() {
        let cyclist = SentinelEvent(id: "1", timestamp: 1, classes: ["car", "person"]), ring = SentinelEvent(id: "2", timestamp: 2, classes: ["ring"])
        #expect(SentinelEvents.counts([cyclist, ring, SentinelEvent(id: "3", timestamp: 3, classes: ["person"])]) == [.person: 2, .car: 1, .ring: 1])
        let de = Localizer(locale: .de)
        #expect(cyclist.label(de) == "\(de.t("nvr.class.person")), \(de.t("nvr.class.car"))")
        for l in AppLocale.allCases { for c in SentinelEventClass.allCases { #expect(!c.label(Localizer(locale: l)).hasPrefix("nvr.")) } }
    }

    @Test func storageForecast() throws {
        for c in try cases("storage") {
            let f = SentinelStorageForecast(try decode(c["st"]), now: c["now"]!.number!)
            #expect(JSONValue.object([
                "spanDays": .number(f.spanDays), "ratePerDay": .number(f.ratePerDay), "reserve": .number(f.reserve), "usableFree": .number(f.usableFree),
                "capacity": .number(f.capacity), "fitsDays": .number(f.fitsDays), "fillsInDays": .number(f.fillsInDays), "steady": .bool(f.steady),
                "other": .number(f.other), "status": .string(f.status.rawValue),
            ]) == c["out"])
        }
    }

    @Test func texts() throws {
        for c in try cases("bytes") {
            let out = SentinelText.bytes(c["b"]!.number!, locale: c["locale"]!.string!)
            #expect(out.value == c["out"]?["value"]?.string && out.unit == c["out"]?["unit"]?.string, "\(c)")
        }
        let l = Dictionary(uniqueKeysWithValues: AppLocale.allCases.map { ($0.rawValue, Localizer(locale: $0)) })
        for c in try cases("words") {
            let ago = c["ago"]!.number!, now = c["now"]!.number!, loc = try #require(l[c["locale"]!.string!])
            #expect(SentinelText.relative(now - ago, now: now, loc) == c["relative"]?.string)
            #expect(SentinelText.days(ago / 86_400_000, loc) == c["days"]?.string)
        }
    }

    @Test func daysAndWallClock() throws {
        for c in try cases("clock") {
            let clock = SentinelClock(try #require(TimeZone(identifier: c["tz"]!.string!)))
            func n(_ k: String) -> Double { c[k]!.number! }
            let ts = n("ts")
            #expect(clock.day(of: ts) == n("day"), "\(c["tz"]!) \(ts)")
            #expect(clock.addDays(ts, Int(n("n"))) == n("add"), "\(c["tz"]!) \(ts)")
            #expect(clock.dayEnd(ts) == n("end"))
            #expect(clock.at(ts, hour: Int(n("h")), minute: Int(n("m")), second: Int(n("s"))) == n("at"), "\(c["tz"]!) \(ts)")
            #expect(Double(clock.wallSeconds(ts)) == n("wall"))
            #expect(clock.ambiguous(ts) == c["ambiguous"]?.bool)
            #expect(clock.wallMarks(from: n("from"), to: n("to"), step: n("step")) == c["marks"]?.array?.compactMap(\.number), "\(c["tz"]!) \(ts) \(n("step"))")
            let nav = SentinelCameraRules.dateNav(day: n("day"), oldest: n("oldest"), today: n("today"), clock: clock)
            #expect(nav.prevDisabled == c["nav"]?["prevDisabled"]?.bool && nav.nextDisabled == c["nav"]?["nextDisabled"]?.bool)
        }
    }

    @Test func daysWithAClockChange() {
        let berlin = SentinelClock(TimeZone(identifier: "Europe/Berlin")!)
        let spring = 1_774_738_800_000.0, autumn = 1_792_879_200_000.0 // 29 March and 25 October 2026, 00:00
        #expect(berlin.day(of: spring) == spring && berlin.day(of: autumn) == autumn)
        #expect(berlin.dayEnd(spring) - spring == 23 * 3_600_000)
        #expect(berlin.dayEnd(autumn) - autumn == 25 * 3_600_000)
        #expect(berlin.wallMarks(from: spring, to: berlin.dayEnd(spring) - 1, step: 3_600_000).count == 23)
        #expect(berlin.wallMarks(from: autumn, to: berlin.dayEnd(autumn) - 1, step: 3_600_000).count == 24)
        #expect(berlin.ambiguous(berlin.at(autumn, hour: 2, minute: 30)))
        #expect(SentinelCameraRules.dateNav(day: spring, oldest: nil, today: spring, clock: berlin) == (false, true))
    }

    @Test func clips() throws {
        for c in try cases("clipCases") {
            let clips: [SentinelClip] = try decode(c["clips"]), next: [SentinelClip] = try decode(c["next"])
            let idx = Int(c["idx"]!.number!), r = try range(c)
            #expect(SentinelClips.runs(clips).map { [$0.from, $0.to] } == (try decode(c["runs"], as: [[Double]].self)))
            #expect(SentinelClips.index(at: c["ts"]!.number!, in: clips) ?? -1 == Int(c["at"]!.number!))
            #expect(SentinelClips.carry(idx, from: clips, to: next) == Int(c["carry"]!.number!))
            let cov = SentinelClipRules.coverage(clips, r)
            #expect(try cov.covered == c["coverage"]?["covered"]?.number && cov.gaps == decode(c["coverage"]?["gaps"], as: [SentinelRange].self))
            let h = SentinelClipRules.hints(r, clips: clips, now: c["now"]!.number!)
            #expect(JSONValue.object(["tooLong": .bool(h.tooLong), "noRecording": .bool(h.noRecording), "gaps": .bool(h.gaps),
                                      "endsAt": h.endsAt.map(JSONValue.number) ?? .null, "canCreate": .bool(h.canCreate)]) == c["hints"])
        }
    }

    @Test func mergedDays() throws {
        let berlin = SentinelClock(TimeZone(identifier: "Europe/Berlin")!)
        for c in try cases("merge") {
            var days: [Double: SentinelDay] = [:]
            for (k, v) in try #require(c["days"]?.object) { days[try #require(Double(k))] = try decode(v) }
            let m = SentinelMergedDays(days)
            #expect(m.clips.map(\.id) == c["clips"]?.array?.compactMap(\.string))
            #expect(m.events.map(\.timestamp) == c["events"]?.array?.compactMap(\.number))
            #expect(try m.motion == decode(c["motion"], as: [SentinelRange].self))
            #expect(m.codecs == c["codecs"]?.string)
            #expect(m.oldestDay == c["oldestDay"]?.number)
            #expect(SentinelCameraRules.events(m.events, on: c["midnight"]!.number!, clock: berlin) == Int(c["today"]!.number!))
        }
    }

    @Test func clipRanges() throws {
        for c in try cases("ranges") {
            let now = c["now"]!.number!, oldest = c["oldest"]?.number
            #expect(try SentinelClipRules.clamp(range(c), now: now, oldest: oldest, cap: c["cap"]!.bool!) == range(c["clamped"]))
            let edge = try #require(SentinelClipRules.Edge(rawValue: c["edge"]!.string!))
            let moved = SentinelClipRules.move(edge, of: try range(c), to: c["ts"]!.number!)
            #expect(try moved.range == range(c["moved"]?["range"]) && moved.edge.rawValue == c["moved"]?["edge"]?.string)
        }
        for c in try cases("errors") {
            #expect(SentinelClipRules.ErrorKind(status: Int(c["status"]!.number!), code: c["code"]?.string).rawValue == c["out"]?.string, "\(c)")
        }
    }

    @Test func timelineGroups() throws {
        for c in try cases("groups") {
            let px = c["px"]!.number!, vh = c["vh"]!.number!
            let out = SentinelEventGroup.groups(try decode(c["events"]), px: px).map { x in
                JSONValue.object(["ids": .array(x.events.map { .string($0.id) }), "cls": .string(x.mainClass.rawValue), "label": .string(x.countLabel),
                                  "zoom": x.zoom(px: px, height: vh, maxPx: vh / 120_000).map(JSONValue.number) ?? .null])
            }
            #expect(JSONValue.array(out) == c["out"])
            guard px > 0 else { continue }
            let now = c["now"]!.number!
            let drawn = SentinelEventGroup.groups(try decode(c["events"]), px: px, gap: SentinelEventGroup.capsule)
            let bars = SentinelEventGroup.bars(drawn, px: px, now: now, ref: now - 600_000), want = try #require(c["bars"]?.array)
            #expect(bars.count == want.count)
            for (b, w) in zip(bars, want) {
                #expect(abs(b.top - w.array![0].number!) < 1e-6 && abs(b.bottom - w.array![1].number!) < 1e-6)
            }
            // with the line around them two never touch
            for (a, b) in zip(bars, bars.dropFirst()) { #expect(b.top - a.bottom >= 3 - 1e-6) }
        }
        #expect(SentinelEventGroup(events: Array(repeating: SentinelEvent(id: "1", timestamp: 1, classes: []), count: 100)).countLabel == "99+")
        for c in try cases("refresh") {
            #expect(SentinelCameraRules.refreshAllowed(hidden: c["hidden"]!.bool!, gestureAt: c["gestureAt"]?.number, settling: c["settling"]!.bool!,
                                                       now: c["now"]!.number!) == c["out"]?.bool)
        }
    }

    @Test func playerDecisions() throws {
        for c in try cases("positions") {
            func n(_ k: String) -> Double { c[k]!.number! }
            let now = n("now")
            #expect(SentinelRelay.verdict(c["t"]?.number, fresh: c["fresh"]!.bool!, now: now, seekAt: n("seekAt"), seekTarget: n("target")).rawValue == c["verdict"]?.string)
            #expect(SentinelRelay.playhead(pos: n("pos"), at: n("at"), now: now, v: c["v"]?.number, rate: n("rate"), target: c["steer"]?.number) == n("playhead"))
            let start = SentinelRelay.start(drift: c["drift"]?.number, driftAge: n("age"), sinceFrame: n("since"))
            #expect(start.how.rawValue == c["start"]?["how"]?.string && start.drift == c["start"]?["drift"]?.number)
            let marker = Int(n("marker")), width = Int(n("width"))
            #expect(SentinelStills.isMarker(pending: c["pending"]!.bool!, marker: marker, width: width) == c["isMarker"]?.bool)
            #expect(SentinelStills.lift(marker: marker, shown: width).rawValue == c["lift"]?.string)
            #expect(Double(SentinelStills.avoid(shown: width, video: Int(n("video")))) == n("avoid"))
            let skip: JSONValue = switch SentinelSkip.target(live: c["live"]!.bool!, current: c["current"]?.number, by: n("by"), now: now) {
            case .to(let ts): .number(ts)
            case .live: "live"
            case .none: .null
            }
            #expect(skip == c["skip"])
        }
        for c in try cases("retries") { #expect(SentinelRelay.retry(afterFailure: Int(c["n"]!.number!)) == (c["out"]?.string == "retry")) }
    }

    @Test func scrubSettles() throws {
        var seen = Set<String>()
        for c in try cases("settles") {
            let target = c["target"]!.number!
            var s = SentinelSettle(pos: c["start"]!["pos"]!.number!, target: target, now: c["start"]!["now"]!.number!)
            for step in c["steps"]?.array ?? [] {
                let x = step["x"]!
                let prev = x["prev"]?["pos"]?.number.map { SentinelSettle.Sample.Poll(pos: $0, at: x["prev"]!["at"]!.number!) }
                let out = s.step(.init(pos: x["pos"]!.number!, at: x["at"]!.number!, rate: x["r"]?.number, prev: prev), target: target, now: step["now"]!.number!)
                #expect(out.rawValue == step["out"]?.string)
                seen.insert(out.rawValue)
            }
        }
        #expect(seen == ["arrived", "wait", "giveup"])
    }

    @Test func rooms() throws {
        let areas = try cases("areas").map { (id: $0["id"]!.string!, name: $0["name"]!.string!) }
        for c in try cases("suggest") { #expect(SentinelRooms.suggestArea(for: c["name"]!.string!, areas: areas) == c["out"]?.string, "\(c)") }
        let r = try #require(g["rooms"])
        let cams: [SentinelCamera] = try decode(r["cams"])
        let assigned = r["assigned"]!.object!.mapValues(\.string)
        #expect(SentinelRooms.cameras(cams, in: "a1", assigned: assigned).map(\.id) == r["ids"]?.array?.compactMap(\.string))
        #expect(SentinelRooms.activeCount(cams) == 1)
    }
}

struct SentinelRequestTests {
    @Test func dayOfAnOldServer() throws {
        func day(_ s: String) throws -> SentinelDay { try JSONDecoder().decode(SentinelDay.self, from: Data(s.utf8)) }
        #expect(try day("{}") == SentinelDay())
        let d = try day(#"{"clips":[{"id":"a","startTime":5}],"events":[{"timestamp":7,"boxes":[{"odd":1}]}],"motion":[[1,2]],"codecs":null}"#)
        #expect(d.clips.first?.segmentId == "a" && d.events.first?.id == "7" && d.events.first?.classes == [] && d.events.first?.boxes == nil)
        #expect(d.motion == [SentinelRange(from: 1, to: 2)] && !d.has("export"))
        let e = try day(#"{"events":[{"id":"evt-9","timestamp":9,"classes":["car"],"score":0.9,"source":"object","boxes":[{"class":"car","score":0.9,"box":[1,2,3,4],"nbox":[0,0,1,1],"ts":9}]}],"features":["export","frame"]}"#)
        #expect(e.events.first?.boxes?.first?.name == "car" && e.has("export") && e.has("frame"))
    }

    @Test func requests() async throws {
        let http = FakeSentinel()
        let c = SentinelClient(origin: "https://h:10443", token: "tok", http: http)
        let base = "https://h:10443/endpoint/@local/sentinel-nvr/public/"
        func last() async -> String? { await http.requests.last.map { "\($0.httpMethod ?? "") \($0.url?.absoluteString ?? "")" } }

        await http.set("api/events-histogram", 200, #"{"buckets":[0,3]}"#)
        #expect(try await c.histogram(tz: "Europe/Berlin").buckets == [0, 3])
        #expect(await last() == "GET \(base)api/events-histogram?tz=Europe%2FBerlin&token=tok")

        await http.set("api/clips", 200, #"{"clips":[{"id":"b","startTime":9},{"id":"a","startTime":5}]}"#)
        #expect(try await c.day(camera: "3 3", SentinelRange(from: 1, to: 9)).clips.map(\.id) == ["a", "b"])
        #expect(await last() == "GET \(base)api/clips?camera=3%203&start=1&end=9&token=tok")

        await http.set("api/export", 202, #"{"id":"x1","camera":"33","from":1,"to":2,"clipped":true,"durationMs":1,"segments":1,"gaps":[[1,2]],"estBytes":5,"filename":"Hof.mp4"}"#)
        let job = try await c.startExport(camera: "33", range: SentinelRange(from: 1.4, to: 2.5), tz: "UTC")
        #expect(job.id == "x1" && job.gaps == [SentinelRange(from: 1, to: 2)] && job.filename == "Hof.mp4")
        #expect(await last() == "POST \(base)api/export?camera=33&from=1&to=3&tz=UTC&token=tok")

        await http.set("api/export-status", 200, #"{"id":"x1","state":"done","progress":1,"bytes":7,"filename":"Hof.mp4","expiresAt":99}"#)
        #expect(try await c.exportStatus("x1").state == .done)
        await http.set("api/export-cancel", 204, "")
        #expect(await c.cancelExport("x1"))
        #expect(await last() == "POST \(base)api/export-cancel?id=x1&token=tok")

        await http.set("api/export", 413, #"{"error":"too long","maxMs":1800000}"#)
        await #expect(throws: SentinelHTTPError(status: 413, path: "api/export?camera=33&from=1&to=2", code: "too long",
                                                body: ["error": "too long", "maxMs": 1_800_000])) {
            try await c.startExport(camera: "33", range: SentinelRange(from: 1, to: 2), tz: nil)
        }
        await http.set("api/export-cancel", 404, #"{"error":"unknown export"}"#)
        #expect(await c.cancelExport("x2") == false)

        #expect(c.frameURL(camera: "33", ts: 17.6) == "\(base)api/frame?camera=33&ts=18&w=1280&token=tok")
        #expect(c.liveMJPEGURL(camera: "33") == "\(base)api/live?camera=33&token=tok")
        #expect(c.segmentURL("a/b") == "\(base)api/segment?id=a%2Fb&token=tok")
    }
}
