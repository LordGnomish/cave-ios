import Foundation
import XCTest
@testable import CaveUI

final class InventedHomeTests: XCTestCase {
    /// What this home says in Turkish. In a home that is lost, a thing says no more that it is new. Here it may.
    private func screen(_ answer: String, _ state: HomeClient.State = .good) throws -> HomeScreen {
        let file = URL(fileURLWithPath: "\(#filePath)/../../../contracts/home-words.json").standardized
        let words = try XCTUnwrap(HomeWords([UInt8](Data(contentsOf: file)), languages: ["tr"]))
        let home = InventedHome(answers: [answer])
        XCTAssertEqual(home.shown.state, .good)
        return HomeScreen((state, home.shown.things), names: home.names, words: words)
    }

    func testItSaysTheSameAsTheHomeOfThePanel() throws {
        let screen = try screen("usual")
        XCTAssertEqual([screen.headline, screen.underline], ["7 lamba açık, 1 lambadan haber yok", "Salon, Mutfak ve 1 oda daha"])
        XCTAssertEqual(screen.rooms.map(\.name),
                       ["Salon", "Mutfak", "Yatak odası", "Çalışma odası", "Banyo", "Koridor", "Henüz adı olmayanlar"])
        XCTAssertEqual(screen.rooms.map(\.air), ["21,5°, %44 nem, CO2 612", "20,8°, %48 nem", "18,4°, %46 nem",
                                                 "20,1°, %41 nem", "22,6°, %57 nem", nil, nil])
        XCTAssertEqual(screen.rooms.map { $0.things.map { "\($0.name): \($0.sentence)" }.joined(separator: ", ") }, [
            "Tavan: %72, Köşe: %38, Kitaplık: Kapalı, Pencere: %18", "Tavan: Kapalı, Tezgâh: %85",
            "Tavan: Kapalı, Sol başucu: Kapalı, Sağ başucu: Cevap vermiyor. 12 dakika önce kapalıydı.",
            "Tavan: %100, Masa: %60", "Tavan: Kapalı, Ayna: Kapalı", "Tavan: Kapalı",
            "Lamba: %30, Bir şey: Yeni bir şey, burada henüz bilinmiyor."
        ])
        let sentences = [["tr-DE"], ["fr-FR", "tr-DE"], ["fr", "en", "tr"], ["trv-TW"], []].map(InventedHome.sentence)
        XCTAssertEqual(sentences.map { $0.prefix(4) }, ["Bu u", "Bu u", "This", "This", "This"], "as the words are chosen")
    }

    func testOnlyWhatIsSureHasLight() throws {
        let (usual, many) = (try screen("usual"), try screen("many"))
        XCTAssertEqual(usual.rooms.map(usual.light(of:)), [72, 85, 0, 100, 0, 0, 30])
        XCTAssertEqual(usual.rooms[2].things.map(usual.light(of:)), [0, 0, nil])
        XCTAssertEqual(many.rooms.map(many.light(of:)), [0] + Array(repeating: nil, count: 63), "air, a silent lamp, nothing")
    }

    func testLampWhoseLightIsNotKnownIsDrawnAsOnAndNotAsDark() throws {
        let screen = try screen("long")
        XCTAssertEqual(screen.light(of: screen.rooms[0].things[0]), 100)
    }

    func testLostHomeHasNoLightAlsoWhenItsThingsStillSayThatTheyAreNew() throws {
        for answer in ["usual", "many"] {
            let screen = try screen(answer, .lost)
            XCTAssertEqual(screen.rooms.flatMap(\.things).contains(where: \.sure), answer == "usual")
            XCTAssertNil(screen.rooms.compactMap(screen.light(of:)).first)
            XCTAssertNil(screen.rooms.flatMap(\.things).compactMap(screen.light(of:)).first)
        }
    }

    func testColorsAreTheOnesInThePicturesOfThePanel() {
        let colors = [.ground, .ink, .soft, .lamp, .bar] + [0, 18, 38, 72].map { HomeColor.card(light: $0).behind }
        let numbers = colors.flatMap { [$0.day, $0.night] }.map { $0.map { String(format: "%02X", Int($0.rounded())) }.joined() }
        XCTAssertEqual(numbers.joined(separator: " "), "E9EFEB 0D1411 16211B EDF3EE 4C5E54 A3B5AA F2A93B FFC56B B86F0C FFC56B "
            + "FFFFFF 19231E FCEED9 46422D FCE9CD 534C32 FAE0B9 6B5D39")
    }

    func testEveryTextHasAContrastOfAtLeastFourAndAHalfToOne() {
        let cards = (-1...100).map { HomeColor.card(light: $0 < 0 ? nil : $0) }
        for (text, behind) in cards + [(.ink, .ground), (.soft, .ground)] {
            for (text, behind) in [(text.day, behind.day), (text.night, behind.night)] {
                let light = [brightness(text), brightness(behind)].sorted()
                XCTAssertGreaterThanOrEqual((light[1] + 0.05) / (light[0] + 0.05), 4.5, "\(text) on \(behind)")
            }
        }
    }

    /// How bright a color is for the eye, from 0 to 1, as WCAG counts it. It has another rule for parts below 11.
    private func brightness(_ color: [Double]) -> Double {
        zip([0.2126, 0.7152, 0.0722], color).reduce(0) { $0 + $1.0 * pow(($1.1 / 255 + 0.055) / 1.055, 2.4) }
    }
}
