#if canImport(SwiftUI)
import SwiftUI
import UniformTypeIdentifiers

public struct TwinView: View {
    private let example:TwinModel
    @State private var model:TwinModel
    @State private var floor:String
    @State private var isometric=false
    @State private var chosen:TwinRoom?
    @State private var importing=false
    @State private var privateModel=false
    @State private var error:String?
    public init(example:TwinModel) {
        self.example=example
        _model=State(initialValue:example)
        _floor=State(initialValue:example.levels[0].id)
    }
    public var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                Text(privateModel ? "Local model · held in memory only" : "Synthetic demonstration · no real residence").font(.footnote)
                Text("Read-only geometry. No live states or device commands.").font(.footnote)
                HStack {Button("Open local model"){importing=true};Button("Reset to demo"){model=example;floor=example.levels[0].id;chosen=nil;privateModel=false;isometric=false;error=nil}}
                if let error {Text(error).foregroundStyle(.red).accessibilityIdentifier("twin-error")}
                Picker("Floor",selection:$floor){ForEach(model.levels){l in Text(l.label).tag(l.id)}}.onChange(of:floor){_,_ in chosen=nil}
                Button(isometric ? "Show 2D plan" : "Whole home · 3D schematic"){isometric.toggle();chosen=nil}
                ForEach(isometric ? model.levels : model.levels.filter{$0.id==floor}) { level in
                    VStack(alignment:.leading) {
                        Text(level.label).font(.headline)
                        GeometryReader { geo in
                            let project=TwinProjection(level:level,width:geo.size.width,height:geo.size.height,isometric:isometric)
                            ZStack {
                                shape(level.footprint,project).fill(Color.gray.opacity(0.2))
                                ForEach(level.rooms) {room in
                                    shape(room.polygon,project).fill(chosen?.id==room.id ? Color.green.opacity(0.38) : Color.green.opacity(0.15))
                                    shape(room.polygon,project).stroke(Color.secondary,lineWidth:1)
                                }
                                ForEach(level.walls.indices,id:\.self) { i in shape(level.walls[i],project,close:false).stroke(.secondary,lineWidth:2) }
                                ForEach(level.unconfirmedEdits.indices,id:\.self) { i in shape(level.unconfirmedEdits[i],project,close:false).stroke(.red,style:StrokeStyle(lineWidth:2,dash:[4,3])) }
                                if !isometric {
                                    ForEach(level.rooms){room in
                                        let p=project.point(TwinPoint(x:room.polygon.map(\.x).reduce(0,+)/Double(room.polygon.count),y:room.polygon.map(\.y).reduce(0,+)/Double(room.polygon.count)))
                                        Button {chosen=room} label: {Text(room.label).font(.caption2).padding(5).background(.thinMaterial,in:RoundedRectangle(cornerRadius:6))}
                                            .buttonStyle(.plain).position(x:p.x,y:p.y).accessibilityIdentifier("twin-room-"+room.id)
                                    }
                                }
                            }
                        }.frame(height:isometric ? 190:270)
                        if isometric {ForEach(level.rooms){room in Button(room.label){chosen=room}.accessibilityIdentifier("twin-room-"+room.id)}}
                        Text("Approximate dimensions · red marks unconfirmed.").font(.caption).foregroundStyle(.secondary)
                    }.padding().background(Color.secondary.opacity(0.06),in:RoundedRectangle(cornerRadius:12))
                }
                VStack(alignment:.leading,spacing:8) {
                    Text("Not connected").foregroundStyle(.orange)
                    Text(chosen?.label ?? "Choose a room").font(.headline).accessibilityIdentifier("twin-selected-room")
                    if let chosen {Text("Approximate area: "+String(format:"%.1f",TwinModel.area(chosen.polygon))+" m²");Text("Room ID: "+chosen.id)}
                    Text("Device bindings in file: \(chosen?.deviceBindings.count ?? 0)")
                    Text("Lighting: Unknown · Temperature: Unknown · Energy: Unknown").font(.caption)
                }
            }.padding()
        }.navigationTitle("Digital twin")
         .fileImporter(isPresented:$importing,allowedContentTypes:[.json]) { result in
            switch result {
            case .success(let url):
                let accessed=url.startAccessingSecurityScopedResource()
                defer {if accessed {url.stopAccessingSecurityScopedResource()}}
                if let imported=TwinModel.readLocal(url) {model=imported;floor=imported.levels[0].id;chosen=nil;privateModel=true;isometric=false;error=nil}
                else {error="Model rejected: unsupported or invalid geometry."}
            case .failure: error="Model could not be read."
            }
         }
    }
    private func shape(_ points:[TwinPoint],_ project:TwinProjection,close:Bool=true)->Path {
        Path { path in
            guard let first=points.first else{return}
            let p=project.point(first);path.move(to:CGPoint(x:p.x,y:p.y))
            for q in points.dropFirst(){let v=project.point(q);path.addLine(to:CGPoint(x:v.x,y:v.y))}
            if close {path.closeSubpath()}
        }
    }
}
#endif
