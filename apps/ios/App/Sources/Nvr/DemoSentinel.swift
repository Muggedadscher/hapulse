#if DEBUG
import HAPulseKit
import SentinelKit
import UIKit

/// A Sentinel for screenshots and UI tests (`-hp-nvr busy|calm|offline|setup`): answers like the plugin, with drawn pictures.
struct DemoSentinel: SentinelHTTP {
    enum Look: String, Sendable {
        /// four cameras: one offline, one whose recording hangs, a day of events
        case busy
        /// one camera with a long name, nothing happened
        case calm
        /// no answer
        case offline
        /// not connected yet; the window's address then has the cameras of `busy`, the password "falsch" is refused
        case setup
    }

    let look: Look

    private struct Camera { let id, name: String; let night: Bool; let online, stalled: Bool }

    private var cameras: [Camera] {
        look == .calm ? [Camera(id: "1", name: "Terrasse hinten beim Gartenhaus", night: true, online: true, stalled: false)]
            // the demo doorbell (`-hp-doorbell`) finds its camera by the name
            : [Camera(id: "1", name: LaunchOptions.current.doorbell == nil ? "Einfahrt" : "Klingel Haustür", night: false, online: true, stalled: false),
               Camera(id: "2", name: "Garage", night: true, online: true, stalled: false),
               Camera(id: "3", name: "Carport", night: false, online: false, stalled: false),
               Camera(id: "4", name: "Hof", night: false, online: false, stalled: true)]
    }

    /// minutes ago, camera, classes
    private static let happened: [(Double, String, [String])] = [
        (4, "1", ["person"]), (26, "1", ["car"]), (41, "4", ["person"]), (58, "1", ["person", "car"]), (97, "2", ["animal"]),
        (133, "1", ["car"]), (171, "1", ["person"]), (198, "4", ["car"]), (240, "2", ["person"]), (276, "1", ["package", "person"]), (330, "1", ["car"]),
    ]

