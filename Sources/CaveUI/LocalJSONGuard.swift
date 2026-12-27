import Foundation

public enum JSONGuardError: Error, Equatable, Sendable {
    case tooLarge(Int)
    case invalidUTF8
    case unexpectedEnd
    case unexpectedByte(UInt8, Int)
    case invalidLiteral(Int)
    case invalidNumber(Int)
    case invalidEscape(Int)
    case invalidUnicodeEscape(Int)
    case unpairedSurrogate(Int)
    case controlCharacterInString(Int)
    case duplicateKey(Int)
    case depthLimitExceeded
    case expectedColon(Int)
    case expectedCommaOrEnd(Int)
    case trailingData(Int)
}

extension JSONGuardError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .tooLarge(let n):          return "JSON exceeds \(JSONGuard.maxByteCount) bytes (\(n))"
        case .invalidUTF8:              return "invalid UTF-8"
        case .unexpectedEnd:            return "unexpected end of input"
        case .unexpectedByte(let b, let p): return "unexpected byte 0x\(String(b, radix: 16)) at offset \(p)"
        case .invalidLiteral(let p):    return "invalid literal at offset \(p)"
        case .invalidNumber(let p):     return "invalid number at offset \(p)"
        case .invalidEscape(let p):     return "invalid escape at offset \(p)"
        case .invalidUnicodeEscape(let p): return "invalid \\u escape at offset \(p)"
        case .unpairedSurrogate(let p): return "unpaired surrogate at offset \(p)"
        case .controlCharacterInString(let p): return "unescaped control character at offset \(p)"
        case .duplicateKey(let p): return "duplicate key at offset \(p)"
        case .depthLimitExceeded:       return "nesting exceeds \(JSONGuard.maxDepth) levels"
        case .expectedColon(let p):     return "expected ':' at offset \(p)"
        case .expectedCommaOrEnd(let p): return "expected ',' or closing bracket at offset \(p)"
        case .trailingData(let p):      return "trailing data at offset \(p)"
        }
    }
}

public enum JSONGuard {
    public static let maxByteCount = 64 * 1024
    public static let maxDepth = 32

    /// Pure guard: validates raw JSON bytes before Foundation decodes them.
    /// Rejects oversize input, invalid UTF-8, malformed grammar, trailing data,
    /// excessive depth, and duplicate keys at any nesting depth.
    public static func validate(_ data: Data) throws {
        guard data.count <= maxByteCount else { throw JSONGuardError.tooLarge(data.count) }
        guard !data.isEmpty else { throw JSONGuardError.unexpectedEnd }
        // Rejects overlong encodings, CESU-8 surrogate encodings, stray continuation bytes.
        guard String(data: data, encoding: .utf8) != nil else { throw JSONGuardError.invalidUTF8 }
        var parser = Parser(bytes: [UInt8](data))
        try parser.parseValue(depth: 0)
        parser.skipWhitespace()
        guard parser.pos == parser.bytes.count else {
            throw JSONGuardError.trailingData(parser.pos)
        }
    }

    private struct Parser {
        let bytes: [UInt8]
        var pos = 0

        mutating func skipWhitespace() {
            while pos < bytes.count {
                switch bytes[pos] {
                case 0x20, 0x09, 0x0A, 0x0D: pos += 1   // space, tab, LF, CR only
                default: return
                }
            }
        }

        mutating func consume(_ byte: UInt8) -> Bool {
            guard pos < bytes.count, bytes[pos] == byte else { return false }
            pos += 1
            return true
        }

        mutating func parseValue(depth: Int) throws {
            skipWhitespace()
            guard pos < bytes.count else { throw JSONGuardError.unexpectedEnd }
            switch bytes[pos] {
            case 0x7B: try parseObject(depth: depth)      // {
            case 0x5B: try parseArray(depth: depth)       // [
            case 0x22: _ = try parseString()              // "
            case 0x74: try parseLiteral("true")           // t
            case 0x66: try parseLiteral("false")          // f
            case 0x6E: try parseLiteral("null")           // n
            case 0x2D, 0x30...0x39: try parseNumber()     // - or digit
            default: throw JSONGuardError.unexpectedByte(bytes[pos], pos)
            }
        }

