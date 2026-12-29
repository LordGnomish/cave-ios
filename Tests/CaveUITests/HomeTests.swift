import Foundation
import XCTest
@testable import CaveUI
#if canImport(CryptoKit)
import CryptoKit
#endif

final class HomeTests: XCTestCase {
    private let ask = "this-word-is-for-one-question"
    private let one = JSON.object(["text": .text("one")])
    private let examples = StrictJSON.read(contract("home-2.json")) ?? .null
    private var client = HomeClient(site: "site-1", room: "room-1")

    private static func contract(_ name: String) -> [UInt8] {
        let file = URL(fileURLWithPath: "\(#filePath)/../../../contracts/\(name)").standardized
        return (try? Data(contentsOf: file)).map { [UInt8]($0) } ?? []
    }

    #if canImport(CryptoKit)
    func testBothFilesAreTheOnesOfTheContract() {
        func sum(_ name: String) -> String { SHA256.hash(data: Self.contract(name)).map { String(format: "%02x", $0) }.joined() }
        XCTAssertEqual(sum("home-2.json"), "ecc273b63a954ef2b577d7e4e1591c62e4462426a6d155e838344d7d5c898f76")
        XCTAssertEqual(sum("home-2.md"), "9853841f196dc8705d2e829d5b0d1177fac37bc158ff71084f5f6aaa5fdce8d3")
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
        if list == "talks" { return example["talk"].list?.allSatisfy(isRight) == true }
        if list == "values" { return .bool(state(after: answer(example)) == .good) == example["good"] }
        if list == "names" { return .bool(HomeNames(answer(example), site: "site-1", ask: ask) != nil) == example["good"] }
        client = HomeClient(site: "site-1", room: text(example["values"])["room"].text)
        _ = state(after: answer(example, "values"))
        let names = HomeNames(answer(example, "names"), site: "site-1", ask: ask)
        let called = client.shows(at: (0, 0)).things.map { [$0.id, names?.called($0)?.name, names?.called($0)?.room] }
        return called == example["called"].list?.map { $0.list?.map(\.text) ?? [] }
    }

    private func isRight(_ step: JSON) -> Bool {
        let at = step["at"].list?.map { Int($0.number ?? 0) } ?? [0, 0]
        if let word = step["asks"].text { _ = client.asks(word, at: (at[0], at[1])) }
        if step["was_away"] == .bool(true) { client.wasAway() }
        if let word = step["hears"].text { client.hears(word, answer(step["answer"], changing: ["@ASK@": word])) }
        guard let state = step["shows"].text else { return true }
        let shown = client.shows(at: (at[0], at[1]))
        let lines = shown.things.map { thing in
            JSON.list([.text(thing.id), .text(thing.standing.rawValue), thing.age.map { .number(Double($0)) } ?? .null])
        }
        return shown.state.rawValue == state && .list(lines) == step["things"]
            && zip(shown.things, text(step["of"])["things"].list ?? []).allSatisfy(isAsSaid)
    }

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
    private func answer(_ example: JSON, _ key: String = "text", changing changes: [String: String] = [:]) -> HomeAnswer {
        if let problem = example["problem"].text {
            return ["network": .noNetwork, "timeout": .noAnswerInTime][problem] ?? .sentSomewhereElse
        }
        var text = examples["texts"][example[key].text ?? ""].text ?? ""
        for (old, new) in changes { text = text.replacingOccurrences(of: old, with: new) }
        var bytes = Array(text.replacingOccurrences(of: "@ASK@", with: ask).utf8)
        bytes += Data(base64Encoded: example["bytes"].text ?? "") ?? Data()
        bytes += [UInt8](repeating: 0x5B, count: Int(example["open"].number ?? 0))
        bytes += [UInt8](repeating: 0x20, count: max(0, Int(example["fill"].number ?? 0) - bytes.count))
        let type = example["status"] == .null ? "application/json ; charset=utf-8" : example["type"].text
        return .response(status: Int(example["status"].number ?? 200), type: type, bytes: bytes)
    }

