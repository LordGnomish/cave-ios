import Foundation
import CoreFoundation

// Synthetic fixture admission only. Context belongs to the trusted harness; not authentication.
enum SnapshotCheck {
    typealias Obj = [String:Any]
    struct Context { let siteID:String; let roomID:String?; let mode:String; let now:Date; let offline:Bool; let prior:Obj? }
    static let top:Set<String> = ["api_version","snapshot_id","site_id","mode","room_id","observed_at","captured_at","ttl_seconds","source","cache_state","read_only","write_policy","authorization","capabilities"]
    static let base:Set<String> = ["id","capability","availability","value_type","unit","reason"]
    static let specs:[String:(String,String)] = ["temperature":("number","Cel"),"humidity":("number","%"),"occupancy":("integer","people"),"light":("boolean","1"),"air_pm25":("integer","ug/m3"),"energy_import":("integer","Wh")]
    static func id(_ v:Any?) -> String? {guard let s=v as? String,s.range(of:#"^[a-z0-9][a-z0-9._-]{0,127}$"#,options:.regularExpression) != nil else{return nil};return s}
    static func boolean(_ v:Any?) -> Bool? {guard let n=v as? NSNumber,CFGetTypeID(n)==CFBooleanGetTypeID() else{return nil};return n.boolValue}
    static func num(_ v:Any?) -> Double? {guard let n=v as? NSNumber,CFGetTypeID(n) != CFBooleanGetTypeID() else{return nil};let d=n.doubleValue;return d.isFinite && abs(d)<=9_007_199_254_740_991 ? d:nil}
    static func same(_ a:Any?,_ b:Any?) -> Bool {
        if a is NSNull && b is NSNull{return true}
        if let x=boolean(a),let y=boolean(b){return x==y}
        if let x=num(a),let y=num(b){return x==y}
        if let x=a as? String,let y=b as? String{return x==y}
        return false
    }
    static func stamp(_ v:Any?) -> Date? {
        guard let s=v as? String,s.range(of:#"^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$"#,options:.regularExpression) != nil else{return nil}
        let f=ISO8601DateFormatter();f.formatOptions=[.withInternetDateTime];f.timeZone=TimeZone(secondsFromGMT:0)
        guard let d=f.date(from:s),f.string(from:d)==s else{return nil};return d
    }
    static func check(_ input:Any,_ ctx:Context) -> Set<String> {
        var e=Set<String>()
        guard let p=input as? Obj,Set(p.keys)==top else{return ["top_keys"]}
        if p["api_version"] as? String != "cave-client-contract-v1"{e.insert("api_version")}
        if id(p["snapshot_id"])==nil || id(p["site_id"]) != ctx.siteID {e.insert("identity")}
        let mode=p["mode"] as? String
        if mode != ctx.mode || (mode=="room" ? id(p["room_id"]) != ctx.roomID || ctx.roomID==nil : mode != "whole_home" || !(p["room_id"] is NSNull) || ctx.roomID != nil){e.insert("scope")}
        if boolean(p["read_only"]) != true || p["write_policy"] as? String != "deny_all"{e.insert("write_policy")}
        if let a=p["authorization"] as? Obj,Set(a.keys)==["server_asserted"],boolean(a["server_asserted"])==true{}else{e.insert("authorization")}
        let o=stamp(p["observed_at"]),c=stamp(p["captured_at"]),ttl=num(p["ttl_seconds"])
        let ttlOK=ttl.map{$0.rounded()==$0 && $0>=1 && $0<=86400} ?? false
        if !ttlOK{e.insert("ttl")}
        var fresh=false
        if let o,let c,o<=c,c<=ctx.now {if let ttl,ttlOK{fresh=ctx.now.timeIntervalSince(o)<ttl}}else{e.insert("time")}
        let source=p["source"] as? String,cache=p["cache_state"] as? String
        if source=="live"{if cache != "fresh"{e.insert("live_state_mismatch")}}
        else if source=="cache"{if cache != "stale" && cache != "offline"{e.insert("cache_state_mismatch")}}
        else{e.insert("source")}
        if ctx.offline ? (source != "cache" || cache != "offline") : cache=="offline" {e.insert("offline_state_mismatch")}
        var previous=[Obj]()
        if let prior=ctx.prior,["snapshot_id","site_id","room_id","mode","observed_at","captured_at","ttl_seconds"].allSatisfy({same(prior[$0],p[$0])}),prior["source"] as? String=="live",prior["cache_state"] as? String=="fresh"{previous=prior["capabilities"] as? [Obj] ?? []}
        guard let caps=p["capabilities"] as? [Any] else{e.insert("capabilities_type");return e}
        if caps.count > (mode=="room" ? 6:128){e.insert("capability_limit")}
        var seen=Set<String>()
        for item in caps {
            guard let cap=item as? Obj,let a=cap["availability"] as? String,["measured","estimated","stale","missing","unsupported","contradictory"].contains(a)else{e.insert("availability");continue}
            let bearing=["measured","estimated","stale"].contains(a)
            guard Set(cap.keys)==(bearing ? base.union(["value"]):base) else{e.insert("capability_keys");continue}
            guard let cid=id(cap["id"]),seen.insert(cid).inserted else{e.insert("capability_id");continue}
            guard let name=cap["capability"] as? String,let spec=specs[name]else{e.insert("capability_name");continue}
            if cap["value_type"] as? String != spec.0 || cap["unit"] as? String != spec.1{e.insert("canonical_type_unit")}
            if a=="measured" || a=="estimated" {
                if !(cap["reason"] is NSNull){e.insert("reason")}
                if ctx.offline || source != "live" || cache != "fresh"{e.insert("offline_fresh_upgrade")}
                if !fresh{e.insert("expired_fresh")}
            }else if (cap["reason"] as? String ?? "").isEmpty{e.insert("reason")}
            if bearing {
                if spec.0=="boolean" {if boolean(cap["value"])==nil{e.insert("value_type_or_finite")}}
                else if let v=num(cap["value"]) {
                    if spec.0=="integer" && (v<0 || v.rounded() != v) || name=="humidity" && !(0...100).contains(v){e.insert("value_type_or_finite")}
                }else{e.insert("value_type_or_finite")}
            }
            if a=="stale"{
                let m=previous.filter{$0["id"] as? String==cid}
                if source != "cache" || m.count != 1 || !["measured","estimated"].contains(m.first?["availability"] as? String ?? "") || !["capability","value_type","unit","value"].allSatisfy({same(m.first?[$0],cap[$0])}){e.insert("stale_without_previous_observation")}
            }
        }
        return e
    }
}
