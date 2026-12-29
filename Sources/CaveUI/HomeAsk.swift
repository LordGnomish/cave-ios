// Asks the home: always with GET, over https, and only the one whose address was handed in. It does what src/lib/askHome.ts
// of cave-portal does in the panel. But no browser helps the app: the session is handed in, Origin is written here, and
// nothing else goes along. And the open line is a request like the others, so its head can be a no.

import Foundation
#if canImport(FoundationNetworking)
@_exported import FoundationNetworking // on Linux URLRequest lives there, and through this line all files see it
#endif

/// What comes back: one head, then the body in pieces of at most 65536 bytes, and then one of the last two.
enum HomePiece: Equatable { case head(status: Int, type: String?), bytes([UInt8]), end, noNetwork }

/// HomePhone.swift has the real ones, and a test has its own. What every and open give back ends what they have begun.
@MainActor protocol HomeTools {
    func now() -> HomeTime
    func newWord() -> String // from a good source of chance
    func every(_ milliseconds: Int, act: @escaping () -> Void) -> () -> Void
    func open(_ request: URLRequest, hears: @escaping (HomePiece) -> Void) -> () -> Void
}

@MainActor struct HomeAsk {
    enum Question: String { case values, names, changes }
    typealias Hears = (_ answer: HomeAnswer, _ isWhole: Bool) -> Void
    let room: String?
    let tools: any HomeTools
    private let home: URL // https, the host, and the port if it is not 443. Nothing else of the address is used
    private let session: String

    /// One for each session, and for one room, or without a room for the whole home. The session is the text of the header
    /// Cookie. Nil if the address has no https or no host, or a name in front of it, or if this is not the id of a room.
    init?(home: URL, room: String?, session: String, tools: any HomeTools) {
        let parts = home.absoluteString.lowercased().wholeMatch(of: #/(https://[^/?#@:][^/?#@]*?)(:443|:)?([/?#].*)?/#)
        guard let parts, let home = URL(string: String(parts.1)) else { return nil }
        if let room, room.wholeMatch(of: #/[a-z0-9][a-z0-9._-]{0,63}/#) == nil { return nil }
        (self.home, self.room, self.session, self.tools) = (home, room, session, tools)
    }

    /// begins gets what ends the request, before anything is heard. Nothing is heard after the end. hears gets the head at
    /// once, because a no does not wait for its body. An answer that is whole, or too long, has ended the request already.
    func send(_ question: Question, _ word: String, begins: (@escaping () -> Void) -> Void, hears: @escaping Hears) {
        var (status, type, bytes): (Int, String?, [UInt8]) = (0, nil, [])
        var (isOpen, close) = (true, {})
        let end = {
            isOpen = false
            close()
        }
        begins(end)
        close = tools.open(request(question, word)) { piece in
            guard isOpen else { return }
            if case .head(let itsStatus, let itsType) = piece { (status, type) = (itsStatus, itsType) }
            if question == .changes { bytes = [] } // each piece of the line comes by itself
            if case .bytes(let more) = piece { bytes += more }
            if piece == .end || piece == .noNetwork || bytes.count > 262_144 { end() }
            hears(piece == .noNetwork ? .noNetwork : .response(status: status, type: type, bytes: bytes), !isOpen)
        }
        if !isOpen { close() } // it may end while it is still opened
    }

    private func request(_ question: Question, _ word: String) -> URLRequest {
        var address = home.appending(path: "api/home/v2/\(question.rawValue)")
        if question != .changes { address.append(queryItems: [URLQueryItem(name: "ask", value: word)]) }
        if question == .values, let room { address.append(queryItems: [URLQueryItem(name: "room", value: room)]) }
        var request = URLRequest(url: address, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpShouldHandleCookies = false
        request.setValue(session, forHTTPHeaderField: "Cookie")
        request.setValue(home.absoluteString, forHTTPHeaderField: "Origin") // the home answers only its own page and app
        return request
    }
}
