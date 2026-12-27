
import Foundation
enum LiveLightState:Equatable {case unavailable,off,on}
struct LiveLightSelection:Equatable {let site:String;let room:String;let capabilityID:String}
struct LiveLightValue:Equatable {let state:LiveLightState;let expires:Date?}
func admitLight(_ data:Data,selection:LiveLightSelection,now:Date)->LiveLightValue {
 let unavailable=LiveLightValue(state:.unavailable,expires:nil)
 guard (try? JSONGuard.validate(data)) != nil,
       let obj=(try? JSONSerialization.jsonObject(with:data)) as? SnapshotCheck.Obj else{return unavailable}
 let ctx=SnapshotCheck.Context(siteID:selection.site,roomID:selection.room,mode:"room",now:now,offline:false,prior:nil)
 guard SnapshotCheck.check(obj,ctx).isEmpty,
       obj["source"] as? String=="live",obj["cache_state"] as? String=="fresh",
       let ttl=SnapshotCheck.num(obj["ttl_seconds"]),ttl<=30,
       let observed=SnapshotCheck.stamp(obj["observed_at"]),
       now.timeIntervalSince(observed)>=0,now.timeIntervalSince(observed)<ttl,
       let caps=obj["capabilities"] as? [SnapshotCheck.Obj] else{return unavailable}
 let selected=caps.filter{$0["id"] as? String==selection.capabilityID && $0["capability"] as? String=="light"}
 guard selected.count==1,let cap=selected.first,cap["availability"] as? String=="measured",let b=SnapshotCheck.boolean(cap["value"]) else{return unavailable}
 return LiveLightValue(state:b ? .on:.off,expires:observed.addingTimeInterval(ttl))
}
@MainActor final class LiveLightModel {
 private var request:UUID?
 private var selected:LiveLightSelection?
 private var lastTime:Date?
 private var deadline:ContinuousClock.Instant?
 private var value=LiveLightValue(state:.unavailable,expires:nil)
 func begin(_ selection:LiveLightSelection,now:Date)->UUID{
    selected=selection;lastTime=now;deadline=nil;value=LiveLightValue(state:.unavailable,expires:nil)
    let id=UUID();request=id;return id
 }
 func receive(_ data:Data,id:UUID,now:Date,monotonic:ContinuousClock.Instant = .now){
    guard id==request,let selected else{return}
    request=nil
    guard let lastTime,now>=lastTime else{value=LiveLightValue(state:.unavailable,expires:nil);return}
    self.lastTime=now;value=admitLight(data,selection:selected,now:now)
    if let expires=value.expires { deadline=monotonic + .seconds(expires.timeIntervalSince(now)) } else { deadline=nil }
 }
 func fail(id:UUID){guard request==id else{return};request=nil;deadline=nil;value=LiveLightValue(state:.unavailable,expires:nil)}
 func state(now:Date,monotonic:ContinuousClock.Instant = .now)->LiveLightState {
    guard let lastTime,now>=lastTime else{request=nil;deadline=nil;value=LiveLightValue(state:.unavailable,expires:nil);return .unavailable}
    self.lastTime=now
    guard let expires=value.expires,now<expires,let deadline,monotonic<deadline else{self.deadline=nil;value=LiveLightValue(state:.unavailable,expires:nil);return .unavailable}
    return value.state
 }
}