        mutating func parseObject(depth: Int) throws {
            // Checked before recursing: stack depth is bounded by maxDepth.
            guard depth < JSONGuard.maxDepth else { throw JSONGuardError.depthLimitExceeded }
            pos += 1 // {
            var keys: Set<String> = []
            skipWhitespace()
            if consume(0x7D) { return } // }
            while true {
                skipWhitespace()
                guard pos < bytes.count else { throw JSONGuardError.unexpectedEnd }
                guard bytes[pos] == 0x22 else {
                    throw JSONGuardError.unexpectedByte(bytes[pos], pos)
                }
                let keyStart = pos
                let key = try parseString()          // fully escape-decoded
                if keys.contains(key) {
                    throw JSONGuardError.duplicateKey(keyStart)
                }
                keys.insert(key)
                skipWhitespace()
                guard consume(0x3A) else { throw JSONGuardError.expectedColon(pos) } // :
                try parseValue(depth: depth + 1)
                skipWhitespace()
                if consume(0x7D) { return } // }
                guard consume(0x2C) else { throw JSONGuardError.expectedCommaOrEnd(pos) } // ,
            }
        }

        mutating func parseArray(depth: Int) throws {
            guard depth < JSONGuard.maxDepth else { throw JSONGuardError.depthLimitExceeded }
            pos += 1 // [
            skipWhitespace()
            if consume(0x5D) { return } // ]
            while true {
                try parseValue(depth: depth + 1)
                skipWhitespace()
                if consume(0x5D) { return } // ]
                guard consume(0x2C) else { throw JSONGuardError.expectedCommaOrEnd(pos) } // ,
            }
        }

        /// Caller has verified bytes[pos] == 0x22. Returns the decoded string,
        /// with all escapes and surrogate pairs resolved.
        mutating func parseString() throws -> String {
            pos += 1 // opening quote
            var result = String()
            var segmentStart = pos
            while pos < bytes.count {
                switch bytes[pos] {
                case 0x22: // "
                    result.append(contentsOf: decodeSegment(segmentStart..<pos))
                    pos += 1
                    return result
                case 0x5C: // backslash
                    result.append(contentsOf: decodeSegment(segmentStart..<pos))
                    pos += 1
                    guard pos < bytes.count else { throw JSONGuardError.unexpectedEnd }
                    let escapePos = pos
                    let escaped = bytes[pos]
                    pos += 1
                    switch escaped {
                    case 0x22: result.unicodeScalars.append("\u{22}")
                    case 0x5C: result.unicodeScalars.append("\u{5C}")
                    case 0x2F: result.unicodeScalars.append("\u{2F}")
                    case 0x62: result.unicodeScalars.append("\u{08}") // b
                    case 0x66: result.unicodeScalars.append("\u{0C}") // f
                    case 0x6E: result.unicodeScalars.append("\u{0A}") // n
                    case 0x72: result.unicodeScalars.append("\u{0D}") // r
                    case 0x74: result.unicodeScalars.append("\u{09}") // t
                    case 0x75: // u
                        result.unicodeScalars.append(try parseUnicodeEscape(escapePos: escapePos))
                    default:
                        throw JSONGuardError.invalidEscape(escapePos)
                    }
                    segmentStart = pos
                case 0x00...0x1F:
                    throw JSONGuardError.controlCharacterInString(pos)
                default:
                    pos += 1 // ASCII or multi-byte UTF-8 lead/continuation bytes
                }
            }
            throw JSONGuardError.unexpectedEnd
        }

