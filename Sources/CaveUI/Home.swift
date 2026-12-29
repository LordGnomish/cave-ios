import Foundation

// The rules for a client of the home. contracts/home-2.md has them in words, and home-2.json has examples.

/// What came back for a question.
enum HomeAnswer {
    /// The type is the header Content-Type, as it came.
    case response(status: Int, type: String?, bytes: [UInt8])
    case noNetwork
    case noAnswerInTime
    case sentSomewhereElse

    /// What a no says about the session. Nil if this is not a no.
    fileprivate var no: HomeClient.State? {
        switch self {
        case .sentSomewhereElse, .response(status: 401, _, _): .signedOut
        // These also send the client somewhere else.
        case .response(status: 301...303, _, _), .response(status: 307...308, _, _): .signedOut
        case .response(status: 403, _, _): .notAllowed
        case .response(status: 200, let type, _): Self.plain(type) == "text/html" ? .signedOut : nil
        default: nil
        }
    }

    /// Nil if this is not a right answer to this question, or if other names stand on top of it.
    fileprivate func read(_ names: Set<String>, site: String, ask: String) -> JSON? {
        guard case .response(status: 200, let type, let bytes) = self,
              Self.plain(type) == "application/json",
              let answer = StrictJSON.read(bytes),
              answer.has(names),
              answer["contract"].text == "cave-home-2",
              answer["site"].isID, answer["site"].text == site,
              answer["ask"].isAsk, answer["ask"].text == ask
        else { return nil }
        return answer
    }

    private static func plain(_ type: String?) -> String? {
        type?.prefix { $0 != ";" }.trimmingCharacters(in: .whitespaces).lowercased()
    }
}

/// The forms of the contract.
private extension JSON {
    /// The kinds that the app knows, with their values. A value without limits is true or false.
    static let kinds: [String: [String: ClosedRange<Double>?]] = [
        "lamp": ["on": nil, "brightness": 0...100],
        "air": ["temperature": -60...100, "humidity": 0...100, "co2": 0...20_000]
    ]

