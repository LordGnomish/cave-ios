import CryptoKit
import UIKit
import XCTest

/// Looks at the invented home on the screen, as somebody does who uses the app. What has to stand there comes from the same
/// code as in the app. That code has tests of its own, in InventedHomeTests.swift.
@MainActor
final class InventedHomeUITests: XCTestCase {
    private lazy var app = XCUIApplication()
    private let device = XCUIDevice.shared
    private let isPad = UIDevice.current.userInterfaceIdiom == .pad
    private var home = InventedHome(answers: [])
    private var words: HomeWords!
    private var screen: HomeScreen { HomeScreen(home.shown, names: home.names, words: words) }
    /// The last answer of the home, the language, the size of the letters, and how the name of the open room begins.
    private var (answer, language, size) = ("", "", "")
    private var room: String?
    private var isBeside: Bool { isPad && device.orientation.isLandscape }

    func testHomeWithoutARoom() throws { try goThrough(["empty"]) }
    func testRoomWithoutAThingAnd64Rooms() throws { try goThrough(["many"], with: "Oda 64") }
    func testNameOf60SignsInTheLargestLetters() throws { try goThrough(["long"], with: "KöşeKöşe", size: "-large") }
    func testLostHomeHasNoLight() throws { try goThrough(["usual", "lost"], with: "Salon") }
    func testSignedOutLeavesNothingOfTheHome() throws { try goThrough(["usual", "signed_out"], with: "Salon") }
    func testNotAllowedLeavesNothingOfTheHome() throws { try goThrough(["usual", "not_allowed"], with: "Salon") }
    func testOpenRoomGoesAwayAndStaysClosed() throws { try goThrough(["usual", "smaller", "usual"], with: "Koridor") }

    /// The home gives all its answers while this room is open. Then somebody goes back to the tiles.
    private func goThrough(_ answers: [String], with room: String? = nil, size: String = "") throws {
        try start(answers, "tr", size, isPad ? .landscapeLeft : .portrait)
        if let room { try go(to: room) }
        for answer in answers.dropFirst() {
            device.press(.home)
            app.activate()
            home.isAsked()
            self.answer = answer
            try look()
        }
        try goBack()
    }

    func testRoomStaysOpenWhenDayTurnsIntoNightAndTheDeviceIsTurned() throws {
        for (language, size) in [("tr", ""), ("tr", "-large"), ("en", ""), ("en", "-large")] {
            try start(["usual"], language, size, .portrait)
            try go(to: "Yatak odası")
            device.appearance = .dark
            for side in [UIDeviceOrientation.landscapeLeft, .portrait] {
                device.orientation = side
                try look()
            }
            try goBack()
        }
    }

    func testFileOfWordsIsTheOneOfThePanelAndMayBeCutOffOrNotThere() throws {
        // This test is an app too, and the simulator puts all apps beside each other.
        let apps = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
        let files = try FileManager.default.contentsOfDirectory(at: apps, includingPropertiesForKeys: nil)
            .map { $0.appendingPathComponent("Cave.app/home-words.json") }
        let file = try XCTUnwrap(files.first { FileManager.default.fileExists(atPath: $0.path) })
        let whole = try Data(contentsOf: file)
        XCTAssertEqual(SHA256.hash(data: whole).map { String(format: "%02x", $0) }.joined(),
                       "256e6af7ce036a91f5ae14ef8f4bf6b8e54e1a43ffd77be34c2a885ad936d67c")
        defer { try? whole.write(to: file) }
        for name in ["cut-off", "not-there"] {
            try name == "cut-off" ? whole.dropLast(3).write(to: file) : FileManager.default.removeItem(at: file)
            app.launch()
            XCTAssertEqual(try read().map(\.label), ["Warning", CocoaError(.fileReadCorruptFile).localizedDescription])
            try keepPicture("words-\(name)")
        }
    }

