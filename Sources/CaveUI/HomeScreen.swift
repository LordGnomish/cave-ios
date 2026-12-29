// What the screen of a home says. The panel says the same, out of the same two files: contracts/home-words.json has the
// texts, and contracts/home-screen.json has the rules and the examples.

/// Everything that the screen of a home draws.
struct HomeScreen {
    struct Notice {
        let title: String
        let sentence: String
    }

    struct Room {
        /// Nil for the group of all things that have no name yet.
        let id: String?
        let name: String
        let sentence: String
        /// One line for each thing that measures. Such a thing is not a row as well.
        let air: String?
        let brightness: Int
        let things: [Row]
    }

    /// A page draws a lamp with its light, and all the rest as plain text.
    struct Row {
        enum Kind: String { case lamp, air, other }

        let id: String
        let kind: Kind
        let name: String
        let sentence: String
        /// On and level say how a lamp was when somebody last knew it. Only what is sure is so now.
        let on: Bool?
        let level: Int
        let sure: Bool
    }

    let headline: String
    let underline: String
    let notice: Notice?
    let rooms: [Room]

    /// This takes what a HomeClient shows. The names are nil as long as the app has none.
    init(_ shown: (state: HomeClient.State, things: [HomeThing]), names: HomeNames?, words: HomeWords) {
        let state = shown.state
        // After a no, nothing of the home may be seen any more, whatever was handed in.
        let isOver = state == .signedOut || state == .notAllowed
        let names = isOver ? nil : names
        let things: [NamedThing] = isOver ? [] : shown.things.map { ($0, names?.called($0)?.name) }

        let rooms = (names?.rooms ?? []).map { room in
            let id = room["id"].text
            let inside = things.filter { $0.name != nil && $0.thing.room == id }
            return Room(id: id, name: room["name"].text ?? "", inside: inside, state: state, words: words)
        }
        let nameless = things.filter { $0.name == nil }
        let group = Room(id: nil, name: words.say("nameless.group"), inside: nameless, state: state, words: words)

        self.rooms = nameless.isEmpty ? rooms : rooms + [group]
        headline = state == .good || state == .lost ? words.lamps(things.map { $0.thing }, state) : ""
        underline = words.rooms(rooms.filter { $0.brightness > 0 }.map(\.name))
        notice = state == .good ? nil : Notice(
            title: words.say("notices.\(state.rawValue).title"),
            sentence: words.say("notices.\(state.rawValue).sentence")
        )
    }
}

/// The name is nil if the names do not know the thing.
private typealias NamedThing = (thing: HomeThing, name: String?)

private extension HomeScreen.Room {
    init(id: String?, name: String, inside: [NamedThing], state: HomeClient.State, words: HomeWords) {
        let lines = inside.filter { $0.thing.hasLine }.map { words.sentence($0.thing) }
        let rows = inside.filter { !$0.thing.hasLine }.map { HomeScreen.Row($0, words) }
        self.id = id
        self.name = name
        sentence = inside.isEmpty ? words.say("empty_room") : words.lamps(inside.map { $0.thing }, state)
        air = lines.isEmpty ? nil : lines.joined(separator: "\n")
        brightness = rows.filter(\.sure).map(\.level).max() ?? 0
        things = rows
    }
}

private extension HomeScreen.Row {
    init(_ named: NamedThing, _ words: HomeWords) {
        let thing = named.thing
        id = thing.id
        kind = Kind(rawValue: thing.kind) ?? .other
        name = named.name ?? words.say("nameless.\(kind.rawValue)")
        sentence = words.sentence(thing)
        on = thing.isOn
        level = thing.level
        sure = thing.standing == .new && on != nil
    }
}

private extension HomeThing {
    /// What measures has a line in the air of its room. Without a value it has none.
    var hasLine: Bool { kind == "air" && !values.isEmpty }

    /// Nil if nobody knows, and for everything that is no lamp.
    var isOn: Bool? {
        guard kind == "lamp", case .bool(let isOn) = values["on"] else { return nil }
        return isOn
    }

