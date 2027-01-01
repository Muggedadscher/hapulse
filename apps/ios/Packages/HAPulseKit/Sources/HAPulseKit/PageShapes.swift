/// How a finished page looks, without anything one could read: its surfaces, and as grey shapes what stands on them (a text
/// as a bar, symbols, buttons, pictures and charts in their outline). Found in a picture of the page on a clear ground, so it
/// fits every page as it is at that moment. The app keeps it for the next start (`PageMemory`).
public struct PageShapes: Equatable, Sendable {
    /// In pixels; `scale` of them make a point.
    public var width: Int
    public var height: Int
    public var scale: Double
    /// How much of each pixel is a card's surface, and how much is grey. Row by row.
    public var surface: [UInt8]
    public var ink: [UInt8]
    /// A large surface in a colour of its own (what plays): in points. What stands on it is not known.
    public var own: Frame?

    public struct Frame: Codable, Equatable, Sendable {
        public var x: Double, y: Double, width: Double, height: Double
    }

    public init(width: Int, height: Int, scale: Double, surface: [UInt8], ink: [UInt8], own: Frame?) {
        (self.width, self.height, self.scale, self.surface, self.ink, self.own) = (width, height, scale, surface, ink, own)
    }

    /// - Parameters:
    ///   - pixels: red, green, blue, alpha (premultiplied), row by row; clear where the page's ground shows
    ///   - card: the surfaces' colour
    ///   - own: the page has a large surface in a colour of its own, which is left out (`own`)
    public init(pixels: [UInt8], width: Int, height: Int, scale: Double, card: (UInt8, UInt8, UInt8), own: Bool = false) {
        let find = Finder(pixels: pixels, width: width, height: height, scale: scale, card: card, looksForOwn: own)
        self.init(width: width, height: height, scale: scale, surface: find.surface, ink: find.grey, own: find.own)
    }
}

/// A piece of a row.
private struct Run {
    var y: Int, from: Int, to: Int
}

private struct Finder {
    let width: Int, height: Int, scale: Double
    var surface: [UInt8]
    var grey: [UInt8]
    var own: PageShapes.Frame?

    /// Gaps between the letters and words of a line.
    private static let gap = 6.0
    /// The surface's own edge, half see-through.
    private static let edge = 1.5

    init(pixels: [UInt8], width: Int, height: Int, scale: Double, card: (UInt8, UInt8, UInt8), looksForOwn: Bool) {
        (self.width, self.height, self.scale) = (width, height, scale)
        let count = width * height
        surface = [UInt8](repeating: 0, count: count)
        grey = surface
        guard count > 0, pixels.count >= count * 4 else { return }

        // what is there at all, and where the card's own colour shows
        var there = [Bool](repeating: false, count: count), plain = there
        for i in 0..<count {
            let p = i * 4, alpha = pixels[p + 3]
            there[i] = alpha >= 90 // less is a shadow
            plain[i] = alpha >= 250 && Self.near(pixels[p], card.0) && Self.near(pixels[p + 1], card.1) && Self.near(pixels[p + 2], card.2)
        }
        var ink = [Bool](repeating: false, count: count)
        for runs in pieces(there) {
            let box = Box(runs), wide = Double(box.width) / scale, high = Double(box.height) / scale
            var all = 0, free = 0
            for run in runs {
                all += run.to - run.from
                for i in row(run) where plain[i] { free += 1 }
            }
            if looksForOwn, own == nil, wide > 280, high > 200, free * 50 < all {
                own = PageShapes.Frame(x: Double(box.left) / scale, y: Double(box.top) / scale, width: wide, height: high)
                continue
            }
            guard wide > 40, high > 24, free * 12 > all else {
                for run in runs { for i in row(run) { ink[i] = true } }
                continue
            }
            for run in runs { for i in row(run) { surface[i] = pixels[i * 4 + 3] } }
            inner(runs, box) { ink[$0] = !plain[$0] }
        }
        for runs in pieces(joined(ink)) { draw(runs, ink) }
    }

    private static func near(_ a: UInt8, _ b: UInt8) -> Bool { max(a, b) - min(a, b) <= 3 }

    private func row(_ run: Run) -> Range<Int> { (run.y * width + run.from)..<(run.y * width + run.to) }

    /// What hangs together, each as its runs from top to bottom.
    private func pieces(_ mask: [Bool]) -> [[Run]] {
        var runs: [Run] = [], parent: [Int] = []
        func root(_ of: Int) -> Int {
            var at = of
            while parent[at] != at {
                parent[at] = parent[parent[at]]
                at = parent[at]
            }
            return at
        }
        var above = 0..<0
        for y in 0..<height {
            let first = runs.count, start = y * width
            var x = 0
            while x < width {
                guard mask[start + x] else { x += 1; continue }
                let from = x
                while x < width, mask[start + x] { x += 1 }
                parent.append(runs.count)
                runs.append(Run(y: y, from: from, to: x))
            }
            // both rows from left to right
            var (a, b) = (above.lowerBound, first)
            while a < above.upperBound, b < runs.count {
                if runs[a].from < runs[b].to, runs[b].from < runs[a].to {
                    let (r, s) = (root(a), root(b))
                    if r != s { parent[max(r, s)] = min(r, s) }
                }
                if runs[a].to < runs[b].to { a += 1 } else { b += 1 }
            }
            above = first..<runs.count
        }
        var at: [Int: Int] = [:], result: [[Run]] = []
        for (i, run) in runs.enumerated() {
            let r = root(i)
            if let known = at[r] { result[known].append(run) } else {
                at[r] = result.count
                result.append([run])
            }
        }
        return result
    }

