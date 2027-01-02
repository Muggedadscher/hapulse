import Foundation

/// The rule of every page of cards on a wide screen (Jannick, 30.12.2026: "Alles endet auf einer Linie"): between two full
/// rows all columns end on one line. A card keeps its look; what gives way are lists (as many rows as fit), a little
/// room in rows and charts, and the picture of a camera. The page decides the order, the grid the column.
public enum LevelGrid {
    public static let gap = HomeGrid.gap

    public struct Card: Equatable, Sendable {
        /// Columns it takes; as many as there are (or more): a row of its own.
        public var span: Int
        /// The heights it can take, ascending, each a range: one for a card that only stretches, one per number of rows for a list.
        public var heights: [ClosedRange<Double>]

        public init(span: Int = 1, heights: [ClosedRange<Double>]) {
            self.span = max(1, span)
            self.heights = heights.isEmpty ? [0...0] : heights
        }

        public init(span: Int = 1, height: Double) { self.init(span: span, heights: [height...height]) }

        var least: Double { heights[0].lowerBound }
        var most: Double { heights[heights.count - 1].upperBound }
    }

    /// The heights of a list that shows `least` to `most` rows, measured with both: every row may be `spread` higher.
    public static func rows(_ least: Int, _ most: Int, low: Double, high: Double, spread: Double) -> [ClosedRange<Double>] {
        guard most > least else { return [low...(low + spread * Double(max(1, least)))] }
        let row = max(0, high - low) / Double(most - least)
        return (least...most).map { n in
            let height = low + row * Double(n - least)
            return height...(height + spread * Double(n))
        }
    }

    /// Two short cards side by side in one column: the heights both can take. nil: they have none in common and stand alone.
    public static func pair(_ a: [ClosedRange<Double>], _ b: [ClosedRange<Double>]) -> [ClosedRange<Double>]? {
        let both = a.flatMap { x in
            b.compactMap { y in
                let low = max(x.lowerBound, y.lowerBound), high = min(x.upperBound, y.upperBound)
                return low <= high ? low...high : nil
            }
        }
        return both.isEmpty ? nil : both.sorted { ($0.lowerBound, $0.upperBound) < ($1.lowerBound, $1.upperBound) }
    }

    /// The page's cards as the grid places them: the short ones two by two in their order, a left over one alone.
    /// `apart`: pairs that have no height in common, by their first card.
    public static func units(halves: [Bool], apart: Set<Int> = []) -> [[Int]] {
        var out: [[Int]] = [], waiting: Int?
        for (i, half) in halves.enumerated() {
            if half, let at = waiting {
                if apart.contains(out[at][0]) { out.append([i]) } else { out[at].append(i) }
                waiting = nil
            } else {
                if half { waiting = out.count }
                out.append([i])
            }
        }
        return out
    }

    public struct Slot: Equatable, Sendable {
        public var column: Int
        public var span: Int
        /// How many columns its block has (`shape`).
        public var columns = 1
        public var y: Double
        public var height: Double
    }

    public struct Result: Equatable, Sendable {
        public var slots: [Slot]
        public var height: Double
        /// How far the shortest column misses the line, at the worst, before the last few points are closed (`Track.close`).
        public var open: Double
        /// What is left of that on screen, after those points: more than 1 and somebody sees it.
        public var rest = 0.0
    }

    /// How wide each card will be: its columns and how many its block has. With fewer cards than columns they are wider, so no
    /// column stays empty. Known before the heights are, which depend on it.
    public static func shape(_ spans: [Int], columns: Int) -> [(span: Int, columns: Int)] {
        let columns = max(1, columns)
        var out = spans.map { (span: min(max(1, $0), columns), columns: columns) }
        guard columns > 1 else { return out }
        for block in blocks(spans, columns: columns) {
            let narrow = block.filter { spans[$0] == 1 }.count
            let covered = block.filter { spans[$0] > 1 }.map { min(spans[$0], columns) }.max() ?? 0
            for i in block {
                if narrow == 0 { out[i] = (columns, columns) } else { out[i].columns = min(columns, max(1, covered + narrow)) }
            }
        }
        return out
    }

    /// One to four of six cards: the fewest first, then the earliest.
    private static let picks: [[Int]] = (1...4).flatMap { n in
        (0..<64).map { mask in (0..<6).filter { mask >> $0 & 1 == 1 } }.filter { $0.count == n }
    }

