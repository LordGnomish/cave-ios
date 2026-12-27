import Foundation
import SwiftUI

@main
struct CaveApp: App {
    var body: some Scene { WindowGroup { FixtureBrowser() } }
}

private struct FixtureBrowser: View {
    private static let names = ["Measured","Measured zero","Estimated","Missing","Unsupported","Contradictory","Expired","Hue On","Hue Off","Hue unknown"]
    @State private var selection = 0
    private let models: [RoomModeState] = Self.loadModels()
    private let twin: TwinModel? = Self.loadTwin()
    private let charging:[ChargingModel] = Self.loadCharging()
    private let hems:[HemsModel] = Self.loadHems()
    private static func loadHems()->[HemsModel] {
        guard let url=Bundle.main.url(forResource:"native-hems-client-v1",withExtension:"json"),let data=try? Data(contentsOf:url),let raw=try? JSONSerialization.jsonObject(with:data),let result=NativeHemsPresentation.bundle(raw) else{return []}
        return result
    }
    private static func loadCharging()->[ChargingModel] {
        guard let url=Bundle.main.url(forResource:"native-charging-client-v1",withExtension:"json"),let data=try? Data(contentsOf:url),let raw=try? JSONSerialization.jsonObject(with:data),let result=NativeChargingPresentation.bundle(raw) else{return []}
        return result
    }
    private static func loadTwin()->TwinModel? {
        guard let url=Bundle.main.url(forResource:"twin-v1.synthetic",withExtension:"json") else{return nil}
        return TwinModel.readLocal(url)
    }

    private static func loadModels() -> [RoomModeState] {
        do {
            guard let url = Bundle.main.url(forResource: "native-room-client-v1", withExtension: "json"),
                  let f = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? SnapshotCheck.Obj,
                  let now = SnapshotCheck.stamp(f["evaluation_now"]),
                  let cases = f["cases"] as? [SnapshotCheck.Obj], cases.count == names.count else { return [] }
            let context = SnapshotCheck.Context(siteID:"site-1",roomID:"room-1",mode:"room",now:now,offline:false,prior:nil)
            let mapped = cases.compactMap { NativeRoomPresentation.model($0, context:context) }
            guard mapped.count == names.count else { return [] }
            return mapped
        } catch { return [] }
    }
    var body: some View {
        NavigationStack {
            VStack {
                if let twin { NavigationLink("Digital twin") { TwinView(example:twin) }.accessibilityIdentifier("open-digital-twin") }
                NavigationLink("Charging") { ChargingFixtureView(models:charging) }.accessibilityIdentifier("open-charging")
                NavigationLink("Energy plan") { HemsFixtureView(models:hems) }.accessibilityIdentifier("open-hems")
                Text("Read-only synthetic fixture · no live connection")
                    .font(.footnote).foregroundStyle(.secondary)
                if models.count == Self.names.count {
                    Picker("Native fixture scenario", selection:$selection) {
                        ForEach(Self.names.indices,id:\.self) { i in Text(Self.names[i]).tag(i) }
                    }.pickerStyle(.menu).accessibilityIdentifier("fixture-scenario")
                    RoomModeView(model:models[selection])
                } else {
                    Text("Snapshot rejected. No value displayed.").accessibilityIdentifier("fixture-rejected")
                }
            }.navigationTitle("Cave")
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Image("CaveMark").resizable().scaledToFit().frame(width:32,height:32)
                            .clipShape(RoundedRectangle(cornerRadius:8))
                            .accessibilityLabel("Cave logo").accessibilityIdentifier("cave-logo")
                    }
                }
        }
    }
}

