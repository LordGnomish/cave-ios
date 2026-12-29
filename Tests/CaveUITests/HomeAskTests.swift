import XCTest
@testable import CaveUI

@MainActor final class HomeAskTests: XCTestCase {
    func testEveryQuestionGoesToTheHomeWithItsAddressAsOriginAndTheSessionAndNothingElse() async {
        let right = ["values?ask=the-word-of-the-question-0&room=room-1", "names?ask=the-word-of-the-question-1", "changes"]
        for (address, port) in ["https://home.test:443/": "", "https://HOME.test:/x?y": "", "https://home.test:8443": ":8443"] {
            let requests = TestHome(at: address).questions.map(\.request)
            XCTAssertEqual(requests.map { "\($0.httpMethod!) \($0.url!)" }, right.map { "GET https://home.test\(port)/api/home/v2/\($0)" })
            for request in requests {
                XCTAssertEqual(request.allHTTPHeaderFields, ["Cookie": "session=invented", "Origin": "https://home.test" + port])
                XCTAssertEqual("\(request.httpShouldHandleCookies) \(request.cachePolicy.rawValue)", "false 1") // no other cookies, no cache
            }
        }
    }
    func testAnAddressWithoutHTTPSOrWithoutAHostIsNeverAsked() async {
        let wrong = [("http://a.test", nil), ("https:///x", nil), ("https://me:key@a.test", nil), ("https://a.test", "a/b")]
        XCTAssertTrue(wrong.allSatisfy { HomeAsk(home: URL(string: $0)!, room: $1, session: "", tools: TestHome()) == nil })
    }
    func testARedirectToAnotherAddressAndOneToTheSameAddressOverHTTPAreNotFollowed() async {
        let phone = HomePhone()
        let task = phone.session.dataTask(with: URL(string: "https://home.test")!)
        let answer = HTTPURLResponse(url: task.originalRequest!.url!, statusCode: 302, httpVersion: nil, headerFields: ["Content-Type": "a/b"])!
        var followed: [URLRequest?] = []
        for address in ["https://example.com", "http://home.test"] {
            let next = URLRequest(url: URL(string: address)!)
            phone.urlSession(phone.session, task: task, willPerformHTTPRedirection: answer, newRequest: next) { followed.append($0) }
        }
        XCTAssertEqual(followed, [nil, nil])
        var pieces: [HomePiece] = []
        phone.hearers[task.taskIdentifier] = { pieces.append($0) }
        phone.urlSession(phone.session, dataTask: task, didReceive: answer) { XCTAssertEqual($0, .allow) }
        phone.urlSession(phone.session, dataTask: task, didReceive: Data(count: 65_537))
        phone.urlSession(phone.session, task: task, didCompleteWithError: nil)
        phone.urlSession(phone.session, task: task, didCompleteWithError: CancellationError())
        XCTAssertEqual(pieces, [.head(status: 302, type: "a/b"), .bytes([UInt8](repeating: 0, count: 65_536)), .bytes([0]), .end, .noNetwork])
    }
    func testAnAnswerThatIsOneByteTooLongAndOneThatNeverEnds() async {
        for (length, seen) in [(262_144, "good new on Kitchen"), (262_145, "nothing Kitchen")] { // a word is 21 longer than @ASK@
            let text = TestHome.lamp.padding(toLength: length - 21, withPad: " ", startingAt: 0)
            XCTAssertEqual(TestHome(["values": text, "names": TestHome.kitchen]).seen.last, seen)
        }
        let home = TestHome([:])
        let ask = HomeAsk(home: URL(string: "https://home.test")!, room: nil, session: "", tools: home)!
        var held: [Int] = []
        ask.send(.values, "", begins: { _ in }) { answer, _ in if case .response(_, _, let bytes) = answer { held.append(bytes.count) } }
        for count in [262_144, 1, 65_536] { home.questions.last!.hears(.bytes([UInt8](repeating: 32, count: count))) }
        XCTAssertEqual(held, [262_144, 262_145]) // never more than what is allowed and one piece
        XCTAssertFalse(home.questions.last!.isOpen) // at once, and not after ten seconds
    }
    func testThePhoneKeepsNothingAndItsWordsAreLongEnough() async {
        let phone = HomePhone()
        XCTAssertNil(phone.session.configuration.urlCache)
        XCTAssertNil(phone.session.configuration.httpCookieStorage)
        XCTAssertNotNil(phone.newWord().wholeMatch(of: #/[0-9a-f]{32}/#))
        XCTAssertNotEqual(phone.newWord(), phone.newWord())
        let files = ["HomeAsk", "HomeWatch", "HomePhone"].map { TestHome.repository.appending(path: "Sources/CaveUI/\($0).swift") }
        let code = files.map { try! String(contentsOf: $0, encoding: .utf8) }.joined()
        XCTAssertFalse(code.contains(#/print|NSLog|Logger|UserDefaults|FileManager|SuspendingClock|\.default\b/#))
    }
}
