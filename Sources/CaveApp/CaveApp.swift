import Foundation
import SwiftUI

@main
struct CaveApp: App {
    var body: some Scene { WindowGroup { CaveDashboard() } }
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
        VStack {
                if let twin { NavigationLink("Digital twin") { TwinView(example:twin) }.accessibilityIdentifier("open-digital-twin") }
                NavigationLink("Charging") { ChargingFixtureView(models:charging) }.accessibilityIdentifier("open-charging")
                NavigationLink("Energy plan") { HemsFixtureView(models:hems) }.accessibilityIdentifier("open-hems")
                Text("Read-only synthetic fixture · no live connection")
                    .font(.footnote).foregroundStyle(.secondary)
                if models.count == Self.names.count {
                    VStack(spacing:4) {
                        Text(Self.names[selection]).font(.subheadline.weight(.semibold))
                            .accessibilityIdentifier("fixture-scenario")
                        ForEach(0..<2,id:\.self) { row in
                            HStack(spacing:4) {
                                ForEach(0..<5,id:\.self) { column in
                                    let index = row * 5 + column
                                    Button { selection = index } label: {
                                        Text("\(index + 1)")
                                            .font(.subheadline.weight(.semibold))
                                            .frame(minWidth:44,minHeight:44)
                                            .contentShape(Rectangle())
                                            .background(selection == index ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.08),in:RoundedRectangle(cornerRadius:10))
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Select \(Self.names[index])")
                                    .accessibilityAddTraits(selection == index ? .isSelected : [])
                                    .accessibilityIdentifier("fixture-select-\(index)")
                                }
                            }
                        }
                    }.padding(.horizontal)
                    RoomModeView(model:models[selection])
                } else {
                    Text("Snapshot rejected. No value displayed.").accessibilityIdentifier("fixture-rejected")
                }
            }.navigationTitle("Diagnostics").toolbar(.visible,for:.navigationBar)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Image("CaveMark").resizable().scaledToFit().frame(width:32,height:32)
                            .clipShape(RoundedRectangle(cornerRadius:8))
                            .accessibilityLabel("Cave logo").accessibilityIdentifier("cave-logo")
                    }
                }
    }
}