    /// What is on is never at 0. When nobody knows how bright it is, it is drawn with full light.
    var level: Int {
        guard isOn == true else { return 0 }
        return values["brightness"]?.number.map { max(1, $0.whole) } ?? 100
    }
}

private extension Double {
    /// A half goes up, because nothing that comes here is below zero.
    /// A number that is too large for Int would end the program. No home sends one, and here it is 0.
    var whole: Int { Int(exactly: rounded()) ?? 0 }
}

private extension HomeNames {
    /// All rooms, in their order. HomeNames keeps them for itself, so this looks into it from outside.
    /// It can go as soon as HomeNames shows them.
    var rooms: [JSON] {
        let answer = Mirror(reflecting: self).children.first?.value as? JSON
        return answer?["rooms"].list ?? []
    }
}

/// The texts of one language. The app makes them once, out of the bytes of contracts/home-words.json.
struct HomeWords {
    /// Every text that is asked for below, by its path in the file. Where something is counted, there are two forms.
    private static let paths = [
        "numbers.point", "numbers.percent",
        "ago.moment", "ago.minutes.one", "ago.minutes.other",
        "ago.hours.one", "ago.hours.other", "ago.days.one", "ago.days.other",
        "reasons.other", "reason_first", "something_new",
        "lamp.now.on", "lamp.now.off", "lamp.now.unclear",
        "lamp.before.on", "lamp.before.off", "lamp.before.unclear",
        "lamps.none", "lamps.unsure.one", "lamps.unsure.other", "lamps.and_unsure.one", "lamps.and_unsure.other",
        "lamps.now.all_off", "lamps.now.on.one", "lamps.now.on.other", "lamps.now.off.one", "lamps.now.off.other",
        "lamps.before.all_off", "lamps.before.on.one", "lamps.before.on.other",
        "lamps.before.off.one", "lamps.before.off.other",
        "air.temperature", "air.humidity", "air.co2", "air.between", "air.before",
        "two_rooms", "more_rooms.one", "more_rooms.other", "empty_room",
        "nameless.group", "nameless.lamp", "nameless.air", "nameless.other",
        "notices.nothing.title", "notices.nothing.sentence", "notices.lost.title", "notices.lost.sentence",
        "notices.signed_out.title", "notices.signed_out.sentence",
        "notices.not_allowed.title", "notices.not_allowed.sentence"
    ]

    private let texts: JSON

    /// The languages are those of the device, the first choice first, such as tr-DE. Nil if the bytes are not right.
    init?(_ bytes: [UInt8], languages: [String]) {
        guard let file = StrictJSON.read(bytes) else { return nil }
        let language = languages.map { String($0.prefix(while: \.isLetter)) }.first { file[$0] != .null }
        texts = file[language ?? "en"]
        guard text("numbers.counting") == "one-other", Self.paths.allSatisfy({ text($0) != nil }) else { return nil }
    }

    private func text(_ path: String) -> String? {
        path.split(separator: ".").reduce(texts) { $0[String($1)] }.text
    }

    /// All places are filled in one go. So a name with a brace stays as it is, and is never taken for a place.
    fileprivate func say(_ path: String, _ places: [String: String] = [:]) -> String {
        // Cut at the braces, every second part is the name of a place. This looks at scalars, because for Swift a brace
        // with an accent behind it is another character.
        let parts = (text(path) ?? "").unicodeScalars.split(omittingEmptySubsequences: false) { $0 == "{" || $0 == "}" }
        return parts.enumerated().map { $0.isMultiple(of: 2) ? String($1) : places[String($1)] ?? "" }.joined()
    }

    /// The rule one-other: one form is for the number 1, and the other form for all the rest.
    private func say(_ path: String, count: Int, _ places: [String: String] = [:]) -> String {
        say(path + (count == 1 ? ".one" : ".other"), places.merging(["n": "\(count)"]) { $1 })
    }

