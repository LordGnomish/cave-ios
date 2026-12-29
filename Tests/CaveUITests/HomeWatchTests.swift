import XCTest
@testable import CaveUI

/// A home and a phone that a test has invented. What goes out gets at once what stands in answers, or it stays open.
@MainActor final class TestHome: HomeTools {
    static let repository = URL(fileURLWithPath: "\(#filePath)/../../..").standardized
    static let texts = StrictJSON.read([UInt8](try! Data(contentsOf: repository.appending(path: "contracts/home-2.json"))))!["texts"]
    static let (lamp, kitchen) = (texts["values: a lamp"].text!, texts["names: a room and a lamp"].text!)

    var answers: [String: String] // each is a text, or only a status. An empty text is a lost answer
    var time: HomeTime = (0, 0)
    var timers: [Int: (at: Int, milliseconds: Int, act: () -> Void)] = [:]
    var questions: [(kind: String, at: Double, request: URLRequest, hears: (HomePiece) -> Void, isOpen: Bool)] = []
    var seen: [String] = [] // each time: the state, how the lamp stands, if it is on, and the name of its room
    var whenTold: () throws -> Void = {}
    var words: [String] = []
    private(set) var watch: HomeWatch!

    init(_ answers: [String: String] = ["values": lamp, "names": kitchen], then: [String: String]? = nil, at: String = "https://home.test") {
        self.answers = answers.merging(["changes": "200"]) { $1 }
        let ask = HomeAsk(home: URL(string: at)!, room: "room-1", session: "session=invented", tools: self)!
        watch = HomeWatch(site: "site-1", ask: ask) { [unowned self] shown, names in
            let lamp = shown.things.first.map { "\($0.standing) \($0.values["on"] == .bool(true) ? "on" : "off")" }
            seen.append([shown.state.rawValue, lamp, names?.rooms.first?.name].compactMap { $0 }.joined(separator: " "))
            try whenTold()
        }
        self.answers = then ?? self.answers
    }
    func now() -> HomeTime { time }
    func newWord() -> String { words.popLast() ?? "the-word-of-the-question-\(questions.count)" }
    func every(_ milliseconds: Int, act: @escaping () -> Void) -> () -> Void {
        let number = (timers.keys.max() ?? 0) + 1
        timers[number] = (time.stopwatch + milliseconds, milliseconds, act)
        return { self.timers[number] = nil }
    }
    func open(_ request: URLRequest, hears: @escaping (HomePiece) -> Void) -> () -> Void {
        let (number, kind) = (questions.count, request.url!.lastPathComponent)
        questions.append((kind, Double(time.stopwatch) / 1_000, request, hears, true))
        if let answer = answers[kind] { comes(kind, answer) }
        return { self.questions[number].isOpen = false }
    }
    func comes(_ kind: String, _ answer: String, _ end: HomePiece = .end) { // for the last question of this kind
        let question = questions.last { $0.kind == kind }!
        question.hears(.head(status: Int(answer) ?? 200, type: kind == "changes" ? " text/event-stream ;" : "Application/JSON; charset=utf-8"))
        guard Int(answer) == nil else { return question.hears(.bytes([10])) } // and this body does not end
        let word = question.request.url!.query()!.dropFirst(4).prefix { $0 != "&" }
        let bytes = [UInt8](answer.replacingOccurrences(of: "@ASK@", with: word).utf8)
        for start in stride(from: 0, to: bytes.count, by: 65_536) { question.hears(.bytes(Array(bytes[start...].prefix(65_536)))) }
        question.hears(end)
    }
    func says(_ words: String?...) { // on the last line. Nil is its end
        let line = questions.last { $0.kind == "changes" }!
        for word in words { line.hears(word.map { .bytes([UInt8]("event: \($0)\ndata: {}\n\n".utf8)) } ?? .end) }
    }
    func pass(_ milliseconds: Int, times: Int = 1, after act: () -> Void = {}) { // whatever is due happens in its order
        for _ in 0..<times {
            act()
            let end = time.stopwatch + milliseconds
            while let next = timers.min(by: { ($0.value.at, $0.key) < ($1.value.at, $1.key) }), next.value.at <= end {
                sleeps(max(0, next.value.at - time.stopwatch))
                timers[next.key]!.at += next.value.milliseconds
                next.value.act()
                guard seen.count < 10_000 else { return XCTFail("a mistake goes on for ever") }
            }
            sleeps(end - time.stopwatch)
        }
    }
    func sleeps(_ milliseconds: Int) { time = (time.stopwatch + milliseconds, time.clock + milliseconds) } // no timer sees it
    var asked: [String: [Double]] { Dictionary(grouping: questions, by: \.kind).mapValues { $0.map(\.at) } } // when, in seconds
    /// How many timers run, and what is still open since which second.
    var left: [String] { ["\(timers.count)"] + questions.filter(\.isOpen).map { "\($0.kind) \(Int($0.at))" } }
}

