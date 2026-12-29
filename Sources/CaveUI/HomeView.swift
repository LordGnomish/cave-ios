import SwiftUI

/// The page of a home. It draws what HomeScreen says, as the page of the panel does, and has no word of its own.
struct HomeView: View {
    let screen: HomeScreen
    /// Says that this home is invented. A real one says nothing here.
    let invented: String?

    /// So wide is a tile at least. It grows with the letters.
    @ScaledMetric private var least = 132.0

    var body: some View {
        GeometryReader { space in
            page {
                if let invented { Text(invented).card(light: 0) }
                header
                notice
                tiles(in: space.size.width)
            }
        }
        .font(.subheadline.weight(.semibold))
        .fontDesign(.rounded)
        .foregroundStyle(HomeColor.ink)
    }

    private func page(@ViewBuilder _ parts: () -> some View) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20, content: parts)
                .frame(maxWidth: .infinity, alignment: .leading)
                .scenePadding()
        }
        .background(HomeColor.ground)
    }

    @ViewBuilder private var header: some View {
        if !screen.headline.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(screen.headline).font(.largeTitle.weight(.heavy)).accessibilityAddTraits(.isHeader)
                Text(screen.underline).font(.callout.weight(.semibold)).foregroundStyle(HomeColor.soft)
            }
        }
    }

    @ViewBuilder private var notice: some View {
        if let notice = screen.notice {
            VStack(alignment: .leading, spacing: 2) {
                Text(notice.title).font(.headline.weight(.heavy)).foregroundStyle(HomeColor.ink)
                Text(notice.sentence)
            }
            .card(light: nil)
            .accessibilityElement(children: .combine)
        }
    }

    /// As many tiles beside each other as fit, but at most three. The tiles of one row are equally high.
    private func tiles(in width: CGFloat) -> some View {
        let columns = min(3, max(1, Int(width / (least + 12))))
        return VStack(spacing: 12) {
            ForEach(Array(stride(from: 0, to: screen.rooms.count, by: columns)), id: \.self) { first in
                HStack(spacing: 12) {
                    ForEach(first..<first + columns, id: \.self) { place in
                        if place < screen.rooms.count {
                            RoomTile(room: screen.rooms[place], isLost: screen.notice != nil)
                        } else {
                            Color.clear
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct RoomTile: View {
    let room: HomeScreen.Room
    let isLost: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(room.name).font(.headline.weight(.heavy))
            Text(room.sentence)
            if let air = room.air { Text(air) }
            Spacer(minLength: 12)
            Bars(lamps: room.lamps)
        }
        .frame(minHeight: 126)
        .card(light: room.light(isLost: isLost))
        .accessibilityElement(children: .combine)
    }
}

/// A small bar for each lamp, as high as it is bright. What is off is a dot, and what is not sure is a dotted ring.
private struct Bars: View {
    let lamps: [HomeScreen.Row]
    @ScaledMetric private var width = 9.0

    var body: some View {
        let column = GridItem(.adaptive(minimum: width, maximum: width), spacing: 5, alignment: .bottom)
        LazyVGrid(columns: [column], alignment: .leading, spacing: 5) {
            ForEach(lamps, id: \.id) { lamp in
                bar(lamp.light).frame(width: width, height: width * (1 + Double(lamp.light ?? 0) / 36))
            }
        }
    }

    @ViewBuilder private func bar(_ light: Int?) -> some View {
        switch light {
        case nil: Capsule().strokeBorder(HomeColor.soft, style: StrokeStyle(lineWidth: 1.5, dash: [1.5, 1.5]))
        case 0?: Capsule().fill(HomeColor.ink.opacity(0.35))
        default: Capsule().fill(HomeColor.bar)
        }
    }
}

private extension View {
    /// A card as in the panel. What is not sure has a dashed frame. Nobody has to know a color to see that.
    func card(light: Int?) -> some View {
        let shape = RoundedRectangle(cornerRadius: 24)
        let colors = HomeColor.card(light: light)
        return padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .foregroundStyle(colors.text)
            .background(colors.behind, in: shape)
            .overlay {
                if light == nil { shape.strokeBorder(HomeColor.soft, style: StrokeStyle(lineWidth: 2, dash: [6, 4])) }
            }
    }
}