        private func decodeSegment(_ range: Range<Int>) -> String {
            // Boundaries always fall on ASCII bytes (quote, backslash, control
            // character), which never occur inside a multi-byte UTF-8 sequence,
            // and the full input was validated as UTF-8 up front.
            String(decoding: bytes[range], as: UTF8.self)
        }

        mutating func parseUnicodeEscape(escapePos: Int) throws -> UnicodeScalar {
            let high = try parseHex4()
            switch high {
            case 0xD800...0xDBFF:
                guard pos + 1 < bytes.count, bytes[pos] == 0x5C, bytes[pos + 1] == 0x75 else {
                    throw JSONGuardError.unpairedSurrogate(escapePos)
                }
                pos += 2 // \u
                let low = try parseHex4()
                guard (0xDC00...0xDFFF).contains(low) else {
                    throw JSONGuardError.unpairedSurrogate(escapePos)
                }
                let value = 0x10000 + ((high - 0xD800) << 10) + (low - 0xDC00)
                guard let scalar = UnicodeScalar(value) else {
                    throw JSONGuardError.unpairedSurrogate(escapePos)
                }
                return scalar
            case 0xDC00...0xDFFF:
                throw JSONGuardError.unpairedSurrogate(escapePos)
            default:
                guard let scalar = UnicodeScalar(high) else {
                    throw JSONGuardError.invalidUnicodeEscape(escapePos)
                }
                return scalar
            }
        }

        mutating func parseHex4() throws -> UInt32 {
            guard pos + 4 <= bytes.count else { throw JSONGuardError.unexpectedEnd }
            var value: UInt32 = 0
            for i in 0..<4 {
                let byte = bytes[pos + i]
                let digit: UInt32
                switch byte {
                case 0x30...0x39: digit = UInt32(byte - 0x30)
                case 0x41...0x46: digit = UInt32(byte - 0x41) + 10
                case 0x61...0x66: digit = UInt32(byte - 0x61) + 10
                default: throw JSONGuardError.invalidUnicodeEscape(pos + i)
                }
                value = value * 16 + digit
            }
            pos += 4
            return value
        }

        mutating func parseLiteral(_ literal: String) throws {
            let expected = Array(literal.utf8)
            guard pos + expected.count <= bytes.count else { throw JSONGuardError.unexpectedEnd }
            for (offset, byte) in expected.enumerated() {
                guard bytes[pos + offset] == byte else {
                    throw JSONGuardError.invalidLiteral(pos + offset)
                }
            }
            pos += expected.count
        }

        mutating func parseNumber() throws {
            let start = pos
            if bytes[pos] == 0x2D { pos += 1 } // -
            guard pos < bytes.count else { throw JSONGuardError.unexpectedEnd }
            if bytes[pos] == 0x30 { // 0 (no leading zeros allowed)
                pos += 1
            } else if (0x31...0x39).contains(bytes[pos]) {
                while pos < bytes.count && (0x30...0x39).contains(bytes[pos]) { pos += 1 }
            } else {
                throw JSONGuardError.invalidNumber(start)
            }
            if pos < bytes.count && bytes[pos] == 0x2E { // .
                pos += 1
                guard pos < bytes.count && (0x30...0x39).contains(bytes[pos]) else {
                    throw JSONGuardError.invalidNumber(start)
                }
                while pos < bytes.count && (0x30...0x39).contains(bytes[pos]) { pos += 1 }
            }
            if pos < bytes.count && (bytes[pos] == 0x65 || bytes[pos] == 0x45) { // e E
                pos += 1
                if pos < bytes.count && (bytes[pos] == 0x2B || bytes[pos] == 0x2D) { pos += 1 } // + -
                guard pos < bytes.count && (0x30...0x39).contains(bytes[pos]) else {
                    throw JSONGuardError.invalidNumber(start)
                }
                while pos < bytes.count && (0x30...0x39).contains(bytes[pos]) { pos += 1 }
            }
        }
    }
}