    fileprivate func sentence(_ thing: HomeThing) -> String {
        guard thing.kind == "lamp" || thing.kind == "air" else { return say("something_new") }
        let reason = thing.why.map { text("reasons.\($0)") ?? say("reasons.other") }
        guard let age = thing.age else { return reason ?? say("something_new") }
        let ago = thing.standing == .new ? nil : self.ago(age)
        let sentence = thing.kind == "lamp" ? lamp(thing, ago) : air(thing, ago)
        return reason.map { say("reason_first", ["reason": $0, "sentence": sentence]) } ?? sentence
    }

    /// How a lamp is, or how it was some time ago.
    private func lamp(_ thing: HomeThing, _ ago: String?) -> String {
        let state = thing.isOn.map { $0 ? "on" : "off" } ?? "unclear"
        if let ago { return say("lamp.before.\(state)", ["ago": ago]) }
        if thing.isOn == true, thing.values["brightness"]?.number != nil { return percent(thing.level) }
        return say("lamp.now.\(state)")
    }

    /// What was measured now, or some time ago. What is not known is left out.
    private func air(_ thing: HomeThing, _ ago: String?) -> String {
        let parts = [
            thing.values["temperature"]?.number.map { say("air.temperature", ["n": oneDigit($0)]) },
            thing.values["humidity"]?.number.map { say("air.humidity", ["percent": percent($0.whole)]) },
            thing.values["co2"]?.number.map { say("air.co2", ["n": "\($0.whole)"]) }
        ]
        let air = parts.compactMap { $0 }.joined(separator: say("air.between"))
        return ago.map { say("air.before", ["ago": $0, "air": air]) } ?? air
    }

    /// The amount is rounded without its sign. A zero has no minus.
    private func oneDigit(_ value: Double) -> String {
        let tenths = (value.magnitude * 10).whole
        let sign = value < 0 && tenths > 0 ? "-" : ""
        return "\(sign)\(tenths / 10)\(say("numbers.point"))\(tenths % 10)"
    }

    private func percent(_ value: Int) -> String { say("numbers.percent", ["n": "\(value)"]) }

    /// What is left over is not said: 119 seconds are 1 minute.
    private func ago(_ seconds: Int) -> String {
        switch seconds {
        case ..<60: say("ago.moment")
        case ..<3600: say("ago.minutes", count: seconds / 60)
        case ..<86_400: say("ago.hours", count: seconds / 3600)
        default: say("ago.days", count: seconds / 86_400)
        }
    }

    /// How many lamps are on. A lamp of which nobody knows it for sure is counted apart.
    fileprivate func lamps(_ things: [HomeThing], _ state: HomeClient.State) -> String {
        let lamps = things.filter { $0.kind == "lamp" }
        guard !lamps.isEmpty else { return say("lamps.none") }
        // In a lost home nothing is new. What counts then is what the home stood behind the last time.
        let isLost = state == .lost
        let sure = lamps.filter { isLost ? $0.why == nil : $0.standing == .new }
        let on = sure.filter { $0.isOn == true }.count
        let off = sure.filter { $0.isOn == false }.count
        let unsure = lamps.count - on - off
        let time = isLost ? "before" : "now"

        if off == lamps.count { return say("lamps.\(time).all_off") }
        if unsure == lamps.count { return say("lamps.unsure", count: unsure) }
        let known = on > 0 ? say("lamps.\(time).on", count: on) : say("lamps.\(time).off", count: off)
        return unsure > 0 ? say("lamps.and_unsure", count: unsure, ["known": known]) : known
    }

    /// Two rooms by name, and how many more.
    fileprivate func rooms(_ names: [String]) -> String {
        guard names.count > 1 else { return names.first ?? "" }
        let places = ["first": names[0], "second": names[1]]
        return names.count == 2 ? say("two_rooms", places) : say("more_rooms", count: names.count - 2, places)
    }
}