/// Linux finds a test on the main actor only when it is async.
@MainActor final class HomeWatchTests: XCTestCase {
    func testAHundredWordsChangedInOneSecondAreOneQuestionAndThenExactlyOneMore() async {
        let home = TestHome(["names": TestHome.kitchen])
        home.pass(10, times: 100) { home.says("changed") }
        home.comes("values", TestHome.lamp)
        home.comes("values", TestHome.lamp)
        XCTAssertEqual(home.asked["values"], [0, 1])
    }
    func testAnAnswerThatNeverComesIsLostAfterTenSecondsAndAskedForAgainOneSecondLater() async {
        let home = TestHome([:])
        home.says("changed") // a wish does not make it faster
        home.pass(22_999)
        XCTAssertEqual(home.asked["values"], [0, 11])
    }
    func testTheTimesBetweenTenLostAnswers() async {
        let home = TestHome(["values": "", "names": ""])
        home.pass(104_000)
        home.watch.wasAway() // a pause does not set the times back
        home.pass(14_000)
        home.answers = ["values": TestHome.lamp, "names": TestHome.kitchen] // and a good answer does
        home.pass(1_000)
        home.answers = ["values": "", "names": ""]
        home.watch.wasAway()
        home.pass(3_000)
        let times: [Double] = [0, 1, 3, 7, 15, 30, 45, 60, 75, 90, 104, 119, 119, 120, 122]
        XCTAssertEqual(home.asked, ["values": times, "names": times, "changes": [0, 31, 63, 97, 104, 119]]) // silent lines
        XCTAssertEqual(home.seen.last, "lost old on Kitchen")
    }
    func testTwentyPullsInOneSecondAreAtMostTwoQuestions() async {
        let home = TestHome([:])
        home.words = ["the-word-of-the-question-0"] // it is still on its way, so another one is taken a second later
        home.pass(5_000, after: home.watch.askNow)
        home.pass(50, times: 21, after: home.watch.askNow)
        XCTAssertEqual(home.left.filter { $0.contains("values") }, ["values 5", "values 6"]) // the oldest one was ended
        home.pass(10_950)
        XCTAssertEqual(home.asked["values"], [0, 1, 5, 6, 17]) // only the last one leads on
    }
    func testAValueThatComesWithChangedIsNeverShown() async {
        let home = TestHome()
        home.says("here", #"changed\#ndata: {"things":[{"id":"lamp-1","values":{"on":false}}]}"#)
        XCTAssertEqual(home.asked["values"], [0, 0, 0])
        XCTAssertEqual(home.seen.last, "good new on Kitchen")
    }
    func testAfterAnHourInTheBackgroundEverythingIsOldBeforeTheFirstAnswer() async {
        let home = TestHome(then: ["names": TestHome.kitchen.replacingOccurrences(of: "Kitchen", with: "Bath")])
        home.watch.goesAway()
        home.watch.askNow()
        home.pass(3_600_000)
        XCTAssertEqual(home.left, ["0"])
        home.watch.wasAway()
        XCTAssertEqual(home.seen.suffix(2) + home.left, ["lost old on Kitchen", "lost old on Bath", "3", "values 3600", "changes 3600"])
    }
    func testA401ForTheNamesWhileAQuestionForTheValuesIsOpenIsTheEnd() async {
        let nos = [("names", "401", "signed_out", 5), ("values", "403", "not_allowed", 4), ("changes", "302", "signed_out", 6)]
        for (kind, no, state, asked) in nos {
            let home = TestHome(then: [kind: no])
            home.watch.wasAway()
            XCTAssertEqual(home.seen.suffix(2), ["lost old on Kitchen", state])
            staysOver(home, asked: asked)
        }
    }
    func testStopInTheMiddleOfAQuestionAndALateAnswer() async {
        let home = TestHome([:])
        home.whenTold = home.watch.stop // the screen may do it from inside of tell
        home.watch.wasAway()
        staysOver(home, asked: 3)
    }
    private func staysOver(_ home: TestHome, asked: Int) { // whatever comes now or somebody does
        let seen = home.seen
        for act in [home.watch.askNow, home.watch.goesAway, home.watch.wasAway, home.watch.stop] {
            XCTAssertEqual(home.left + home.seen + ["\(home.questions.count)"], ["0"] + seen + ["\(asked)"])
            for question in home.questions { question.hears(.head(status: 403, type: nil)) }
            act()
            home.pass(20_000)
        }
    }
    func testAThingThatStaysWithoutANameIsOneQuestionForTheNamesInAMinute() async {
        let home = TestHome(["values": TestHome.texts["one"].text!, "names": TestHome.kitchen]) // two have no name
        home.pass(179_000)
        home.sleeps(60_000)
        home.pass(1_000)
        XCTAssertEqual(home.asked["names"], [0, 60, 120, 239]) // and after a pause it is only one too
    }
    func testWhenTellThrowsEverythingGoesOnInTheNextSecond() async {
        let home = TestHome()
        home.whenTold = { throw CancellationError() }
        home.pass(2_000)
        XCTAssertEqual(home.seen.count, 5)
    }
    func testThePhoneSleepsForAnHourInTheMiddleOfAQuestion() async {
        let off = TestHome.lamp.replacingOccurrences(of: "true", with: "false")
        let late = [("values", off, ["4", "names 0", "values 3600", "changes 3600"]),
                    ("names", TestHome.kitchen, ["5", "values 0", "values 3600", "changes 3600", "names 3600"]),
                    ("changes", "503", ["5", "values 0", "names 0", "values 3600", "changes 3600"])]
        for (kind, answer, left) in late { // each one is the first that comes after the hour
            let home = TestHome(then: [:])
            home.watch.wasAway()
            home.sleeps(3_600_000)
            home.comes(kind, answer) // it was given up
            XCTAssertEqual(home.seen.last, "lost old on Kitchen")
            XCTAssertEqual(home.left, left) // old and new ones have their own timers and requests
            home.sleeps(3_600_000)
            home.pass(0) // and now a timer is the first
            XCTAssertEqual(home.asked["values"], [0, 0, 3_600, 7_200])
        }
    }
    func testTheClockIsSetBackByADayWhileTheAppIsOpen() async {
        let home = TestHome()
        home.time.clock -= 86_400_000
        home.pass(15_000, times: 6, after: home.watch.askNow)
        XCTAssertEqual(Set(home.seen.dropFirst(3)), ["good new on Kitchen"])
        XCTAssertEqual(home.asked["values"]?.prefix(3), [0, 0, 15])
    }
    func testALineThatIsSilentFor30SecondsCountsAsEnded() async {
        let home = TestHome()
        home.answers["changes"] = "503" // the next line ends while it is still opened
        home.pass(10_000, times: 2) { home.says("here") }
        home.says("surprise", "Changed")
        home.pass(22_999)
        XCTAssertEqual(home.asked["values"], [0, 0, 30, 40, 41])
        XCTAssertEqual(home.left, ["3"])
    }
    func testOnlyTextEventStreamIsALineAndAPageIsTheEnd() async {
        let types: [String?: Int] = ["Text/Event-Stream; charset=utf-8": 3, "application/json": 2, nil: 2, "text/plain": 2,
                                     "text/event-streams": 2, "text/html": 1]
        for (type, count) in types { // so many questions: at the start, and then for the end or for each word
            let home = TestHome()
            if type == "text/html" { home.sleeps(3_600_000) } // a no counts also when it is the first thing after a pause
            home.questions[2].hears(.head(status: 200, type: type))
            home.says("changed", "changed")
            XCTAssertEqual(home.asked["values"]!.count, count, type ?? "no type")
            XCTAssertEqual(home.seen.last, count == 1 ? "signed_out" : "good new on Kitchen")
        }
    }
    func testAQuietHomeForAnHourNeverLooksOld() async {
        let home = TestHome()
        home.pass(15_000, times: 240) { home.says("here") }
        XCTAssertEqual(Set(home.seen.dropFirst(3)), ["good new on Kitchen"])
        XCTAssertEqual([home.asked["names"], home.asked["changes"]], [[0], [0]])
    }
    func testALampThatChangesBetweenTwoLinesIsRightAfterTheFirstWord() async {
        for end in [.end, .noNetwork, .head(status: 503, type: nil), .bytes([UInt8](repeating: 1, count: 65_537))] as [HomePiece] {
            let home = TestHome()
            home.questions[2].hears(end) // too many bytes without a word break the line
            home.answers["values"] = TestHome.lamp.replacingOccurrences(of: "true", with: "false")
            home.pass(1_000)
            home.says("here")
            XCTAssertEqual(home.seen.suffix(2), ["good new on Kitchen", "good new off Kitchen"])
        }
    }
    func testNamesThatAreLostAtTheStartAreThereASecondLater() async {
        let home = TestHome(["values": TestHome.lamp])
        home.comes("names", TestHome.kitchen, .noNetwork) // nobody knows if this was all of it
        home.answers["names"] = TestHome.kitchen
        home.pass(2_000)
        XCTAssertEqual(home.seen.suffix(3), ["good new on", "good new on Kitchen", "good new on Kitchen"]) // after 1, 1 and 2 seconds
    }
    func testThirtyTimesBackFromTheBackgroundAndPulledDownInTenSeconds() async {
        let home = TestHome([:])
        home.pass(333, times: 30) {
            home.watch.wasAway()
            home.watch.askNow()
            XCTAssertEqual(home.questions.filter(\.isOpen).map(\.kind).sorted(), ["changes", "names", "values", "values"])
        }
        home.comes("names", TestHome.kitchen) // they are asked for once more, because of the pauses
        home.questions.first { $0.kind == "values" && $0.isOpen }!.hears(.head(status: 401, type: nil)) // it was given up
        staysOver(home, asked: 72) // 39 times for the values, 31 for the line, and twice for the names
    }
    func testALineThatAlwaysEndsAfterItsFirstWordForTenMinutes() async {
        let home = TestHome()
        home.pass(1_000, times: 600) { home.says("here", nil) }
        XCTAssertLessThan(home.asked["values"]!.count, 100)
        home.pass(1_000, times: 20) { home.says("here", "here", nil) } // the second word sets it back
        XCTAssertEqual(home.asked["changes"]?.suffix(2), [619, 620])
    }
}
