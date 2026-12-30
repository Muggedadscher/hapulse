import Foundation
@testable import HAPulseKit

/// Golden cases computed by the TypeScript code (`apps/ios/tools/export`), stored in `Fixtures/`.
enum Golden {
    /// Reads the text with the app's own `JSONParser` and the types out of its values. `JSONDecoder` finds the kind of a
    /// `JSONValue` by failing at the wrong ones first, and Swift Testing takes a backtrace of every error thrown: that was
    /// 90 % of the whole run (30.12.2026), and on a busy runner other tests ran into their time limits meanwhile.
    static func load<T: Decodable>(_ name: String, as: T.Type = T.self) throws -> T {
        guard let url = Bundle.module.resourceURL?.appendingPathComponent("Fixtures/\(name).json") else {
            throw NSError(domain: "Golden", code: 1)
        }
        return try decode(JSONParser.parse(String(decoding: Data(contentsOf: url), as: UTF8.self)))
    }

    static func decode<T: Decodable>(_ value: JSONValue, as: T.Type = T.self) throws -> T {
        try ValueDecoder(value: value, codingPath: []).read(T.self)
    }
}

/// A `Decoder` over a `JSONValue` that is already there; strict like `JSONDecoder` (no 1.5 as an Int, no missing key).
private struct ValueDecoder: Decoder, SingleValueDecodingContainer {
    let value: JSONValue
    let codingPath: [any CodingKey]
    var userInfo: [CodingUserInfoKey: Any] { [:] }

    func wrong(_ type: Any.Type) -> DecodingError {
        .typeMismatch(type, .init(codingPath: codingPath, debugDescription: "not \(type): \(String(describing: value).prefix(80))"))
    }

    func read<T: Decodable>(_ type: T.Type) throws -> T {
        if type == JSONValue.self { return value as! T }
        if type == URL.self { // `JSONDecoder` reads it from a string as well
            guard let s = value.string, let url = URL(string: s) else { throw wrong(type) }
            return url as! T
        }
        return try T(from: self)
    }

    func container<Key: CodingKey>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> {
        guard let o = value.object else { throw wrong([String: JSONValue].self) }
        return KeyedDecodingContainer(Keyed<Key>(object: o, codingPath: codingPath))
    }
    func unkeyedContainer() throws -> any UnkeyedDecodingContainer {
        guard let a = value.array else { throw wrong([JSONValue].self) }
        return Unkeyed(array: a, codingPath: codingPath)
    }
    func singleValueContainer() -> any SingleValueDecodingContainer { self }

    func decodeNil() -> Bool { value == .null }
    func decode(_ type: Bool.Type) throws -> Bool { if let v = value.bool { return v }; throw wrong(type) }
    func decode(_ type: String.Type) throws -> String { if let v = value.string { return v }; throw wrong(type) }
    func decode(_ type: Double.Type) throws -> Double { if let v = value.number { return v }; throw wrong(type) }
    func decode(_ type: Float.Type) throws -> Float { Float(try decode(Double.self)) }
    func decode(_ type: Int.Type) throws -> Int { try whole(type) }
    func decode(_ type: Int8.Type) throws -> Int8 { try whole(type) }
    func decode(_ type: Int16.Type) throws -> Int16 { try whole(type) }
    func decode(_ type: Int32.Type) throws -> Int32 { try whole(type) }
    func decode(_ type: Int64.Type) throws -> Int64 { try whole(type) }
    func decode(_ type: UInt.Type) throws -> UInt { try whole(type) }
    func decode(_ type: UInt8.Type) throws -> UInt8 { try whole(type) }
    func decode(_ type: UInt16.Type) throws -> UInt16 { try whole(type) }
    func decode(_ type: UInt32.Type) throws -> UInt32 { try whole(type) }
    func decode(_ type: UInt64.Type) throws -> UInt64 { try whole(type) }
    func decode<T: Decodable>(_ type: T.Type) throws -> T { try read(type) }

    private func whole<I: FixedWidthInteger>(_ type: I.Type) throws -> I {
        guard let n = value.number, let i = I(exactly: n) else { throw wrong(type) }
        return i
    }

    private struct Keyed<Key: CodingKey>: KeyedDecodingContainerProtocol {
        let object: [String: JSONValue]
        let codingPath: [any CodingKey]
        var allKeys: [Key] { object.keys.compactMap(Key.init(stringValue:)) }

        func contains(_ key: Key) -> Bool { object[key.stringValue] != nil }
        private func at(_ key: Key) throws -> ValueDecoder {
            guard let v = object[key.stringValue] else {
                throw DecodingError.keyNotFound(key, .init(codingPath: codingPath, debugDescription: "no \(key.stringValue)"))
            }
            return ValueDecoder(value: v, codingPath: codingPath + [key])
        }
        func decodeNil(forKey key: Key) throws -> Bool { try at(key).decodeNil() }
        func decode<T: Decodable>(_ type: T.Type, forKey key: Key) throws -> T { try at(key).read(type) }
        func nestedContainer<N: CodingKey>(keyedBy type: N.Type, forKey key: Key) throws -> KeyedDecodingContainer<N> {
            try at(key).container(keyedBy: type)
        }
        func nestedUnkeyedContainer(forKey key: Key) throws -> any UnkeyedDecodingContainer { try at(key).unkeyedContainer() }
        func superDecoder() throws -> any Decoder { ValueDecoder(value: .object(object), codingPath: codingPath) }
        func superDecoder(forKey key: Key) throws -> any Decoder { try at(key) }
    }

    private struct Unkeyed: UnkeyedDecodingContainer {
        let array: [JSONValue]
        let codingPath: [any CodingKey]
        var currentIndex = 0
        var count: Int? { array.count }
        var isAtEnd: Bool { currentIndex >= array.count }

        private struct Index: CodingKey {
            let intValue: Int?
            var stringValue: String { "\(intValue ?? 0)" }
            init(intValue: Int) { self.intValue = intValue }
            init?(stringValue: String) { nil }
        }
        private func here() throws -> ValueDecoder {
            guard !isAtEnd else {
                throw DecodingError.valueNotFound(JSONValue.self, .init(codingPath: codingPath, debugDescription: "the list ends at \(currentIndex)"))
            }
            return ValueDecoder(value: array[currentIndex], codingPath: codingPath + [Index(intValue: currentIndex)])
        }
        mutating func decodeNil() throws -> Bool {
            let null = try here().decodeNil()
            if null { currentIndex += 1 }
            return null
        }
        mutating func decode<T: Decodable>(_ type: T.Type) throws -> T {
            let v = try here().read(type)
            currentIndex += 1
            return v
        }
        mutating func nestedContainer<N: CodingKey>(keyedBy type: N.Type) throws -> KeyedDecodingContainer<N> {
            let c = try here().container(keyedBy: type)
            currentIndex += 1
            return c
        }
        mutating func nestedUnkeyedContainer() throws -> any UnkeyedDecodingContainer {
            let c = try here().unkeyedContainer()
            currentIndex += 1
            return c
        }
        mutating func superDecoder() throws -> any Decoder {
            let d = try here()
            currentIndex += 1
            return d
        }
    }
}
