import SwiftUI

/// The page of a home. It draws what HomeScreen says, as the page of the panel does, and has no word of its own.
struct HomeView: View {
    let screen: HomeScreen
    /// Says that this home is invented. A real one says nothing here.
    let invented: String?

    /// The room that is open. The group without a name has no id, and no id begins with a dash.
    @State private var openID: String?
    // These grow with the letters: the least width of a tile, the width of a room beside the tiles, and of a small bar.
    @ScaledMetric private var tileWidth = 132.0
    @ScaledMetric private var roomWidth = 384.0
    @ScaledMetric private var barWidth = 9.0

    private var open: HomeScreen.Room? { screen.rooms.first { ($0.id ?? "-") == openID } }
    private var nameOfTheWayBack: String { screen.headline.isEmpty ? screen.notice?.title ?? "" : screen.headline }

    var body: some View {
        GeometryReader { space in
            // On a wide screen the open room stands beside the tiles. On all others it is a page of its own.
            let isWide = space.size.width >= 896
            let beside = isWide && open != nil ? min(roomWidth, space.size.width / 2) : 0
            HStack(spacing: 0) {
                NavigationStack {
                    page {
                        top(hasHeadline: true)
                        tiles(in: space.size.width - beside)
                    }
                    .navigationTitle(nameOfTheWayBack)
                    .toolbar(.hidden, for: .automatic)
                    .navigationDestination(item: isWide ? .constant(nil) : $openID) { _ in
                        page {
                            top(hasHeadline: false)
                            room(hasArrow: false)
                        }
                    }
                }
                if beside > 0 { page { room(hasArrow: true) }.frame(width: beside) }
            }
        }
        // A room that went away stays closed, also when it comes back one day.
        .onChange(of: open == nil) { if open == nil { openID = nil } }
        .onChange(of: screen.notice?.title) {
            if let notice = screen.notice { AccessibilityNotification.Announcement(notice.title + "\n" + notice.sentence).post() }
        }
    }

    private func page(@ViewBuilder _ parts: () -> some View) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20, content: parts)
                .frame(maxWidth: .infinity, alignment: .leading)
                .scenePadding()
        }
        .font(.subheadline.weight(.semibold))
        .fontDesign(.rounded)
        .background(HomeColor.ground)
        // What is scrolled away does not shine through the clock of the device.
        .overlay(alignment: .top) { Rectangle().fill(HomeColor.ground).ignoresSafeArea(edges: .top).frame(height: 0) }
    }

    @ViewBuilder private func top(hasHeadline: Bool) -> some View {
        if let invented { card(nil, invented, light: 0) {} }
        if hasHeadline, !screen.headline.isEmpty { heading(screen.headline, screen.underline) }
        if let notice = screen.notice { card(notice.title, notice.sentence, light: nil, hasHouse: true) {} }
    }

    private func heading(_ large: String, _ quiet: String, hasArrow: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 0) {
                if hasArrow {
                    Button { openID = nil } label: {
                        Image(systemName: "chevron.backward").font(.title2.weight(.semibold))
                            .frame(minWidth: 44, minHeight: 44, alignment: .leading).contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityLabel(nameOfTheWayBack)
                }
                Text(large).font(.largeTitle.weight(.heavy)).accessibilityAddTraits(.isHeader)
            }
            .foregroundStyle(HomeColor.ink)
            if !quiet.isEmpty { Text(quiet).font(.callout.weight(.semibold)).foregroundStyle(HomeColor.soft) }
        }
    }

    /// As many tiles beside each other as fit, but at most three. The tiles of one row are equally high.
    private func tiles(in width: CGFloat) -> some View {
        let columns = min(3, max(1, Int(width / (tileWidth + 12))))
        return Grid(horizontalSpacing: 12, verticalSpacing: 12) {
            ForEach(Array(stride(from: 0, to: screen.rooms.count, by: columns)), id: \.self) { first in
                GridRow { ForEach(screen.rooms.dropFirst(first).prefix(columns), id: \.id) { tile($0) } }
            }
        }
    }

    private func tile(_ room: HomeScreen.Room) -> some View {
        Button { openID = room.id ?? "-" } label: {
            card(room.name, room.sentence, light: screen.light(of: room)) {
                if let air = room.air { Text(air) }
                Spacer(minLength: 12)
                bars(room.things.filter { $0.kind == .lamp })
            }
            .frame(minHeight: 158)
        }
        .buttonStyle(.plain)
    }

    /// A small bar for each lamp, as high as it is bright. What is off is a dot, and what is not sure is a dotted ring.
    private func bars(_ lamps: [HomeScreen.Row]) -> some View {
        let column = GridItem(.adaptive(minimum: barWidth, maximum: barWidth), spacing: 5, alignment: .bottom)
        return LazyVGrid(columns: [column], alignment: .leading, spacing: 5) {
            ForEach(lamps, id: \.id) { lamp in
                if let light = screen.light(of: lamp) {
                    Capsule().fill(light > 0 ? HomeColor.bar : .ink).opacity(light > 0 ? 1 : 0.35)
                        .frame(width: barWidth, height: barWidth * (1 + Double(light) / 36))
                } else {
                    Capsule().strokeBorder(HomeColor.soft, style: StrokeStyle(lineWidth: 1.5, dash: [1.5, 1.5]))
                        .frame(width: barWidth, height: barWidth)
                }
            }
        }
    }

    /// Its name, its air, and a row for each thing. Beside the tiles it has an arrow that closes it, as in the panel.
    @ViewBuilder private func room(hasArrow: Bool) -> some View {
        if let open {
            heading(open.name, open.air ?? open.sentence, hasArrow: hasArrow)
            VStack(spacing: 12) {
                ForEach(open.things, id: \.id) { thing in
                    let light = screen.light(of: thing)
                    card(thing.name, thing.sentence, light: light) {}.overlay(alignment: .bottom) {
                        GeometryReader { Capsule().fill(HomeColor.lamp).frame(width: $0.size.width * Double(light ?? 0) / 100) }
                            .frame(height: 5).padding(.horizontal, 16).padding(.bottom, 9)
                    }
                }
            }
        }
    }

    /// What is not sure has a dashed frame. Nobody has to know a color to see that.
    private func card(_ name: String?, _ text: String, light: Int?, hasHouse: Bool = false,
                      @ViewBuilder _ more: () -> some View) -> some View {
        let shape = RoundedRectangle(cornerRadius: 24)
        let colors = HomeColor.card(light: light)
        return HStack(spacing: 12) {
            if hasHouse {
                Image(systemName: "house").overlay { Image(systemName: "line.diagonal") }
                    .font(.system(size: 22, weight: .semibold)).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                if let name { Text(name).font(.title3.weight(.heavy)) }
                Text(text)
                more()
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(colors.text)
        .background(colors.behind, in: shape)
        .overlay { if light == nil { shape.strokeBorder(HomeColor.soft, style: StrokeStyle(lineWidth: 2, dash: [6, 4])) } }
        .accessibilityElement(children: .combine)
    }
}