    /// Where the cards go. `before`: the columns they had; they stay while those still end on a line, so no card changes its column
    /// because a text got longer. `wideBelow`: the wide cards of a block stand under the narrow ones instead of above them.
    public static func place(_ cards: [Card], columns: Int, before: [Int]? = nil, wideBelow: Bool = false) -> Result {
        let columns = max(1, columns), shape = shape(cards.map(\.span), columns: columns)
        var slots = [Slot](repeating: Slot(column: 0, span: 1, y: 0, height: 0), count: cards.count)
        let known = before.flatMap { $0.count == cards.count ? $0 : nil }
        var blocks = blocks(cards.map(\.span), columns: columns)
        func narrow(_ block: [Int]) -> Int { block.count { cards[$0].span == 1 } }
        func solved(_ block: [Int]) -> Result {
            Solver(block.map { cards[$0] }, columns: shape[block[0]].columns, wideBelow: wideBelow).solve(before: known.map { k in block.map { k[$0] } })
        }
        /// The cards of `at` do not end on a line and a full row follows: a few of the next cards stand above it if that
        /// helps, as few and as early ones as possible. Only where every card keeps its width, or its height would be another one.
        func filled(_ at: Int, _ alone: Result) -> Result {
            let block = blocks[at], wide = shape[block[0]].columns
            guard alone.open > 8, narrow(block) >= wide, let next = blocks.indices.first(where: { $0 > at && narrow(blocks[$0]) > 0 }),
                  shape[blocks[next][0]].columns == wide else { return alone }
            let rest = blocks[next]
            let small = rest.filter { cards[$0].span == 1 }.prefix(6).map { $0 }
            var best = (open: max(alone.open, solved(rest).open) - 8, up: [Int](), result: alone)
            for pick in picks where pick.allSatisfy({ $0 < small.count }) {
                if !best.up.isEmpty && best.open <= 1 { break }
                let up = pick.map { small[$0] }
                let left = rest.filter { !up.contains($0) }
                if !left.isEmpty && narrow(left) < wide { continue }
                let result = solved(block + up)
                if result.open >= best.open { continue }
                let open = max(result.open, left.isEmpty ? 0 : solved(left).open)
                if open < best.open { best = (open, up, result) }
            }
            blocks[at] += best.up
            blocks[next].removeAll { best.up.contains($0) }
            return best.result
        }
        var y = 0.0, open = 0.0, rest = 0.0
        for at in blocks.indices where !blocks[at].isEmpty {
            if y > 0 { y += gap }
            if columns == 1 || narrow(blocks[at]) == 0 {
                for i in blocks[at] {
                    if i != blocks[at][0] { y += gap }
                    let height = cards[i].most
                    slots[i] = Slot(column: 0, span: columns, columns: columns, y: y, height: height)
                    y += height
                }
                continue
            }
            let result = filled(at, solved(blocks[at]))
            for (k, i) in blocks[at].enumerated() {
                slots[i] = result.slots[k]
                slots[i].y += y
            }
            y += result.height
            open = max(open, result.open)
            rest = max(rest, result.rest)
        }
        return Result(slots: slots, height: y, open: open, rest: rest)
    }

    /// The cards between two full rows, by their index. A wide card with nothing to stand beside waits for the next block
    /// that has narrow ones; is there none, it is a full row.
    static func blocks(_ spans: [Int], columns: Int) -> [[Int]] {
        var out: [[Int]] = [], block: [Int] = []
        func narrow(_ block: [Int]) -> Bool { block.contains { spans[$0] == 1 } }
        for (i, span) in spans.enumerated() {
            if span >= columns, columns > 1 {
                if narrow(block) { out.append(block); block = [] }
                out.append([i])
            } else {
                block.append(i)
            }
        }
        if !block.isEmpty { out.append(block) }
        return out
    }

    // MARK: - One block

    /// Tries which narrow card stands in which column (the wide ones stand at the top left, or below) and takes what ends most evenly, then what
    /// is lowest, shows the most rows and keeps the page's order.
    struct Solver {
        let cards: [Card]
        let columns: Int
        let wide: [Int]
        let narrow: [Int]
        /// Columns under the wide cards.
        let covered: Int
        /// The heights the wide cards take together, without and with their room to give.
        let wideHeight: Double
        let wideRange: ClosedRange<Double>
        let wideBelow: Bool

