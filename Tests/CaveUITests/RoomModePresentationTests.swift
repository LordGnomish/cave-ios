import XCTest
@testable import CaveUI
final class RoomModePresentationTests: XCTestCase {
    func cap(_ a: RoomAvailability,_ v:String?) -> RoomCapability {.init(id:"fixture",label:"Fiction",displayValue:v,availability:a)}
    func testZero(){XCTAssertEqual(RoomModePresentation.capability(cap(.measured,"0")).value,"0")}
    func testMissing(){XCTAssertEqual(RoomModePresentation.capability(cap(.missing,"unverified")).value,"Not reported")}
    func testUnsupported(){XCTAssertEqual(RoomModePresentation.capability(cap(.unsupported,"0")).value,"Not supported")}
    func testContradictory(){XCTAssertEqual(RoomModePresentation.capability(cap(.contradictory,"unverified")).value,"Value withheld")}
    func testLabels(){XCTAssertEqual(RoomModePresentation.capability(cap(.estimated,"5")).status,"Estimated");XCTAssertEqual(RoomModePresentation.capability(cap(.stale,"5")).status,"Last known value")}
    func testBanners(){XCTAssertNil(RoomModePresentation.banner(.fresh));XCTAssertTrue(RoomModePresentation.banner(.offline)?.contains("Offline") ?? false);XCTAssertTrue(RoomModePresentation.banner(.stale)?.contains("Stale") ?? false)}
}
