import Foundation

/// The rule of every room on a wide screen (Jannick, 30.12.2026: "Alles endet auf einer Linie"): the sections keep their
/// order, every row of tiles reaches both edges, and what stands side by side ends on one line. Small sections share a
/// row, a high card (heating plan, camera) stands beside the sections that together are as high.
public enum RoomGrid {
    /// Between two tiles, and between two sections.
    public static let tileGap = 10.0, gap = HomeGrid.gap
    /// Between a section's title and its tiles.
    public static let headGap = 6.0
    /// The only row of a room: its tiles get no wider, there is nothing they would end beside.
    static let widestAlone = 420.0

    public enum Item: Equatable, Sendable {
        /// An ordinary tile.
        case tile
        /// A tile with buttons: a blind.
        case wide
        /// A tile with buttons beside its name: a thermostat.
        case stepper
        /// A card: the heating plan, a camera.
        case card
        /// Several cameras side by side.
        case broad

        /// Narrower, its name breaks or its buttons no longer fit.
        var narrowest: Double {
            switch self {
            case .tile: 200
            case .wide: 270
            case .stepper: 300
            case .card: 370
            case .broad: 620
            }
        }

        var isCard: Bool { self == .card || self == .broad }
        /// Its share of a row.
        var weight: Int { self == .broad ? 3 : isCard ? 2 : 1 }
        /// How much higher than its own height it may be.
        var give: Double { isCard ? 0 : 50 }
    }

    public struct Section: Equatable, Sendable {
        /// The height of its title.
        public var head: Double
        public var items: [Item]

        public init(head: Double, items: [Item]) {
            self.head = head
            self.items = items
        }
    }

    public struct Frame: Equatable, Sendable {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double

        var right: Double { x + width }
        var bottom: Double { y + height }
        func moved(_ dx: Double, _ dy: Double) -> Frame { Frame(x: x + dx, y: y + dy, width: width, height: height) }
    }

    public struct Placed: Equatable, Sendable {
        public var head: Frame
        public var items: [Frame]

    }

    public struct Result: Equatable, Sendable {
        public var sections: [Placed]
        public var height: Double
        /// How far apart the ends of two neighbours are, at the worst.
        public var open: Double
    }

    /// Where a room's titles and tiles go. `height`: an item's own height at a width (section, item, width).
    public static func place(_ sections: [Section], width: Double, height: @escaping (Int, Int, Double) -> Double) -> Result {
        guard !sections.isEmpty, width > 0 else { return Result(sections: [], height: 0, open: 0) }
        let solver = Solver(sections, height), best = solver.page(width)
        let none = Frame(x: 0, y: 0, width: 0, height: 0)
        var placed = sections.map { Placed(head: none, items: $0.items.map { _ in none }) }
        for piece in best.build(best.low) {
            let part = solver.parts[piece.part]
            if let head = piece.head { placed[part.section].head = head }
            for (i, frame) in zip(part.items, piece.items) { placed[part.section].items[i] = frame }
        }
        return Result(sections: placed, height: best.low, open: best.open)
    }

    // MARK: -

    /// One way to lay out something: every height from `low` to `high`.
    private struct Way<Content> {
        var low: Double
        var high: Double
        /// Rows that share what is added to `low`.
        var rows: Int
        var cost: Double
        var open = 0.0
        var build: (Double) -> [Content]

        /// Lower is better: how it looks, then how long the page gets.
        var total: Double { cost + low * 0.05 }

        /// What it costs to be `height` high: a little room in a row is not seen, more is.
        func stretched(_ height: Double) -> Double {
            let rows = Double(max(1, rows))
            return cost + rows * stretch((height - low) / rows)
        }

        /// `b` under `a`; both share what is added by how much each can give.
        static func below(_ a: Way, _ b: Way, gap: Double, move: @escaping (Content, Double) -> Content) -> Way {
            Way(low: a.low + gap + b.low, high: a.high + gap + b.high, rows: a.rows + b.rows, cost: a.cost + b.cost,
                open: max(a.open, b.open)) { height in
                let more = max(0, height - a.low - gap - b.low), room = a.high - a.low + b.high - b.low
                let first = a.low + (room > 0 ? min(1, more / room) * (a.high - a.low) : 0)
                return a.build(first) + b.build(height - gap - first).map { move($0, first + gap) }
            }
        }
    }

    /// A section, or of one with a card the tiles and the card by themselves.
    private struct Part {
        var section: Int
        var items: [Int]
        /// The card beside its section's tiles: it has a title of its own, above it stays free what theirs takes.
        var headless = false
    }

    private struct Piece {
        var part: Int
        var head: Frame?
        var items: [Frame]

        func moved(_ dx: Double, _ dy: Double) -> Piece { Piece(part: part, head: head?.moved(dx, dy), items: items.map { $0.moved(dx, dy) }) }
    }

