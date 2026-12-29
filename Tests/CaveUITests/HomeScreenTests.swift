import Foundation
import XCTest
@testable import CaveUI

final class HomeScreenTests: XCTestCase {
    private static let contracts = URL(fileURLWithPath: "\(#filePath)/../../../contracts").standardized
    private let ask = "this-word-is-for-one-question"
    private let wordsFile = contract("home-words.json")
    private let examplesFile = contract("home-screen.json")

    private static func contract(_ name: String) -> [UInt8] {
        (try? Data(contentsOf: contracts.appendingPathComponent(name))).map { [UInt8]($0) } ?? []
    }

    #if os(macOS) || os(Linux)
    func testBothFilesAreTheOnesOfThePanel() throws {
        // Linux has no CryptoKit, so a program counts the sums.
        let (program, output) = (Process(), Pipe())
        program.executableURL = URL(fileURLWithPath: "/usr/bin/shasum")
        program.arguments = ["-a", "256", "home-words.json", "home-screen.json"]
        program.currentDirectoryURL = Self.contracts
        program.standardOutput = output
        try program.run()
        XCTAssertEqual(String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self), """
            256e6af7ce036a91f5ae14ef8f4bf6b8e54e1a43ffd77be34c2a885ad936d67c  home-words.json
            f629654aef50fbbcfd5d9e7d35a194e74d2bca716faef02bc0e15c13262f82e8  home-screen.json

            """)
    }
    #endif

    func testEveryExample() throws {
        let examples = StrictJSON.read(examplesFile) ?? .null
        XCTAssertEqual(["things", "screens"].map { examples[$0].list?.count }, [30, 21])
        XCTAssertEqual(try wrongThings(in: examples) + wrongScreens(in: examples), [])
    }

    func testNameWithABraceOrAPlaceNeverFillsAPlace() throws {
        for (one, other) in [("{second}", "{n}"), ("{n}", "{first}"), ("{", "}"), ("}", "{n"), ("{{n}}", "{}")] {
            XCTAssertEqual(try wrongScreens(in: examples(calling: one, other)), [])
        }
    }

    func testAccentEmojiAndNameOf60SignsComeOutAsTheyWentIn() throws {
        let long = (String(repeating: "e\u{301}", count: 30), String(repeating: "\u{1F6CB}", count: 60))
        for (one, other) in [("\u{E9}", "e\u{301}"), ("\u{1F6CB}\u{FE0F}", "\u{301}\u{1F1F9}\u{1F1F7}"), long] {
            XCTAssertEqual(try wrongScreens(in: examples(calling: one, other)), [])
        }
    }

    func testPlaceIsFilledAlsoWhenAnAccentStandsBehindItsBrace() throws {
        let text = String(decoding: wordsFile, as: UTF8.self).replacingOccurrences(of: "{n}%", with: "{n}\u{301}{n}\\r\\n")
        let words = try XCTUnwrap(HomeWords(Array(text.utf8), languages: ["en"]))
        let lamp = try thing("lamp", ["on": .bool(true), "brightness": .number(5)])
        let said = HomeScreen((.good, [lamp]), names: nil, words: words).rooms.first?.things.first?.sentence
        XCTAssertEqual(said.map { Array($0.utf8) }, Array("5\u{301}5\r\n".utf8))
    }

    func testRoomsStayInTheOrderOfTheNames() throws {
        // Neither the ids nor the names stand in the order of the alphabet.
        let rooms = [("room-2", "Salon"), ("room-3", "Banyo"), ("room-1", "Mutfak")]
        let list = rooms.map { JSON.object(["id": .text($0), "name": .text($1)]) }
        let names = JSON.object(["rooms": .list(list), "things": .list([])])
        let screen = try screen(.object(["state": .text("nothing")]), names, in: "tr")
        XCTAssertEqual(screen.rooms.map { [$0.id, $0.name] }, rooms.map { [$0, $1] })
    }

    func testNothingIsSureInAHomeThatIsNotGoodWhateverItsThingsSay() throws {
        let (words, lamp) = (try words(for: ["en"]), try thing("lamp", ["on": .bool(true), "brightness": .number(5)]))
        let isSure = [HomeClient.State.good, .lost].map { state in
            HomeScreen((state, [lamp]), names: nil, words: words).rooms.first?.things.first?.sure
        }
        XCTAssertEqual(isSure, [true, false])
    }

    /// The examples with other names. Where the old name came out, the new one has to come out now.
    private func examples(calling one: String, _ other: String) -> JSON {
        var text = String(decoding: examplesFile, as: UTF8.self)
        for (old, new) in [("Mutfak", other), ("Masa", other), ("Salon", one), ("Tavan", one)] {
            text = text.replacingOccurrences(of: old, with: new)
        }
        return StrictJSON.read(Array(text.utf8)) ?? .null
    }

    func testHalfGoesUpAlsoWhenAComputerCannotHoldTheNumber() throws {
        var air = try thing("air", ["temperature": .null])
        // Every half of a tenth, in hundredths. So 21.45 and 0.05 are among them.
        let halves = Array(stride(from: -5995, through: 9995, by: 10))
        let things = halves.map { half in
            air.values = ["temperature": .number(Double(half) / 100)]
            return air
        }
        let lines = try room(things).air?.components(separatedBy: "\n") ?? []
        XCTAssertEqual(lines.count, halves.count)
        for (half, line) in zip(halves, lines) {
            // What is right is counted in whole numbers only.
            let tenths = (abs(half) + 5) / 10
            XCTAssertEqual(line, "\(half < 0 ? "-" : "")\(tenths / 10).\(tenths % 10)°")
        }
    }

    func testTurkishOfGermanyIsTurkishAndOnlyFrenchIsEnglish() throws {
        let devices = [["tr-DE"], ["fr-FR", "tr-DE", "en-DE"], ["fr-FR"], ["fr-FR", "en-DE", "tr-DE"], ["trv-TW"], []]
        let titles = try devices.map { HomeScreen((.nothing, []), names: nil, words: try words(for: $0)).notice?.title }
        let (turkish, english) = ("Evden henüz haber yok", "No word from the home yet")
        XCTAssertEqual(titles, [turkish, turkish, english, english, english, english])
    }

    func testFileIsRightInEveryLanguageAndEveryKeyIsNeeded() {
        let languages = StrictJSON.read(wordsFile)?.object ?? [:]
        XCTAssertEqual(languages.keys.sorted(), ["en", "tr"])
        for (language, texts) in languages {
            XCTAssertNotNil(HomeWords(wordsFile, languages: [language]))
            let notNeeded = withoutOne(texts).filter { copy in
                let file = JSON.object(languages.merging([language: copy.rest]) { $1 })
                return HomeWords(Array(written(file).utf8), languages: [language]) != nil
            }
            // A reason without a text takes the text other.
            XCTAssertEqual(notNeeded.map(\.path).sorted(), ["apart", "silent", "unfit", "unseen"].map { ".reasons.\($0)" })
        }
    }

    func testWrongBytesGiveNoWords() {
        let text = String(decoding: wordsFile, as: UTF8.self)
        let otherRule = text.replacingOccurrences(of: "one-other", with: "one-few-other")
        for wrong in ["", String(text.dropLast(3)), otherRule] {
            XCTAssertNil(HomeWords(Array(wrong.utf8), languages: ["en"]))
        }
    }

    /// The same part again and again, each time with null in place of another one of its texts.
    private func withoutOne(_ part: JSON, at path: String = "") -> [(path: String, rest: JSON)] {
        guard let object = part.object else { return [(path, .null)] }
        return object.flatMap { name, part in
            withoutOne(part, at: "\(path).\(name)").map { ($0.path, .object(object.merging([name: $0.rest]) { $1 })) }
        }
    }

    func testNothingEndsTheProgramAlsoWhatNoHomeSends() throws {
        var (lamp, air, door) = (try thing("lamp"), try thing("air"), try thing("door"))
        for number in [-1, 1e19, -1e300, .infinity, .nan] {
            for age in [Int.min, -1, .max] {
                (lamp.age, air.age, door.age) = (age, age, age)
                lamp.values = ["on": .bool(true), "brightness": .number(number)]
                air.values = ["temperature": .number(number), "humidity": .number(number), "co2": .number(number)]
                (door.values, door.why) = (lamp.values, "silent")
                let room = try room([lamp, air, door])
                XCTAssertEqual(room.things.map(\.level), [1, 0])
                XCTAssertEqual(room.things.last?.sentence, "Something new, not known here yet.")
            }
        }
    }

    func testOneLampThatIsOnIsSaidAlsoWhenMoreAreOff() throws {
        let lamps = try [false, true, false].map { try thing("lamp", ["on": .bool($0)]) }
        XCTAssertEqual(try room(lamps).sentence, "1 lamp is on")
    }

    func testThingWithoutANameIsCalledByItsKind() throws {
        let room = try room(["lamp", "air", "door", "other"].map { try thing($0) })
        XCTAssertEqual(room.things.map(\.name), ["Lamp", "Air", "Something", "Something"])
    }

    /// All that a good home shows in English when the app has no names.
    private func room(_ things: [HomeThing]) throws -> HomeScreen.Room {
        try XCTUnwrap(HomeScreen((.good, things), names: nil, words: try words(for: ["en"])).rooms.first)
    }

    /// A new thing with these values. Without a value, nothing is known of it.
    private func thing(_ kind: String, _ values: [String: JSON] = [:]) throws -> HomeThing {
        let unknown = ["id": JSON.text("thing-1"), "room": .text("room-1"), "kind": .text(kind), "why": .null]
        var thing = try XCTUnwrap(things([.object(unknown)]).first)
        if !values.isEmpty { (thing.standing, thing.age, thing.values) = (.new, 1, values) }
        return thing
    }

    private func words(for languages: [String]) throws -> HomeWords {
        try XCTUnwrap(HomeWords(wordsFile, languages: languages))
    }

    /// The name of each example that is wrong, and what was said.
    private func wrongThings(in examples: JSON) throws -> [String] {
        try (examples["things"].list ?? []).flatMap { example in
            try (example["says"].object ?? [:]).compactMap { language, sentence in
                let shown = JSON.object(["state": .text("good"), "things": .list([example["thing"]])])
                let room = try XCTUnwrap(screen(shown, in: language).rooms.first)
                let row = room.things.first.map { row in
                    JSON.object([
                        "kind": .text(row.kind.rawValue),
                        "on": row.on.map(JSON.bool) ?? .null,
                        "level": .number(Double(row.level)),
                        "sure": .bool(row.sure)
                    ])
                }
                let said = room.things.first?.sentence ?? room.air
                let isRight = said == sentence.text && row ?? .null == example["row"]
                return isRight ? nil : "\(example["name"].text ?? ""): \(said ?? "")"
            }
        }
    }

    /// The bytes are compared, because Swift takes two texts for equal when they look the same.
    private func wrongScreens(in examples: JSON) throws -> [String] {
        XCTAssertNotEqual(examples, .null)
        return try (examples["screens"].list ?? []).compactMap { example in
            let names = examples["names"][example["names"].text ?? ""]
            let said = written(json(try screen(example["shown"], names, in: example["language"].text ?? "")))
            return said.utf8.elementsEqual(written(example["says"]).utf8) ? nil : "\(example["name"].text ?? ""): \(said)"
        }
    }

    private func json(_ screen: HomeScreen) -> JSON {
        .object([
            "headline": .text(screen.headline),
            "underline": .text(screen.underline),
            "notice": screen.notice.map { .object(["title": .text($0.title), "sentence": .text($0.sentence)]) } ?? .null,
            "rooms": .list(screen.rooms.map { room in
                .object([
                    "id": room.id.map(JSON.text) ?? .null,
                    "name": .text(room.name),
                    "sentence": .text(room.sentence),
                    "air": room.air.map(JSON.text) ?? .null,
                    "brightness": .number(Double(room.brightness)),
                    "things": .list(room.things.map { .text("\($0.name): \($0.sentence)") })
                ])
            })
        ])
    }

    private func screen(_ shown: JSON, _ names: JSON = .null, in language: String) throws -> HomeScreen {
        let state = try XCTUnwrap(HomeClient.State(rawValue: shown["state"].text ?? ""))
        let names = try names.object.map { try XCTUnwrap(HomeNames(answer($0), site: "site-1", ask: ask)) }
        return HomeScreen((state, things(shown["things"].list ?? [])), names: names, words: try words(for: [language]))
    }

    /// Things as they stand in the examples. They go through a client, because nobody else can make them.
    private func things(_ examples: [JSON]) -> [HomeThing] {
        let answered = examples.map { example in
            var thing = example.object ?? [:]
            thing["stands"] = nil
            thing["holds"] = .number(example["stands"] == .text("new") ? 86_400 : 1)
            if example["values"] == .null {
                // The client knows none of these, so it shows no value at all.
                let known = ["on", "brightness", "temperature", "humidity", "co2"]
                thing["values"] = .object(known.reduce(into: ["later": .bool(true)]) { $0[$1] = .null })
                thing["age"] = .number(1)
            }
            return JSON.object(thing)
        }
        var client = HomeClient(site: "site-1", room: nil)
        _ = client.asks(ask, at: (0, 0))
        client.hears(ask, answer(["room": .null, "things": .list(answered)]))
        return client.shows(at: (0, 0)).things
    }

    private func answer(_ parts: [String: JSON]) -> HomeAnswer {
        let top: [String: JSON] = ["contract": .text("cave-home-2"), "site": .text("site-1"), "ask": .text(ask)]
        let all = JSON.object(parts.merging(top) { $1 })
        return .response(status: 200, type: "application/json", bytes: Array(written(all).utf8))
    }

    /// The same value gives the same bytes. No text in here has a quote or a backslash in it.
    private func written(_ json: JSON) -> String {
        switch json {
        case .null: "null"
        case .bool(let bool): "\(bool)"
        case .number(let number): "\(number)"
        case .text(let text): "\"\(text)\""
        case .list(let list): "[" + list.map(written).joined(separator: ",") + "]"
        case .object(let object):
            "{" + object.sorted { $0.key < $1.key }.map { "\"\($0)\":" + written($1) }.joined(separator: ",") + "}"
        }
    }
}
