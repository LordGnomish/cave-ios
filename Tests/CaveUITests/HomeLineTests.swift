import XCTest
@testable import CaveUI

final class HomeLineTests: XCTestCase {
    private func bytes(_ text: String) -> [UInt8] { Array(text.utf8) }

    private func read(_ bytes: [UInt8]) -> [Word] {
        var reader = HomeLine()
        return reader.hears(bytes)
    }

    private func read(_ text: String) -> [Word] { read(bytes(text)) }

    func testEveryExampleAtEveryCutAndOneByteAtATime() {
        let marked = [UInt8]([0xEF, 0xBB, 0xBF]) + bytes("event:here\ndata\n\n")
            + bytes("event: elsewhere\ndata:x\n\n")
            + bytes("data:x\n\nevent: changed\n\n")
            + bytes("event: changed\ndata:\n\nevent: here")
        let examples: [([UInt8], [Word])] = [
            (bytes("event: changed\ndata: {\"rooms\":[\"room-1\"]}\n\n"), [.changed]),
            (bytes("event: here\rdata: {}\r\r"), [.here]),
            (bytes(": note\r\nid: 9\r\nevent: changed\r\ndata: one\r\ndata: two\r\nretry: 5\r\n\r\nevent: here\ndata:\n\n"), [.changed, .here]),
            (marked, [.here, .changed]),
            ([0xEF] + bytes("event: changed\ndata\n\nevent: here\ndata\n\n"), [.here]),
            ([0xEF] + bytes("xevent: changed\ndata\n\nevent: here\ndata\n\n"), [.here]),
            ([0xEF, 0xBB] + bytes("event: changed\ndata\n\nevent: here\ndata\n\n"), [.here]),
            ([0xEF, 0xBB] + bytes("xevent: changed\ndata\n\nevent: here\ndata\n\n"), [.here])
        ]

        for (example, expected) in examples {
            XCTAssertEqual(read(example), expected)
            for cut in 0...example.count {
                var reader = HomeLine()
                var actual = reader.hears(Array(example[..<cut]))
                actual.append(contentsOf: reader.hears(Array(example[cut...])))
                XCTAssertEqual(actual, expected, "cut \(cut)")
            }

            var reader = HomeLine()
            var actual: [Word] = []
            for byte in example {
                actual.append(contentsOf: reader.hears([byte]))
            }
            XCTAssertEqual(actual, expected, "one byte at a time")
        }
    }

    func testCarriageReturnAndLineFeedInDifferentPiecesAreOneLineEnding() {
        var reader = HomeLine()
        XCTAssertEqual(reader.hears(bytes("event: changed\r")), [])
        XCTAssertEqual(reader.hears(bytes("\ndata: x\n\n")), [.changed])
    }

    func testByteOrderMarkOnlyAtTheBeginning() {
        var reader = HomeLine()
        XCTAssertEqual(reader.hears([0xEF]), [])
        XCTAssertEqual(reader.hears([0xBB]), [])
        XCTAssertEqual(reader.hears([0xBF] + bytes("event: changed\ndata\n\n")), [.changed])

        let middle = bytes("ev") + [0xEF, 0xBB, 0xBF]
            + bytes("ent: changed\ndata\n\n")
        XCTAssertEqual(read(middle), [])
    }

    func testOnlyExactEventSyntaxAndWordsCount() {
        XCTAssertEqual(read("event:changed\ndata\n\n"), [.changed])
        for text in [
            "event:  changed\ndata\n\n",
            "event: changed \ndata\n\n",
            "Event: changed\ndata\n\n",
            "event: Changed\ndata\n\n",
            "event: elsewhere\ndata\n\n",
            "data\n\n"
        ] {
            XCTAssertEqual(read(text), [], text)
        }
    }

    func testTheLastEventFieldCounts() {
        XCTAssertEqual(read("event: changed\nevent: here\ndata\n\n"), [.here])
        XCTAssertEqual(read("event: here\nevent: changed\ndata\n\n"), [.changed])
        XCTAssertEqual(read("event: changed\nevent: other\ndata\n\n"), [])
    }

    func testDataFieldIsRequiredAndBareDataCounts() {
        XCTAssertEqual(read("event: changed\n\n"), [])
        XCTAssertEqual(read("event: changed\ndata\n\n"), [.changed])
        XCTAssertEqual(read("event: changed\nid: 8\nretry: 100\n\n"), [])
        XCTAssertEqual(read("event: changed\ndata\n\ndata\n\n"), [.changed])
    }

