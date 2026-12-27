import Foundation
import XCTest
@testable import CaveUI
final class TwinModelTests: XCTestCase {
    private var data:Data {
        let root=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try! Data(contentsOf:root.appendingPathComponent("contracts/twin-v1.synthetic.json"))
    }
    func testFixtureAndProjection() throws {
        let model=try XCTUnwrap(TwinModel.parse(data))
        XCTAssertEqual(model.levels.count,2);XCTAssertEqual(model.levels.flatMap(\.rooms).count,3)
        for floor in model.levels {for iso in [false,true] {
            let project=TwinProjection(level:floor,width:820,height:300,isometric:iso)
            for room in floor.rooms {XCTAssertGreaterThan(TwinModel.area(room.polygon),0);XCTAssertTrue(room.deviceBindings.isEmpty)
                for p in room.polygon {let q=project.point(p);XCTAssertTrue(q.x>=0&&q.x<=820&&q.y>=0&&q.y<=300)}
            }
        }}
    }
    func testMalformedAndOversized() {
        XCTAssertNil(TwinModel.parse(Data("{".utf8)));XCTAssertNil(TwinModel.parse(Data(repeating:32,count:TwinModel.maxBytes+1)))
    }
    func testWrongVersionBooleanAndDuplicateFloors() throws {
        var root=try XCTUnwrap(try JSONSerialization.jsonObject(with:data) as? [String:Any])
        root["schemaVersion"]=true;XCTAssertNil(TwinModel.parse(try JSONSerialization.data(withJSONObject:root)))
        root["schemaVersion"]=2;XCTAssertNil(TwinModel.parse(try JSONSerialization.data(withJSONObject:root)))
        root["schemaVersion"]=1;var levels=try XCTUnwrap(root["levels"] as? [[String:Any]])
        levels.append(levels[0]);root["levels"]=levels;XCTAssertNil(TwinModel.parse(try JSONSerialization.data(withJSONObject:root)))
    }
    func testBoundedLocalRead() throws {
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:directory)}
        let file=directory.appendingPathComponent("fixture.json");try data.write(to:file)
        XCTAssertNotNil(TwinModel.readLocal(file))
        try Data(repeating:32,count:TwinModel.maxBytes+1).write(to:file)
        XCTAssertNil(TwinModel.readLocal(file))
    }
}
