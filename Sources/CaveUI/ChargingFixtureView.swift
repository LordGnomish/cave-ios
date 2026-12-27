import Foundation
import SwiftUI

struct ChargingCard:Identifiable,Equatable {
    let id:String
    let label:String
    let value:String
    let state:String
}
struct ChargingModel:Equatable {
    let cards:[ChargingCard]
    let fault:String?
}
enum NativeChargingPresentation {
    typealias Obj = SnapshotCheck.Obj
    private static func exact(_ obj:Obj,_ keys:Set<String>)->Bool { Set(obj.keys)==keys }
    private static func integer(_ value:Any?,_ range:ClosedRange<Int>)->Int? {
        guard let n=SnapshotCheck.num(value),n.rounded(.towardZero)==n,n>=Double(range.lowerBound),n<=Double(range.upperBound) else{return nil}
        return Int(n)
    }
    private static func percent(_ bp:Int,_ unit:String)->String {
        let q=bp/100,r=bp%100
        return (r==0 ? String(q) : r%10==0 ? "\(q).\(r/10)" : "\(q).\(String(format:"%02d",r))")+" "+unit
    }
    static func model(_ value:Any)->ChargingModel? {
        guard let v=value as? Obj,exact(v,["case","mode","read_only","write_policy","goe","tesla","commands"]),
              integer(v["case"],0...8) != nil,v["mode"] as? String=="synthetic_charging_read_only",
              SnapshotCheck.boolean(v["read_only"])==true,v["write_policy"] as? String=="deny_all",
              let commands=v["commands"] as? [Any],commands.isEmpty,
              let g=v["goe"] as? Obj,let t=v["tesla"] as? Obj,
              let gc=integer(g["code"],0...5),let tc=integer(t["code"],1...5) else{return nil}
        var allowed="Not reported",soc="Not reported",reserve="Not reported",fault:String?=nil
        if gc==0 {
            guard exact(g,["code","availability","allowed_amps","car","allow"]),g["availability"] as? String=="reported",
                  let amp=integer(g["allowed_amps"],0...32),integer(g["car"],1...4) != nil,integer(g["allow"],0...1) != nil else{return nil}
            allowed="\(amp) A"
        } else {
            let hasFault=g.keys.contains("reported_error")
            guard g["availability"] as? String=="missing",exact(g,hasFault ? ["code","availability","reported_error"] : ["code","availability"]) else{return nil}
            if hasFault {guard gc==4,let code=integer(g["reported_error"],0...255) else{return nil};fault="Reported charger fault \(code)"}
        }
        if tc==1 {
            guard exact(t,["code","availability","usable_soc_bp","reserve_deficit_bp"]),t["availability"] as? String=="reported",
                  let charge=integer(t["usable_soc_bp"],0...10000),let deficit=integer(t["reserve_deficit_bp"],0...10000),charge+deficit<=10000 else{return nil}
            soc=percent(charge,"%");reserve=percent(deficit,"pp")
        } else {
            guard exact(t,["code","availability"]),t["availability"] as? String=="missing" else{return nil}
        }
        return ChargingModel(cards:[
            .init(id:"allowed-current",label:"Reported allowed current",value:allowed,state:gc==0 ? "Reported limit, not measured current" : "Unavailable"),
            .init(id:"usable-soc",label:"Usable vehicle charge",value:soc,state:tc==1 ? "Reported SOC" : "Unavailable"),
            .init(id:"reserve-deficit",label:"Departure reserve deficit",value:reserve,state:tc==1 ? "Computed from reported SOC" : "Unavailable")
        ],fault:fault)
    }
    static func bundle(_ raw:Any)->[ChargingModel]? {
        guard let v=raw as? Obj,exact(v,["contract","cases"]),v["contract"] as? String=="native-charging-client-v1",
              let cases=v["cases"] as? [Obj],cases.count==9 else{return nil}
        var results:[ChargingModel]=[]
        for (i,c) in cases.enumerated() {
            guard integer(c["case"],0...8)==i,let model=model(c) else{return nil}
            results.append(model)
        }
        return results
    }
}

struct ChargingFixtureView:View {
    let models:[ChargingModel]
    @State private var scenario=0
    private let names=["Nominal","Idle zero limit","Unverified charger","Valid zero SOC","Missing SOC","Expired SOC","Wrong Tesla source","Charger fault","Both unknown"]
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                Text("Synthetic native fixture replay · read only · no live charger or vehicle connection").font(.footnote)
                if models.count==names.count {
                    Picker("Charging scenario",selection:$scenario) {ForEach(names.indices,id:\.self){i in Text(names[i]).tag(i)}}
                        .pickerStyle(.menu).accessibilityIdentifier("charging-scenario")
                    if let fault=models[scenario].fault {Text(fault).foregroundStyle(.orange).accessibilityIdentifier("charging-fault")}
                    ForEach(models[scenario].cards){card in
                        VStack(alignment:.leading,spacing:6){
                            Text(card.label).font(.headline)
                            Text(card.value).font(.title2)
                            Text(card.state).font(.footnote)
                        }.padding().frame(maxWidth:.infinity,alignment:.leading)
                        .background(Color.secondary.opacity(0.08),in:RoundedRectangle(cornerRadius:12))
                        .accessibilityElement(children:.ignore).accessibilityLabel(card.label)
                        .accessibilityValue(card.value).accessibilityIdentifier("charging-card-\(card.id)")
                    }
                } else {Text("Snapshot rejected. No value displayed.").accessibilityIdentifier("charging-rejected")}
                Text("Commands disabled. Reported limits are never actual electrical current.").font(.footnote)
            }.padding()
        }.navigationTitle("Charging")
    }
}