    private struct Box {
        var left = Int.max, right = 0, top: Int, bottom: Int
        var width: Int { right - left }
        var height: Int { bottom - top }

        init(_ runs: [Run]) {
            top = runs[0].y
            bottom = runs[runs.count - 1].y + 1
            for run in runs { (left, right) = (min(left, run.from), max(right, run.to)) }
        }
    }

    /// The pixels of a surface without its edge, whose colour is mixed with the ground.
    private func inner(_ runs: [Run], _ box: Box, _ each: (Int) -> Void) {
        let edge = max(1, Int((Self.edge * scale).rounded()))
        var inside = [Bool](repeating: false, count: box.width * box.height)
        for run in runs { for x in run.from..<run.to { inside[(run.y - box.top) * box.width + x - box.left] = true } }
        for run in runs {
            let y = run.y - box.top
            guard y >= edge, y + edge < box.height else { continue }
            for x in stride(from: run.from + edge, to: run.to - edge, by: 1) {
                let at = x - box.left
                if inside[(y - edge) * box.width + at], inside[(y + edge) * box.width + at] { each(run.y * width + x) }
            }
        }
    }

    /// The letters of a line as one.
    private func joined(_ ink: [Bool]) -> [Bool] {
        let gap = Int((Self.gap * scale).rounded())
        var mask = ink
        for y in 0..<height {
            var last = -1
            for x in 0..<width where ink[y * width + x] {
                if last >= 0, x - last > 1, x - last - 1 <= gap { for i in (last + 1)..<x { mask[y * width + i] = true } }
                last = x
            }
        }
        return mask
    }

    private mutating func draw(_ runs: [Run], _ ink: [Bool]) {
        let box = Box(runs), wide = Double(box.width) / scale, high = Double(box.height) / scale
        guard wide * high >= 6 else { return }
        if high <= 1.6 {
            guard wide > 30 else { return }
            // a hairline between rows
            for run in runs { for i in row(run) { grey[i] = max(grey[i], 128) } }
            return
        }
        let covered = runs.reduce(0) { sum, run in sum + row(run).count { ink[$0] } }
        let full = Double(covered) / Double(box.width * box.height)
        // letters leave much of their place free; what is filled or hollow and large keeps its own outline
        if full < 0.7, high <= 44, high <= 30 || wide >= high * 1.5 {
            bar(box)
        } else if full > 0.45 {
            filled(runs, box, ink)
        } else {
            for run in runs { for i in row(run) where ink[i] { grey[i] = 255 } }
        }
    }

    /// Without the letters on it; the gaps between a chart's columns stay, they are higher than a letter.
    private mutating func filled(_ runs: [Run], _ box: Box, _ ink: [Bool]) {
        let letter = Int((14 * scale).rounded())
        var place = [Bool](repeating: false, count: box.width * box.height)
        for run in runs { for x in run.from..<run.to { place[(run.y - box.top) * box.width + x - box.left] = true } }
        for x in 0..<box.width {
            var open = 0 // since which row nothing is there
            for y in 0...box.height {
                let i = (box.top + y) * width + box.left + x
                guard y == box.height || !place[y * box.width + x] || ink[i] else { continue }
                // a gap ends: closed if it was low
                if y > open, y - open <= letter { for k in open..<y { grey[(box.top + k) * width + box.left + x] = 255 } }
                if y < box.height, ink[i], place[y * box.width + x] { grey[i] = 255 }
                open = y + 1
            }
        }
    }

    /// A text or a small symbol: as high as its letters, with round ends.
    private mutating func bar(_ box: Box) {
        let cut = Double(box.height) * 0.1
        let top = Double(box.top) + cut, bottom = Double(box.bottom) - cut, left = Double(box.left), right = Double(box.right)
        let radius = min((bottom - top) / 2, (right - left) / 2, 8 * scale)
        for y in box.top..<box.bottom {
            for x in box.left..<box.right {
                let px = Double(x) + 0.5, py = Double(y) + 0.5
                let dx = max(left + radius - px, px - right + radius, 0), dy = max(top + radius - py, py - bottom + radius, 0)
                let out = (dx * dx + dy * dy).squareRoot() - radius
                let cover = UInt8((min(1, max(0, 0.5 - out)) * 255).rounded())
                grey[y * width + x] = max(grey[y * width + x], cover)
            }
        }
    }
}