        init(_ cards: [Card], columns: Int, wideBelow: Bool = false) {
            self.wideBelow = wideBelow
            self.cards = cards
            let wide = cards.indices.filter { cards[$0].span > 1 }, narrow = cards.indices.filter { cards[$0].span == 1 }
            self.wide = wide
            self.narrow = narrow
            let covered = wide.map { min(cards[$0].span, columns) }.max() ?? 0
            self.covered = covered
            self.columns = columns
            let gaps = gap * Double(max(0, wide.count - 1))
            let low = wide.reduce(gaps) { $0 + cards[$1].least }, high = wide.reduce(gaps) { $0 + cards[$1].most }
            wideRange = low...max(low, high)
            wideHeight = low + (high - low) * 0.57 // the picture's own height (60 less, 45 more)
        }

        private struct Plan {
            var column: [Int] // of each narrow card
            var line: Double
            var top: Double // height of the wide cards
            var open: Double
            var cost: Double
        }

        func solve(before: [Int]?) -> Result {
            var reach: [Int: [ClosedRange<Double>]] = [:]
            if let before {
                let column = narrow.map { before[$0] }
                if column.allSatisfy({ 0..<columns ~= $0 }), let plan = best(column, &reach), plan.open <= 1 { return build(plan).result }
            }
            var found: [Plan] = []
            func take(_ column: [Int]) {
                guard let plan = best(column, &reach) else { return }
                found.append(plan)
                if found.count > 400 { shorten() }
            }
            func shorten() { found = Array(found.sorted { $0.cost < $1.cost }.prefix(60)) }
            if pow(Double(columns), Double(narrow.count)) <= 20_000 {
                eachColumn(take)
            } else {
                search(take, cost: { best($0, &reach)?.cost ?? .infinity })
            }
            shorten()
            let results = found.map { build($0) }
            return zip(results, found).min { fine($0.0, $0.1) < fine($1.0, $1.1) }?.0.result
                ?? build(Plan(column: narrow.map { _ in 0 }, line: 0, top: wideHeight, open: 0, cost: 0)).result
        }

        /// Every way to spread the cards, columns that begin alike in the order of their first card only.
        private func eachColumn(_ take: ([Int]) -> Void) {
            var column = [Int](repeating: 0, count: narrow.count)
            func step(_ k: Int, _ left: Int, _ right: Int) { // columns used so far below the wide cards and beside them
                if k == narrow.count { return take(column) }
                for c in 0..<min(covered, left + 1) { column[k] = c; step(k + 1, max(left, c + 1), right) }
                for c in 0..<min(columns - covered, right + 1) { column[k] = covered + c; step(k + 1, left, max(right, c + 1)) }
            }
            step(0, 0, 0)
        }

        /// Too many cards to try everything: the highest first into the shortest column, then single cards moved and swapped while that helps.
        private func search(_ take: ([Int]) -> Void, cost: ([Int]) -> Double) {
            var ends = (0..<columns).map { $0 < covered ? wideHeight + gap : 0 }
            var column = [Int](repeating: 0, count: narrow.count)
            for k in narrow.indices.sorted(by: { (cards[narrow[$0]].least, $1) > (cards[narrow[$1]].least, $0) }) {
                let c = ends.indices.min { (ends[$0], $0) < (ends[$1], $1) }!
                column[k] = c
                ends[c] += cards[narrow[k]].least + gap
            }
            var now = cost(column)
            for _ in 0..<12 {
                var better: (column: [Int], cost: Double)?
                func attempt(_ next: [Int]) {
                    let c = cost(next)
                    if c < (better?.cost ?? now) - 1e-6 { better = (next, c) }
                }
                for k in narrow.indices {
                    for c in 0..<columns where c != column[k] { var next = column; next[k] = c; attempt(next) }
                    for m in narrow.indices where m > k && column[m] != column[k] { var next = column; next.swapAt(k, m); attempt(next) }
                }
                guard let better else { break }
                (column, now) = better
            }
            take(column)
        }

        /// The heights a set of cards can take below each other, the gap above each included, merged.
        private func reachable(_ set: Int, _ memo: inout [Int: [ClosedRange<Double>]]) -> [ClosedRange<Double>] {
            if let known = memo[set] { return known }
            var sums: [ClosedRange<Double>] = [0...0]
            for k in narrow.indices where set & (1 << k) != 0 {
                let card = cards[narrow[k]]
                sums = merged(sums.flatMap { sum in
                    card.heights.map { (sum.lowerBound + $0.lowerBound + gap)...(sum.upperBound + $0.upperBound + gap) }
                })
            }
            memo[set] = sums
            return sums
        }