    func testCommentsIdAndRetryBetweenFieldsChangeNothing() {
        let text = ": before\nevent: changed\nid: 8\n: between\nretry: 100\ndata: {}\nid: 9\n\n"
        XCTAssertEqual(read(text), [.changed])
    }

    func testLineOf65536BytesIsTakenAndOneMoreBreaksIt() {
        let longest = [UInt8]([58]) + [UInt8](repeating: 120, count: 65_535)
        let event = bytes("event: changed\ndata\n\n")

        var accepted = HomeLine()
        XCTAssertEqual(accepted.hears(longest + [10, 10] + event), [.changed])
        XCTAssertFalse(accepted.isBroken)

        var broken = HomeLine()
        _ = broken.hears(longest + [120])
        XCTAssertTrue(broken.isBroken)
        let keptLists = Mirror(reflecting: broken).children.compactMap { $0.value as? [UInt8] }
        XCTAssertFalse(keptLists.isEmpty)
        XCTAssertTrue(keptLists.allSatisfy { $0.isEmpty })
        XCTAssertEqual(broken.hears(event), [])
    }

    func testEventOf65536BytesIsTakenAndOneMoreBreaksIt() {
        let ending = bytes("event: changed\ndata\n\n")
        let comment = [UInt8]([58]) + [UInt8](repeating: 120, count: 65_517)
        let longerComment = [UInt8]([58]) + [UInt8](repeating: 120, count: 65_518)

        var accepted = HomeLine()
        XCTAssertEqual(accepted.hears(comment + [10] + ending), [.changed])
        XCTAssertFalse(accepted.isBroken)

        var broken = HomeLine()
        XCTAssertEqual(broken.hears(longerComment + [10] + ending), [])
        XCTAssertTrue(broken.isBroken)
        var completed = HomeLine()
        let flood = [UInt8](repeating: 120, count: 65_537)
        XCTAssertEqual(completed.hears(ending + flood), [.changed])
        XCTAssertTrue(completed.isBroken)
        for byte in ending { XCTAssertEqual(completed.hears([byte]), []) }
    }

    func testAHundredThousandDataLinesWithoutAnEmptyLineBreakIt() {
        var reader = HomeLine()
        let dataLine = bytes("data\n")
        for _ in 0..<100_000 {
            _ = reader.hears(dataLine)
        }
        XCTAssertTrue(reader.isBroken)
        XCTAssertEqual(reader.hears(bytes("event: here\ndata\n\n")), [])
    }

    func testZeroInWordAndInvalidUTF8InData() {
        let zeroWord = bytes("event: chan") + [0] + bytes("ged\ndata\n\n")
        XCTAssertEqual(read(zeroWord), [])

        let invalidData = bytes("event: here\ndata: ") + [0xFF, 0xFE, 0x80] + bytes("\n\n")
        XCTAssertEqual(read(invalidData), [.here])
    }

    func testTwentyThousandRandomPiecesStayBounded() {
        let invalidData = bytes("data: ") + [0xFF, 0] + bytes("\n")
        let tokens: [[UInt8]] = [
            bytes("event: changed\n"), bytes("event: here\r"),
            bytes("event: other\n"), bytes("data\n"),
            bytes("data: {}\r\n"), bytes("\n"), bytes("\r"),
            bytes("\r\n"), bytes(": comment\n"), bytes("id: 1\n"),
            bytes("retry: 2\n"), invalidData, bytes("Event: changed\n"),
            bytes("x\n"), [0xEF, 0xBB, 0xBF] + bytes(": comment\n")
        ]
        var chance: UInt64 = 0x9E3779B97F4A7C15
        var reader = HomeLine()
        var heard = 0
        var eventLines = 0

        for _ in 0..<20_000 {
            chance = chance &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let choice = Int((chance >> 32) % UInt64(tokens.count))
            // Every token ends its lines, and only these three contain "event".
            if choice < 3 { eventLines += 1 }
            heard += reader.hears(tokens[choice]).count
            if reader.isBroken { reader = HomeLine() }
        }
        XCTAssertLessThanOrEqual(heard, eventLines)
    }
}
