import XCTest
@testable import CaveUI

final class StrictJSONTests: XCTestCase {
    private func read(_ text: String) -> JSON? { StrictJSON.read(Array(text.utf8)) }

    func testWhatIsRightIsReadAsItStands() {
        let numbers = read("[0,-0.5,10,0.1,1e2,1E+2,25e-1,1e-999,9007199254740991,9007199254740993.0]")?.list
        XCTAssertEqual(numbers?.map(\.number), [0, -0.5, 10, 0.1, 100, 100, 2.5, 0, 9_007_199_254_740_991, 9_007_199_254_740_992])
        let objects = read("\t[ { } ,\r\n[ ] , { \"a\" : true } , { \"a\" : 1 , \"b\" : \"\" } ] ")
        XCTAssertEqual(objects, .list([.object([:]), .list([]), .object(["a": .bool(true)]), .object(["a": .number(1), "b": .text("")])]))
        let signs = "/* ' \u{7F}\u{E9}\u{2028}\u{1F600}\u{FFFD}\u{FEFF}" + String(repeating: "\u{301}", count: 500)
        XCTAssertEqual(read("\"\(signs)\""), .text(signs))
        let escapes = read(#""\"\\\/\b\f\n\r\t\u0000\u00e9\u00E9\ud83d\ude00\uDBFF\uDFFF\ud7ff\ue000""#)
        XCTAssertEqual(escapes, .text("\"\\/\u{8}\u{C}\n\r\t\0\u{E9}\u{E9}\u{1F600}\u{10FFFF}\u{D7FF}\u{E000}"))
    }

    func testControlCharacterInsideOfATextIsRefused() {
        for control in UInt8(0)..<0x20 { XCTAssertNil(read("\"\(Character(Unicode.Scalar(control)))\""), "\(control)") }
    }

    func testWrongNumbersCommentsSingleQuotesAndOtherMistakesAreRefused() {
        for text in [
            "+1", ".5", "1.", "01", "1e", "0x1", "-", "-01", "1.e1", "1e+", "1e1.5", "1_0", "\u{661}", "1e999", "-1e999", "NaN", "inf",
            "9007199254740992", "-9007199254740992", "/* a */ 1", "1/* a */", "// a\n1", "1// a", "# a\n1", "'a'", "{'a':1}",
            "", " ", "{}{}", "1 2", "null\0", "\u{FEFF}{}", "\u{B}1", "\u{C}1", "\u{A0}1", "True", "truE", "falsy", "nul", "a",
            "[1,]", "[,1]", "[1 2]", "[1", "[1}", "]", "[1]]", "{\"a\":1,}", "{,}", "{\"a\"}", "{\"a\" 1}", "{\"a\":}", "\"", "\"a", "\"\\\"",
            "{\"a\":1 \"b\":2}", "{a:1}", "{1:1}", "{\"a\":1", "{\"a\":1]", "{\"a\":1,\"\\u0061\":2}", "[{\"b\":{\"a\":1,\"a\":2}}]",
            #""\a""#, #""\U0041""#, #""\u004""#, #""\u004g""#, #""\u+041""#, #""\ud83d""#, #""\ude00""#, #""\ude00\ud83d""#,
            #""\ud83d\ud83d""#, #""\ud83d\u0041""#, #""\ud83dude00""#, #""\ud83d\n""#, #""\ud83d\ude0""#
        ] {
            XCTAssertNil(read(text), text)
        }
    }

    func test262144TimesABracketIsRefused() {
        XCTAssertNil(read(String(repeating: "[", count: 262_144)))
        XCTAssertNil(read(String(repeating: "{\"\":", count: 52_428)))
    }

    func testTextOf262144BytesIsReadInLessThanOneSecond() {
        // Swift itself needs many seconds to compare names with so many accents. So this one is refused.
        let accents = "{\"a\(String(repeating: "\u{316}\u{301}", count: 65_000))\":1}"
        XCTAssertLessThan(ContinuousClock().measure { XCTAssertNil(read(accents)) }, .seconds(1))
        for (start, part, end) in [("\"", "a", "\""), ("\"", "\\n", "\""), ("[0", ",0", "]"), ("[{\"\":0}", ",{\"\":0}", "]")] {
            let many = String(repeating: part, count: 262_130 / part.utf8.count)
            let text = (start + many + end).padding(toLength: 262_144, withPad: " ", startingAt: 0)
            XCTAssertLessThan(ContinuousClock().measure { XCTAssertNotNil(read(text)) }, .seconds(1), part)
        }
    }
}