        private func merged(_ ranges: [ClosedRange<Double>]) -> [ClosedRange<Double>] {
            ranges.sorted { $0.lowerBound < $1.lowerBound }.reduce(into: []) { out, r in
                if let last = out.last, r.lowerBound <= last.upperBound + 0.5 {
                    out[out.count - 1] = last.lowerBound...max(last.upperBound, r.upperBound)
                } else {
                    out.append(r)
                }
            }
        }

        /// The line these columns meet best; nil with an empty column.
        private func best(_ column: [Int], _ memo: inout [Int: [ClosedRange<Double>]]) -> Plan? {
            var sets = [Int](repeating: 0, count: columns)
            for (k, c) in column.enumerated() { sets[c] |= 1 << k }
            guard !sets[covered...].contains(0) else { return nil }
            let own = sets.map { reachable($0, &memo) }
            var plan: Plan?
            let room = wideRange.upperBound - wideRange.lowerBound
            // the wide cards at their own height first; they give way only when that closes the line
            var tops = [wideHeight]
            if covered > 0, room > 1 { tops += stride(from: 0.0, through: 1, by: 0.125).map { wideRange.lowerBound + room * $0 } }
            for top in tops {
                if let plan, plan.open <= 0.5, plan.top == wideHeight { break }
                // measured with the gap above the first card: the columns beside the wide cards begin one gap higher
                let ranges = own.enumerated().map { c, r in
                    let start = c < covered ? top + gap : 0
                    return r.map { ($0.lowerBound + start)...($0.upperBound + start) }
                }
                let lines = ranges.flatMap { $0.flatMap { [$0.lowerBound, $0.upperBound] } }
                for line in Set(lines) {
                    var open = 0.0
                    for r in ranges {
                        open = max(open, r.reduce(Double.infinity) { d, x in
                            min(d, line < x.lowerBound ? x.lowerBound - line : line > x.upperBound ? line - x.upperBound : 0)
                        })
                        if let plan, open * 10 > plan.cost { break }
                    }
                    let cost = open * 10 + line * 0.02 + abs(top - wideHeight) * 0.03
                    if cost < (plan?.cost ?? .infinity) { plan = Plan(column: column, line: line - gap, top: top, open: open, cost: cost) }
                }
            }
            return plan
        }

        /// Beside what `best` counts: rows that are not shown, cards that stand above an earlier one, and cards that begin nearly level.
        private func fine(_ built: Built, _ plan: Plan) -> Double {
            let result = built.result
            var cost = plan.cost + Double(built.steps) * 2 + built.lower * 0.02
            for (i, card) in cards.enumerated() where card.heights.count > 1 {
                let shown = card.heights.lastIndex { $0.lowerBound <= result.slots[i].height + 0.5 } ?? 0
                cost += Double(card.heights.count - 1 - shown) * 0.4
            }
            for (a, first) in narrow.enumerated() {
                let slot = result.slots[first]
                for later in narrow[(a + 1)...] {
                    let next = result.slots[later]
                    if next.y < slot.y - 1 {
                        cost += 0.15
                    } else if next.y <= slot.y + 1, next.column < slot.column {
                        cost += 0.1 // on one line: the earlier one on the left
                    }
                }
            }
            return cost
        }

        private struct Built {
            var result: Result
            /// How many cards begin nearly level with one beside them.
            var steps: Int
            /// How much lower the columns end because of that.
            var lower: Double
        }

        private struct Filled {
            var tracks: [Track] = []
            /// How far a column misses the line.
            var off = 0.0
            var steps = 0
            var lack: [Double] = []
        }

        /// The narrow cards of each column down to `line`.
        private func filled(_ plan: Plan, to line: Double) -> Filled {
            var out = Filled()
            for c in 0..<columns {
                let mine = narrow.indices.filter { plan.column[$0] == c }.map { narrow[$0] }
                guard !mine.isEmpty else { continue }
                let start = c < covered && !wideBelow ? plan.top + gap : 0
                let total = line - start - (c < covered && wideBelow ? plan.top + gap : 0) - gap * Double(mine.count - 1)
                let ranges = share(total, mine.map { cards[$0] }), heights = spread(total, ranges)
                out.tracks.append(Track(column: c, cards: mine, ranges: ranges, heights: heights, start: start))
                out.off = max(out.off, abs(heights.reduce(0, +) - total))
            }
            (out.steps, out.lack) = straighten(&out.tracks)
            return out
        }