    private static func stretch(_ more: Double) -> Double { more <= 0 ? 0 : more <= 14 ? more * 0.1 : 1.4 + (more - 14) * 0.5 }
    /// A tile or card much wider than its words looks empty.
    private static func broad(_ width: Double, _ item: Item) -> Double { max(0, width - (item == .broad ? 1500 : item == .card ? 720 : 440)) * 0.05 }

    private final class Solver {
        typealias Pieces = Way<Piece>
        private struct Key: Hashable { var parts: [Int], width: Int }

        private let sections: [Section]
        private let height: (Int, Int, Double) -> Double
        /// The sections, then the split ones.
        let parts: [Part]
        private var stacks: [Key: [Pieces]] = [:]
        private var heights: [Key: Double] = [:]

        init(_ sections: [Section], _ height: @escaping (Int, Int, Double) -> Double) {
            self.sections = sections
            self.height = height
            var parts = sections.indices.map { Part(section: $0, items: Array(sections[$0].items.indices)) }
            for (s, section) in sections.enumerated() where section.items.count > 1 && section.items.filter(\.isCard).count == 1 {
                let card = section.items.firstIndex(where: \.isCard)!
                parts.append(Part(section: s, items: section.items.indices.filter { $0 != card }))
                parts.append(Part(section: s, items: [card], headless: true))
            }
            self.parts = parts
        }

        private func own(_ s: Int, _ i: Int, _ width: Double) -> Double {
            let key = Key(parts: [s, i], width: Int(width))
            if let known = heights[key] { return known }
            let own = height(s, i, width)
            heights[key] = own
            return own
        }

        private func kinds(_ part: Int) -> [Item] { parts[part].items.map { sections[parts[part].section].items[$0] } }
        private func head(_ part: Int) -> Double { sections[parts[part].section].head }

        /// The whole page: rows over the full width and blocks of two columns, in the sections' order.
        func page(_ width: Double) -> Pieces {
            let count = sections.count
            var best: [Pieces?] = Array(repeating: nil, count: count + 1)
            for end in 1...count {
                for start in 0..<end where start == 0 || best[start] != nil {
                    let own = Array(start..<end), alone = end - start == count
                    // a room with nothing but its heating plan: no wider than it is beside something
                    var ways = own.count == 1 ? single(start, alone && kinds(start).contains(.card) ? min(width, 720) : width) : []
                    if let line = line(own, width, alone: alone) { ways.append(line) }
                    if let block = block(own, width) { ways.append(block) }
                    for way in ways {
                        let page = best[start].map { Pieces.below($0, way, gap: gap) { $0.moved(0, $1) } } ?? way
                        if page.total < (best[end]?.total ?? .infinity) { best[end] = page }
                    }
                }
            }
            return best[count] ?? Way(low: 0, high: 0, rows: 0, cost: 0) { _ in [] }
        }

        /// Two columns that end on one line: the first sections left and the others right; or a high card by itself, the
        /// others beside it.
        private func block(_ own: [Int], _ width: Double) -> Pieces? {
            var columns: [(left: [Int], right: [Int], cost: Double)] = (1..<own.count).map { (Array(own[..<$0]), Array(own[$0...]), 0) }
            for s in own where kinds(s).contains(where: \.isCard) {
                let rest = own.filter { $0 != s }
                if s != own.first, s != own.last { columns.append((rest, [s], 1)) }
                if let split = parts.indices.first(where: { $0 >= sections.count && parts[$0].section == s && !parts[$0].headless }) {
                    columns.append((own.map { $0 == s ? split : $0 }, [split + 1], s == own.first ? 3 : 10))
                }
            }
            let half = (width - gap) / 2
            var best: Pieces?
            for column in columns {
                for a in stack(column.left, half) {
                    for b in stack(column.right, half) {
                        let line = max(a.low, b.low), left = min(line, a.high), right = min(line, b.high)
                        let open = line - min(left, right), cost = column.cost + a.stretched(left) + b.stretched(right) + open * 1.5
                        guard cost + line * 0.05 < (best?.total ?? .infinity) else { continue }
                        best = Way(low: line, high: line, rows: 0, cost: cost, open: open) { _ in
                            a.build(left) + b.build(right).map { $0.moved(half + gap, 0) }
                        }
                    }
                }
            }
            return best
        }

        /// A column of sections, each alone or beside its neighbours: the best way for every height it can have.
        private func stack(_ own: [Int], _ width: Double) -> [Pieces] {
            let key = Key(parts: own, width: Int(width))
            if let known = stacks[key] { return known }
            var kept: [Int: Pieces] = [:]
            func keep(_ way: Pieces) {
                let step = Int(way.low / 6)
                if way.cost < (kept[step]?.cost ?? .infinity) { kept[step] = way }
            }
            for count in 1...own.count {
                var first = count == 1 ? single(own[0], width) : []
                if let line = line(Array(own[..<count]), width, alone: false) { first.append(line) }
                if count == own.count {
                    first.forEach(keep)
                } else if !first.isEmpty {
                    for rest in stack(Array(own[count...]), width) {
                        for a in first { keep(Pieces.below(a, rest, gap: gap) { $0.moved(0, $1) }) }
                    }
                }
            }
            let ways = kept.sorted { $0.key < $1.key }.map(\.value)
            stacks[key] = ways
            return ways
        }