private enum CaveStyle {
    static let canvas=Color(red:0.965,green:0.965,blue:0.953)
    static let surface=Color.white
    static let forest=Color(red:0.247,green:0.431,blue:0.345)
    static let deep=Color(red:0.118,green:0.239,blue:0.192)
    static let amber=Color(red:0.788,green:0.478,blue:0.169)
    static let ink=Color(red:0.125,green:0.153,blue:0.125)
    static let muted=Color(red:0.35,green:0.39,blue:0.36)
    static let border=Color(red:0.89,green:0.91,blue:0.88)
}
private struct CaveRoom:Identifiable {
    let id:String
    let name:String
    let subtitle:String
    let symbol:String
    let details:[String]
    static let all=[
        Self(id:"living",name:"Living room",subtitle:"Lighting · comfort",symbol:"sofa.fill",details:["Lighting","Temperature","Air quality"]),
        Self(id:"kitchen",name:"Kitchen",subtitle:"Lighting · appliances",symbol:"fork.knife",details:["Lighting","Appliances","Water"]),
        Self(id:"bedroom",name:"Bedroom",subtitle:"Sleep · climate",symbol:"bed.double.fill",details:["Lighting","Temperature","Ventilation"]),
        Self(id:"garage",name:"Garage",subtitle:"EV · energy",symbol:"car.fill",details:["Charger","Vehicle","Lighting"])
    ]
}
private struct CaveDashboard:View {
    @State private var section=0
    var body:some View {
        TabView(selection:$section){
            NavigationStack{CaveHomeScreen(selection:$section)}
                .tabItem{Label("Home",systemImage:"house.fill")}.tag(0)
            NavigationStack{CaveRoomsScreen()}
                .tabItem{Label("Rooms",systemImage:"square.grid.2x2.fill")}.tag(1)
            NavigationStack{CaveEnergyScreen()}
                .tabItem{Label("Energy",systemImage:"bolt.fill")}.tag(2)
            NavigationStack{CaveSettingsScreen()}
                .tabItem{Label("Settings",systemImage:"gearshape.fill")}.tag(3)
        }.tint(CaveStyle.forest).preferredColorScheme(.light)
    }
}
private struct CaveHeader:View {
    let title:String
    let subtitle:String
    var brand:Bool=false
    var body:some View {
        HStack(alignment:.center,spacing:12) {
            if brand {
                Image("CaveMark").resizable().scaledToFit().frame(width:48,height:48)
                    .clipShape(RoundedRectangle(cornerRadius:14))
                    .accessibilityLabel("Cave logo").accessibilityIdentifier("cave-logo")
            }
            VStack(alignment:.leading,spacing:3){
                Text(title).font(.system(.largeTitle,design:.rounded).weight(.bold)).foregroundStyle(CaveStyle.ink)
                Text(subtitle).font(.subheadline).foregroundStyle(CaveStyle.muted)
            }
            Spacer(minLength:0)
        }.accessibilityElement(children:.contain)
    }
}
private struct CaveStatusPill:View {
    let text:String
    var body:some View {
        HStack(spacing:6){Circle().fill(CaveStyle.amber).frame(width:7,height:7);Text(text).font(.caption.weight(.semibold))}
            .foregroundStyle(CaveStyle.ink).padding(.horizontal,11).padding(.vertical,7)
            .background(CaveStyle.amber.opacity(0.13),in:Capsule())
    }
}
private struct CaveMetric:View {
    let icon:String
    let label:String
    let value:String
    var body:some View {
        VStack(alignment:.leading,spacing:7){
            Image(systemName:icon).font(.system(size:19,weight:.medium)).foregroundStyle(Color.white.opacity(0.78))
            Text(label).font(.caption).foregroundStyle(Color.white.opacity(0.77))
            Text(value).font(.title3.weight(.semibold)).foregroundStyle(.white)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}
private struct CaveEnergyHero:View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var body:some View {
        VStack(alignment:.leading,spacing:17){
            HStack(alignment:.top){
                VStack(alignment:.leading,spacing:5){
                    Text("Energy at a glance").font(.headline.weight(.semibold)).foregroundStyle(Color.white.opacity(0.78))
                    Text("Home energy").font(.system(.title,design:.rounded).weight(.bold)).foregroundStyle(.white)
                }
                Spacer()
                Image(systemName:"bolt.circle").font(.system(size:36,weight:.light)).foregroundStyle(CaveStyle.amber)
            }
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment:.leading,spacing:16){
                    CaveMetric(icon:"sun.max.fill",label:"Solar",value:"—")
                    CaveMetric(icon:"battery.75percent",label:"Battery",value:"—")
                    CaveMetric(icon:"ev.charger.fill",label:"Charging",value:"—")
                }
            } else {
                HStack(alignment:.top,spacing:8){
                    CaveMetric(icon:"sun.max.fill",label:"Solar",value:"—")
                    CaveMetric(icon:"battery.75percent",label:"Battery",value:"—")
                    CaveMetric(icon:"ev.charger.fill",label:"Charging",value:"—")
                }
            }
            Rectangle().fill(Color.white.opacity(0.17)).frame(height:1)
            HStack(spacing:7){
                Image(systemName:"link").font(.caption)
                Text("Live energy connection pending").font(.caption.weight(.medium))
            }.foregroundStyle(Color.white.opacity(0.8))
        }.padding(20).background(
            LinearGradient(colors:[CaveStyle.deep,CaveStyle.forest],startPoint:.topLeading,endPoint:.bottomTrailing),
            in:RoundedRectangle(cornerRadius:24))
        .accessibilityElement(children:.contain).accessibilityIdentifier("energy-hero")
    }
}
private struct CaveHomeScreen:View {
    @Binding var selection:Int
    private let columns=[GridItem(.adaptive(minimum:145),spacing:12)]
    var body:some View {
        ScrollView{
            VStack(alignment:.leading,spacing:21){
                CaveHeader(title:"Cave",subtitle:"Your home, in your hands",brand:true)
                HStack{CaveStatusPill(text:"Local setup pending");Spacer();Text("Local first").font(.caption.weight(.medium)).foregroundStyle(CaveStyle.muted)}
                CaveEnergyHero()
                HStack{Text("Your rooms").font(.title2.weight(.semibold));Spacer()
                    Button("All rooms"){selection=1}.font(.subheadline.weight(.semibold)).foregroundStyle(CaveStyle.forest)
                }
                LazyVGrid(columns:columns,spacing:12){
                    ForEach(CaveRoom.all){room in NavigationLink{CaveRoomScreen(room:room)}label:{CaveRoomCard(room:room)}.buttonStyle(.plain)}
                }
                VStack(alignment:.leading,spacing:6){
                    Label("Local control",systemImage:"lock.shield").font(.headline).foregroundStyle(CaveStyle.forest)
                    Text("Connect your home to enable device controls. No cloud connection is required.").font(.subheadline).foregroundStyle(CaveStyle.muted)
                }.padding(17).frame(maxWidth:.infinity,alignment:.leading)
                 .background(CaveStyle.surface,in:RoundedRectangle(cornerRadius:16))
            }.padding(.horizontal,20).padding(.top,16).padding(.bottom,36)
        }.safeAreaPadding(.bottom,16).background(CaveStyle.canvas).foregroundStyle(CaveStyle.ink).toolbar(.hidden,for:.navigationBar)
        .accessibilityIdentifier("cave-home")
    }
}
private struct CaveRoomCard:View {
    let room:CaveRoom
    var body:some View{
        VStack(alignment:.leading,spacing:12){
            HStack{
                Image(systemName:room.symbol).font(.system(size:21,weight:.medium)).foregroundStyle(CaveStyle.forest)
                    .frame(width:44,height:44).background(CaveStyle.forest.opacity(0.10),in:RoundedRectangle(cornerRadius:13))
                Spacer()
                Image(systemName:"chevron.right").font(.caption.weight(.semibold)).foregroundStyle(CaveStyle.muted)
            }
            Text(room.name).font(.headline.weight(.semibold)).foregroundStyle(CaveStyle.ink).lineLimit(2)
            Text(room.subtitle).font(.caption).foregroundStyle(CaveStyle.muted).lineLimit(2)
            Text("Setup pending").font(.caption2.weight(.medium)).foregroundStyle(CaveStyle.muted)
        }.padding(14).frame(maxWidth:.infinity,alignment:.leading)
         .background(CaveStyle.surface,in:RoundedRectangle(cornerRadius:18))
         .overlay(RoundedRectangle(cornerRadius:18).strokeBorder(CaveStyle.border,lineWidth:1))
        .accessibilityElement(children:.combine).accessibilityIdentifier("room-card-\(room.id)")
    }
}
private struct CaveRoomsScreen:View{
    private let twin: TwinModel? = {
        guard let url=Bundle.main.url(forResource:"twin-v1.synthetic",withExtension:"json") else{return nil}
        return TwinModel.readLocal(url)
    }()
    var body:some View{
        ScrollView{
            VStack(alignment:.leading,spacing:18){
                CaveHeader(title:"Rooms",subtitle:"Comfort and control by room")
                if let twin {
                    NavigationLink { TwinView(example:twin).toolbar(.visible,for:.navigationBar) } label: {
                        HStack(alignment:.center,spacing:14){
                            Image(systemName:"square.stack.3d.up").font(.system(size:26,weight:.medium)).foregroundStyle(.white)
                                .frame(width:58,height:58).background(CaveStyle.forest,in:RoundedRectangle(cornerRadius:16))
                            VStack(alignment:.leading,spacing:5){
                                Text("Floor plan").font(.headline).foregroundStyle(CaveStyle.ink)
                                Text("Open your local model · example included").font(.caption).foregroundStyle(CaveStyle.muted)
                            }
                            Spacer(minLength:0);Image(systemName:"chevron.right").foregroundStyle(CaveStyle.forest)
                        }.padding(17).frame(maxWidth:.infinity,alignment:.leading).background(CaveStyle.surface,in:RoundedRectangle(cornerRadius:18))
                    }.buttonStyle(.plain).accessibilityIdentifier("open-floor-plan")
                }
                Text("Example layout · rooms appear after local setup").font(.footnote).foregroundStyle(CaveStyle.muted)
                ForEach(CaveRoom.all){room in NavigationLink{CaveRoomScreen(room:room)}label:{CaveRoomCard(room:room)}.buttonStyle(.plain)}
            }.padding(20)
        }.background(CaveStyle.canvas).foregroundStyle(CaveStyle.ink).toolbar(.hidden,for:.navigationBar)
    }
}
private struct CaveRoomScreen:View{
    let room:CaveRoom
    var body:some View{
        ScrollView{
            VStack(alignment:.leading,spacing:20){
                Image(systemName:room.symbol).font(.system(size:43,weight:.medium)).foregroundStyle(CaveStyle.forest)
                CaveHeader(title:room.name,subtitle:room.subtitle)
                CaveStatusPill(text:"Example room · not connected")
                ForEach(room.details,id:\.self){name in HStack{Text(name).font(.headline);Spacer();Text("Unavailable").font(.subheadline).foregroundStyle(CaveStyle.muted)}
                  .padding(17).background(CaveStyle.surface,in:RoundedRectangle(cornerRadius:16))}
                Text("Live controls will be available after device connection.").font(.footnote).foregroundStyle(CaveStyle.muted)
            }.padding(20)
        }.background(CaveStyle.canvas).foregroundStyle(CaveStyle.ink).navigationTitle(room.name).navigationBarTitleDisplayMode(.inline).toolbar(.visible,for:.navigationBar)
    }
}
private struct CaveEnergyScreen:View{
    var body:some View{
        ScrollView{
            VStack(alignment:.leading,spacing:18){
                CaveHeader(title:"Energy",subtitle:"Solar, storage and mobility")
                CaveEnergyHero()
                ForEach(["Solar production","Home battery","Vehicle charging","Energy plan"],id:\.self){title in
                    HStack{VStack(alignment:.leading,spacing:5){Text(title).font(.headline);Text("No live reading").font(.caption).foregroundStyle(CaveStyle.muted)}
                        Spacer();Text("—").font(.title3.weight(.semibold)).foregroundStyle(CaveStyle.forest)}
                    .padding(18).background(CaveStyle.surface,in:RoundedRectangle(cornerRadius:16))
                }
            }.padding(20)
        }.background(CaveStyle.canvas).foregroundStyle(CaveStyle.ink).toolbar(.hidden,for:.navigationBar)
    }
}
private struct CaveSettingsScreen:View{
    var body:some View{
        ScrollView{
            VStack(alignment:.leading,spacing:18){
                CaveHeader(title:"Settings",subtitle:"Manage your home connection")
                VStack(alignment:.leading,spacing:10){
                    Label("Local controller",systemImage:"network").font(.headline)
                    CaveStatusPill(text:"Read-only pilot · setup pending")
                    Button("Connect to home") {}.buttonStyle(.borderedProminent).disabled(true).accessibilityIdentifier("local-connect-pending")
                    Text("Local network access will be requested when you connect to your verified home controller. No live connection or commands are enabled yet.").font(.subheadline).foregroundStyle(CaveStyle.muted)
                }.padding(18).frame(maxWidth:.infinity,alignment:.leading)
                .background(CaveStyle.surface,in:RoundedRectangle(cornerRadius:16))
                NavigationLink{FixtureBrowser()}label:{
                    HStack{Image(systemName:"wrench.and.screwdriver").foregroundStyle(CaveStyle.forest)
                        VStack(alignment:.leading){Text("Diagnostics").font(.headline);Text("Synthetic developer fixtures").font(.caption).foregroundStyle(CaveStyle.muted)}
                        Spacer();Image(systemName:"chevron.right").font(.caption).foregroundStyle(CaveStyle.muted)}
                    .padding(18).background(CaveStyle.surface,in:RoundedRectangle(cornerRadius:16))
                }.buttonStyle(.plain).accessibilityIdentifier("open-diagnostics")
                Text("Cave · development pilot").font(.caption).foregroundStyle(CaveStyle.muted)
            }.padding(20)
        }.background(CaveStyle.canvas).foregroundStyle(CaveStyle.ink).toolbar(.hidden,for:.navigationBar)
    }
}