    private func state(after answer: HomeAnswer) -> HomeClient.State {
        _ = client.asks(ask, at: (0, 0))
        client.hears(ask, answer)
        return client.shows(at: (0, 0)).state
    }

    func testAnswerThatIsCutOffAfterEachOfItsBytesIsNeverTaken() {
        guard case .response(_, let type, let bytes) = answer(one) else { return XCTFail("no text") }
        for count in 0...bytes.count {
            let cutOff = HomeAnswer.response(status: 200, type: type, bytes: Array(bytes.prefix(count)))
            XCTAssertEqual(state(after: cutOff), count == bytes.count ? .good : .nothing, "\(count) bytes")
        }
    }

    func testCopyThatGoesOnDoesNotChangeTheOtherOne() {
        XCTAssertEqual(state(after: answer(one)), .good)
        client.hearsElsewhere(.noNetwork)
        var copy = client
        copy.hearsElsewhere(.sentSomewhereElse)
        copy.hearsElsewhere(.response(status: 403, type: nil, bytes: []))
        XCTAssertEqual(copy.shows(at: (0, 0)).state, .signedOut)
        XCTAssertFalse(copy.asks(ask, at: (0, 0)))
        XCTAssertEqual(client.shows(at: (0, 0)).state, .good)
    }

    func testSixteenQuestionsWithoutAnEnd() {
        let words = (10...26).map { "this-is-the-question-number-\($0)" }
        XCTAssertEqual(words.map { client.asks($0, at: (0, 0)) }, Array(repeating: true, count: 16) + [false])
        let redirects = (300...309).filter { status in
            var copy = client
            copy.hears(words[0], .response(status: status, type: nil, bytes: []))
            return copy.shows(at: (0, 0)).state == .signedOut
        }
        XCTAssertEqual(redirects, [301, 302, 303, 307, 308], "each is a no, also for the oldest one")
        client.hears(words[0], .noNetwork)
        XCTAssertFalse(client.asks(words[1], at: (0, 0)), "it has no end yet")
        XCTAssertTrue(client.asks(words[16], at: (0, 0)))
    }

    func testWhatNoExampleHas() {
        XCTAssertEqual([21, 22, 64, 65].map { client.asks(String(repeating: "a", count: $0), at: (0, 0)) }, [false, true, true, false])
        let names = JSON.object(["text": .text("names: a room and a lamp")])
        let rooms = (2...64).map { #"{"id":"room-\#($0)","name":"Room"},"# }.joined()
        XCTAssertNotNil(HomeNames(answer(names, changing: [#""rooms":["#: #""rooms":[\#(rooms)"#]), site: "site-1", ask: ask))
        XCTAssertNil(HomeNames(answer(names, changing: [#""can":"#: #""more":1,"can":"#]), site: "site-1", ask: ask))
        XCTAssertNil(HomeNames(answer(names, changing: ["@ASK@": "short"]), site: "site-1", ask: "short"))
        XCTAssertNil(HomeNames(answer(names, changing: ["site-1": "Site-1"]), site: "Site-1", ask: ask))
        let home = JSON.object(["text": .text("values: the whole home")])
        let (accents, kind) = (String(repeating: "e\u{301}", count: 33), String(repeating: "a", count: 32))
        client = HomeClient(site: "site-1", room: nil)
        XCTAssertEqual(state(after: answer(home, changing: ["room-2": "Room-2"])), .nothing)
        XCTAssertEqual(state(after: answer(home, changing: [#""on":"#: #""color":"\#(accents)","on":"#])), .nothing)
        _ = client.asks(ask, at: (.min, .max))
        client.hears(ask, answer(home, changing: [#""lamp""#: "\"\(kind)\"", #""why":null"#: #""why":"silent""#]))
        let shown = client.shows(at: (.max, .min)).things.map { [$0.standing.rawValue, $0.why] }
        XCTAssertEqual(shown, [["strange", nil], ["strange", nil]])
    }
}
