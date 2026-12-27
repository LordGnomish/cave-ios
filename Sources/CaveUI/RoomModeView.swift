import SwiftUI
public struct RoomModeView: View {
    public let model: RoomModeState
    public init(model: RoomModeState) { self.model = model }
    private let columns = [GridItem(.adaptive(minimum: 220), spacing: 12)]
    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(model.label).font(.largeTitle).bold()
                Text(model.mode == .room ? "Room mode" : "Home mode").font(.headline)
                if let banner=RoomModePresentation.banner(model.freshness) {
                    Label(banner,systemImage:model.freshness == .offline ? "wifi.slash" : "exclamationmark.triangle")
                        .padding().frame(maxWidth:.infinity,alignment:.leading)
                        .background(Color.orange.opacity(0.13),in:RoundedRectangle(cornerRadius:12))
                        .accessibilityLabel("Data freshness").accessibilityValue(banner)
                        .accessibilityIdentifier("room-data-freshness")
                }
                if model.capabilities.isEmpty { Text("No capabilities reported.") }
                LazyVGrid(columns:columns,spacing:12) {
                    ForEach(model.capabilities) { c in
                        let text=RoomModePresentation.capability(c)
                        VStack(alignment:.leading,spacing:8) {
                            Text(c.label).font(.headline)
                            Text(text.value).font(.title3).fixedSize(horizontal:false,vertical:true)
                            Text(text.status).font(.subheadline)
                        }.padding().frame(maxWidth:.infinity,alignment:.leading)
                         .background(Color.secondary.opacity(0.08),in:RoundedRectangle(cornerRadius:12))
                         .accessibilityElement(children:.ignore)
                         .accessibilityLabel(c.label).accessibilityValue("\(text.status). \(text.value)")
                         .accessibilityIdentifier("room-capability-\(c.id)")
                    }
                }
            }.padding()
        }
    }
}
