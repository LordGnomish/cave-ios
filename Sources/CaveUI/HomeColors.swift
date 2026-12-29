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

    /// The text on a card, and what lies behind it. The brighter the light, the warmer the card. Without a light nobody
    /// knows how it is. Then the ink is softer, and one sees the ground.
    static func card(light: Int?) -> (text: HomeColor, behind: HomeColor) {
        guard let light else { return (soft, ground) }
        let share = light > 0 ? 0.14 + 0.003 * Double(light) : 0
        func warm(_ tile: [Double], _ lamp: [Double]) -> [Double] { zip(tile, lamp).map { $0 + ($1 - $0) * share } }
        return (ink, HomeColor(day: warm(tile.day, lamp.day), night: warm(tile.night, lamp.night)))
    }
}

/// Every word and every light of the screen goes through here.
extension HomeScreen {
    /// The one place that says if something is new. Only in a good home it can be. In any other one every thing is old,
    /// whatever it says. So nobody speaks of it as of now, and it has no light.
    init(counting shown: (state: HomeClient.State, things: [HomeThing]), names: HomeNames?, words: HomeWords) {
        var things = shown.things
        for place in things.indices where shown.state != .good && things[place].standing == .new { things[place].standing = .old }
        self.init((shown.state, things), names: names, words: words)
    }

    /// Nil if nobody knows it for sure.
    func light(of thing: Row) -> Int? { thing.sure ? thing.level : nil }

    /// The light of a tile, as in the panel. One lamp that is sure is enough. In a room without lamps the air has to do.
    func light(of room: Room) -> Int? {
        let lamps = room.things.filter { $0.kind == .lamp }
        let isSure = lamps.isEmpty ? notice == nil && room.air != nil : lamps.contains(where: \.sure)
        return isSure ? room.brightness : nil
    }
}

#if canImport(SwiftUI)
import SwiftUI

extension HomeColor: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color {
        let parts = (environment.colorScheme == .dark ? night : day).map { $0 / 255 }
        return Color(red: parts[0], green: parts[1], blue: parts[2])
    }
}
#endif
