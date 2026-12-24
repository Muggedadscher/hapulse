import Foundation
import HAPulseKit

/// Sentinel's cameras in the rooms of Home Assistant (web `apps/dashboard/src/nvr/cameraSource.ts`).
public enum SentinelRooms {
    /// The cameras an admin has assigned to an area, in Sentinel's order (`camerasForArea`).
    public static func cameras(_ cameras: [SentinelCamera], in area: String, assigned: [String: String?]) -> [SentinelCamera] {
        cameras.filter { assigned[$0.id] == .some(area) }
    }

    /// Active cameras for the security counters: online and the recording does not hang (`useCameraCount`).
    public static func activeCount(_ cameras: [SentinelCamera]) -> Int { cameras.count { $0.online && $0.stalled != true } }

    /// Suggests an area by name: the longest area name contained in the camera name ("Kamera Pool" → "Pool"), else the
    /// one area name that contains the camera name; nil = no idea (`suggestArea`).
    public static func suggestArea(for camera: String, areas: [(id: String, name: String)]) -> String? {
        let bare = normalized(camera)
        let cam = " \(bare) "
        var best: (id: String, length: Int)?
        for a in areas {
            let n = normalized(a.name)
            if !n.isEmpty, cam.contains(" \(n) "), n.count > best?.length ?? 0 { best = (a.id, n.count) }
        }
        if let best { return best.id }
        if bare.count < 3 { return nil }
        let hits = areas.filter { " \(normalized($0.name)) ".contains(cam) }
        return hits.count == 1 ? hits[0].id : nil
    }

    /// Lower case, German umlauts spelled out ("Buero" = "Büro"), accents dropped, everything else but a–z and 0–9 one space.
    static func normalized(_ s: String) -> String {
        var spelled = String.UnicodeScalarView()
        for u in s.lowercased().unicodeScalars {
            switch u {
            case "ä": spelled.append(contentsOf: "ae".unicodeScalars)
            case "ö": spelled.append(contentsOf: "oe".unicodeScalars)
            case "ü": spelled.append(contentsOf: "ue".unicodeScalars)
            case "ß": spelled.append(contentsOf: "ss".unicodeScalars)
            default: spelled.append(u)
            }
        }
        var words: [String] = [], word = ""
        for u in String(spelled).decomposedStringWithCanonicalMapping.unicodeScalars where !(0x300...0x36F).contains(u.value) {
            if ("a"..."z").contains(u) || ("0"..."9").contains(u) { word.unicodeScalars.append(u) } else if !word.isEmpty { words.append(word); word = "" }
        }
        if !word.isEmpty { words.append(word) }
        return words.joined(separator: " ")
    }
}
