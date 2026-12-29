import Foundation
import XCTest
@testable import CaveUI
#if canImport(CryptoKit)
import CryptoKit
#endif

final class HomeTests: XCTestCase {
    private let ask = "this-word-is-for-one-question"
    private let examples = StrictJSON.read(contract("home-2.json")) ?? .null
    private var client = HomeClient(site: "site-1", room: "room-1")

    private static func contract(_ name: String) -> [UInt8] {
        let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let file = tests.deletingLastPathComponent().appendingPathComponent("contracts/\(name)")
        return (try? Data(contentsOf: file)).map { [UInt8]($0) } ?? []
    }

    #if canImport(CryptoKit)
    func testBothFilesAreTheOnesOfTheContract() {
        for (name, wanted) in [
            ("home-2.json", "ecc273b63a954ef2b577d7e4e1591c62e4462426a6d155e838344d7d5c898f76"),
            ("home-2.md", "9853841f196dc8705d2e829d5b0d1177fac37bc158ff71084f5f6aaa5fdce8d3")
        ] {
            XCTAssertEqual(SHA256.hash(data: Self.contract(name)).map { String(format: "%02x", $0) }.joined(), wanted, name)
        }
    }
    #endif

    func testEveryExample() {
        for (list, count) in ["values": 147, "names": 41, "called": 6, "talks": 77] {
            XCTAssertEqual(examples[list].list?.count, count)
            for example in examples[list].list ?? [] {
                XCTAssertTrue(isRight(example, in: list), "\(list): \(example["name"].text ?? "")")
            }
        }
    }

    private func isRight(_ example: JSON, in list: String) -> Bool {
        client = HomeClient(site: "site-1", room: example.object?["room"] == nil ? "room-1" : nil)
        switch list {
        case "values":
            return .bool(state(after: answer(example)) == .good) == example["good"]
        case "names":
            return .bool(HomeNames(answer(example), site: "site-1", ask: ask) != nil) == example["good"]
        case "called":
            client = HomeClient(site: "site-1", room: text(example["values"])["room"].text)
            _ = state(after: answer(example, "values"))
            let names = HomeNames(answer(example, "names"), site: "site-1", ask: ask)
            let called = client.shows(at: (0, 0)).things.map { [$0.id, names?.called($0)?.name, names?.called($0)?.room] }
            return called == example["called"].list?.map { $0.list?.map(\.text) ?? [] }
        default:
            return example["talk"].list?.allSatisfy(isRight) == true
        }
    }

    /// Does one step of a talk. False if the client does not show what the example wants.
    private func isRight(_ step: JSON) -> Bool {
        let at = step["at"].list?.map { Int($0.number ?? 0) } ?? [0, 0]
        if let word = step["asks"].text { _ = client.asks(word, at: (at[0], at[1])) }
        if step["was_away"] == .bool(true) { client.wasAway() }
        if let word = step["hears"].text { client.hears(word, answer(step["answer"], ask: word)) }
        guard let state = step["shows"].text else { return true }
        let shown = client.shows(at: (at[0], at[1]))
        let lines = shown.things.map { thing in
            JSON.list([.text(thing.id), .text(thing.standing.rawValue), thing.age.map { .number(Double($0)) } ?? .null])
        }
        return shown.state.rawValue == state && .list(lines) == step["things"]
            && zip(shown.things, text(step["of"])["things"].list ?? []).allSatisfy(isAsSaid)
    }

    /// True if the room, the kind, the values and the why are the ones of the text.
    private func isAsSaid(_ thing: HomeThing, _ said: JSON) -> Bool {
        let known = ["on", "brightness", "temperature", "humidity", "co2"]
        let values = said["values"].object?.filter { known.contains($0.key) && thing.age != nil } ?? [:]
        let why = thing.standing == .strange ? nil : said["why"].text
        return [thing.room, thing.kind, thing.why] == [said["room"].text, said["kind"].text, why] && thing.values == values
    }

    private func text(_ name: JSON) -> JSON {
        StrictJSON.read(Array((examples["texts"][name.text ?? ""].text ?? "").utf8)) ?? .null
    }

    /// The answer in an example. Without a status it is one that the client can read.
    private func answer(_ example: JSON, _ key: String = "text", ask: String? = nil) -> HomeAnswer {
        if let problem = example["problem"].text {
            return ["network": .noNetwork, "timeout": .noAnswerInTime][problem] ?? .sentSomewhereElse
        }
        let text = examples["texts"][example[key].text ?? ""].text ?? ""
        var bytes = Array(text.replacingOccurrences(of: "@ASK@", with: ask ?? self.ask).utf8)
        bytes += Data(base64Encoded: example["bytes"].text ?? "") ?? Data()
        bytes += [UInt8](repeating: 0x5B, count: Int(example["open"].number ?? 0))
        bytes += [UInt8](repeating: 0x20, count: max(0, Int(example["fill"].number ?? 0) - bytes.count))
        let type = example["status"] == .null ? "application/json" : example["type"].text
        return .response(status: Int(example["status"].number ?? 200), type: type, bytes: bytes)
    }

    private func state(after answer: HomeAnswer) -> HomeClient.State {
        _ = client.asks(ask, at: (0, 0))
        client.hears(ask, answer)
        return client.shows(at: (0, 0)).state
    }

    func testAnswerThatIsCutOffAfterEachOfItsBytesIsNeverTaken() {
        guard case .response(_, let type, let bytes) = answer(.object(["text": .text("one")])) else { return XCTFail("no text") }
        for count in 0...bytes.count {
            let cutOff = HomeAnswer.response(status: 200, type: type, bytes: Array(bytes.prefix(count)))
            XCTAssertEqual(state(after: cutOff), count == bytes.count ? .good : .nothing, "\(count) bytes")
        }
    }

    func testCopyThatGoesOnDoesNotChangeTheOtherOne() {
        XCTAssertEqual(state(after: answer(.object(["text": .text("one")]))), .good)
        var copy = client
        copy.hearsElsewhere(.response(status: 308, type: nil, bytes: []))
        copy.hearsElsewhere(.response(status: 403, type: nil, bytes: []))
        XCTAssertEqual(copy.shows(at: (0, 0)).state, .signedOut)
        XCTAssertFalse(copy.asks("another-word-for-a-question", at: (0, 0)))
        client.hearsElsewhere(.noNetwork)
        XCTAssertEqual(client.shows(at: (0, 0)).state, .good)
    }

    func testSixteenQuestionsWithoutAnEnd() {
        let words = (10...26).map { "this-is-the-question-number-\($0)" }
        XCTAssertEqual(words.map { client.asks($0, at: (0, 0)) }, Array(repeating: true, count: 16) + [false])
        var other = client
        other.hears(words[0], .response(status: 302, type: nil, bytes: []))
        XCTAssertEqual(other.shows(at: (0, 0)).state, .signedOut)
        client.hears(words[0], .noNetwork)
        XCTAssertFalse(client.asks(words[1], at: (0, 0)), "it has no end yet")
        XCTAssertFalse(client.asks("a short word", at: (0, 0)))
        XCTAssertTrue(client.asks(words[16], at: (0, 0)))
    }
}
