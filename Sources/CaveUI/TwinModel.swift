import Foundation
import CoreFoundation

public struct TwinPoint: Equatable, Sendable {
    public let x: Double
    public let y: Double
}

public struct TwinRoom: Identifiable, Equatable, Sendable {
    public let id: String
    public let label: String
    public let polygon: [TwinPoint]
    public let kind: String
    public let deviceBindings: [String]
}

public struct TwinLevel: Identifiable, Equatable, Sendable {
    public let id: String
    public let label: String
    public let footprint: [TwinPoint]
    public let heightEstimateM: Double
    public let rooms: [TwinRoom]
    public let walls: [[TwinPoint]]
    public let unconfirmedEdits: [[TwinPoint]]
}

public struct TwinModel: Equatable, Sendable {
    public let source: String
    public let levels: [TwinLevel]
    public static let maxBytes=256*1024

    private typealias Obj=[String:Any]
    private static func exact(_ x:Obj,_ keys:[String])->Bool { Set(x.keys)==Set(keys) }
    private static func string(_ v:Any?,_ max:Int)->String? {
        guard let s=v as? String,!s.isEmpty,s.utf16.count<=max,
              !s.unicodeScalars.contains(where:{$0.value<=31 || $0.value==127}) else{return nil}
        return s
    }
    private static func id(_ v:Any?)->String? {
        guard let s=string(v,100),s.range(of:"^[a-z0-9][a-z0-9.-]*$",options:.regularExpression) != nil else{return nil}
        return s
    }
    private static func number(_ v:Any?,_ min:Double,_ max:Double)->Double? {
        guard let n=v as? NSNumber,CFGetTypeID(n) != CFBooleanGetTypeID() else{return nil}
        let x=n.doubleValue
        return x.isFinite && x>=min && x<=max ? x : nil
    }
    private static func points(_ v:Any?,_ min:Int,_ max:Int)->[TwinPoint]? {
        guard let rows=v as? [[Any]],rows.count>=min,rows.count<=max else{return nil}
        var out:[TwinPoint]=[]
        for p in rows {
            guard p.count==2,let x=number(p[0],-500,500),let y=number(p[1],-500,500) else{return nil}
            out.append(TwinPoint(x:x,y:y))
        }
        return out
    }
    public static func area(_ p:[TwinPoint])->Double {
        guard p.count>=3 else{return 0}
        var a=0.0
        for i in p.indices {let q=p[(i+1)%p.count];a += p[i].x*q.y-q.x*p[i].y}
        return abs(a)/2
    }
    private static func polygon(_ v:Any?)->[TwinPoint]? {
        guard let p=points(v,3,200),area(p)>0.001 else{return nil}
        return p
    }
    private static func lines(_ v:Any?)->[[TwinPoint]]? {
        guard let rows=v as? [Any],rows.count<=500 else{return nil}
        var out:[[TwinPoint]]=[]
        for row in rows {guard let p=points(row,2,200) else{return nil};out.append(p)}
        return out
    }
    public static func parse(_ data:Data)->TwinModel? {
        guard data.count<=maxBytes,let root=(try? JSONSerialization.jsonObject(with:data)) as? Obj,
              exact(root,["schemaVersion","units","geometryConfidence","source","levels"]),
              number(root["schemaVersion"],1,1)==1,
              root["units"] as? String=="m",root["geometryConfidence"] as? String=="approximate",
              let source=string(root["source"],500),let floors=root["levels"] as? [Obj],(1...16).contains(floors.count) else{return nil}
        var seenFloors=Set<String>(),seenRooms=Set<String>(),levels:[TwinLevel]=[]
        for f in floors {
            guard exact(f,["id","label","footprint","heightEstimateM","rooms","walls","unconfirmedEdits"]),
                  let fid=id(f["id"]),seenFloors.insert(fid).inserted,let label=string(f["label"],160),
                  let footprint=polygon(f["footprint"]),let height=number(f["heightEstimateM"],0.2,15),
                  let walls=lines(f["walls"]),let edits=lines(f["unconfirmedEdits"]),
                  let entries=f["rooms"] as? [Obj],entries.count<=200 else{return nil}
            var rooms:[TwinRoom]=[]
            for r in entries {
                guard exact(r,["id","label","polygon","kind","deviceBindings"]),
                      let rid=id(r["id"]),rid.hasPrefix(fid+"."),seenRooms.insert(rid).inserted,seenRooms.count<=1000,
                      let name=string(r["label"],160),let poly=polygon(r["polygon"]),
                      let kind=r["kind"] as? String,kind=="room" || kind=="outdoor",
                      let binds=r["deviceBindings"] as? [Any],binds.count<=200 else{return nil}
                let ids=binds.compactMap{id($0)}
                guard ids.count==binds.count,Set(ids).count==ids.count else{return nil}
                rooms.append(TwinRoom(id:rid,label:name,polygon:poly,kind:kind,deviceBindings:ids))
            }
            levels.append(TwinLevel(id:fid,label:label,footprint:footprint,heightEstimateM:height,rooms:rooms,walls:walls,unconfirmedEdits:edits))
        }
        return TwinModel(source:source,levels:levels)
    }

    /// Read at most cap + 1 bytes, never load a whole large document into memory.
    public static func readLocal(_ url:URL)->TwinModel? {
        guard url.isFileURL,let handle=try? FileHandle(forReadingFrom:url) else{return nil}
        defer {try? handle.close()}
        var data=Data()
        do {
            while data.count<=maxBytes {
                let cap=min(32*1024,maxBytes+1-data.count)
                guard cap>0 else{return nil}
                guard let chunk=try handle.read(upToCount:cap),!chunk.isEmpty else {return parse(data)}
                data.append(chunk)
            }
        } catch {return nil}
        return nil
    }
}

public struct TwinProjection: Sendable {
    private let iso:Bool
    private let minX:Double
    private let maxY:Double
    private let originX:Double
    private let originY:Double
    private let scale:Double
    private static func transform(_ p:TwinPoint,_ iso:Bool)->TwinPoint {
        iso ? TwinPoint(x:p.x-p.y,y:(p.x+p.y)*0.45) : p
    }
    public init(level:TwinLevel,width:Double,height:Double,isometric:Bool=false) {
        iso=isometric
        let all=(level.footprint + level.rooms.flatMap(\.polygon) + level.walls.flatMap{$0} + level.unconfirmedEdits.flatMap{$0}).map{Self.transform($0,isometric)}
        let loX=all.map(\.x).min() ?? 0,hiX=all.map(\.x).max() ?? 1,loY=all.map(\.y).min() ?? 0,hiY=all.map(\.y).max() ?? 1
        let w=max(width-24,1),h=max(height-24,1)
        let s=min(w/max(hiX-loX,0.01),h/max(hiY-loY,0.01))
        minX=loX;maxY=hiY;scale=s;originX=(width-(hiX-loX)*s)/2;originY=(height-(hiY-loY)*s)/2
    }
    public func point(_ p:TwinPoint)->TwinPoint {
        let q=Self.transform(p,iso)
        return TwinPoint(x:originX+(q.x-minX)*scale,y:originY+(maxY-q.y)*scale)
    }
}
