import Foundation

/// An invented home, like the one of the panel. It goes the way of a real answer: bytes in, and out comes what may be shown.
struct InventedHome {
    /// What has no name is new, and the names do not know it yet. The values are written as in contracts/home-2.md.
    private typealias Thing = (kind: String, name: String?, values: String, isSilent: Bool)
    private typealias Room = (name: String, things: [Thing])

    private static let usual: [Room] = [
        ("Salon", [lamp("Tavan", 72), lamp("Köşe", 38), lamp("Kitaplık", 0), lamp("Pencere", 18), air(21.5, 44, "612")]),
        ("Mutfak", [lamp("Tavan", 0), lamp("Tezgâh", 85), lamp(nil, 30), air(20.8, 48)]),
        ("Yatak odası", [lamp("Tavan", 0), lamp("Sol başucu", 0), lamp("Sağ başucu", 0, isSilent: true), air(18.4, 46)]),
        ("Çalışma odası", [lamp("Tavan", 100), lamp("Masa", 60), air(20.1, 41)]),
        ("Banyo", [lamp("Tavan", 0), lamp("Ayna", 0), air(22.6, 57)]),
        ("Koridor", [lamp("Tavan", 0), ("door", nil, #""open":false"#, false)])
    ]

    /// A light of 0 is off. Without a light it is on, and nobody knows how bright.
    private static func lamp(_ name: String?, _ light: Int?, isSilent: Bool = false) -> Thing {
        ("lamp", name, #""on":\#(light != 0),"brightness":\#(light.map(String.init) ?? "null")"#, isSilent)
    }

    private static func air(_ temperature: Double, _ humidity: Int, _ co2: String = "null") -> Thing {
        ("air", "Hava", #""temperature":\#(temperature),"humidity":\#(humidity),"co2":\#(co2)"#, false)
    }

    private static let ask = "this-word-is-for-one-question"
    private var client = HomeClient(site: "site-1", room: nil)
    /// No time goes by in this home. So what is new stays new, however long somebody looks at it.
    private(set) var shown = (state: HomeClient.State.nothing, things: [HomeThing]())
    private(set) var names: HomeNames?
    private var answers: [String]

    /// These answers come one after the other, and the last one stays. All but the usual one are there for the tests.
    init(answers: [String]) {
        self.answers = answers
        isAsked()
    }

    mutating func isAsked() {
        _ = client.asks(Self.ask, at: (0, 0))
        defer { shown = client.shows(at: (0, 0)) }
        switch answers.count > 1 ? answers.removeFirst() : answers.first {
        case "lost": client.hears(Self.ask, .noNetwork)
        case "signed_out": client.hears(Self.ask, .response(status: 401, type: nil, bytes: []))
        case "not_allowed": client.hears(Self.ask, .response(status: 403, type: nil, bytes: []))
        case "empty": hears([])
        case "many": hears([("Kiler", [Self.air(12.4, 63)]), ("Depo", [Self.lamp("Tavan", 40, isSilent: true), Self.air(9.8, 71)])]
            + (3...64).map { ("Oda \($0)", []) })
        case "long": hears([(String(repeating: "Köşe", count: 15), [Self.lamp(String(repeating: "Lamba", count: 12), nil)])])
        case "smaller": hears(Self.usual.dropLast())
        default: hears(Self.usual)
        }
    }

    private mutating func hears(_ house: [Room]) {
        var (rooms, said, named) = ([String](), [String](), [String]())
        for room in house {
            rooms.append(#"{"id":"room-\#(rooms.count + 1)","name":"\#(room.name)"}"#)
            for (kind, name, values, isSilent) in room.things {
                let thing = #"{"id":"thing-\#(said.count + 1)","room":"room-\#(rooms.count)","kind":"\#(kind)","#
                let age = isSilent ? #""age":720,"why":"silent""# : #""age":1,"why":null"#
                said.append(thing + #"\#(age),"holds":60,"values":{\#(values)}}"#)
                if let name { named.append(thing + #""name":"\#(name)","can":{"dim_from":1,"dim_step":1}}"#) }
            }
        }
        client.hears(Self.ask, Self.answer(#""room":null,"things":[\#(said.joined(separator: ","))]"#))
        let both = #""rooms":[\#(rooms.joined(separator: ","))],"things":[\#(named.joined(separator: ","))]"#
        names = HomeNames(Self.answer(both), site: "site-1", ask: Self.ask)
    }

    private static func answer(_ parts: String) -> HomeAnswer {
        let text = #"{"contract":"cave-home-2","site":"site-1","ask":"\#(ask)",\#(parts)}"#
        return .response(status: 200, type: "application/json", bytes: Array(text.utf8))
    }

    /// The only text of the app that does not stand in home-words.json. The language is chosen as it is there.
    static func sentence(in languages: [String]) -> String {
        let known = languages.map { $0.prefix(while: \.isLetter) }.first { ["tr", "en"].contains($0) }
        return known == "tr" ? "Bu uydurma bir ev. Burada gördüğün hiçbir şey gerçek değil."
            : "This is an invented home. Nothing that you see here is real."
    }
}

extension HomeWords {
    /// The app hands in the file of its bundle, and a test another one. Nil if it is not there or cut off.
    init?(file: URL?, languages: [String]) {
        self.init(file.flatMap { try? [UInt8](Data(contentsOf: $0)) } ?? [], languages: languages)
    }
}