    var isID: Bool { matches("[a-z0-9][a-z0-9._-]{0,63}") }
    var isWord: Bool { matches("[a-z]{1,32}") }
    var isAsk: Bool { matches("[A-Za-z0-9_-]{22,64}") }
    /// No space at the ends, and no sign that nobody can see. An ordinary space may stand in the middle.
    var isName: Bool { matches(#"(?! )[[^\p{Cc}\p{Z}\p{DI}]\p{VS} ]{1,60}(?<! )"#) }

    private func matches(_ form: String) -> Bool {
        let text = text ?? ""
        return text.range(of: form, options: [.regularExpression, .anchored]) == text.startIndex..<text.endIndex
    }

    func isWhole(_ limits: ClosedRange<Double>) -> Bool { number.map { $0 == $0.rounded() && limits.contains($0) } == true }

    /// True for null, for a number inside of the limits, and without limits for true and false.
    func fits(_ limits: ClosedRange<Double>?) -> Bool {
        if case .bool = self { return limits == nil }
        return self == .null || number.map { limits?.contains($0) == true } == true
    }

    /// An object with these names and no others.
    func has(_ names: Set<String>) -> Bool { object.map { Set($0.keys) } == names }

    /// An object with at most 32 values, and none of them is a list, an object or a long text.
    var hasSingleValues: Bool {
        guard let object, object.count <= 32 else { return false }
        return object.allSatisfy { name, value in
            JSON.text(name).matches("[a-z][a-z0-9_]{0,31}") && value.list == nil && value.object == nil
                && (value.text ?? "").unicodeScalars.count <= 64
        }
    }

    /// The parts of a list with at most so many. Each has an id of its own.
    func parts(most: Int) -> [JSON]? {
        guard let list, list.count <= most, list.allSatisfy({ $0["id"].isID }),
              Set(list.map { $0["id"].text }).count == list.count
        else { return nil }
        return list
    }

    /// A thing in an answer with values. If a room was asked for, it is in this one.
    func isThing(in asked: JSON) -> Bool {
        guard has(["id", "room", "kind", "age", "holds", "values", "why"]),
              self["room"].isID, asked == .null || asked == self["room"],
              self["kind"].isWord,
              self["why"] == .null || self["why"].isWord
        else { return false }
        if self["values"] == .null { return self["age"] == .null && self["holds"] == .null && self["why"] != .null }
        let values = self["values"].object ?? [:]
        let known = JSON.kinds[self["kind"].text ?? ""] ?? [:]
        return self["age"].isWhole(0...1_000_000_000)
            && self["holds"].isWhole(1...86_400)
            && self["values"].hasSingleValues
            && values.contains { $0.value != .null }
            && known.allSatisfy { values[$0.key]?.fits($0.value) == true }
    }

    /// A thing in an answer with names. A lamp says its lowest brightness and its smallest step, or null for both.
    func isNamedThing(in rooms: [JSON]) -> Bool {
        guard has(["id", "room", "kind", "name", "can"]),
              rooms.contains(where: { $0["id"] == self["room"] }),
              self["kind"].isWord,
              self["name"].isName,
              self["can"].hasSingleValues
        else { return false }
        let dim = [self["can"].object?["dim_from"], self["can"].object?["dim_step"]]
        return self["kind"] != .text("lamp") || dim == [.null, .null]
            || dim.allSatisfy { ($0?.number).map { $0 > 0 && $0 <= 100 } == true }
    }
}

/// How the rooms and the things are called.
struct HomeNames {
    private let answer: JSON

    init?(_ answer: HomeAnswer, site: String, ask: String) {
        guard let answer = answer.read(["contract", "site", "ask", "rooms", "things"], site: site, ask: ask),
              let rooms = answer["rooms"].parts(most: 64),
              let things = answer["things"].parts(most: 256),
              rooms.allSatisfy({ $0.has(["id", "name"]) && $0["name"].isName }),
              things.allSatisfy({ $0.isNamedThing(in: rooms) })
        else { return nil }
        self.answer = answer
    }

    /// A name belongs to a thing only when the id, the room and the kind are all the same.
    func called(_ thing: HomeThing) -> (name: String, room: String)? {
        let same = answer["things"].list?.first {
            [$0["id"].text, $0["room"].text, $0["kind"].text] == [thing.id, thing.room, thing.kind]
        }
        let room = answer["rooms"].list?.first { $0["id"].text == thing.room }
        guard let name = same?["name"].text, let roomName = room?["name"].text else { return nil }
        return (name, roomName)
    }
}

/// A thing of the home, as the app may show it. Its age is in whole seconds.
struct HomeThing {
    /// Unknown: it says nothing that the app knows. Strange: the app does not know its kind.
    enum Standing: String { case new, old, unknown, strange }

    let id: String
    let room: String
    let kind: String
    var standing = Standing.strange
    var age: Int?
    /// The values that the app knows. One is null if the thing does not say it.
    var values: [String: JSON] = [:]
    var why: String?

    /// The answer with this thing went out so many milliseconds ago. It is good if nothing went wrong since then.
    fileprivate init(_ thing: JSON, after milliseconds: Double, isGood: Bool) {
        id = thing["id"].text ?? ""
        room = thing["room"].text ?? ""
        kind = thing["kind"].text ?? ""
        guard let known = JSON.kinds[kind] else { return }
        why = thing["why"].text
        standing = .unknown
        let said = thing["values"].object?.filter { known[$0.key] != nil } ?? [:]
        guard said.contains(where: { $0.value != .null }) else { return }
        values = said
        let seconds = (thing["age"].number ?? 0) + milliseconds / 1000
        age = Int(seconds)
        standing = isGood && why == nil && seconds < thing["holds"].number ?? 0 ? .new : .old
    }
}

/// In milliseconds. Nobody can set the stopwatch, but it may stand still while the device sleeps.
typealias HomeTime = (stopwatch: Int, clock: Int)

/// What a screen knows and may show. It is for one session, and for one room, or without a room for the whole home.
struct HomeClient {
    enum State: String { case good, lost, signedOut = "signed_out", notAllowed = "not_allowed", nothing }

    private let site: String
    private let room: JSON
    private var state = State.nothing
    /// The questions that have no end yet, and when they went out. At most one is open. The others were given up.
    private var asked: [String: HomeTime] = [:]
    private var open: String?
    private var last: (things: [JSON], sent: HomeTime, gone: Double)?

    init(site: String, room: String?) {
        self.site = site
        self.room = room.map(JSON.text) ?? .null
    }

    private var isOver: Bool { state == .signedOut || state == .notAllowed }

    /// A question goes out, and the one before is given up. Each one needs its end in hears, also one that was given up.
    /// False: it must not go out. The client is over, 16 have no end yet, or the word is not new or not in the right form.
    mutating func asks(_ word: String, at now: HomeTime) -> Bool {
        guard !isOver, asked.count < 16, asked[word] == nil, JSON.text(word).isAsk else { return false }
        asked[word] = now
        open = word
        return true
    }

    /// The app was in the background, or the device slept. Nobody knows for sure how long.
    mutating func wasAway() {
        open = nil
        if state == .good { state = .lost }
    }

    /// The end of a question, also of one that was given up.
    mutating func hears(_ word: String, _ answer: HomeAnswer) {
        guard let sent = asked.removeValue(forKey: word) else { return }
        hearsElsewhere(answer)
        guard open == word else { return }
        open = nil
        state = last == nil ? .nothing : .lost
        guard let answer = answer.read(["contract", "site", "room", "ask", "things"], site: site, ask: word),
              answer["room"] == room,
              let things = answer["things"].parts(most: 256),
              things.allSatisfy({ $0.isThing(in: room) })
        else { return }
        last = (things, sent, 0)
        state = .good
    }

    /// An answer to another question of this session, for the names or for the open line. Only a no counts here.
    mutating func hearsElsewhere(_ answer: HomeAnswer) {
        guard !isOver, let no = answer.no else { return }
        self = HomeClient(site: site, room: room.text)
        state = no
    }

    mutating func shows(at now: HomeTime) -> (state: State, things: [HomeThing]) {
        guard let last else { return (state, []) }
        // Double, because the difference of two whole numbers can be too large.
        let byStopwatch = Double(now.stopwatch) - Double(last.sent.stopwatch)
        let byClock = Double(now.clock) - Double(last.sent.clock)
        let gone = max(last.gone, byStopwatch, byClock)
        self.last?.gone = gone
        return (state, last.things.map { HomeThing($0, after: gone, isGood: state == .good) })
    }
}
