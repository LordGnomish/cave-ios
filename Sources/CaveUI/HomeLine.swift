/// A word that the home can write on its open line.
enum Word: Equatable {
    /// Something in the home has changed.
    case changed
    /// The home is still here.
    case here
}

/// Reads server-sent events from pieces of bytes and keeps only unfinished input.
struct HomeLine {
    private static let limit = 65_536
    private static let byteOrderMark: [UInt8] = [0xEF, 0xBB, 0xBF]

    /// Whether a size limit has permanently broken this reader.
    private(set) var isBroken = false

    private var beginning: [UInt8] = []
    private var isAtBeginning = true
    private var line: [UInt8] = []
    private var eventLength = 0
    private var eventWord: Word? = nil
    private var hasData = false
    private var skipsLineFeed = false

    /// Makes a reader for the beginning of a new connection.
    init() {}

    /// Consumes one piece of bytes and returns the words completed by it.
    mutating func hears(_ bytes: [UInt8]) -> [Word] {
        var words: [Word] = []
        guard !isBroken else { return words }

        for byte in bytes {
            if isAtBeginning {
                beginning.append(byte)
                if Self.byteOrderMark.starts(with: beginning) {
                    if beginning.count == Self.byteOrderMark.count {
                        isAtBeginning = false
                        beginning.removeAll()
                    }
                    continue
                }
                isAtBeginning = false
                let delayed = beginning
                beginning.removeAll()
                for oldByte in delayed {
                    hear(oldByte, into: &words)
                }
            } else {
                hear(byte, into: &words)
            }
            if isBroken { break }
        }
        return words
    }

    /// Consumes one byte after any leading byte-order mark.
    private mutating func hear(_ byte: UInt8, into words: inout [Word]) {
        if skipsLineFeed {
            skipsLineFeed = false
            if byte == 10 { return }
        }
        if byte == 13 {
            finishLine(into: &words)
            skipsLineFeed = true
            return
        }
        if byte == 10 {
            finishLine(into: &words)
            return
        }

        line.append(byte)
        eventLength += 1
        if line.count > Self.limit {
            breakIt()
            return
        }
        if eventLength > Self.limit {
            breakIt()
        }
    }

    /// Ends the current line and dispatches its event when the line is empty.
    private mutating func finishLine(into words: inout [Word]) {
        if line.isEmpty {
            if hasData, let eventWord {
                words.append(eventWord)
            }
            eventWord = nil
            hasData = false
            eventLength = 0
        } else {
            readField()
        }
        line.removeAll(keepingCapacity: true)
    }

    /// Reads event or data from the current line and ignores every other field.
    private mutating func readField() {
        guard line[0] != 58 else { return }

        let colon = line.firstIndex(of: 58)
        let nameEnd = colon ?? line.endIndex
        let name = line[..<nameEnd]
        var valueStart = nameEnd
        if colon != nil { valueStart += 1 }
        if valueStart < line.endIndex, line[valueStart] == 32 {
            valueStart += 1
        }
        let value = line[valueStart...]

        if name.elementsEqual([101, 118, 101, 110, 116]) {
            eventWord = Self.word(for: value)
        } else if name.elementsEqual([100, 97, 116, 97]) {
            hasData = true
        }
    }

    /// Matches an event value as bytes without turning it into text.
    private static func word(for value: ArraySlice<UInt8>) -> Word? {
        if value.elementsEqual([99, 104, 97, 110, 103, 101, 100]) { return .changed }
        if value.elementsEqual([104, 101, 114, 101]) { return .here }
        return nil
    }

    /// Throws unfinished input away and refuses everything that comes later.
    private mutating func breakIt() {
        isBroken = true
        isAtBeginning = false
        beginning.removeAll()
        line.removeAll()
        eventLength = 0
        eventWord = nil
        hasData = false
        skipsLineFeed = false
    }
}
