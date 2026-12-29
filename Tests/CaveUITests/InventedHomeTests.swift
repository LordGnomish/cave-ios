import Foundation
import XCTest
@testable import CaveUI

final class InventedHomeTests: XCTestCase {
    private let file = URL(fileURLWithPath: "\(#filePath)/../../../contracts/home-words.json").standardized

    /// What this home says in Turkish. It is asked once more than it has answers, because the last one has to stay.
    private func screen(_ answers: String..., as state: HomeClient.State? = nil) throws -> HomeScreen {
        let words = try XCTUnwrap(HomeWords(file: file, languages: ["tr"]))
        var home = InventedHome(answers: answers)
        for _ in answers { home.isAsked() }
        return HomeScreen((state ?? home.shown.state, home.shown.things), names: home.names, words: words)
    }

    func testItSaysTheSameAsTheHomeOfThePanel() throws {
        let screen = try screen("usual")
        XCTAssertEqual([screen.headline, screen.underline], ["7 lamba açık, 1 lambadan haber yok", "Salon, Mutfak ve 1 oda daha"])
        XCTAssertEqual(screen.rooms.map { room in
            ([room.name, room.air ?? "-"] + room.things.map { "\($0.name): \($0.sentence)" }).joined(separator: ", ")
        }, [
            "Salon, 21,5°, %44 nem, CO2 612, Tavan: %72, Köşe: %38, Kitaplık: Kapalı, Pencere: %18",
            "Mutfak, 20,8°, %48 nem, Tavan: Kapalı, Tezgâh: %85",
            "Yatak odası, 18,4°, %46 nem, Tavan: Kapalı, Sol başucu: Kapalı, Sağ başucu: Cevap vermiyor. 12 dakika önce kapalıydı.",
            "Çalışma odası, 20,1°, %41 nem, Tavan: %100, Masa: %60", "Banyo, 22,6°, %57 nem, Tavan: Kapalı, Ayna: Kapalı",
            "Koridor, -, Tavan: Kapalı", "Henüz adı olmayanlar, -, Lamba: %30, Bir şey: Yeni bir şey, burada henüz bilinmiyor."
        ])
        let sentences = [["tr-DE"], ["fr-FR", "tr-DE"], ["fr", "en", "tr"], ["trv-TW"], []].map(InventedHome.sentence)
        XCTAssertEqual(sentences.map { $0.prefix(4) }, ["Bu u", "Bu u", "This", "This", "This"], "as the words are chosen")
    }

    func testItGivesItsAnswersOneAfterTheOther() throws {
        let ends = try ["lost", "signed_out", "not_allowed", "smaller", "empty"].map { try screen("usual", $0) }
        XCTAssertEqual(ends.map { "\($0.notice?.title ?? ""), \($0.rooms.count)" },
                       ["Eve ulaşılamıyor, 7", "Oturumun kapandı, 0", "Burayı görme iznin yok, 0", ", 6", ", 0"])
    }

    func testOnlyWhatIsSureHasLight() throws {
        let (usual, many) = (try screen("usual"), try screen("many"))
        XCTAssertEqual(usual.rooms.map(usual.light(of:)), [72, 85, 0, 100, 0, 0, 30])
        XCTAssertEqual(usual.rooms.map(usual.bars), [[72, 38, 0, 18], [0, 85], [0, 0, nil], [100, 60], [0, 0], [0], [30]])
        XCTAssertEqual(many.rooms.map(many.light(of:)), [0] + Array(repeating: nil, count: 63), "air, a silent lamp, nothing")
    }

    func testLampWhoseLightIsNotKnownIsDrawnAsOnAndNotAsDark() throws {
        let screen = try screen("long")
        XCTAssertEqual(screen.light(of: screen.rooms[0].things[0]), 100)
        XCTAssertEqual([screen.rooms[0].name, screen.rooms[0].things[0].name].map(\.count), [60, 60])
    }

    func testLostHomeWhoseThingsSayThatTheyAreNewHasNoWordOfNowNoLitTileNoBarAndNoLineOfLitRooms() throws {
        let (screen, many) = (try screen("usual", as: .lost), try screen("many", as: .lost))
        let salon = screen.rooms[0]
        XCTAssertEqual([screen.headline, screen.underline, salon.sentence, salon.air] + salon.things.map(\.sentence), [
            "7 lamba açıktı, 1 lambadan haber yok", "", "3 lamba açıktı", "Az önce 21,5°, %44 nem, CO2 612 ölçüldü.",
            "Az önce açıktı.", "Az önce açıktı.", "Az önce kapalıydı.", "Az önce açıktı."
        ])
        XCTAssertEqual((screen.rooms + many.rooms).compactMap(screen.light), [], "a lit tile")
        XCTAssertEqual(screen.rooms.flatMap(\.things).compactMap(screen.light), [], "a bar")
    }

    func testFileOfWordsThatIsNotThereOrCutOffGivesNoWords() throws {
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        XCTAssertNil(HomeWords(file: copy, languages: ["tr"]), "The file is not there.")
        try Data(contentsOf: file).dropLast(3).write(to: copy)
        XCTAssertNil(HomeWords(file: copy, languages: ["tr"]), "The file is cut off.")
    }

    func testColorsAreTheOnesInThePicturesOfThePanel() {
        let cards = [nil, 0, 18, 38, 72].map(HomeColor.card)
        let colors = [cards[0].text, cards[1].text, .lamp, .bar] + cards.map(\.behind)
        let numbers = colors.flatMap { [$0.day, $0.night] }.map { $0.map { String(format: "%02X", Int($0.rounded())) }.joined() }
        XCTAssertEqual(numbers.joined(separator: " "), "4C5E54 A3B5AA 16211B EDF3EE F2A93B FFC56B B86F0C FFC56B "
            + "E9EFEB 0D1411 FFFFFF 19231E FCEED9 46422D FCE9CD 534C32 FAE0B9 6B5D39")
    }

    func testEveryTextHasAContrastOfAtLeastFourAndAHalfToOne() {
        let cards = ([nil] + (0...100).map { $0 }).map(HomeColor.card) + [(.ink, .ground), (.soft, .ground)]
        for (text, behind) in cards.flatMap({ [($0.text.day, $0.behind.day), ($0.text.night, $0.behind.night)] }) {
            let light = [brightness(text), brightness(behind)].sorted()
            XCTAssertGreaterThanOrEqual((light[1] + 0.05) / (light[0] + 0.05), 4.5, "\(text) on \(behind)")
        }
    }

    /// How bright a color is for the eye, from 0 to 1, as WCAG counts it. It has another rule for parts below 11.
    private func brightness(_ color: [Double]) -> Double {
        zip([0.2126, 0.7152, 0.0722], color).reduce(0) { $0 + $1.0 * pow(($1.1 / 255 + 0.055) / 1.055, 2.4) }
    }
}
