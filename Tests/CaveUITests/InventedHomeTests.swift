import Foundation
import XCTest
@testable import CaveUI

final class InventedHomeTests: XCTestCase {
    func testItSaysTheSameAsTheHomeOfThePanel() throws {
        let screen = try screen(["usual"])
        XCTAssertEqual([screen.headline, screen.underline], ["7 lamba açık, 1 lambadan haber yok", "Salon, Mutfak ve 1 oda daha"])
        XCTAssertNil(screen.notice)
        XCTAssertEqual(screen.rooms.map(line), [
            "Salon, 3 lamba açık, 21,5°, %44 nem, CO2 612: Tavan %72, Köşe %38, Kitaplık Kapalı, Pencere %18",
            "Mutfak, 1 lamba açık, 20,8°, %48 nem: Tavan Kapalı, Tezgâh %85",
            "Yatak odası, 2 lamba kapalı, 1 lambadan haber yok, 18,4°, %46 nem: "
                + "Tavan Kapalı, Sol başucu Kapalı, Sağ başucu Cevap vermiyor. 12 dakika önce kapalıydı.",
            "Çalışma odası, 2 lamba açık, 20,1°, %41 nem: Tavan %100, Masa %60",
            "Banyo, Hepsi kapalı, 22,6°, %57 nem: Tavan Kapalı, Ayna Kapalı",
            "Koridor, Hepsi kapalı: Tavan Kapalı",
            "Henüz adı olmayanlar, 1 lamba açık: Lamba %30, Bir şey Yeni bir şey, burada henüz bilinmiyor."
        ])
    }

    func testEveryTextHasAContrastOfAtLeastFourAndAHalfToOne() {
        let cards = [nil] + (0...100).map { $0 }
        for (text, behind) in cards.map(HomeColor.card) + [(.ink, .ground), (.soft, .ground)] {
            for (text, behind) in [(text.day, behind.day), (text.night, behind.night)] {
                let light = [text, behind].map(brightness).sorted()
                XCTAssertGreaterThanOrEqual((light[1] + 0.05) / (light[0] + 0.05), 4.5, "\(text) on \(behind)")
            }
        }
    }

    /// How bright a color is for the eye, from 0 to 1, as the rules of WCAG count it.
    private func brightness(_ color: [Double]) -> Double {
        let parts = color.map { part -> Double in
            let share = part / 255
            return share <= 0.04045 ? share / 12.92 : pow((share + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
    }

    /// What this home says in Turkish, after it has given all these answers.
    private func screen(_ answers: [String]) throws -> HomeScreen {
        let file = URL(fileURLWithPath: "\(#filePath)/../../../contracts/home-words.json").standardized
        let words = try XCTUnwrap(HomeWords([UInt8](Data(contentsOf: file)), languages: ["tr"]))
        var home = InventedHome(answers: answers)
        answers.dropFirst().forEach { _ in home.isAsked() }
        return home.screen(in: words)
    }

    private func line(_ room: HomeScreen.Room) -> String {
        let said = [room.name, room.sentence, room.air].compactMap { $0 }.joined(separator: ", ")
        return said + ": " + room.things.map { "\($0.name) \($0.sentence)" }.joined(separator: ", ")
    }
}