        private func build(_ plan: Plan) -> Built {
            var slots = cards.map { Slot(column: 0, span: min($0.span, columns), columns: columns, y: 0, height: 0) }
            // the wide cards share what they give by how much each can
            let ratio = wideRange.upperBound > wideRange.lowerBound ? (plan.top - wideRange.lowerBound) / (wideRange.upperBound - wideRange.lowerBound) : 0
            var y = 0.0
            for i in wide {
                slots[i].y = y
                slots[i].height = cards[i].least + (cards[i].most - cards[i].least) * ratio
                y += slots[i].height + gap
            }
            var ends: [Double] = Set(plan.column.filter { $0 < covered }).count < covered ? [plan.top] : []
            var above = 0.0 // the narrow cards over the wide ones
            var filled = filled(plan, to: plan.line), lower = 0.0
            // cards still begin nearly level: the columns may end that little lower, if all of them reach it
            if filled.steps > 0, plan.open <= 1 {
                for more in filled.lack {
                    let next = self.filled(plan, to: plan.line + more)
                    if next.off <= plan.open + 0.5, next.steps < filled.steps { (filled, lower) = (next, more) }
                }
            }
            // a column that ends a few points above the line: its lists, rows and charts give a little more than they should
            func end(_ t: Track) -> Double {
                t.start + t.heights.reduce(0, +) + gap * Double(t.cards.count - 1) + (t.column < covered && wideBelow ? gap + plan.top : 0)
            }
            let reached = filled.tracks.map(end) + ends
            let line = max(0, reached.max() ?? 0), missed = line - min(line, reached.min() ?? line)
            for k in filled.tracks.indices { filled.tracks[k].close(line - end(filled.tracks[k])) }
            let rest = line - min(line, (filled.tracks.map(end) + ends).min() ?? line)
            for track in filled.tracks {
                let under = track.column < covered && wideBelow
                let end = track.start + track.heights.reduce(0, +) + gap * Double(track.cards.count)
                if under { above = max(above, end) }
                ends.append(under ? end + plan.top : end - gap)
                for (i, (y, height)) in zip(track.cards, zip(track.tops, track.heights)) {
                    slots[i].column = track.column
                    slots[i].y = y
                    slots[i].height = height
                }
            }
            if above > 0 { for i in wide { slots[i].y += above } }
            let bottom = max(ends.max() ?? 0, covered > 0 ? above + plan.top : 0)
            return Built(result: Result(slots: slots, height: bottom, open: missed, rest: rest), steps: filled.steps, lower: lower)
        }

        /// A column of narrow cards.
        private struct Track {
            var column: Int
            var cards: [Int]
            /// What each may be high with the rows it shows.
            var ranges: [ClosedRange<Double>]
            var heights: [Double]
            var start: Double
            /// The card whose top is settled.
            var held: Int?

            var tops: [Double] { heights.indices.map { k in start + heights[..<k].reduce(0, +) + gap * Double(k) } }

            /// Where card `k` can begin while the column keeps its end.
            func window(_ k: Int) -> (low: Double, high: Double)? {
                let now = tops[k]
                if k == 0 || held == k { return (now, now) }
                if held != nil { return nil }
                let total = heights.reduce(0, +), from = start + gap * Double(k), up = ranges[..<k], down = ranges[k...]
                return (from + max(up.reduce(0) { $0 + $1.lowerBound }, total - down.reduce(0) { $0 + $1.upperBound }),
                        from + min(up.reduce(0) { $0 + $1.upperBound }, total - down.reduce(0) { $0 + $1.lowerBound }))
            }

            /// Columns that end up to 16 points apart look like a mistake: that much the cards give beyond their range. The lowest
            /// card that can give takes it, by at most half as much again as it may be stretched, else all that can together.
            mutating func close(_ lack: Double) {
                guard lack >= 0.5, lack <= 16 else { return }
                let more = ranges.map { ($0.upperBound - $0.lowerBound) / 2 }, all = more.reduce(0, +)
                guard all >= lack else { return }
                if let last = more.lastIndex(where: { $0 >= lack }) {
                    heights[last] += lack
                } else {
                    for k in heights.indices { heights[k] += lack * more[k] / all }
                }
            }

