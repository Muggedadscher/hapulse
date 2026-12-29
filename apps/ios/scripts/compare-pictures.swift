// [fork] Trial: the same pictures from two runs side by side: `xcrun swift scripts/compare-pictures.swift <xcui> <inapp> <out>`.
// The strip of the status bar is left out (it is not the app's). Writes the ten that differ most next to each other.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let (a, b, out) = (CommandLine.arguments[1], CommandLine.arguments[2], CommandLine.arguments[3])
func load(_ path: String) -> CGImage? {
    guard let s = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(s, 0, nil)
}
func pixels(_ i: CGImage, _ w: Int, _ h: Int) -> [UInt8] {
    var d = [UInt8](repeating: 0, count: w * h * 4)
    d.withUnsafeMutableBytes { p in
        let c = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.interpolationQuality = .medium
        c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    return d
}
func names(_ dir: String) -> Set<String> {
    Set(((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasSuffix(".png") && !$0.hasPrefix("fail-") })
}
let (na, nb) = (names(a), names(b))
print("only in the first: \(na.subtracting(nb).sorted().joined(separator: ", "))")
print("only in the second: \(nb.subtracting(na).sorted().joined(separator: ", "))")
var rows: [(name: String, share: Double)] = []
let lock = NSLock()
let both = na.intersection(nb).sorted()
DispatchQueue.concurrentPerform(iterations: both.count) { k in
    autoreleasepool {
        guard let x = load(a + "/" + both[k]), let y = load(b + "/" + both[k]) else { return }
        let w = x.width / 3, h = x.height / 3
        var share = 1.0
        if abs(x.width * y.height - x.height * y.width) < x.width * 4 {
            let (p, q) = (pixels(x, w, h), pixels(y, w, h))
            var off = 0
            let top = 60 * w * 4
            for i in stride(from: top, to: p.count, by: 4)
                where abs(Int(p[i]) - Int(q[i])) > 24 || abs(Int(p[i + 1]) - Int(q[i + 1])) > 24 || abs(Int(p[i + 2]) - Int(q[i + 2])) > 24 { off += 1 }
            share = Double(off) / Double((p.count - top) / 4)
        }
        lock.lock(); rows.append((both[k], share)); lock.unlock()
    }
}
rows.sort { $0.share > $1.share }
for (limit, text) in [(0.001, "alike (under 0.1 %)"), (0.01, "0.1 to 1 %"), (0.05, "1 to 5 %"), (2, "over 5 %")] {
    let low = limit == 0.001 ? -1 : limit == 0.01 ? 0.001 : limit == 0.05 ? 0.01 : 0.05
    print("\(text): \(rows.filter { $0.share >= low && $0.share < limit }.count)")
}
for r in rows where r.share >= 0.001 { print(String(format: "%6.2f %% %@", r.share * 100, r.name)) }
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
for r in rows.prefix(10) where r.share >= 0.001 {
    guard let x = load(a + "/" + r.name), let y = load(b + "/" + r.name) else { continue }
    let w = x.width / 2, h = x.height / 2
    let c = CGContext(data: nil, width: w * 2 + 20, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.draw(x, in: CGRect(x: 0, y: 0, width: w, height: h))
    c.draw(y, in: CGRect(x: w + 20, y: 0, width: w, height: h))
    if let i = c.makeImage(), let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out + "/" + r.name) as CFURL, UTType.png.identifier as CFString, 1, nil) {
        CGImageDestinationAddImage(d, i, nil)
        CGImageDestinationFinalize(d)
    }
}
