import Foundation

/// The answer stream of the assistant service, `text/event-stream` (web `assistant/sse.ts`). Chunks may end anywhere,
/// also inside a line or a CRLF; comment lines (`: ping`) and events without data are skipped.
public struct AssistantSSE: Sendable {
    public struct Event: Equatable, Sendable {
        public let event: String
        public let data: String

        public init(event: String, data: String) {
            self.event = event
            self.data = data
        }
    }

    private var buf = ""
    private var event = ""
    private var data: [String] = []

    public init() {}

    /// The events this chunk completes.
    public mutating func push(_ chunk: String) -> [Event] {
        var out: [Event] = []
        buf += chunk
        while true {
            // the first line end: CRLF, CR or LF (scalars: Swift sees "\r\n" as one Character)
            let scalars = Array(buf.unicodeScalars)
            guard let i = scalars.firstIndex(where: { $0 == "\r" || $0 == "\n" }) else { break }
            var len = 1
            if scalars[i] == "\r" {
                // a lone CR at the very end may be the first half of CRLF: wait for the next chunk
                if i == scalars.count - 1 { break }
                if scalars[i + 1] == "\n" { len = 2 }
            }
            line(String(String.UnicodeScalarView(scalars[..<i])), &out)
            buf = String(String.UnicodeScalarView(scalars[(i + len)...]))
        }
        return out
    }

    /// The last events at the end of the stream.
    public mutating func end() -> [Event] {
        var out: [Event] = []
        if !buf.isEmpty { line(buf, &out) }
        buf = ""
        dispatch(&out)
        return out
    }

    private mutating func dispatch(_ out: inout [Event]) {
        if !data.isEmpty { out.append(Event(event: event.isEmpty ? "message" : event, data: data.joined(separator: "\n"))) }
        event = ""
        data = []
    }

    private mutating func line(_ l: String, _ out: inout [Event]) {
        if l.isEmpty { return dispatch(&out) }
        if l.hasPrefix(":") { return }
        let field: String
        var value: String
        if let i = l.firstIndex(of: ":") {
            field = String(l[..<i])
            value = String(l[l.index(after: i)...])
        } else {
            field = l
            value = ""
        }
        if value.hasPrefix(" ") { value.removeFirst() }
        if field == "event" { event = value } else if field == "data" { data.append(value) }
    }
}

/// The little Markdown the answers use (web `assistant/markdown.ts`): paragraphs, lists, quotes, bold, italics, code,
/// headings, as plain data. The page builds its text from it, never from HTML.
public enum AssistantMarkdown {
    public enum Inline: Equatable, Sendable {
        case text(String), strong(String), em(String), code(String)
    }

    public enum Block: Equatable, Sendable {
        case p(lines: [[Inline]])
        case h([Inline])
        case ul(items: [[Inline]])
        case ol(items: [[Inline]], start: Int)
        /// `> …`: a text to pass on, with its own paragraphs and lists; a quote in a quote is part of the same one.
        indirect case quote([Block])
    }