            func moved(_ k: Int, to y: Double) -> [Double] {
                if k == 0 || held == k { return heights }
                let up = y - start - gap * Double(k)
                return spread(up, Array(ranges[..<k])) + spread(heights.reduce(0, +) - up, Array(ranges[k...]))
            }
        }

        /// Two cards side by side that begin this near each other look like a mistake.
        private static let near = 24.0

        private struct Step { var a: Int, k: Int, b: Int, m: Int, off: Double }

        private func nearly(_ tracks: [Track]) -> [Step] {
            let tops = tracks.map(\.tops)
            var found: [Step] = []
            for a in tops.indices {
                for b in tops.indices where b > a {
                    for (k, y) in tops[a].enumerated() {
                        for (m, z) in tops[b].enumerated() where abs(y - z) > 0.5 && abs(y - z) <= Self.near {
                            found.append(Step(a: a, k: k, b: b, m: m, off: abs(y - z)))
                        }
                    }
                }
            }
            return found.sorted { ($0.off, $0.a, $0.b, $0.k) < ($1.off, $1.a, $1.b, $1.k) }
        }

        /// Cards of two columns that begin nearly level begin on one line, where the cards above and below them can give that
        /// much. `steps`: how many still begin nearly level; `lack`: how much lower the columns would have to end for them.
        private func straighten(_ tracks: inout [Track]) -> (steps: Int, lack: [Double]) {
            var left = nearly(tracks), again = !left.isEmpty
            while again {
                again = false
                for step in left {
                    let one = tracks[step.a], other = tracks[step.b]
                    guard let x = one.window(step.k), let z = other.window(step.m) else { continue }
                    let low = max(x.low, z.low), high = min(x.high, z.high)
                    if low > high + 0.01 { continue }
                    let y = min(high, max(low, (one.tops[step.k] + other.tops[step.m]) / 2))
                    var next = tracks
                    next[step.a].heights = one.moved(step.k, to: y)
                    next[step.b].heights = other.moved(step.m, to: y)
                    let now = nearly(next)
                    if now.count >= left.count { continue }
                    if step.k > 0 { next[step.a].held = step.k }
                    if step.m > 0 { next[step.b].held = step.m }
                    tracks = next
                    left = now
                    again = !left.isEmpty
                    break
                }
            }
            let lack = left.compactMap { step -> Double? in
                guard let x = tracks[step.a].window(step.k), let z = tracks[step.b].window(step.m) else { return nil }
                let more = max(x.low, z.low) - min(x.high, z.high)
                return more > 0.01 && more <= Self.near ? more : nil
            }
            return (left.count, lack.sorted())
        }

        /// The cards of a column, together `total` high if they can: which number of rows each list shows (the most rows it can).
        private func share(_ total: Double, _ cards: [Card]) -> [ClosedRange<Double>] {
            var best: (pick: [Int], cost: Double)?
            var pick = [Int](repeating: 0, count: cards.count)
            func step(_ k: Int, _ low: Double, _ high: Double, _ hidden: Double) {
                if k == cards.count {
                    let off = max(0, low - total, total - high)
                    // little stretched: between two ways to fill the column the one with more rows
                    let cost = off * 1000 + hidden * 10 + max(0, total - low) * 0.01
                    if cost < (best?.cost ?? .infinity) { best = (pick, cost) }
                    return
                }
                for (n, r) in cards[k].heights.enumerated() {
                    if low + r.lowerBound > total + 200, n > 0 { break }
                    pick[k] = n
                    // the first rows of a list count more than the tenth
                    let left = Double(cards[k].heights.count - 1 - n) / Double(max(1, cards[k].heights.count - 1))
                    step(k + 1, low + r.lowerBound, high + r.upperBound, hidden + left * left)
                }
            }
            step(0, 0, 0, 0)
            return zip(cards, best?.pick ?? pick).map { $0.heights[$1] }
        }
    }

    /// `total` for all together, each gives by how much it can.
    fileprivate static func spread(_ total: Double, _ ranges: [ClosedRange<Double>]) -> [Double] {
        let low = ranges.reduce(0) { $0 + $1.lowerBound }, room = ranges.reduce(0) { $0 + $1.upperBound - $1.lowerBound }
        let ratio = room > 0 ? min(1, max(0, (total - low) / room)) : 0
        return ranges.map { $0.lowerBound + ($0.upperBound - $0.lowerBound) * ratio }
    }
}
