import UIKit
import XCTest

/// Looks at the screen. What has to stand there comes from the same code as in the app, and InventedHomeTests tests that.
@MainActor
final class InventedHomeUITests: XCTestCase {
    private lazy var app = XCUIApplication()
    private let device = XCUIDevice.shared
    private let isPad = UIDevice.current.userInterfaceIdiom == .pad
    private var home = InventedHome(answers: [])
    private var words: HomeWords!
    private var screen: HomeScreen { HomeScreen(home.shown, names: home.names, words: words) }
    /// The last answer of the home, the language, the size of the letters, and how the name of the open room begins.
    private var (answer, language, size, room) = ("", "", "", nil as String?)
    private var isBeside: Bool { isPad && device.orientation.isLandscape }
    private var endOfTheClock: CGFloat { isPad ? 32 : 62 }
    /// How often all tests together took a picture of the same state. From the second one on, this number is part of its name.
    private static var taken: [String: Int] = [:]

    func testHomeWithoutARoom() throws { try goThrough(["empty"]) }
    func testRoomWithoutAThingAnd64Rooms() throws { try goThrough(["many"], with: "Oda 64") }
    func testNameOf60SignsInTheLargestLetters() throws { try goThrough(["long"], with: "KöşeKöşe", "tr", "-large") }
    func testLostHomeHasNoLight() throws { try goThrough(["usual", "lost"], with: "Salon") }
    func testSignedOutLeavesNothingOfTheHome() throws { try goThrough(["usual", "signed_out"], with: "Salon") }
    func testNotAllowedLeavesNothingOfTheHome() throws { try goThrough(["usual", "not_allowed"], with: "Salon") }
    func testOpenRoomGoesAwayAndStaysClosed() throws { try goThrough(["usual", "smaller", "usual"], with: "Koridor") }

    func testRoomStaysOpenWhenDayTurnsIntoNightAndTheDeviceIsTurned() throws {
        for (language, size) in [("tr", ""), ("tr", "-large"), ("en", ""), ("en", "-large")] {
            try goThrough(["usual"], with: "Yatak odası", language, size, sides: [.portrait, .landscapeLeft, .portrait])
        }
    }

    /// While this room is open the home gives all its answers, or the device is turned at night. Then the room is closed.
    private func goThrough(_ answers: [String], with room: String? = nil, _ language: String = "tr", _ size: String = "",
                           sides: [UIDeviceOrientation] = []) throws {
        try start(answers, language, size, sides.first ?? (isPad ? .landscapeLeft : .portrait))
        if let room { try go(to: room) }
        for answer in answers.dropFirst() {
            device.press(.home)
            app.activate()
            home.isAsked()
            self.answer = answer
            try look()
        }
        for side in sides.dropFirst() {
            (device.appearance, device.orientation) = (.dark, side)
            try look()
        }
        if self.room != nil { try go(to: nil) }
    }

