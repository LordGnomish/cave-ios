import Foundation

/// The real network, clock, chance and timers. One for the whole app, because its URLSession keeps it for ever.
@MainActor final class HomePhone: NSObject, HomeTools, @preconcurrency URLSessionDataDelegate {
    /// Nothing of it is on the disk, or goes on in the background. It waits for no network, because HomeWatch asks again.
    private(set) lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil // no cookies of others. HomeAsk writes the session into the request
        return URLSession(configuration: configuration, delegate: self, delegateQueue: .main)
    }()
    var hearers: [Int: (HomePiece) -> Void] = [:]
    private let start = ContinuousClock.now // goes on while the phone sleeps, and nobody can set it
    func now() -> HomeTime { (Int(start.duration(to: .now) / .milliseconds(1)), Int(Date().timeIntervalSince1970 * 1_000)) }
    func newWord() -> String { (0..<16).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined() }

    /// It sleeps by the same clock. So what was due while the phone slept happens as soon as it wakes up.
    func every(_ milliseconds: Int, act: @escaping () -> Void) -> () -> Void {
        let timer = Task {
            while (try? await ContinuousClock().sleep(for: .milliseconds(milliseconds))) != nil, !Task.isCancelled { act() }
        }
        return timer.cancel
    }

    func open(_ request: URLRequest, hears: @escaping (HomePiece) -> Void) -> () -> Void {
        let task = session.dataTask(with: request)
        hearers[task.taskIdentifier] = hears
        task.resume()
        return { [self] in
            hearers[task.taskIdentifier] = nil
            task.cancel()
        }
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) { completionHandler(nil) } // no redirect is followed. It is the answer itself then, and for the home that is a no

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        let head = response as? HTTPURLResponse
        let type = head?.value(forHTTPHeaderField: "Content-Type")
        hearers[dataTask.taskIdentifier]?(.head(status: head?.statusCode ?? 0, type: type))
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        for start in stride(from: 0, to: data.count, by: 65_536) {
            hearers[dataTask.taskIdentifier]?(.bytes([UInt8](data.dropFirst(start).prefix(65_536))))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        hearers[task.taskIdentifier]?(error == nil ? .end : .noNetwork)
    }
}