        /// Neighbouring sections side by side: one row of tiles, all equally high.
        private func line(_ row: [Int], _ width: Double, alone: Bool) -> Pieces? {
            let kinds = row.map { self.kinds($0) }
            guard kinds.allSatisfy({ !$0.isEmpty }) else { return nil }
            let units = kinds.joined().reduce(0) { $0 + $1.weight }
            let gaps = Double(row.count - 1) * gap + Double(units - row.count) * tileGap
            let free = (width - gaps) / Double(units), unit = alone ? min(free, widestAlone) : free
            func wide(_ item: Item) -> Double { unit * Double(item.weight) + tileGap * Double(item.weight - 1) }
            guard kinds.joined().allSatisfy({ wide($0) >= $0.narrowest }) else { return nil }
            var own: [(item: Item, height: Double)] = []
            for (part, kinds) in zip(row, kinds) {
                for (i, item) in zip(parts[part].items, kinds) { own.append((item, self.own(parts[part].section, i, wide(item)))) }
            }
            let low = own.map(\.height).max() ?? 0, high = own.map { $0.height + $0.item.give }.min() ?? 0
            guard high >= low - 0.5 else { return nil } // a card beside something higher
            let cost = own.reduce(0) { $0 + stretch(low - $1.height) + broad(wide($1.item), $1.item) }
            let heads = row.map { self.head($0) }, head = heads.max() ?? 0, top = head + headGap
            return Way(low: top + low, high: top + max(low, high), rows: 1, cost: cost) { height in
                var x = 0.0
                return row.indices.map { k in
                    let start = x
                    let items = kinds[k].map { item in
                        defer { x += wide(item) + tileGap }
                        return Frame(x: x, y: top, width: wide(item), height: height - top)
                    }
                    let end = x - tileGap
                    x = end + gap
                    return Piece(part: row[k], head: Frame(x: start, y: head - heads[k], width: end - start, height: heads[k]), items: items)
                }
            }
        }

        /// A section alone: its tiles in one to many even rows, a card over the whole width.
        private func single(_ part: Int, _ width: Double) -> [Pieces] {
            let kinds = self.kinds(part), headless = parts[part].headless
            var runs: [[Int]] = [] // tiles that follow each other, a card by itself
            for (i, item) in kinds.enumerated() {
                if !item.isCard, i > 0, !kinds[i - 1].isCard { runs[runs.count - 1].append(i) } else { runs.append([i]) }
            }
            var ways: [Way<Frame>] = []
            for (n, run) in runs.enumerated() {
                let next = rows(part, run, kinds, width)
                ways = n == 0 ? next : ways.flatMap { a in next.map { Way.below(a, $0, gap: tileGap) { $0.moved(0, $1) } } }
            }
            let frame = Frame(x: 0, y: 0, width: width, height: head(part)), top = frame.height + headGap
            if ways.isEmpty { return [Way(low: frame.height, high: frame.height, rows: 0, cost: 0) { _ in [Piece(part: part, head: frame, items: [])] }] }
            return ways.map { way in
                Way(low: top + way.low, high: top + way.high, rows: way.rows, cost: way.cost) { height in
                    [Piece(part: part, head: headless ? nil : frame, items: way.build(height - top).map { $0.moved(0, top) })]
                }
            }
        }

        /// Tiles in even rows, the fuller rows first: one way for every number of rows.
        private func rows(_ part: Int, _ run: [Int], _ kinds: [Item], _ width: Double) -> [Way<Frame>] {
            let narrowest = run.map { kinds[$0].narrowest }.max() ?? 0, items = parts[part].items, section = parts[part].section
            let most = max(1, min(run.count, Int((width + tileGap) / (narrowest + tileGap))))
            return (((run.count + most - 1) / most)...run.count).map { count in
                let base = run.count / count, more = run.count % count
                var way: Way<Frame>?, from = 0
                for r in 0..<count {
                    let n = base + (r < more ? 1 : 0), wide = (width - tileGap * Double(n - 1)) / Double(n)
                    let row = run[from..<(from + n)].map { (item: kinds[$0], height: own(section, items[$0], wide)) }
                    from += n
                    let low = row.map(\.height).max() ?? 0, high = max(low, row.map { $0.height + $0.item.give }.min() ?? 0)
                    let cost = row.reduce(0) { $0 + broad(wide, $1.item) }
                    let line = Way<Frame>(low: low, high: high, rows: high > low ? 1 : 0, cost: cost) { height in
                        (0..<n).map { Frame(x: Double($0) * (wide + tileGap), y: 0, width: wide, height: height) }
                    }
                    way = way.map { Way.below($0, line, gap: tileGap) { $0.moved(0, $1) } } ?? line
                }
                var out = way!
                if more > 0 { out.cost += 2 } // rows of different tiles
                if width < narrowest { out.cost += 200 } // one per row and still too narrow
                return out
            }
        }
    }
}
