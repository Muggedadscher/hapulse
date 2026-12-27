import Foundation
import Testing
@testable import HAPulseKit

/// `JSONParser` reads what `JSONDecoder` reads, and refuses what it refuses.
struct JSONParserTests {
    static let good = [
        "null", "true", " false ", "0", "-0", "-0.0", "12", "-7.25", "0.1", "19.999999999999996", "1e3", "1E-7", "2.5e+10", "123456789012345678",
        "9007199254740993", "1766780000.123456", "0.000001", "5e-324", "100000000000000.5", "0.30000000000000004", "1.7976931348623157e308",
        #""""#, #""Tür öffnen 😀""#, #""a\"b\\c\/d\b\f\n\r\t""#, #""T\u00fcr \u20AC \ud83d\ude00 \u0000""#,
        "[]", "[ ]", "[1, \"a\", null, [true]]", "{}", "{ }", #"{"a": {"b": [1, 2.5, {"c": ""}]}, "ü": false}"#, "\t{\r\n\"a\" : 1 }\n",
    ]
    static let bad = [
        "", " ", "nul", "truex", "tru", "01", "-", "+1", "1.", ".5", "1e", "1e+", "0x10", "NaN", "Infinity", "1 2", "[1 2]", "[", "[1",
        "{", #"{"a"}"#, #"{"a":}"#, "{a:1}", #"{"a":1"#, #"""#, #""a"#, #""\x""#, #""\u12""#, #""\u12G4""#, #""\ud83d""#, #""\ude00""#, #""\ud83d\u0041""#,
        "\"a\nb\"", "'a'", "{not json",
    ]

    @Test(arguments: good) func same(_ text: String) throws {
        #expect(try JSONParser.parse(text) == JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)))
    }

    @Test(arguments: bad) func refused(_ text: String) {
        #expect(throws: JSONParser.Failure.self) { try JSONParser.parse(text) }
        #expect(throws: (any Error).self) { try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)) }
    }

    /// Foundation lets these pass, the JSON standard does not.
    @Test(arguments: ["[1,]", #"{"a":1,}"#]) func strict(_ text: String) {
        #expect(throws: JSONParser.Failure.self) { try JSONParser.parse(text) }
    }

    /// Whatever number Swift prints comes back as the same one.
    @Test func numbers() throws {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<20_000 {
            let v = Double(sign: .plus, exponent: .random(in: -40...60, using: &random), significand: .random(in: 1..<2, using: &random))
            let short = (v * 1000).rounded() / 1000
            #expect(try JSONParser.parse("[\(v),\(-short)]") == .array([.number(v), .number(-short)]))
        }
    }

    @Test func tooDeep() {
        let deep = String(repeating: "[", count: 100_000)
        #expect(throws: JSONParser.Failure.self) { try JSONParser.parse(deep) }
    }

    /// The demo home as it comes from the export.
    @Test func demoHome() throws {
        let url = try #require(Resources.url("demo.json"))
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(try JSONParser.parse(text) == JSONDecoder().decode(JSONValue.self, from: Data(text.utf8)))
    }
}
