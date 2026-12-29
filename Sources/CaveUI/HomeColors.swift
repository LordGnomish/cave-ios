/// A color of the screen of a home, by day and by night. All of them stand here, and they are the ones of the panel.
struct HomeColor: Sendable {
    /// Red, green and blue, each from 0 to 255.
    let day, night: [Double]

    static let ground = HomeColor(day: [0xE9, 0xEF, 0xEB], night: [0x0D, 0x14, 0x11])
    static let tile = HomeColor(day: [0xFF, 0xFF, 0xFF], night: [0x19, 0x23, 0x1E])
    static let ink = HomeColor(day: [0x16, 0x21, 0x1B], night: [0xED, 0xF3, 0xEE])
    static let soft = HomeColor(day: [0x4C, 0x5E, 0x54], night: [0xA3, 0xB5, 0xAA])
    static let lamp = HomeColor(day: [0xF2, 0xA9, 0x3B], night: [0xFF, 0xC5, 0x6B])
    /// The small bars lie on a warm tile. By day they are darker, so that one can see them there.
    static let bar = HomeColor(day: [0xB8, 0x6F, 0x0C], night: [0xFF, 0xC5, 0x6B])

    /// The text on a card, and what lies behind it. The light is nil if nobody knows it. Then one sees the ground.
    static func card(light: Int?) -> (text: HomeColor, behind: HomeColor) {
        guard let light else { return (soft, ground) }
        let share = light > 0 ? 0.14 + 0.003 * Double(light) : 0
        func warm(_ tile: [Double], _ lamp: [Double]) -> [Double] { zip(tile, lamp).map { $0 + ($1 - $0) * share } }
        return (ink, HomeColor(day: warm(tile.day, lamp.day), night: warm(tile.night, lamp.night)))
    }
}

/// Whoever draws a light asks here, and never looks into a lamp by himself. Nil is a light that nobody knows for sure.
extension HomeScreen {
    func light(of thing: Row) -> Int? { thing.sure ? thing.level : nil }

    /// The light of a tile, as in the panel. One lamp that is sure is enough. In a room without lamps the air has to do.
    func light(of room: Room) -> Int? {
        let lamps = room.things.filter { $0.kind == .lamp }
        let isSure = lamps.isEmpty ? notice == nil && room.air != nil : lamps.contains(where: \.sure)
        return isSure ? room.brightness : nil
    }
}
