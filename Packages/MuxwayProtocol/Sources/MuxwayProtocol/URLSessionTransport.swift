import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The transport that reaches a hub: one `URLSession` that keeps nothing between requests.
///
/// - No cookie is stored or sent, no answer is cached, no credential is kept.
/// - No redirect is followed: a 3xx is the answer, so the `Authorization` header never reaches
///   the address a hub, or whoever answers in its place, points at.
/// - An answer's body is read up to the request's `maxBody` and the transfer is stopped there;
///   the answer then says `cut`.
/// - A request that got no answer, for whatever reason (refused, timed out, the task cancelled),
///   throws `ApiError(status: 0, code: "offline")`.
///
/// `timeout` is the request's idle timeout; `URLSession` has no separate one for connecting.
public final class URLSessionTransport: Transport, @unchecked Sendable {
    private let session: URLSession
    private let tasks = Tasks()

    public init() {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.httpCookieAcceptPolicy = .never
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.urlCredentialStorage = nil
        session = URLSession(configuration: c, delegate: tasks, delegateQueue: nil)
    }

    deinit { session.finishTasksAndInvalidate() }

    public func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        var r = URLRequest(url: request.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: request.timeout)
        r.httpMethod = request.method
        r.httpShouldHandleCookies = false
        for (name, value) in request.headers { r.setValue(value, forHTTPHeaderField: name) }
        r.httpBody = request.body
        if Task.isCancelled { throw ApiError(status: 0, code: "offline") }
        let task = session.dataTask(with: r)
        let tasks = self.tasks
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { c in
                tasks.begin(task, maxBody: max(request.maxBody, 0), c)
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }
}

/// The session's delegate: what each running request has received so far, and who waits for it.
private final class Tasks: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private struct State {
        let maxBody: Int
        let waiting: CheckedContinuation<HTTPResponse, Error>
        var response: HTTPURLResponse?
        var body = Data()
        var cut = false
    }

    private let lock = NSLock()
    private var states: [Int: State] = [:]

    func begin(_ task: URLSessionTask, maxBody: Int, _ waiting: CheckedContinuation<HTTPResponse, Error>) {
        lock.lock()
        states[task.taskIdentifier] = State(maxBody: maxBody, waiting: waiting)
        lock.unlock()
    }

    /// No redirect is followed: the 3xx is the answer.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        lock.lock()
        states[dataTask.taskIdentifier]?.response = response as? HTTPURLResponse
        lock.unlock()
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        var stop = false
        if var s = states[dataTask.taskIdentifier], !s.cut {
            let room = s.maxBody - s.body.count
            if data.count > room {
                s.body.append(data.prefix(max(room, 0)))
                s.cut = true
                stop = true
            } else {
                s.body.append(data)
            }
            states[dataTask.taskIdentifier] = s
        }
        lock.unlock()
        // The rest is never read: the transfer ends here.
        if stop { dataTask.cancel() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let state = states.removeValue(forKey: task.taskIdentifier)
        lock.unlock()
        guard let s = state else { return }
        guard let http = s.response ?? (task.response as? HTTPURLResponse), error == nil || s.cut else {
            s.waiting.resume(throwing: ApiError(status: 0, code: "offline"))
            return
        }
        var headers: [String: String] = [:]
        for (name, value) in http.allHeaderFields {
            if let name = name as? String, let value = value as? String { headers[name.lowercased()] = value }
        }
        s.waiting.resume(returning: HTTPResponse(status: http.statusCode, headers: headers, body: s.body, cut: s.cut))
    }
}
