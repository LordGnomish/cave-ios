/// A value out of a JSON text. Here true is never 1.
enum JSON: Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case text(String)
    case list([JSON])
    case object([String: JSON])

    var number: Double? { if case .number(let number) = self { number } else { nil } }
    var text: String? { if case .text(let text) = self { text } else { nil } }
    var list: [JSON]? { if case .list(let list) = self { list } else { nil } }
    var object: [String: JSON]? { if case .object(let object) = self { object } else { nil } }

    /// A part of an object. A part that is not there looks like null.
    subscript(name: String) -> JSON { object?[name] ?? .null }
}

/// Reads one JSON text from its bytes. It repairs nothing: what is not exactly right is refused.
struct StrictJSON {
    private struct Refused: Error {}

    private static let escapes: [Unicode.Scalar: String] = [
        "\"": "\"", "\\": "\\", "/": "/", "b": "\u{8}", "f": "\u{C}", "n": "\n", "r": "\r", "t": "\t"
    ]

    private let bytes: [UInt8]
    private var position = 0

    static func read(_ bytes: [UInt8]) -> JSON? {
        // Swift repairs wrong UTF-8. Then these are no longer the same bytes.
        guard bytes.count <= 262_144, String(decoding: bytes, as: UTF8.self).utf8.elementsEqual(bytes) else { return nil }
        var reader = StrictJSON(bytes: bytes)
        guard let value = try? reader.value(level: 1), reader.here == nil else { return nil }
        return value
    }

    private mutating func value(level: Int) throws -> JSON {
        // The contract has four levels. Without a limit, very many brackets would end the program.
        guard level <= 100 else { throw Refused() }
        skipSpace()
        defer { skipSpace() }
        switch here {
        case "{": return .object(try object(level: level))
        case "[": return .list(try list(level: level))
        case "\"": return .text(try text())
        case "t": return try expect("true", for: .bool(true))
        case "f": return try expect("false", for: .bool(false))
        case "n": return try expect("null")
        default: return .number(try number())
        }
    }

    private mutating func object(level: Int) throws -> [String: JSON] {
        var object: [String: JSON] = [:]
        try expect("{")
        skipSpace()
        while !skip("}") {
            if !object.isEmpty { try expect(",") }
            guard let name = try value(level: level + 1).text else { throw Refused() }
            try expect(":")
            let sameName = object.updateValue(try value(level: level + 1), forKey: name)
            guard sameName == nil else { throw Refused() }
        }
        return object
    }

    private mutating func list(level: Int) throws -> [JSON] {
        var list: [JSON] = []
        try expect("[")
        skipSpace()
        while !skip("]") {
            if !list.isEmpty { try expect(",") }
            list.append(try value(level: level + 1))
        }
        return list
    }

    private mutating func text() throws -> String {
        var characters: [UInt8] = []
        try expect("\"")
        while !skip("\"") {
            if skip("\\") {
                characters += try escapedCharacter().utf8
            } else {
                characters.append(try next())
            }
        }
        let text = String(decoding: characters, as: UTF8.self)
        // To compare texts, Swift puts the accents of each letter in order. With 100000 accents this takes many seconds.
        guard !text.contains(where: { $0.utf8.count > 1000 }) else { throw Refused() }
        return text
    }

    private mutating func escapedCharacter() throws -> String {
        if skip("u") { return try numberedCharacter() }
        guard let character = Self.escapes[Unicode.Scalar(try next())] else { throw Refused() }
        return character
    }

    /// A number above FFFF is written in two halves.
    private mutating func numberedCharacter() throws -> String {
        var halves = [try fourHexDigits()]
        if UTF16.isLeadSurrogate(halves[0]) {
            try expect("\\u")
            halves.append(try fourHexDigits())
        }
        // Swift repairs a half that stands alone. Then these are no longer the same halves.
        let character = String(decoding: halves, as: UTF16.self)
        guard character.utf16.elementsEqual(halves) else { throw Refused() }
        return character
    }

    private mutating func fourHexDigits() throws -> UInt16 {
        let digits = String(decoding: [try next(), try next(), try next(), try next()], as: UTF8.self)
        guard digits.allSatisfy(\.isHexDigit), let number = UInt16(digits, radix: 16) else { throw Refused() }
        return number
    }

    private mutating func number() throws -> Double {
        let start = position
        _ = skip("-")
        // After a zero in front comes no other digit.
        if !skip("0") { try digits() }
        let endOfWholeNumber = position
        if skip(".") { try digits() }
        if skip("e") || skip("E") {
            _ = skip("+") || skip("-")
            try digits()
        }
        let most = position == endOfWholeNumber ? 9_007_199_254_740_991 : Double.greatestFiniteMagnitude
        let number = Double(String(decoding: bytes[start..<position], as: UTF8.self))
        guard let number, number.magnitude <= most else { throw Refused() }
        return number
    }

    private mutating func digits() throws {
        let start = position
        while let here, ("0"..."9").contains(here) { position += 1 }
        guard position > start else { throw Refused() }
    }

    private mutating func skipSpace() {
        while skip(" ") || skip("\n") || skip("\r") || skip("\t") {}
    }

    /// The byte that stands here, as a character. Nil at the end.
    private var here: Unicode.Scalar? { position < bytes.count ? Unicode.Scalar(bytes[position]) : nil }

    /// The next byte of a text. A control character cannot stand there.
    private mutating func next() throws -> UInt8 {
        guard position < bytes.count, bytes[position] >= 0x20 else { throw Refused() }
        position += 1
        return bytes[position - 1]
    }

    private mutating func skip(_ character: Unicode.Scalar) -> Bool {
        guard position < bytes.count, bytes[position] == UInt8(ascii: character) else { return false }
        position += 1
        return true
    }

    /// Goes past these characters. Three words stand for a value.
    @discardableResult
    private mutating func expect(_ characters: String, for value: JSON = .null) throws -> JSON {
        for character in characters.unicodeScalars {
            guard skip(character) else { throw Refused() }
        }
        return value
    }
}
