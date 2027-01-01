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
        var there = [Bool](repeating: false, count: count), plain = there, marked = there, faint = there, pale = there
        for i in 0..<count {
            let p = i * 4, alpha = pixels[p + 3]
            there[i] = alpha >= 90 // less is a shadow
            let far = max(Self.far(pixels[p], card.0), Self.far(pixels[p + 1], card.1), Self.far(pixels[p + 2], card.2))
            plain[i] = alpha >= 250 && far <= 3
            marked[i] = alpha < 250 || far > 8 // less is a shadow, like the one under a switch's knob
            // or a pale button, which is even
            if !there[i], alpha >= 6 { faint[i] = true } else if far > 3, far <= 8, alpha >= 250 { pale[i] = true }
        }
        for i in filled(faint, pixels, 3) { there[i] = true }
        for i in filled(pale, pixels, 0) { marked[i] = true }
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
            inner(runs, box) { ink[$0] = marked[$0] }
        }
        // What is no letter stands for itself, however close a text is to it: else the two would be one shape, in which the text
        // could still be read (the ring around an active scene's symbol), and a chart's columns would be one block.
        var texts: [Box] = [], others: [(runs: [Run], box: Box, holes: [[Run]])] = []
        for runs in pieces(ink) {
            let box = Box(runs), holes = holes(runs, box)
            if isShape(runs, box, holes) {
                others.append((runs, box, holes))
            } else if isChart(runs, box) {
                others.append((runs, box, [])) // between two columns is no hole
            } else {
                texts.append(box)
            }
        }
        // an "l" is as solid as a column, and a large "O" is a ring: beside a letter they are letters
        var at = 0
        while at < texts.count {
            let text = texts[at]
            others.removeAll { other in
                guard isLetter(other.box, beside: text) else { return false }
                texts.append(other.box)
                return true
            }
            at += 1
        }
        for other in others {
            shape(other.runs, other.box, other.holes)
            for run in other.runs { for i in row(run) { ink[i] = false } }
        }
        // what is left is text and small symbols
        for runs in pieces(joined(ink)) { line(Box(runs)) }
    }

    private static func far(_ a: UInt8, _ b: UInt8) -> UInt8 { max(a, b) - min(a, b) }

    /// The pale buttons among what could also be a shadow: even, unlike a shadow, and filled up to its edges.
    private func filled(_ mask: [Bool], _ pixels: [UInt8], _ channel: Int) -> [Int] {
        let far = Int((3 * scale).rounded())
        func like(_ i: Int, _ other: Int) -> Bool {
            other >= 0 && other < mask.count && mask[other] && Self.far(pixels[i * 4 + channel], pixels[other * 4 + channel]) <= 1
        }
        var even = mask
        for i in mask.indices where mask[i] {
            even[i] = (like(i, i - far * width) || like(i, i + far * width)) && (like(i, i - far) || like(i, i + far))
        }
        var result: [Int] = []
        for runs in pieces(even) {
            let box = Box(runs)
            guard points(box.width) >= 20, (20...80).contains(points(box.height)) else { continue }
            let holes = holes(runs, box), place = Double(box.width * box.height)
            guard Double(holes.reduce(Self.count(runs)) { $0 + Self.count($1) }) > place * 0.76 else { continue }
            for run in runs { result += row(run) }
            // and its words
            for hole in holes where isWord(hole, in: place) {
                for run in hole { result += row(Run(y: box.top + run.y - 1, from: box.left + run.from - 1, to: box.left + run.to - 1)) }
            }
        }
        return result
    }

    private func row(_ run: Run) -> Range<Int> { (run.y * width + run.from)..<(run.y * width + run.to) }

    /// What hangs together, each as its runs from top to bottom.
    private func pieces(_ mask: [Bool]) -> [[Run]] { Self.pieces(mask, width, height) }

    private static func pieces(_ mask: [Bool], _ width: Int, _ height: Int) -> [[Run]] {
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

    private func points(_ pixels: Int) -> Double { Double(pixels) / scale }

    private static func count(_ runs: [Run]) -> Int { runs.reduce(0) { $0 + $1.to - $1.from } }

    /// A line no thicker than this only parts things.
    private static let hairline = 1.6

    /// A hairline, a dash, a curve, a column, something filled or a ring.
    private func isShape(_ runs: [Run], _ box: Box, _ holes: [[Run]]) -> Bool {
        let wide = points(box.width), high = points(box.height), place = Double(box.width * box.height), count = Double(Self.count(runs))
        if count > place * 0.8, high <= Self.hairline ? wide >= 2.5 : wide >= 5 { return true }
        if wide > 60, high > 90 || count < place * 0.12 { return true }
        if wide >= 20, high >= 20 {
            let enclosed = holes.map { Double(Self.count($0)) }
            if count + enclosed.reduce(0, +) > place * 0.76 || enclosed.contains(where: { $0 > place / 2 }) { return true }
        }
        return false
    }

    /// Columns that only hang together by the lines behind them, or the area under a curve. (Bold letters can touch each other for
    /// a whole word.)
    private func isChart(_ runs: [Run], _ box: Box) -> Bool {
        guard points(box.width) > 12 else { return false }
        let high = thick(runs, box)
        var all = 0, solid = 0
        for part in Self.pieces(high, box.width, box.height) {
            let place = Box(part), count = Self.count(part)
            all += count
            if points(place.width) >= 5, Double(count) > Double(place.width * place.height) * 0.8 || stands(part, place) { solid += count }
        }
        return all > 0 && Double(solid) > Double(all) * 0.8
    }

    /// Filled from its upper edge down to one even ground.
    private func stands(_ runs: [Run], _ box: Box) -> Bool {
        guard points(box.width) > 40 else { return false }
        var top = [Int](repeating: box.bottom, count: box.width), standing = 0
        for run in runs.reversed() {
            for x in (run.from - box.left)..<(run.to - box.left) where points(top[x] - run.y - 1) <= 2 {
                top[x] = run.y
                standing += 1
            }
        }
        return Double(standing) > Double(Self.count(runs)) * 0.8
    }

    /// The box without what is no higher than a hairline.
    private func thick(_ runs: [Run], _ box: Box) -> [Bool] {
        let thin = Int((Self.hairline * scale).rounded())
        var mask = [Bool](repeating: false, count: box.width * box.height)
        for run in runs { for x in run.from..<run.to { mask[(run.y - box.top) * box.width + x - box.left] = true } }
        for x in 0..<box.width {
            var y = 0
            while y < box.height {
                guard mask[y * box.width + x] else { y += 1; continue }
                let from = y
                while y < box.height, mask[y * box.width + x] { y += 1 }
                if y - from <= thin { for i in from..<y { mask[i * box.width + x] = false } }
            }
        }
        return mask
    }

    /// In one line with a letter, no higher than letters are and as close to it as they are to each other.
    private func isLetter(_ box: Box, beside text: Box) -> Bool {
        let high = points(text.height)
        guard high >= 6, points(box.height) <= high * 1.5 else { return false }
        let gap = points(max(box.left - text.right, text.left - box.right))
        let shared = min(box.bottom, text.bottom) - max(box.top, text.top)
        return gap <= max(Self.gap, high * 0.35) && Double(shared) > Double(box.height) * 0.6
    }

    private mutating func shape(_ runs: [Run], _ box: Box, _ holes: [[Run]]) {
        // a hairline between rows is paler, and so are the lines behind a chart
        let high = thick(runs, box)
        for run in runs {
            let start = (run.y - box.top) * box.width - box.left
            var x = run.from
            while x < run.to {
                let from = x, isHigh = high[start + x]
                while x < run.to, high[start + x] == isHigh { x += 1 }
                let value: UInt8 = isHigh || points(x - from) < 2 ? 255 : 128
                for i in from..<x { grey[run.y * width + i] = value }
            }
        }
        // the words on a button and a symbol in a circle; a switch keeps its knob, and a ring stays open
        let place = Double(box.width * box.height)
        for hole in holes where isWord(hole, in: place) {
            // with what lies in it, like the dot in a letter
            var from = 0
            for (i, run) in hole.enumerated() {
                if i == 0 || hole[i - 1].y != run.y { from = run.from }
                for x in from..<run.to { grey[(box.top + run.y - 1) * width + box.left + x - 1] = 255 }
            }
        }
        withoutShadow(runs, box)
    }

    /// The knob of a switch throws a shadow over its lower edge. What is filled ends below as it begins above, if it does so at
    /// all: then what hangs out is the shadow.
    private mutating func withoutShadow(_ runs: [Run], _ box: Box) {
        guard points(box.width) >= 20, (20...60).contains(points(box.height)) else { return }
        var sides = [(from: Int, to: Int)](repeating: (Int.max, 0), count: box.height)
        for run in runs { sides[run.y - box.top] = (min(sides[run.y - box.top].from, run.from), max(sides[run.y - box.top].to, run.to)) }
        func uneven(_ bottom: Int) -> Int {
            (0..<(bottom / 2)).reduce(0) { $0 + abs(sides[$1].from - sides[bottom - 1 - $1].from) + abs(sides[$1].to - sides[bottom - 1 - $1].to) }
        }
        let most = Int(8 * scale), all = uneven(box.height)
        guard let best = ((box.height - most)..<box.height).min(by: { uneven($0) < uneven($1) }),
              uneven(best) * 3 < all, points(uneven(best)) < Double(best) else { return }
        for y in (best / 2)..<box.height {
            let side = y < best ? sides[best - 1 - y] : (from: box.right, to: box.right)
            for x in sides[y].from..<max(sides[y].from, sides[y].to) where x < side.from || x >= side.to { grey[(box.top + y) * width + x] = 0 }
        }
    }

    /// A letter or symbol on a button, and not the knob of a switch.
    private func isWord(_ hole: [Run], in place: Double) -> Bool { points(Box(hole).height) <= 26 && Double(Self.count(hole)) < place * 0.2 }

    /// What a piece closes in on all sides; counted from one pixel above and left of its box.
    private func holes(_ runs: [Run], _ box: Box) -> [[Run]] {
        let (w, h) = (box.width + 2, box.height + 2)
        guard points(box.width) >= 20 else { return [] }
        var free = [Bool](repeating: true, count: w * h)
        for run in runs { for x in run.from..<run.to { free[(run.y - box.top + 1) * w + x - box.left + 1] = false } }
        return Self.pieces(free, w, h).filter { $0[0].y > 0 } // the first one is the outside
    }

    /// A line of text. Never as it is drawn, so that nobody can read it.
    private mutating func line(_ box: Box) {
        let high = points(box.height)
        // without the dots of an "ü", which would stick out of the bar
        guard points(box.width) * high >= 6, high > (points(box.width) < 12 ? 3.5 : Self.hairline) else { return }
        bar(box)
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