    private static func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static let ulRe = re(#"^\s{0,3}[-*•]\s+(.*)$"#)
    private static let olRe = re(#"^\s{0,3}(\d{1,3})[.)]\s+(.*)$"#)
    private static let hRe = re(#"^\s{0,3}#{1,6}\s+(.*?)\s*#*\s*$"#)
    private static let ruleRe = re(#"^\s{0,3}([-*_])(\s*\1){2,}\s*$"#)
    private static let quoteRe = re(#"^(?:\s{0,3}>)+\s?(.*)$"#)
    private static let inlineRe = re(#"(`+)([^`]+?)\1|\*\*(?=\S)([\s\S]+?)\*\*|\*(?=\S)([^*]+?)\*"#)
    private static let continuationRe = re(#"^\s{2,}\S"#)

    private static func groups(_ re: NSRegularExpression, _ s: String) -> [String?]? {
        let ns = s as NSString
        guard let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? nil : ns.substring(with: m.range(at: $0)) }
    }

    /// `**bold**`, `*em*`, `` `code` ``; anything unmatched stays text. Underscores stay: `sensor.akku_ladestand`.
    public static func inline(_ src: String) -> [Inline] {
        let ns = src as NSString
        var out: [Inline] = []
        var last = 0
        for m in inlineRe.matches(in: src, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > last { out.append(.text(ns.substring(with: NSRange(location: last, length: m.range.location - last)))) }
            func g(_ i: Int) -> String? { m.range(at: i).location == NSNotFound ? nil : ns.substring(with: m.range(at: i)) }
            if let c = g(2) { out.append(.code(c)) } else if let b = g(3) { out.append(.strong(b)) } else { out.append(.em(g(4) ?? "")) }
            last = m.range.location + m.range.length
        }
        if last < ns.length { out.append(.text(ns.substring(from: last))) }
        return out
    }

    /// JavaScript's `trim`/`trimEnd` whitespace.
    private static let jsSpace = CharacterSet(charactersIn: "\u{9}\u{A}\u{B}\u{C}\u{D}\u{20}\u{A0}\u{1680}\u{2000}\u{2001}\u{2002}\u{2003}\u{2004}\u{2005}\u{2006}\u{2007}\u{2008}\u{2009}\u{200A}\u{2028}\u{2029}\u{202F}\u{205F}\u{3000}\u{FEFF}")

    static func trimEnd(_ s: String) -> String {
        var scalars = Array(s.unicodeScalars)
        while let l = scalars.last, jsSpace.contains(l) { scalars.removeLast() }
        return String(String.UnicodeScalarView(scalars))
    }

    static func trim(_ s: String) -> String {
        var scalars = Array(trimEnd(s).unicodeScalars)
        while let f = scalars.first, jsSpace.contains(f) { scalars.removeFirst() }
        return String(String.UnicodeScalarView(scalars))
    }

    public static func parse(_ src: String) -> [Block] { parse(src, quoted: false) }

    private static func parse(_ src: String, quoted: Bool) -> [Block] {
        var blocks: [Block] = []
        // the lines of the open quote, without their marks
        var quote: [String]?
        var para: [[Inline]]?
        // the open list: ordered or not, its items, its start
        var list: (ordered: Bool, items: [[Inline]], start: Int)?
        func close() {
            if let p = para { blocks.append(.p(lines: p)) }
            if let l = list { blocks.append(l.ordered ? .ol(items: l.items, start: l.start) : .ul(items: l.items)) }
            if let q = quote { blocks.append(.quote(parse(q.joined(separator: "\n"), quoted: true))) }
            para = nil
            list = nil
            quote = nil
        }
        let text = src.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        for raw in text.components(separatedBy: "\n") {
            let line = trimEnd(raw)
            if !quoted, let q = groups(quoteRe, line) {
                if quote == nil {
                    close()
                    quote = []
                }
                quote!.append(q[1] ?? "")
                continue
            }
            if quote != nil { close() }
            if trim(line).isEmpty || groups(ruleRe, line) != nil {
                close()
                continue
            }
            if let h = groups(hRe, line) {
                close()
                blocks.append(.h(inline(h[1] ?? "")))
                continue
            }
            if let ul = groups(ulRe, line) {
                if list == nil || list!.ordered {
                    close()
                    list = (false, [], 0)
                }
                list!.items.append(inline(ul[1] ?? ""))
                continue
            }
            if let ol = groups(olRe, line) {
                if list == nil || !list!.ordered {
                    close()
                    list = (true, [], Int(ol[1] ?? "") ?? 1)
                }
                list!.items.append(inline(ol[2] ?? ""))
                continue
            }
            if list != nil, groups(continuationRe, raw) != nil {
                // continuation of a list item
                list!.items[list!.items.count - 1] += [.text(" ")] + inline(trim(line))
                continue
            }
            if list != nil { close() }
            if para == nil { para = [] }
            para!.append(inline(trim(line)))
        }
        close()
        return blocks
    }
}
