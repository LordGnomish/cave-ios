import Foundation
import SwiftUI

struct HemsModel:Equatable {
    let label:String
    let status:Int
    let steps:[Int]
    let interval:String?
    let phase:[String]?
}
enum NativeHemsPresentation {
    typealias Obj = SnapshotCheck.Obj
    static let names=["valid_charge_discharge","reserve_breach_cannot_be_rescued","mid_horizon_grid_loss","later_phase_envelope","manual_hold","stale_observation","writer_loss"]
    static let labels=["Charge then discharge","Reserve constraint","Grid loss","Phase constraint","Manual hold","Stale observation","Writer loss"]
    static let statusLabels=["Invalid input","Policy or safety precondition failed","Physical phase or reserve constraint","Shadow admission only"]
    private static func exact(_ obj:Obj,_ keys:Set<String>)->Bool { Set(obj.keys)==keys }
    private static func integer(_ value:Any?,_ range:ClosedRange<Int>)->Int? {
        guard let n=SnapshotCheck.num(value),n.rounded(.towardZero)==n,n>=Double(range.lowerBound),n<=Double(range.upperBound) else{return nil}
        return Int(n)
    }
    static func model(_ raw:Any)->HemsModel? {
        guard let v=raw as? Obj,exact(v,["scenario","mode","read_only","write_policy","commands","steps"]),
              let name=v["scenario"] as? String,let index=names.firstIndex(of:name),
              v["mode"] as? String=="synthetic_hems_shadow",SnapshotCheck.boolean(v["read_only"])==true,
              v["write_policy"] as? String=="deny_all",let commands=v["commands"] as? [Any],commands.isEmpty,
              let rows=v["steps"] as? [Obj],(1...2).contains(rows.count) else{return nil}
        var history:[Int]=[],interval:String?=nil,phase:[String]?=nil
        for (i,s) in rows.enumerated(){
            guard let status=integer(s["status"],0...3) else{return nil}
            history.append(status)
            if status==3 {
                guard exact(s,["status","modeled_soc_lower_wh","modeled_soc_upper_wh","modeled_phase_current_upper_ma"]),
                      let lo=integer(s["modeled_soc_lower_wh"],0...10000000),let hi=integer(s["modeled_soc_upper_wh"],lo...10000000),
                      let currents=s["modeled_phase_current_upper_ma"] as? [Any],currents.count==3 else{return nil}
                let limits=currents.compactMap{integer($0,0...1000000)}
                guard limits.count==3 else{return nil}
                interval="\(lo)–\(hi) Wh";phase=limits.map{"\($0) mA"}
            } else {
                guard exact(s,["status"]),i==rows.count-1 else{return nil}
                interval=nil;phase=nil
            }
        }
        guard let terminal=history.last else{return nil}
        return HemsModel(label:labels[index],status:terminal,steps:history,interval:interval,phase:phase)
    }
    static func bundle(_ raw:Any)->[HemsModel]? {
        guard let v=raw as? Obj,exact(v,["contract","cases"]),v["contract"] as? String=="native-hems-client-v1",
              let cases=v["cases"] as? [Obj],cases.count==names.count else{return nil}
        var result:[HemsModel]=[]
        for (i,c) in cases.enumerated(){
            guard c["scenario"] as? String==names[i],let m=model(c) else{return nil}
            result.append(m)
        }
        return result
    }
}
struct HemsFixtureView:View {
    let models:[HemsModel]
    @State private var scenario=0
    var body:some View {
        ScrollView{
            VStack(alignment:.leading,spacing:16){
                Text("Native synthetic planning replay · no live battery or device connection").font(.footnote)
                if models.count==NativeHemsPresentation.labels.count{
                    Picker("Shadow scenario",selection:$scenario){ForEach(NativeHemsPresentation.labels.indices,id:\.self){i in Text(NativeHemsPresentation.labels[i]).tag(i)}}
                    .pickerStyle(.menu).accessibilityIdentifier("hems-scenario")
                    let m=models[scenario]
                    Text(NativeHemsPresentation.statusLabels[m.status]).font(.headline).accessibilityIdentifier("hems-status")
                    Text("Evaluated slots: \(m.steps.count). Native status sequence: \(m.steps.map{String($0)}.joined(separator:" → ")).").font(.footnote)
                    if let interval=m.interval,let currents=m.phase {
                        Text("Modeled battery energy interval").font(.headline)
                        Text(interval).font(.title2).accessibilityIdentifier("hems-interval")
                        Text("Modeled phase current upper bounds").font(.headline)
                        ForEach(currents.indices,id:\.self){i in Text("L\(i+1): \(currents[i])").accessibilityIdentifier("hems-phase-\(i+1)")}
                    }else{Text("Bounds unavailable. No later slot evaluated after denial.").accessibilityIdentifier("hems-bounds-unavailable")}
                }else{Text("Snapshot rejected. No value displayed.").accessibilityIdentifier("hems-rejected")}
                Text("Modeled bounds, not actual measured battery energy or current. Commands disabled.").font(.footnote)
            }.padding()
        }.navigationTitle("Energy plan")
    }
}