    func send(_ request: URLRequest) async throws -> (status: Int, contentType: String?, body: Data) {
        guard look != .offline, let url = request.url, let c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { throw URLError(.cannotConnectToHost) }
        if let wait = LaunchOptions.current.energyWait { try? await Task.sleep(for: .seconds(wait)) }
        func query(_ name: String) -> String? { c.queryItems?.first { $0.name == name }?.value }
        let now = Date.now.timeIntervalSince1970 * 1000
        let events = look == .calm ? [] : Self.happened
        func json(_ v: JSONValue) throws -> (status: Int, contentType: String?, body: Data) { (200, "application/json", try JSONEncoder().encode(v)) }
        switch url.lastPathComponent {
        case "token-exchange":
            let wrong = request.httpBody.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) }?["password"] == "falsch"
            return wrong ? (401, nil, Data()) : try json(.object(["token": "demo"]))
        case "cameras":
            return try json(.array(cameras.map { cam in
                let mine = events.filter { $0.1 == cam.id }
                var o: JSONObject = ["id": .string(cam.id), "name": .string(cam.name), "recording": true, "online": .bool(cam.online),
                                     "stalled": .bool(cam.stalled), "eventsToday": .number(Double(mine.count))]
                // the doorbell has a speaker
                if cam.id == "1", look == .busy, LaunchOptions.current.doorbell != nil { o["intercom"] = true }
                if let last = mine.first { o["lastEventTs"] = .number(now - last.0 * 60_000) }
                return .object(o)
            }))
        case "recent-events":
            return try json(.array(events.map { e in
                let ts = now - e.0 * 60_000
                return .object(["camera": .string(e.1), "cameraName": .string(cameras.first { $0.id == e.1 }?.name ?? ""), "ts": .number(ts),
                                "startTs": .number(ts - 2000), "endTs": .number(ts + 22_000), "classes": .array(e.2.map(JSONValue.string)), "score": .number(0.86)])
            }))
        case "clips":
            // recordings without a gap up to now, the events of this camera
            let from = query("start").flatMap(Double.init) ?? now, to = min(query("end").flatMap(Double.init) ?? now, now)
            let clips = stride(from: from, to: max(from, to), by: 3_600_000).map { t in
                JSONValue.object(["id": .string("\(Int(t))"), "startTime": .number(t), "duration": .number(min(3_600_000, to - t))])
            }
            let own = events.filter { $0.1 == query("camera") }.map { (now - $0.0 * 60_000, $0.2, $0.0) }.filter { $0.0 >= from && $0.0 < to }
            return try json(.object(["clips": .array(clips), "motion": .array(own.map { .array([.number($0.0 - 2000), .number($0.0 + 24_000)]) }),
                                     "features": ["frame", "export"], "events": .array(own.map { ts, classes, ago in
                var o: JSONObject = ["id": .string("\(Int(ts))"), "timestamp": .number(ts), "startTs": .number(ts - 2000), "classes": .array(classes.map(JSONValue.string)), "score": .number(0.86)]
                if ago < 5 { o["open"] = true } else { o["endTs"] = .number(ts + 22_000) }
                return .object(o)
            })]))
        case "stats":
            let recording = cameras.filter { $0.online && !$0.stalled }.count
            return try json(.object(["cameras": .number(Double(cameras.count)), "recording": .number(Double(recording)),
                                     "eventsToday": .number(Double(events.count)), "segments": .number(61_342), "bytes": .number(912_043_225_907),
                                     "earliest": .number(now - 14.2 * 86_400_000), "retentionDays": .number(14), "diskFree": .number(2_418_926_614_118),
                                     "diskTotal": .number(3_848_934_612_992), "minFreeBytes": .number(99_965_162_291)]))
        case "events-histogram":
            var buckets = [Double](repeating: 0, count: 24)
            for e in events { buckets[Calendar.current.component(.hour, from: Date(timeIntervalSince1970: now / 1000 - e.0 * 60))] += 1 }
            return try json(.object(["buckets": .array(buckets.map(JSONValue.number))]))
        case "snapshot", "evthumb", "evframe", "frame", "thumb":
            let night = cameras.first { $0.id == query("camera") }?.night ?? false
            return (200, "image/jpeg", Self.picture(night: night))
        case "export":
            // the job is its own clock: ready two seconds after its start
            return try json(.object(["id": .string("\(Int(now))"), "from": .number(query("from").flatMap(Double.init) ?? now), "to": .number(query("to").flatMap(Double.init) ?? now),
                                     "gaps": .array([]), "estBytes": .number(8_400_000), "filename": "Einfahrt.mp4"]))
        case "export-status":
            let part = (now - (query("id").flatMap(Double.init) ?? 0)) / 2000
            return try json(.object(["id": .string(query("id") ?? ""), "state": part < 1 ? "running" : "done", "progress": .number(min(1, part))]))
        case "export-file":
            return (200, "video/mp4", Data(count: 8_400_000))
        case "export-cancel":
            return try json(.object([:]))
        default:
            return (404, nil, Data())
        }
    }

    /// A drawn house at a road, by day in colour, at night like an infrared camera.
    private static func picture(night: Bool) -> Data {
        let size = CGSize(width: 960, height: 720)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.8) { ctx in
            func fill(_ day: (CGFloat, CGFloat, CGFloat), _ gray: CGFloat, _ r: CGRect) {
                (night ? UIColor(white: gray, alpha: 1) : UIColor(red: day.0, green: day.1, blue: day.2, alpha: 1)).setFill()
                ctx.fill(r)
            }
            fill((0.70, 0.82, 0.92), 0.10, CGRect(x: 0, y: 0, width: 960, height: 300))
            fill((0.36, 0.50, 0.32), 0.16, CGRect(x: 0, y: 290, width: 960, height: 60))
            fill((0.66, 0.63, 0.57), 0.22, CGRect(x: 0, y: 350, width: 960, height: 370))
            fill((0.79, 0.72, 0.60), 0.36, CGRect(x: 610, y: 130, width: 270, height: 230))
            fill((0.50, 0.29, 0.24), 0.28, CGRect(x: 595, y: 105, width: 300, height: 34))
            fill((0.27, 0.33, 0.38), 0.04, CGRect(x: 650, y: 190, width: 60, height: 50))
            fill((0.27, 0.33, 0.38), 0.04, CGRect(x: 780, y: 190, width: 60, height: 50))
            fill((0.42, 0.27, 0.22), 0.12, CGRect(x: 720, y: 260, width: 52, height: 100))
            fill((0.88, 0.88, 0.86), 0.42, CGRect(x: 90, y: 470, width: 310, height: 26))
        }
    }
}
#endif
