import XCTest
import Foundation
@testable import CaveUI
final class HemsPresentationTests:XCTestCase {
    func file()throws -> [String:Any]{
        let root=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:root.appendingPathComponent("contracts/native-hems-client-v1.json"))) as? [String:Any])
    }
    func testSequenceBoundsAndDenials()throws{
        let models=try XCTUnwrap(NativeHemsPresentation.bundle(try file()))
        XCTAssertEqual(models.map{$0.steps},[[3,3],[2],[3,1],[3,2],[3,1],[3,1],[3,1]])
        XCTAssertEqual(models[0].interval,"1872–2039 Wh")
        XCTAssertEqual(models[0].phase,["1757 mA","3479 mA","5218 mA"])
        for x in models.dropFirst(){XCTAssertNil(x.interval);XCTAssertNil(x.phase)}
    }
    func testTamperingDenied()throws{
        let f=try file();let cases=try XCTUnwrap(f["cases"] as? [[String:Any]])
        var x=cases[2];var steps=try XCTUnwrap(x["steps"] as? [[String:Any]])
        steps[1]["modeled_soc_lower_wh"]=0;x["steps"]=steps;XCTAssertNil(NativeHemsPresentation.model(x))
        x=cases[1];steps=try XCTUnwrap(x["steps"] as? [[String:Any]]);steps.append(["status":1]);x["steps"]=steps;XCTAssertNil(NativeHemsPresentation.model(x))
        x=cases[0];steps=try XCTUnwrap(x["steps"] as? [[String:Any]]);steps[0]["status"]=true;x["steps"]=steps;XCTAssertNil(NativeHemsPresentation.model(x))
        x=cases[0];x["commands"]=["write"];XCTAssertNil(NativeHemsPresentation.model(x))
        x=cases[0];steps=try XCTUnwrap(x["steps"] as? [[String:Any]]);steps[1]["modeled_phase_current_upper_ma"]=[0,0];x["steps"]=steps;XCTAssertNil(NativeHemsPresentation.model(x))
    }
}