    func testZOnlyForOneRun() throws {
        func say(_ what: String) throws {
            sleep(1)
            let color = try colors()
            XCTContext.runActivity(named: "DIAG \(what): \(device.appearance.rawValue), \(color(3, 300)), \(color(100, 300))") { _ in }
            try keepPicture("diag-\(what)")
        }
        device.appearance = .light
        app.launch(); try say("1-day")
        device.appearance = .dark
        for second in 1...4 { try say("2-night-\(second)") }
        device.press(.home); try say("3-home")
        app.activate(); try say("4-back")
        app.launch(); try say("5-started-again")
        device.appearance = .light
        for second in 1...3 { try say("6-day-\(second)") }
        try app.performAccessibilityAudit()
        device.appearance = .dark
        for second in 1...4 { try say("7-audit-night-\(second)") }
        device.press(.home); try say("8-home")
        app.activate(); try say("9-back")
        app.launch(); try say("91-started-again")
        device.appearance = .light
    }

    private func start(_ answers: [String], _ language: String, _ size: String, _ side: UIDeviceOrientation) throws {
        XCTAssertEqual(UIAccessibility.isReduceMotionEnabled, isPad, "The workflow lets the iPad ask for less motion.")
        (home, answer, self.language, self.size) = (InventedHome(answers: answers), answers[0], language, size)
        let file = URL(fileURLWithPath: "\(#filePath)/../../contracts/home-words.json").standardized
        words = HomeWords([UInt8](try Data(contentsOf: file)), languages: [language])
        (device.appearance, device.orientation) = (.light, side)
        let letters: UIContentSizeCategory = size.isEmpty ? .large : .accessibilityExtraExtraExtraLarge
        app.launchArguments = ["-answers", "(\(answers.joined(separator: ",")))", "-AppleLanguages", "(\(language))",
                               "-UIPreferredContentSizeCategoryName", letters.rawValue]
        app.launch()
        try look()
    }

    private func go(to name: String) throws {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch.tap()
        room = name
        try look()
    }

    /// Goes back to the tiles, if a room is open. The system looks at both pages, if everybody can use them.
    private func goBack() throws {
        try app.performAccessibilityAudit()
        if room == nil { return }
        (isBeside ? app.buttons.matching(NSPredicate(format: "label == %@", screen.headline)) : app.navigationBars.buttons)
            .firstMatch.tap()
        room = nil
        try look()
        try app.performAccessibilityAudit()
    }

    /// Texts with the light of their card. What is no card has the light -1.
    private typealias Parts = [(text: String, light: Int?)]

    /// Waits until the screen is right, for at most 10 seconds, and keeps a picture.
    private func look() throws {
        let (screen, end) = (screen, Date(timeIntervalSinceNow: 10))
        let open = screen.rooms.first { $0.name.hasPrefix(room ?? "-") }
        if open == nil { room = nil }
        func said(_ parts: String?...) -> String { parts.compactMap { $0 }.joined(separator: ", ") }
        let top: Parts = [(InventedHome.sentence(in: [language]), 0)]
        let notice: Parts = screen.notice.map { [(said($0.title, $0.sentence), nil)] } ?? []
        let tiles: Parts = screen.rooms.map { (said($0.name, $0.sentence, $0.air), screen.light(of: $0)) }
        let first = top + [(screen.headline, -1), (screen.underline, -1)] + notice + tiles
        let rows: Parts = (open?.things ?? []).map { (said($0.name, $0.sentence), screen.light(of: $0)) }
        let page: Parts = open.map { [($0.name, -1), ($0.air ?? $0.sentence, -1)] + rows } ?? []
        let right = open == nil ? first : isBeside ? first + [(screen.headline, -1)] + page : top + notice + page
        var wrong: String?
        repeat { wrong = try autoreleasepool { try whatIsWrong(right.filter { !$0.text.isEmpty }) } } while wrong != nil && Date.now < end
        XCTAssertNil(wrong)
        let places = try read().map { "\($0.label.prefix(12)) \($0.frame)" }.joined(separator: " | ")
        XCTContext.runActivity(named: "DIAG places \(answer) \(language)\(size) \(app.frame): \(places)") { _ in }
        let how = [device.appearance == .dark ? "night" : "day", device.orientation.isLandscape ? "lying" : "standing"]
        try keepPicture("\(answer)-\(language)\(size)-\(how[0])-\(how[1])-\(room == nil ? "tiles" : "room")")
    }

