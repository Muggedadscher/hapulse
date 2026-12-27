import Foundation

/// Reads JSON text into `JSONValue`. The same result as `JSONDecoder`, which finds out the kind of every value by
/// failing at the wrong ones first: the first answers of a big home (states and registries, several MB) took it seconds.
struct JSONParser {
    struct Failure: Error, Equatable {
        /// where in the text, in bytes
        let offset: Int
    }

    static func parse(_ text: String) throws -> JSONValue {
        var text = text
        return try text.withUTF8 { bytes in
            var p = JSONParser(bytes: bytes)
            p.skip()
            let value = try p.value(depth: 0)
            p.skip()
            guard p.i == bytes.count else { throw p.failure }
            return value
        }
    }

    private static let maxDepth = 512
    private let bytes: UnsafeBufferPointer<UInt8>
    private var i = 0

    private init(bytes: UnsafeBufferPointer<UInt8>) { self.bytes = bytes }

    private var failure: Failure { Failure(offset: i) }
    /// 0 at the end, which no JSON text holds
    private var next: UInt8 { i < bytes.count ? bytes[i] : 0 }

    private mutating func skip() {
        while i < bytes.count {
            switch bytes[i] {
            case 0x20, 0x0A, 0x0D, 0x09: i += 1
            default: return
            }
        }
    }

    private mutating func value(depth: Int) throws -> JSONValue {
        guard depth < Self.maxDepth else { throw failure }
        switch next {
        case UInt8(ascii: "{"): return try object(depth: depth)
        case UInt8(ascii: "["): return try array(depth: depth)
        case UInt8(ascii: "\""): return .string(try string())
        case UInt8(ascii: "t"): try word("true"); return .bool(true)
        case UInt8(ascii: "f"): try word("false"); return .bool(false)
        case UInt8(ascii: "n"): try word("null"); return .null
        default: return .number(try number())
        }
    }

    private mutating func word(_ w: StaticString) throws {
        let n = w.utf8CodeUnitCount
        guard i + n <= bytes.count, memcmp(bytes.baseAddress! + i, w.utf8Start, n) == 0 else { throw failure }
        i += n
    }

    private mutating func object(depth: Int) throws -> JSONValue {
        i += 1
        skip()
        var out: [String: JSONValue] = [:]
        if next == UInt8(ascii: "}") { i += 1; return .object(out) }
        while true {
            guard next == UInt8(ascii: "\"") else { throw failure }
            let key = try string()
            skip()
            guard next == UInt8(ascii: ":") else { throw failure }
            i += 1
            skip()
            out[key] = try value(depth: depth + 1)
            skip()
            switch next {
            case UInt8(ascii: ","): i += 1; skip()
            case UInt8(ascii: "}"): i += 1; return .object(out)
            default: throw failure
            }
        }
    }

    private mutating func array(depth: Int) throws -> JSONValue {
        i += 1
        skip()
        var out: [JSONValue] = []
        if next == UInt8(ascii: "]") { i += 1; return .array(out) }
        while true {
            out.append(try value(depth: depth + 1))
            skip()
            switch next {
            case UInt8(ascii: ","): i += 1; skip()
            case UInt8(ascii: "]"): i += 1; return .array(out)
            default: throw failure
            }
        }
    }

    // MARK: strings

    private mutating func string() throws -> String {
        i += 1
        let start = i
        while i < bytes.count {
            switch bytes[i] {
            case UInt8(ascii: "\""):
                defer { i += 1 }
                return String(decoding: UnsafeBufferPointer(rebasing: bytes[start..<i]), as: UTF8.self)
            case UInt8(ascii: "\\"): return try escaped(from: start)
            case 0..<0x20: throw failure
            default: i += 1
            }
        }
        throw failure
    }

