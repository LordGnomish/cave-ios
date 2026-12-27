import Foundation
import XCTest
@testable import CaveUI
final class NativeRoomPresentationTests:XCTestCase {
    typealias Obj=SnapshotCheck.Obj
    func bundle()throws -> (cases:[Obj],ctx:SnapshotCheck.Context){
        let root=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let f=try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:root.appendingPathComponent("contracts/native-room-client-v1.json"))) as? Obj)
        let now=try XCTUnwrap(SnapshotCheck.stamp(f["evaluation_now"]))
        return (try XCTUnwrap(f["cases"] as? [Obj]),SnapshotCheck.Context(siteID:"site-1",roomID:"room-1",mode:"room",now:now,offline:false,prior:nil))
    }
    func testTenActualNativeBackendOutputs()throws{
        let f=try bundle();XCTAssertEqual(f.cases.count,10)
        let models=try f.cases.map{try XCTUnwrap(NativeRoomPresentation.model($0,context:f.ctx))}
        let labels=models.map{RoomModePresentation.capability($0.capabilities[0]).value}
        XCTAssertEqual(labels,["21 °C","0 °C","21 °C","Not reported","Not supported","Value withheld","Not reported","On","Off","Not reported"])
        XCTAssertEqual(models[2].capabilities[0].availability,.estimated)
        XCTAssertEqual(models[6].freshness,.stale)
    }
    func testTamperingRejected()throws{
        let f=try bundle();var c=f.cases[0];c["room_id"]="other"
        XCTAssertNil(NativeRoomPresentation.model(c,context:f.ctx))
        c=f.cases[3];var caps=try XCTUnwrap(c["capabilities"] as? [Obj]);caps[0]["value"]=0;c["capabilities"]=caps
        XCTAssertNil(NativeRoomPresentation.model(c,context:f.ctx))
        c=f.cases[9];caps=try XCTUnwrap(c["capabilities"] as? [Obj]);caps[0]["value"]=false;c["capabilities"]=caps
        XCTAssertNil(NativeRoomPresentation.model(c,context:f.ctx))
    }
}
