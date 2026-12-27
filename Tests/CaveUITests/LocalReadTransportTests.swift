import Foundation
import XCTest
@testable import CaveUI

import Foundation
enum ReadTransportError: Error, Equatable {case status, responseURL, mime, size, timeout, invalid, unauthenticated, cancelled}
final class ReadOnlyDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?)->Void) {completionHandler(nil)}
    func urlSession(_ session:URLSession, task:URLSessionTask, didReceive challenge:URLAuthenticationChallenge, completionHandler:@escaping(URLSession.AuthChallengeDisposition,URLCredential?)->Void) {
       if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust {completionHandler(.performDefaultHandling,nil)}
       else {completionHandler(.cancelAuthenticationChallenge,nil)}
    }
}
// Test-only transport has no token and no production entry point.
func readFixture(_ target:RoomSnapshotTarget, testProtocol:AnyClass) async throws -> Data {
    let conf=URLSessionConfiguration.ephemeral
    conf.protocolClasses=[testProtocol]
    conf.urlCache=nil;conf.httpCookieStorage=nil;conf.urlCredentialStorage=nil
    conf.httpShouldSetCookies=false
    conf.waitsForConnectivity=true
    conf.requestCachePolicy = .reloadIgnoringLocalCacheData
    conf.connectionProxyDictionary=[:]
    conf.timeoutIntervalForRequest=5;conf.timeoutIntervalForResource=5
    conf.httpMaximumConnectionsPerHost=1
    let delegate=ReadOnlyDelegate()
    let session=URLSession(configuration:conf,delegate:delegate,delegateQueue:nil)
    defer {session.invalidateAndCancel()}
    let request=makeSnapshotGETRequest(target:target)
    return try await withThrowingTaskGroup(of:Data.self) {group in
       group.addTask {
         let (stream,response)=try await session.bytes(for:request,delegate:delegate)
         guard let http=response as? HTTPURLResponse,http.statusCode==200 else{throw ReadTransportError.status}
         guard http.url?.absoluteString==request.url?.absoluteString else{throw ReadTransportError.responseURL}
         guard http.mimeType?.lowercased()=="application/json" else{throw ReadTransportError.mime}
         guard http.expectedContentLength<=65536 else{throw ReadTransportError.size}
         var body=Data()
         for try await byte in stream {try Task.checkCancellation();guard body.count<65536 else{throw ReadTransportError.size};body.append(byte)}
         try JSONGuard.validate(body)
         return body
       }
       group.addTask {try await Task.sleep(for:.seconds(5));throw ReadTransportError.timeout}
       defer {group.cancelAll()}
       guard let data=try await group.next() else{throw ReadTransportError.invalid};return data
    }
}


final class FixtureProtocol:URLProtocol,@unchecked Sendable {
    override class func canInit(with request:URLRequest)->Bool {true}
    override class func canonicalRequest(for request:URLRequest)->URLRequest {request}
    override func startLoading(){
       let host=request.url!.host!
       let mode=host.split(separator:".").last!
       let status=mode=="2" ? 401 : mode=="3" ? 302 : 200
       let mime=mode=="4" ? "text/html":"application/json"
       let data:Data
       switch mode {
       case "5":data=Data(repeating:0x61,count:65537)
       case "6":data=Data("{\"a\":1,\"a\":2}".utf8)
       case "7":data=Data("{}".utf8)
       default:data=Data("{}".utf8)
       }
       let url=mode=="7" ? URL(string:"https://cave.local/other")! : request.url!
       var headers=["Content-Type":mime]
       if mode=="5" {headers["Content-Length"]=String(data.count)}
       let response=HTTPURLResponse(url:url,statusCode:status,httpVersion:"HTTP/1.1",headerFields:headers)!
       client?.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
       client?.urlProtocol(self,didLoad:data)
       client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading(){}
}
final class LocalReadTransportTests:XCTestCase {
 func testSyntheticPipeline() async throws {
  let target=try makeRoomSnapshotTarget(origin:"https://10.0.0.1")
  let good=try await readFixture(target,testProtocol:FixtureProtocol.self)
  XCTAssertEqual(good,Data("{}".utf8))
  var passed=1
  for i in 2...7 { let t=try makeRoomSnapshotTarget(origin:"https://10.0.0.\(i)")
      do { _=try await readFixture(t,testProtocol:FixtureProtocol.self); XCTFail("accepted adverse fixture \(i)") }
      catch {passed+=1}
  }
  XCTAssertEqual(passed,7)
 }
}