    /// The rest of a string from its first backslash on.
    private mutating func escaped(from start: Int) throws -> String {
        var out = [UInt8](bytes[start..<i])
        while i < bytes.count {
            let b = bytes[i]
            switch b {
            case UInt8(ascii: "\""):
                i += 1
                return String(decoding: out, as: UTF8.self)
            case UInt8(ascii: "\\"):
                i += 1
                let e = next
                i += 1
                switch e {
                case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"): out.append(e)
                case UInt8(ascii: "b"): out.append(0x08)
                case UInt8(ascii: "f"): out.append(0x0C)
                case UInt8(ascii: "n"): out.append(0x0A)
                case UInt8(ascii: "r"): out.append(0x0D)
                case UInt8(ascii: "t"): out.append(0x09)
                case UInt8(ascii: "u"): out.append(contentsOf: String(try scalar()).utf8)
                default: throw failure
                }
            case 0..<0x20: throw failure
            default:
                out.append(b)
                i += 1
            }
        }
        throw failure
    }

    /// `\uXXXX`, two of them for a character beyond the first 65,536.
    private mutating func scalar() throws -> Character {
        let first = try hex()
        if let s = Unicode.Scalar(first) { return Character(s) }
        // half a pair alone is no text
        guard (0xD800..<0xDC00).contains(first), next == UInt8(ascii: "\\") else { throw failure }
        i += 1
        guard next == UInt8(ascii: "u") else { throw failure }
        i += 1
        let second = try hex()
        guard (0xDC00..<0xE000).contains(second),
              let s = Unicode.Scalar(0x10000 + (first - 0xD800) << 10 + (second - 0xDC00)) else { throw failure }
        return Character(s)
    }

    private mutating func hex() throws -> UInt32 {
        guard i + 4 <= bytes.count else { throw failure }
        var v: UInt32 = 0
        for _ in 0..<4 {
            switch bytes[i] {
            case let b where b >= 0x30 && b <= 0x39: v = v << 4 + UInt32(b - 0x30)
            case let b where b >= 0x41 && b <= 0x46: v = v << 4 + UInt32(b - 0x37)
            case let b where b >= 0x61 && b <= 0x66: v = v << 4 + UInt32(b - 0x57)
            default: throw failure
            }
            i += 1
        }
        return v
    }

    // MARK: numbers

    private static let powers: [Double] = [1, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7, 1e8, 1e9, 1e10, 1e11, 1e12, 1e13, 1e14, 1e15]

    private mutating func number() throws -> Double {
        let start = i
        var digits = 0, mantissa: UInt64 = 0, places = 0, simple = true
        func isDigit(_ b: UInt8) -> Bool { b >= 0x30 && b <= 0x39 }
        let negative = next == UInt8(ascii: "-")
        if negative { i += 1 }
        guard isDigit(next) else { throw failure }
        // no digits after a leading 0
        if next == 0x30, i + 1 < bytes.count, isDigit(bytes[i + 1]) { throw failure }
        while isDigit(next) {
            if digits < 16 { mantissa = mantissa * 10 + UInt64(next - 0x30) }
            digits += 1
            i += 1
        }
        if next == UInt8(ascii: ".") {
            i += 1
            guard isDigit(next) else { throw failure }
            while isDigit(next) {
                if digits < 16 { mantissa = mantissa * 10 + UInt64(next - 0x30) }
                digits += 1
                places += 1
                i += 1
            }
        }
        if next | 0x20 == UInt8(ascii: "e") {
            simple = false
            i += 1
            if next == UInt8(ascii: "+") || next == UInt8(ascii: "-") { i += 1 }
            guard isDigit(next) else { throw failure }
            while isDigit(next) { i += 1 }
        }
        // up to 15 digits both parts are exact, so the division rounds once: the nearest Double
        if simple, digits <= 15 {
            let v = Double(mantissa) / Self.powers[places]
            return negative ? -v : v
        }
        guard let v = Double(String(decoding: UnsafeBufferPointer(rebasing: bytes[start..<i]), as: UTF8.self)), v.isFinite else { throw failure }
        return v
    }
}
