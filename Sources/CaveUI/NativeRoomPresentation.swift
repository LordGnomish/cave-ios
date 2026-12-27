import Foundation
enum NativeRoomPresentation {
    static func model(_ p:SnapshotCheck.Obj,context:SnapshotCheck.Context)->RoomModeState? {
        guard SnapshotCheck.check(p,context).isEmpty,
              let caps=p["capabilities"] as? [SnapshotCheck.Obj],
              let observed=SnapshotCheck.stamp(p["observed_at"]),let ttl=SnapshotCheck.num(p["ttl_seconds"]) else{return nil}
        let freshness:RoomFreshness = context.offline ? .offline : (p["source"] as? String=="cache" || context.now.timeIntervalSince(observed)>=ttl ? .stale:.fresh)
        let labels=["temperature":"Temperature","humidity":"Humidity","occupancy":"Occupancy","light":"Light","air_pm25":"PM2.5","energy_import":"Energy import"]
        let items=caps.compactMap{c -> RoomCapability? in
            guard let id=c["id"] as? String,let name=c["capability"] as? String,let a=c["availability"] as? String,let availability=RoomAvailability(rawValue:a),let unit=c["unit"] as? String else{return nil}
            var value:String?=nil
            if [.measured,.estimated,.stale].contains(availability){
                if let b=SnapshotCheck.boolean(c["value"]){value=b ? "On":"Off"}
                else if let n=SnapshotCheck.num(c["value"]){
                    let display=n.rounded()==n ? String(Int64(n)):String(n)
                    value=display+" "+(unit=="Cel" ? "°C":unit)
                }
            }
            return RoomCapability(id:id,label:labels[name] ?? "Unknown",displayValue:value,availability:availability)
        }
        guard items.count==caps.count else{return nil}
        return RoomModeState(mode:p["mode"] as? String=="whole_home" ? .home:.room,label:"Native room fixture",capabilities:items,freshness:freshness)
    }
}
