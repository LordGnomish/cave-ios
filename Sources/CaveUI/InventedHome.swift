import Foundation

/// An invented home, to look at the app without a real one. What it answers goes the way of a real answer: bytes go in,
/// and out comes what may be shown.
struct InventedHome {
    /// On says how bright, or nil if nobody knows. Something strange is of a kind that the app does not know.
    private enum Light { case off, on(Int?), silent, strange }
    private typealias Air = (temperature: Double, humidity: Int, co2: Int?)
    /// What has no name is new, and the names do not know it yet.
    private typealias Room = (name: String, air: Air?, lamps: [(name: String?, light: Light)])

    /// The same six rooms as in the panel.
    private static let usual: [Room] = [
        ("Salon", (21.5, 44, 612), [("Tavan", .on(72)), ("Köşe", .on(38)), ("Kitaplık", .off), ("Pencere", .on(18))]),
        ("Mutfak", (20.8, 48, nil), [("Tavan", .off), ("Tezgâh", .on(85)), (nil, .on(30))]),
        ("Yatak odası", (18.4, 46, nil), [("Tavan", .off), ("Sol başucu", .off), ("Sağ başucu", .silent)]),
        ("Çalışma odası", (20.1, 41, nil), [("Tavan", .on(100)), ("Masa", .on(60))]),
        ("Banyo", (22.6, 57, nil), [("Tavan", .off), ("Ayna", .off)]),
        ("Koridor", nil, [("Tavan", .off), (nil, .strange)])
    ]

    private static let ask = "this-word-is-for-one-question"
    private var client = HomeClient(site: "site-1", room: nil)
    private var names: HomeNames?
    private var answers: [String]

    /// The app gets the first answer when it starts, and the next one each time when it was away. The last one stays.
    /// The usual home has the six rooms. The tests ask for all the others.
    init(answers: [String]) {
        self.answers = answers
        isAsked()
    }

    mutating func isAsked() {
        let answer = answers.count > 1 ? answers.removeFirst() : answers.first
        _ = client.asks(Self.ask, at: (0, 0))
        switch answer {
        case "lost": client.hears(Self.ask, .noNetwork)
        case "signed_out": client.hears(Self.ask, .response(status: 401, type: nil, bytes: []))
        case "not_allowed": client.hears(Self.ask, .response(status: 403, type: nil, bytes: []))
        case "empty": hears([])
        case "many": hears((1...64).map { ("Oda \($0)", nil, []) })
        case "long": hears([(String(repeating: "Köşe", count: 15), nil, [(String(repeating: "Lamba", count: 12), .on(nil))])])
        case "smaller": hears(Self.usual.dropLast())
        default: hears(Self.usual)
        }
    }

    /// No time goes by in this home. So what is new stays new, however long somebody looks at it.
    func screen(in words: HomeWords) -> HomeScreen {
        var client = client
        return HomeScreen(client.shows(at: (0, 0)), names: names, words: words)
    }

    /// The only text of the app that does not stand in home-words.json. The language is chosen as it is there.
    static func sentence(in languages: [String]) -> String {
        let english = "This is an invented home. Nothing that you see here is real."
        let sentences = ["tr": "Bu uydurma bir ev. Burada gördüğün hiçbir şey gerçek değil.", "en": english]
        return languages.compactMap { sentences[String($0.prefix(while: \.isLetter))] }.first ?? english
    }

    /// It answers both questions, the one for the values and the one for the names, as contracts/home-2.md says.
    private mutating func hears(_ house: [Room]) {
        var (rooms, said, named): ([[String: Any]], [[String: Any]], [[String: Any]]) = ([], [], [])
        func add(_ kind: String, _ name: String?, _ values: [String: Any], isSilent: Bool = false) {
            let thing: [String: Any] = ["id": "\(kind)-\(said.count + 1)", "room": "room-\(rooms.count)", "kind": kind]
            let more: [String: Any] = ["values": values, "holds": 60, "age": isSilent ? 720 : 1, "why": isSilent ? "silent" : NSNull()]
            said.append(thing.merging(more) { $1 })
            guard let name else { return }
            named.append(thing.merging(["name": name, "can": kind == "lamp" ? ["dim_from": 1, "dim_step": 1] : [:]]) { $1 })
        }
        for room in house {
            rooms.append(["id": "room-\(rooms.count + 1)", "name": room.name])
            for (name, light) in room.lamps {
                switch light {
                case .off: add("lamp", name, ["on": false, "brightness": NSNull()])
                case .on(let brightness): add("lamp", name, ["on": true, "brightness": brightness ?? NSNull()])
                case .silent: add("lamp", name, ["on": false, "brightness": NSNull()], isSilent: true)
                case .strange: add("door", name, ["open": false])
                }
            }
            guard let air = room.air else { continue }
            add("air", "Hava", ["temperature": air.temperature, "humidity": air.humidity, "co2": air.co2 ?? NSNull()])
        }
        client.hears(Self.ask, Self.answer(["room": NSNull(), "things": said]))
        names = HomeNames(Self.answer(["rooms": rooms, "things": named]), site: "site-1", ask: Self.ask)
    }

    private static func answer(_ parts: [String: Any]) -> HomeAnswer {
        let all = parts.merging(["contract": "cave-home-2", "site": "site-1", "ask": ask]) { $1 }
        let bytes = (try? JSONSerialization.data(withJSONObject: all)).map { [UInt8]($0) } ?? []
        return .response(status: 200, type: "application/json", bytes: bytes)
    }
}