    private func start(_ answers: [String], _ language: String, _ size: String, _ side: UIDeviceOrientation) throws {
        continueAfterFailure = false
        XCTAssertEqual(UIAccessibility.isReduceMotionEnabled, isPad, "The workflow lets the iPad ask for less motion.")
        (home, answer, self.language, self.size) = (InventedHome(answers: answers), answers[0], language, size)
        words = HomeWords(file: Bundle(for: Self.self).url(forResource: "home-words", withExtension: "json"), languages: [language])
        (device.appearance, device.orientation) = (.light, side)
        app.launchArguments = ["-answers", "(\(answers.joined(separator: ",")))", "-AppleLanguages", "(\(language))"]
        if !size.isEmpty { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        app.launch()
        try look()
    }

    private func go(to name: String?) throws {
        let label = NSPredicate(format: "label BEGINSWITH %@", name ?? screen.headline)
        (name == nil && !isBeside ? app.navigationBars.buttons : app.buttons.matching(label)).firstMatch.tap()
        room = name
        try look()
    }

    /// Waits until the screen is right, keeps a picture, and asks the system if everybody can use this page.
    private func look() throws {
        let (screen, end) = (screen, Date(timeIntervalSinceNow: longestWait))
        let open = screen.rooms.first { $0.name.hasPrefix(room ?? "-") }
        if open == nil { room = nil }
        let hasTiles = open == nil || isBeside
        func said(_ parts: String?...) -> String { parts.compactMap { $0 }.joined(separator: ", ") }
        var right: [(text: String, light: Int?)] = [(InventedHome.sentence(in: [language]), 0)]
        if hasTiles { right += [(screen.headline, -1), (screen.underline, -1)] }
        if let notice = screen.notice { right.append((said(notice.title, notice.sentence), nil)) }
        if hasTiles { right += screen.rooms.map { (said($0.name, $0.sentence, $0.air), screen.light(of: $0)) } }
        if let open {
            if isBeside { right.append((screen.headline, -1)) }
            right += [(open.name, -1), (open.air ?? open.sentence, -1)]
            right += open.things.map { (said($0.name, $0.sentence), screen.light(of: $0)) }
        }
        right.removeAll { $0.text.isEmpty }
        var wrong: String?
        repeat { wrong = try autoreleasepool { try whatIsWrong(right) } } while wrong != nil && Date.now < end
        let how = [device.appearance == .dark ? "night" : "day", device.orientation.isLandscape ? "lying" : "standing"]
        let state = "\(isPad ? "ipad" : "iphone")-\(answer)-\(language)\(size)-\(how[0])-\(how[1])-\(room == nil ? "tiles" : "room")"
        let times = Self.taken[state, default: 0] + 1
        Self.taken[state] = times
        let name = times == 1 ? state : "\(state)-\(times)"
        let picture = XCTAttachment(uniformTypeIdentifier: "public.png", name: name, payload: XCUIScreen.main.screenshot().pngRepresentation)
        picture.lifetime = .keepAlways
        add(picture)
        XCTAssertNil(wrong)
        // The system said "Contrast failed" for a card that was scrolled away and has 14.4 to 1 in its own picture, so the page
        // goes to its top first. The contrast of what is further down is held by testColorsAreTheOnesInThePicturesOfThePanel
        // and testEveryTextHasAContrastOfAtLeastFourAndAHalfToOne, which counts it for every light.
        while try read(app.snapshot())[0].frame.minY < endOfTheClock, Date.now < end { app.swipeDown(velocity: .fast) }
        try app.performAccessibilityAudit()
    }

    /// The screen says these texts in this order, and nothing else. None of them leaves it at its sides, lies on another one
    /// or shines through the clock. A card has the color of its light, or a dashed frame if that is nil. -1 is for no card.
    private func whatIsWrong(_ right: [(text: String, light: Int?)]) throws -> String? {
        let (all, color) = (try app.snapshot(), try colors())
        let (parts, width) = (read(all), Int(all.frame.width))
        func count(_ right: HomeColor, _ line: Range<Int>, _ y: Int) -> Int {
            let right = device.appearance == .dark ? right.night : right.day
            return line.filter { x in zip(color(x, y), right).allSatisfy { abs($0 - $1) < 3 } }.count
        }
        if parts.map(\.label) != right.map(\.text) { return "It says \(parts.map(\.label))" }
        if count(.ground, 0..<width, 2) < width { return "Something lies behind the clock." }
        for (part, place) in zip(right, parts.map(\.frame)) {
            let isAlone = parts.filter { $0.frame.insetBy(dx: 1, dy: 1).intersects(place) }.count == 1
            if !isAlone || place.minX < 0 || Int(place.maxX) > width { return "Its place is wrong: \(part.text)" }
            guard part.light != -1, place.minY >= endOfTheClock, place.maxY < all.frame.maxY else { continue }
            // Lines through the whole card: its upper edge, the fill above the text, and at the end where bars can be.
            let (line, top, end) = (Int(place.minX) + 24..<Int(place.maxX) - 24, Int(place.minY), Int(place.maxY))
            let isDashed = (1..<line.count).contains(count(.soft, line, top + 1))
            let isFilled = count(HomeColor.card(light: part.light).behind, line, top + 8) == line.count
            let isWarm = [end - 12, end - 20].contains { y in line.contains { color($0, y)[0] > color($0, y)[2] + 16 } }
            let isRight = [isDashed == (part.light == nil), isFilled, isWarm == ((part.light ?? 0) > 0)]
            if isRight.contains(false) { return "Its light is wrong: \(part.text) \(isRight)" }
        }
        return nil
    }

    /// All that VoiceOver can read, in its order. The bars of the system do not count.
    private func read(_ one: XCUIElementSnapshot) -> [XCUIElementSnapshot] {
        if one.elementType == .navigationBar || one.label.contains("scroll bar") { return [] }
        return one.label.isEmpty || one.elementType == .application ? one.children.flatMap(read) : [one]
    }

    /// The color of each point of the screen: red, green and blue, each from 0 to 255, in sRGB as in HomeColor.
    private func colors() throws -> (Int, Int) -> [Double] {
        let screen = XCUIScreen.main.screenshot().image
        let format = UIGraphicsImageRendererFormat(for: UITraitCollection(displayScale: screen.scale))
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: screen.size, format: format).image { _ in screen.draw(at: .zero) }.cgImage
        let (bytes, row, step) = (try XCTUnwrap(image?.dataProvider?.data as Data?), image?.bytesPerRow ?? 0, Int(screen.scale))
        return { x, y in [2, 1, 0].map { Double(bytes[y * step * row + x * step * 4 + $0]) } }
    }
}