    /// The screen says these texts in this order, and nothing else. None of them leaves it at its sides, lies on another one
    /// or shines through the clock. A card has the color of its light. If nobody knows its light, it has a dashed frame.
    private func whatIsWrong(_ right: Parts) throws -> String? {
        let (parts, color, space) = (try read(), try colors(), app.frame)
        func shows(_ right: HomeColor, _ x: Int, _ y: Int) -> Bool {
            zip(color(x, y), device.appearance == .dark ? right.night : right.day).allSatisfy { abs($0 - $1) < 3 }
        }
        guard parts.map(\.label) == right.map(\.text) else { return "It says \(parts.map(\.label))" }
        guard (0..<Int(space.width)).allSatisfy({ shows(.ground, $0, 2) }) else { return "Something lies behind the clock." }
        for (part, place) in zip(right, parts.map(\.frame)) {
            let isAlone = parts.filter { $0.frame.insetBy(dx: 1, dy: 1).intersects(place) }.count == 1
            if !isAlone || place.minX < 0 || place.maxX > space.maxX { return "Its place is wrong: \(part.text)" }
            guard part.light != -1, place.minY > 62, place.maxY < space.maxY else { continue }
            // Whole lines inside of the card: its upper edge, the fill above the text, and then all of it.
            let (across, top) = (Int(place.minX) + 24..<Int(place.maxX) - 24, Int(place.minY))
            let isDashed = (1..<across.count).contains(across.filter { shows(.soft, $0, top + 1) }.count)
            let isFilled = across.allSatisfy { shows(HomeColor.card(light: part.light).behind, $0, top + 8) }
            let isWarm = stride(from: top, to: Int(place.maxY), by: 4).contains { y in
                stride(from: across.lowerBound - 8, to: across.upperBound, by: 4).contains { color($0, y)[0] > color($0, y)[2] + 16 }
            }
            if isDashed != (part.light == nil) || !isFilled || isWarm != ((part.light ?? 0) > 0) {
                return "Its light is wrong: \(part.text), \(isDashed), \(isFilled), \(isWarm), \(place), \(color(across.lowerBound, top + 8))"
            }
        }
        return nil
    }

    /// All that VoiceOver can read, in its order. The bars of the system do not count.
    private func read() throws -> [XCUIElementSnapshot] {
        func parts(_ one: XCUIElementSnapshot) -> [XCUIElementSnapshot] {
            if one.elementType == .navigationBar || one.label.contains("scroll bar") { return [] }
            return one.label.isEmpty || one.elementType == .application ? one.children.flatMap(parts) : [one]
        }
        return parts(try app.snapshot())
    }

    /// The color of each point of the screen as it looks now: red, green and blue, each from 0 to 255, as in HomeColor.
    private func colors() throws -> (Int, Int) -> [Double] {
        let screen = XCUIScreen.main.screenshot().image
        let format = UIGraphicsImageRendererFormat(for: UITraitCollection(displayScale: screen.scale))
        // Whatever color space the screen has, this gives the numbers in sRGB, as in HomeColor.
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: screen.size, format: format).image { _ in screen.draw(at: .zero) }.cgImage
        let (bytes, row, scale) = (try XCTUnwrap(image?.dataProvider?.data as Data?), image?.bytesPerRow ?? 0, Int(screen.scale))
        return { x, y in [2, 1, 0].map { Double(bytes[y * scale * row + x * scale * 4 + $0]) } }
    }

    /// The workflow says where the pictures go, and looks if each of them is there.
    private func keepPicture(_ name: String) throws {
        let folder = try XCTUnwrap(ProcessInfo.processInfo.environment["PICTURES"])
        let file = URL(fileURLWithPath: "\(folder)/\(isPad ? "ipad" : "iphone")-\(name).png")
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: file)
    }
}
