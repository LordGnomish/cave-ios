import Foundation
import XCTest
@testable import CaveUI
final class SnapshotCheckTests:XCTestCase {
    typealias Obj=SnapshotCheck.Obj
    func fixtures() throws -> Obj {
        let root=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try XCTUnwrap(JSONSerialization.jsonObject(with:Data(contentsOf:root.appendingPathComponent("contracts/client-fixtures-v1.json"))) as? Obj)
    }
    func entry(_ i:Int) throws -> (Obj,SnapshotCheck.Context){
        let f=try fixtures(), cases=try XCTUnwrap(f["cases"] as? [Obj]),c=cases[i]
        let scope=try XCTUnwrap(f["scope"] as? Obj), now=try XCTUnwrap(SnapshotCheck.stamp(f["evaluation_now"]))
        let ctx=SnapshotCheck.Context(siteID:try XCTUnwrap(scope["site_id"] as? String),roomID:scope["room_id"] as? String,mode:try XCTUnwrap(scope["mode"] as? String),now:now,offline:(c["offline"] as? Bool) ?? false,prior:c["trusted_prior_fixture"] as? Obj)
        return (try XCTUnwrap(c["snapshot"] as? Obj),ctx)
    }
    func testSixCanonicalFixtures()throws{for i in 0..<6 {let(p,c)=try entry(i);XCTAssertEqual(SnapshotCheck.check(p,c),[],"fixture \(i)")}}
    func testExpiredFutureCacheFresh()throws{
        let(p,c)=try entry(0);var x=p;x["source"]="cache";XCTAssertFalse(SnapshotCheck.check(x,c).isEmpty)
        x=p;x["observed_at"]="2026-01-01T00:00:00Z";x["captured_at"]="2026-01-01T00:00:02Z";XCTAssertTrue(SnapshotCheck.check(x,c).contains("expired_fresh"))
        x=p;x["captured_at"]="2026-01-01T00:11:00Z";XCTAssertTrue(SnapshotCheck.check(x,c).contains("time"))
    }
    func testFakeStaleAndScope()throws {
        let(p,c)=try entry(1);var x=p;var caps=try XCTUnwrap(x["capabilities"] as? [Obj]);caps[0]["value"]=999;x["capabilities"]=caps;XCTAssertTrue(SnapshotCheck.check(x,c).contains("stale_without_previous_observation"))
        x=p;x["snapshot_id"]="different";XCTAssertTrue(SnapshotCheck.check(x,c).contains("stale_without_previous_observation"))
        x=p;x["room_id"]="other";XCTAssertTrue(SnapshotCheck.check(x,c).contains("scope"))
    }
    func testStrictNumericAndUnit()throws{
        let(p,c)=try entry(0);let caps=try XCTUnwrap(p["capabilities"] as? [Obj])
        for v:Any in [true,Double.nan,Double.infinity,9_007_199_254_740_992.0]{var q=p;var a=caps;a[0]["value"]=v;q["capabilities"]=a;XCTAssertTrue(SnapshotCheck.check(q,c).contains("value_type_or_finite"))}
        var q=p;var a=caps;a[0]["unit"]="C";q["capabilities"]=a;XCTAssertTrue(SnapshotCheck.check(q,c).contains("canonical_type_unit"))
        q=p;a=caps;a.append(a[0]);q["capabilities"]=a;XCTAssertTrue(SnapshotCheck.check(q,c).contains("capability_id"))
    }
    func testZeroFractionMissingAndPolicy()throws {
        let(p,c)=try entry(3);var q=p;var a=try XCTUnwrap(p["capabilities"] as? [Obj]);a[0]["value"]=0.5;q["capabilities"]=a;XCTAssertTrue(SnapshotCheck.check(q,c).contains("value_type_or_finite"))
        a[0]["value"]=0.0;q["capabilities"]=a;XCTAssertTrue(SnapshotCheck.check(q,c).isEmpty)
        let(m,mc)=try entry(2);q=m;a=try XCTUnwrap(m["capabilities"] as? [Obj]);a[0]["value"]=0;q["capabilities"]=a;XCTAssertTrue(SnapshotCheck.check(q,mc).contains("capability_keys"))
        q=p;q["read_only"]=false;XCTAssertTrue(SnapshotCheck.check(q,c).contains("write_policy"))
        q=p;q["ttl_seconds"]=1e30;XCTAssertTrue(SnapshotCheck.check(q,c).contains("ttl"))
    }
}
