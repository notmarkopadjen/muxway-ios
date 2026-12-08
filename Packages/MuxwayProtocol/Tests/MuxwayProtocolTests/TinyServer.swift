import Foundation
import XCTest
@testable import MuxwayProtocol
#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

final class Request: @unchecked Sendable {
    let method: String
    let uri: String
    let headers: [String: String]
    let body: Data

    init(method: String, uri: String, headers: [String: String], body: Data) {
        self.method = method; self.uri = uri; self.headers = headers; self.body = body
    }

    var path: String { uri.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? "" }
    var query: String {
        let parts = uri.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        return parts.count > 1 ? String(parts[1]) : ""
    }
    func header(_ name: String) -> String? { headers[name.lowercased()] }
    /// The body as text, as the tests compare it.
    var text: String { String(decoding: body, as: UTF8.self) }
}

final class Response: @unchecked Sendable {
    let status: Int
    let body: Data
    let headers: [String: String]

    init(_ status: Int, body: Data = Data(), headers: [String: String] = [:]) {
        self.status = status; self.body = body; self.headers = headers
    }
}

private func stream() -> Int32 {
    #if canImport(Glibc)
    return Int32(SOCK_STREAM.rawValue)
    #else
    return SOCK_STREAM
    #endif
}

/// A socket bound to a loopback port the system chose; -1 and 0 when there is none to have.
private func bound() -> (fd: Int32, port: Int) {
    let fd = socket(AF_INET, stream(), 0)
    if fd < 0 { return (-1, 0) }
    var addr = sockaddr_in()
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = 0
    addr.sin_addr.s_addr = UInt32(0x7f00_0001).bigEndian
    var len = socklen_t(MemoryLayout<sockaddr_in>.size)
    let ok = withUnsafeMutablePointer(to: &addr) { p in
        p.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, len) == 0 && getsockname(fd, $0, &len) == 0 }
    }
    if !ok {
        close(fd)
        return (-1, 0)
    }
    return (fd, Int(UInt16(bigEndian: addr.sin_port)))
}

/// A one-request-per-connection HTTP server on loopback, for tests that need a server that misbehaves.
/// One thread: the connections are served one after the other.
final class TinyServer: @unchecked Sendable {
    private let handler: (Request) -> Response
    private let socket: Int32
    let port: Int
    let url: String
    private let lock = NSLock()
    private var closed = false

    init(_ handler: @escaping (Request) -> Response) {
        self.handler = handler
        let b = bound()
        socket = b.fd
        port = b.port
        url = "http://127.0.0.1:\(b.port)"
        precondition(b.fd >= 0 && listen(b.fd, 16) == 0, "no loopback port to listen on")
        let fd = b.fd
        let thread = Thread { [handler] in
            while true {
                let s = accept(fd, nil, nil)
                if s < 0 {
                    if errno == EINTR { continue }
                    return
                }
                TinyServer.serve(s, handler)
                closeSocket(s)
            }
        }
        thread.name = "tiny-http-\(port)"
        thread.start()
    }

    deinit { close() }

    func close() {
        lock.lock()
        let was = closed
        closed = true
        lock.unlock()
        if was { return }
        // The shutdown wakes the thread out of its accept; the close alone does not, on Linux.
        shutdown(socket, Int32(SHUT_RDWR))
        closeSocket(socket)
    }

    private static func serve(_ s: Int32, _ handler: (Request) -> Response) {
        var timeout = timeval(tv_sec: 10, tv_usec: 0)
        setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        #if !canImport(Glibc)
        var one: Int32 = 1
        setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        #endif
        var input = Reader(fd: s)
        guard let line = input.line() else { return }
        let parts = line.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        if parts.count < 2 { return }
        var headers: [String: String] = [:]
        while true {
            guard let h = input.line() else { return }
            if h.isEmpty { break }
            if let i = h.firstIndex(of: ":"), i != h.startIndex {
                headers[h[..<i].trimmingCharacters(in: .whitespaces).lowercased()] = h[h.index(after: i)...].trimmingCharacters(in: .whitespaces)
            }
        }
        let length = max(headers["content-length"].flatMap { Int($0) } ?? 0, 0)
        let body = input.bytes(length)
        let r = handler(Request(method: parts[0], uri: parts[1], headers: headers, body: body))
        var head = "HTTP/1.1 \(r.status) \(reason(r.status))\r\nConnection: close\r\n"
        for (k, v) in r.headers { head += "\(k): \(v)\r\n" }
        if r.status != 304 { head += "Content-Length: \(r.body.count)\r\n" }
        head += "\r\n"
        var out = head.data(using: .isoLatin1, allowLossyConversion: true) ?? Data(head.utf8)
        if r.status != 304 && r.status != 204 { out.append(r.body) }
        write(s, out)
    }

