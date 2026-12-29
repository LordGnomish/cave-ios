/// A color of the screen of a home, by day and by night. All of them stand here, and they are the ones of the panel.
struct HomeColor {
    /// Red, green and blue, each from 0 to 255.
    let day, night: [Double]

    static let ground = HomeColor(day: [0xE9, 0xEF, 0xEB], night: [0x0D, 0x14, 0x11])
    static let tile = HomeColor(day: [0xFF, 0xFF, 0xFF], night: [0x19, 0x23, 0x1E])
    static let ink = HomeColor(day: [0x16, 0x21, 0x1B], night: [0xED, 0xF3, 0xEE])
    static let soft = HomeColor(day: [0x4C, 0x5E, 0x54], night: [0xA3, 0xB5, 0xAA])
    static let lamp = HomeColor(day: [0xF2, 0xA9, 0x3B], night: [0xFF, 0xC5, 0x6B])
    /// The small bars lie on a warm tile. By day they are darker, so that one can see them there.
    static let bar = HomeColor(day: [0xB8, 0x6F, 0x0C], night: [0xFF, 0xC5, 0x6B])

    /// The text on a card, and what lies behind it. The brighter the light, the warmer the card. What is off is not warm.
    /// Without a light nobody knows how it is. Then the ink is softer, and the ground is seen through the card.
    static func card(light: Int?) -> (text: HomeColor, behind: HomeColor) {
        guard let light else { return (soft, ground) }
        let share = light > 0 ? 0.14 + 0.003 * Double(light) : 0
        func warm(_ tile: [Double], _ lamp: [Double]) -> [Double] { zip(tile, lamp).map { $0 + ($1 - $0) * share } }
        return (ink, HomeColor(day: warm(tile.day, lamp.day), night: warm(tile.night, lamp.night)))
    }
}

extension HomeScreen.Row {
    /// The light that is drawn. Nil if nobody knows it for sure.
    var light: Int? { sure ? level : nil }
}

extension HomeScreen.Room {
    var lamps: [HomeScreen.Row] { things.filter { $0.kind == .lamp } }

    /// The light of its tile, as in the panel. One lamp that is sure is enough. In a room without lamps the air has to do.
    func light(isLost: Bool) -> Int? {
        let isSure = !isLost && (lamps.isEmpty ? air != nil : lamps.contains(where: \.sure))
        return isSure ? brightness : nil
    }
}

#if canImport(SwiftUI)
import SwiftUI

extension HomeColor: ShapeStyle {
    /// Day and night follow the device.
    func resolve(in environment: EnvironmentValues) -> Color {
        let parts = (environment.colorScheme == .dark ? night : day).map { $0 / 255 }
        return Color(red: parts[0], green: parts[1], blue: parts[2])
    }
}
#endif
