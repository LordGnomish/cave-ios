import Foundation
import XCTest
@testable import CaveUI
final class LocalReadAdmissionTests:XCTestCase {
func testJSONGuard() throws {
let accept:[String] = ["{}", "[]", "{\"a\":1,\"b\":[true,false,null]}", "{\"o1\":{\"k\":1},\"o2\":{\"k\":2}}", "{\"A\":1,\"a\":2}", "{\"\\u0061\":1,\"b\":2}", "[1,-0.5e+12]", "\"\\uD83D\\uDE00\"", String(repeating:"[",count:32)+String(repeating:"]",count:32), "\""+String(repeating:"a",count:65534)+"\""]
let reject:[String] = ["", " ", "{\"a\":1,\"a\":2}", "{\"a\":1,\"\\u0061\":2}", "{\"o\":{\"x\":1,\"x\":2}}", "[{\"k\":1,\"k\":2}]", "{\"\\u00e9\":1,\"é\":2}", "{\"\\uD83D\\uDE00\":1,\"😀\":2}", "{\"\\u00e9\":1,\"e\\u0301\":2}", "{}", "{\"a\":1,}", "[1,]", "01", "1e+", "\"\\uD800\"", "\"\\uDC00\"", "\"\\uZZZZ\"", "{\"a\":}", "{} {}", String(repeating:"[",count:33)+String(repeating:"]",count:33), "\""+String(repeating:"a",count:65535)+"\""]
var count=0
for x in accept { try JSONGuard.validate(Data(x.utf8)); count+=1 }
for x in reject.enumerated() where x.offset != 9 {
    do { try JSONGuard.validate(Data(x.element.utf8)); XCTFail("accepted malformed #\(x.offset)") } catch { count+=1 }
}
for bytes:[UInt8] in [[0x22,0xff,0x22],[0x22,0xc0,0xaf,0x22],[0x22,0x01,0x22],[0xef,0xbb,0xbf,0x7b,0x7d]] {
    do {try JSONGuard.validate(Data(bytes)); XCTFail("accepted invalid bytes")} catch {count+=1}
}
XCTAssertEqual(count,34)

}
func testOrigins() throws {
let ok=["https://cave.local","https://cave.local/","https://cave.local:443","https://cave.local:443/","https://cave.home.arpa","https://10.0.0.1","https://10.255.255.255:443/","https://172.16.0.1","https://172.31.255.254","https://192.168.0.1","https://192.168.255.255:443"]
let bad=["","   ","cave.local","http://cave.local","HTTPS://cave.local","https:/cave.local"," https://cave.local","https://cave.local ","https://cave.local\n","https://cave.loc\u{0430}l","https://user@cave.local","https://user:pass@cave.local","https://@cave.local","https://cave.local\\@evil.com","https://cave.local%2F@evil.com","https://","https:///cave.local","https://:443","https://[10.0.0.1]","https://cave.local:443:443","https://cave.local%00.evil.com","https://cave.local:","https://cave.local:0443","https://cave.local:444","https://cave.local:8443","https://cave.local:abc","https://cave.local.","https://CAVE.LOCAL","https://cave.local.evil.com","https://notcave.local","https://sub.cave.local","https://8.8.8.8","https://127.0.0.1","https://169.254.10.10","https://0.0.0.0","https://11.0.0.1","https://172.15.255.255","https://172.32.0.0","https://192.167.255.255","https://192.169.0.0","https://10.0.0.256","https://10.0.0.-1","https://10.0.0","https://10.0.0.1.5","https://010.0.0.1","https://10.00.0.1","https://0x0a000001","https://167772161","https://10.1","https://10.0.0.1.","https://cave.local/v1/room-snapshot","https://cave.local//","https://cave.local?x=1","https://cave.local/?x=1","https://cave.local?","https://cave.local#frag","https://cave.local/#frag","https://cave.local?#",String(repeating:"x",count:129)]
var n=0
for input in ok { let target=try makeRoomSnapshotTarget(origin:input); let req=makeSnapshotGETRequest(target:target); XCTAssertTrue(req.httpMethod=="GET" && req.url!.absoluteString=="https://\(target.host.rawValue)/v1/room-snapshot" && req.httpBody==nil && (req.allHTTPHeaderFields?.isEmpty ?? true)); n+=1 }
for input in bad { do { _=try makeRoomSnapshotTarget(origin:input); XCTFail("accepted bad origin") } catch { n+=1 } }
XCTAssertEqual(n,70)

}

@MainActor func testLiveAdmission() async throws {
  let now=SnapshotCheck.stamp("2026-01-01T00:00:10Z")!
  let sel=LiveLightSelection(site:"synthetic-site",room:"synthetic-room",capabilityID:"synthetic-light")
  let cap:[String:Any]=["id":"synthetic-light","capability":"light","availability":"measured","value_type":"boolean","unit":"1","reason":NSNull(),"value":true]
  let base:[String:Any]=["api_version":"cave-client-contract-v1","snapshot_id":"synthetic-snap","site_id":"synthetic-site","mode":"room","room_id":"synthetic-room","observed_at":"2026-01-01T00:00:00Z","captured_at":"2026-01-01T00:00:09Z","ttl_seconds":30,"source":"live","cache_state":"fresh","read_only":true,"write_policy":"deny_all","authorization":["server_asserted":true],"capabilities":[cap]]
  func data(_ edits:[String:Any]=[:])->Data {try! JSONSerialization.data(withJSONObject:base.merging(edits){_,b in b})}
  func state(_ edits:[String:Any]=[:],_ time:Date?=nil)->LiveLightState{admitLight(data(edits),selection:sel,now:time ?? now).state}
  var n=0
  func expect(_ result:Bool){XCTAssertTrue(result);n+=1}
  expect(state() == .on)
  expect(state(["capabilities":[cap.merging(["value":false]){_,b in b}]]) == .off)
  var missing=cap;missing["value"]=nil;missing["availability"]="missing";missing["reason"]="unavailable"
  expect(state(["capabilities":[missing]]) == .unavailable)
  for change:[String:Any] in [["site_id":"wrong"],["room_id":"wrong"],["mode":"whole_home"],["ttl_seconds":31],["ttl_seconds":true],["ttl_seconds":0],["read_only":false],["write_policy":"allow"],["authorization":["server_asserted":false]],["authorization":["server_asserted":true,"x":true]],["source":"cache","cache_state":"stale"],["api_version":"1"],["observed_at":"2026-01-01T00:00:11Z"],["extra":true],["capabilities":[cap,cap]],["capabilities":[cap.merging(["value":1]){_,b in b}]],["capabilities":[cap.merging(["availability":"estimated"]){_,b in b}]],["capabilities":[cap.merging(["id":"wrong"]){_,b in b}]]] {expect(state(change) == .unavailable)}
  expect(state([:],now.addingTimeInterval(19.999)) == .on)
  expect(state([:],now.addingTimeInterval(20)) == .unavailable)
  expect(admitLight(Data("{\"x\":1,\"x\":2}".utf8),selection:sel,now:now).state == .unavailable)
  let m=LiveLightModel()
  let first=m.begin(sel,now:now);let second=m.begin(sel,now:now)
  m.receive(data(),id:first,now:now);expect(m.state(now:now) == .unavailable)
  m.receive(data(),id:second,now:now);expect(m.state(now:now) == .on)
  expect(m.state(now:now.addingTimeInterval(20)) == .unavailable)
  let third=m.begin(sel,now:now);m.fail(id:third);m.receive(data(),id:third,now:now);expect(m.state(now:now) == .unavailable)
  let fourth=m.begin(sel,now:now);m.receive(data(),id:fourth,now:now);expect(m.state(now:now.addingTimeInterval(-1)) == .unavailable)
  let a=ContinuousClock.now
  let fifth=m.begin(sel,now:now);m.receive(data(),id:fifth,now:now,monotonic:a)
  expect(m.state(now:now,monotonic:a + .seconds(19.999)) == .on)
  expect(m.state(now:now,monotonic:a + .seconds(20)) == .unavailable)
  let sixth=m.begin(sel,now:now);m.receive(data(),id:sixth,now:now,monotonic:a)
  expect(m.state(now:now.addingTimeInterval(-1),monotonic:a + .seconds(1)) == .unavailable)
  expect(m.state(now:now,monotonic:a + .seconds(2)) == .unavailable)
  let seventh=m.begin(sel,now:now);m.receive(data(),id:seventh,now:now,monotonic:a)
  let eighth=m.begin(sel,now:now);m.receive(data(["capabilities":[cap.merging(["value":false]){_,b in b}]]),id:eighth,now:now,monotonic:a + .seconds(5))
  m.receive(data(),id:seventh,now:now,monotonic:a + .seconds(6));expect(m.state(now:now,monotonic:a + .seconds(20)) == .off)
  expect(m.state(now:now,monotonic:a + .seconds(25)) == .unavailable)
  XCTAssertEqual(n,35)
}

}