    private static func write(_ s: Int32, _ data: Data) {
        #if canImport(Glibc)
        let flags = Int32(MSG_NOSIGNAL)
        #else
        let flags: Int32 = 0
        #endif
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            var sent = 0
            while sent < raw.count {
                let n = send(s, raw.baseAddress! + sent, raw.count - sent, flags)
                if n <= 0 {
                    if n < 0 && errno == EINTR { continue }
                    return
                }
                sent += n
            }
        }
    }

    private static func reason(_ status: Int) -> String {
        switch status {
        case 200: return "OK"
        case 204: return "No Content"
        case 302: return "Found"
        case 304: return "Not Modified"
        case 400: return "Bad Request"
        case 401: return "Unauthorized"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 429: return "Too Many Requests"
        case 500: return "Internal Server Error"
        case 503: return "Service Unavailable"
        default: return "Status"
        }
    }

    /// A connection's bytes, read a block at a time.
    private struct Reader {
        let fd: Int32
        var buf: [UInt8] = []
        var at = 0

        mutating func byte() -> UInt8? {
            if at >= buf.count {
                var block = [UInt8](repeating: 0, count: 16 * 1024)
                var n = recv(fd, &block, block.count, 0)
                while n < 0 && errno == EINTR { n = recv(fd, &block, block.count, 0) }
                if n <= 0 { return nil }
                buf = Array(block[0..<n])
                at = 0
            }
            at += 1
            return buf[at - 1]
        }

        mutating func line() -> String? {
            var out: [UInt8] = []
            while true {
                guard let c = byte() else { return out.isEmpty ? nil : String(decoding: out, as: UTF8.self) }
                if c == 0x0a {
                    while out.last == 0x0d { out.removeLast() }
                    return String(decoding: out, as: UTF8.self)
                }
                out.append(c)
                if out.count > 16 * 1024 { return nil }
            }
        }

        mutating func bytes(_ n: Int) -> Data {
            var out = Data(capacity: min(n, 1 << 20))
            while out.count < n {
                guard let c = byte() else { break }
                out.append(c)
            }
            return out
        }
    }
}

/// `close`, which a type with a `close()` of its own cannot call by that name.
private func closeSocket(_ fd: Int32) { _ = close(fd) }

/// A port held open but never listened on: every connection to it is refused, and nothing else
/// on the machine can take the port while the test runs, as it could a closed server's.
final class HeldPort {
    private let fd: Int32
    let port: Int

    init() {
        let b = bound()
        fd = b.fd
        port = b.port
    }

    deinit { if fd >= 0 { closeSocket(fd) } }
}

/// A `TinyServer` that records what reaches it and answers as the test says, for the tests that
/// stand a hub up: what the Kotlin tests keep in a synchronized list and a field.
final class FakeHub: @unchecked Sendable {
    private let lock = NSLock()
    private var requests: [Request] = []
    private var answers: (Request) -> Response
    private(set) var server: TinyServer!

    init(_ answer: @escaping (Request) -> Response = { _ in json(200, "{}") }) {
        answers = answer
        server = TinyServer { [unowned self] r in
            self.lock.lock()
            self.requests.append(r)
            let answer = self.answers
            self.lock.unlock()
            return answer(r)
        }
    }

    var url: String { server.url }

    var seen: [Request] {
        lock.lock()
        defer { lock.unlock() }
        return requests
    }

    var answer: (Request) -> Response {
        get {
            lock.lock()
            defer { lock.unlock() }
            return answers
        }
        set {
            lock.lock()
            answers = newValue
            lock.unlock()
        }
    }

    func clear() {
        lock.lock()
        requests.removeAll()
        lock.unlock()
    }

    func close() { server.close() }
}

func json(_ status: Int, _ body: String, headers: [String: String] = [:]) -> Response {
    Response(status, body: Data(body.utf8), headers: ["Content-Type": "application/json"].merging(headers) { _, new in new })
}

/// The error `body` throws; a failure when it throws none.
@discardableResult
func thrown<T>(_ body: @autoclosure () async throws -> T, file: StaticString = #filePath, line: UInt = #line) async -> Error? {
    do {
        _ = try await body()
        XCTFail("nothing was thrown", file: file, line: line)
        return nil
    } catch {
        return error
    }
}

/// The `ApiError` `body` throws; a failure when it throws none, or something else.
func refusal<T>(_ body: @autoclosure () async throws -> T, file: StaticString = #filePath, line: UInt = #line) async -> ApiError? {
    guard let e = await thrown(try await body(), file: file, line: line) else { return nil }
    guard let api = e as? ApiError else {
        XCTFail("not an ApiError: \(e)", file: file, line: line)
        return nil
    }
    return api
}

/// `body` is refused before anything is sent: Kotlin's `IllegalArgumentException`.
func assertInvalid<T>(_ body: @autoclosure () async throws -> T, file: StaticString = #filePath, line: UInt = #line) async {
    guard let e = await thrown(try await body(), file: file, line: line) else { return }
    XCTAssertTrue(e is Api.Invalid || e is Files.Invalid, "not an argument's refusal: \(e)", file: file, line: line)
}
