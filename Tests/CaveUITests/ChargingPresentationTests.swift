import XCTest
import Foundation
@testable import CaveUI
final class ChargingPresentationTests:XCTestCase {
    func file()throws -> [String:Any] {
        let root=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:root.appendingPathComponent("contracts/native-charging-client-v1.json"))) as? [String:Any])
    }
    func testNativeChargingCases() throws {
        let models=try XCTUnwrap(NativeChargingPresentation.bundle(try file()))
        XCTAssertEqual(models.map{$0.cards.map{$0.value}},[
            ["16 A","80 %","0 pp"],["0 A","80 %","0 pp"],["Not reported","80 %","0 pp"],["16 A","0 %","20 pp"],["16 A","Not reported","Not reported"],["16 A","Not reported","Not reported"],["16 A","Not reported","Not reported"],["Not reported","15 %","5 pp"],["Not reported","Not reported","Not reported"]])
        XCTAssertEqual(models[7].fault,"Reported charger fault 16")
    }
    func testTamperingDenied() throws {
        let f=try file();let cases=try XCTUnwrap(f["cases"] as? [[String:Any]])
        var x=cases[0];x["read_only"]=false;XCTAssertNil(NativeChargingPresentation.model(x))
        x=cases[0];x["commands"]=["write"];XCTAssertNil(NativeChargingPresentation.model(x))
        x=cases[0];var g=try XCTUnwrap(x["goe"] as? [String:Any]);g["allowed_amps"]=false;x["goe"]=g;XCTAssertNil(NativeChargingPresentation.model(x))
        x=cases[2];g=try XCTUnwrap(x["goe"] as? [String:Any]);g["allowed_amps"]=0;x["goe"]=g;XCTAssertNil(NativeChargingPresentation.model(x))
        x=cases[4];var t=try XCTUnwrap(x["tesla"] as? [String:Any]);t["usable_soc_bp"]=0;x["tesla"]=t;XCTAssertNil(NativeChargingPresentation.model(x))
        x=cases[0];t=try XCTUnwrap(x["tesla"] as? [String:Any]);t["usable_soc_bp"]=10000;t["reserve_deficit_bp"]=1;x["tesla"]=t;XCTAssertNil(NativeChargingPresentation.model(x))
    }
}
