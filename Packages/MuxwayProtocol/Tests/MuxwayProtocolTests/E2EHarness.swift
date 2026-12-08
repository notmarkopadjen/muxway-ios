import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import MuxwayProtocol
#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

/// The host every test's agent pairs as.
let testHost = "alice-laptop"

/// What a wait or a helper of the suite throws: the test fails with these words.
struct E2EFailure: Error, CustomStringConvertible {
    let description: String
    init(_ what: String) { description = what }
}

/// Where the suite runs: the core binary and the run directory, both from scripts/e2e.sh.
enum Env {
    static let bin: String? = {
        guard let b = ProcessInfo.processInfo.environment["MUXWAY_BIN"], !b.isEmpty else { return nil }
        var dir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: b, isDirectory: &dir), !dir.boolValue,
              FileManager.default.isExecutableFile(atPath: b) else { return nil }
        return b
    }()

    static let runDir: URL = {
        if let d = ProcessInfo.processInfo.environment["MUXWAY_RUN_DIR"], !d.isEmpty { return URL(fileURLWithPath: d) }
        return tempDir("muxway-ios-run-")
    }()

    static let secrets = Secrets()

    static func logs(_ test: String) -> URL {
        let d = runDir.appendingPathComponent("logs/\(test)")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
}

/// Every secret the suite made: kept for the suite's own search of its logs, and written, one
/// per line, to `<run>/secrets/e2e` for the run's check, which searches every file of the run.
final class Secrets: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [String] = []

    func add(_ s: String) {
        if s.isEmpty { return }
        lock.lock()
        defer { lock.unlock() }
        list.append(s)
        let dir = Env.runDir.appendingPathComponent("secrets")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        chmod(dir.path, 0o700)
        let fd = open(dir.appendingPathComponent("e2e").path, O_WRONLY | O_CREAT | O_APPEND, 0o600)
        if fd < 0 { return }
        let line = Array((s + "\n").utf8)
        _ = write(fd, line, line.count)
        close(fd)
    }

    var all: [String] {
        lock.lock()
        defer { lock.unlock() }
        return list
    }

    var count: Int { all.count }
}

/// A new directory of the owner's alone under the system's temporary one, by its real path:
/// tmux names a pane's directory with the links resolved.
func tempDir(_ prefix: String) -> URL {
    let base = FileManager.default.temporaryDirectory.path
    var template = Array("\(base)/\(prefix)XXXXXX".utf8CString)
    let made: String
    if let p = mkdtemp(&template) {
        made = String(cString: p)
    } else {
        made = "\(base)/\(prefix)\(UUID().uuidString.prefix(8))"
        try? FileManager.default.createDirectory(atPath: made, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
    return URL(fileURLWithPath: canonical(made))
}

/// The path with every link resolved, as the file system names it; the path itself when it is not there.
func canonical(_ path: String) -> String {
    guard let p = realpath(path, nil) else { return path }
    defer { free(p) }
    return String(cString: p)
}

func freePort() -> Int {
    #if canImport(Glibc)
    let kind = Int32(SOCK_STREAM.rawValue)
    #else
    let kind = SOCK_STREAM
    #endif
    let fd = socket(AF_INET, kind, 0)
    if fd < 0 { return 0 }
    defer { close(fd) }
    var addr = sockaddr_in()
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = 0
    addr.sin_addr.s_addr = UInt32(0x7f00_0001).bigEndian
    var len = socklen_t(MemoryLayout<sockaddr_in>.size)
    let ok = withUnsafeMutablePointer(to: &addr) { p in
        p.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, len) == 0 && getsockname(fd, $0, &len) == 0 }
    }
    return ok ? Int(UInt16(bigEndian: addr.sin_port)) : 0
}

/// Waits for `ok`, asked every tenth of a second; for the harness, which is not async.
func waitFor(_ what: String, seconds: Int = 15, ok: () throws -> Bool) throws {
    let end = Date().addingTimeInterval(TimeInterval(seconds))
    while Date() < end {
        if try ok() { return }
        Thread.sleep(forTimeInterval: 0.1)
    }
    throw E2EFailure("timed out waiting for \(what)")
}

/// The same for a test, whose question is often a call to the hub.
func waitFor(_ what: String, seconds: Int = 15, ok: () async throws -> Bool) async throws {
    let end = Date().addingTimeInterval(TimeInterval(seconds))
    while Date() < end {
        if try await ok() { return }
        try await Task.sleep(nanoseconds: 100_000_000)
    }
    throw E2EFailure("timed out waiting for \(what)")
}

/// A child process, started and watched with `posix_spawn` and `waitpid`. Foundation's
/// `Process` is not used: on Linux it learns of a child's end through a descriptor the child
/// inherits and a run loop on the launching thread, and inside this suite its
/// `waitUntilExit` stopped returning once a long-lived child (the hub) was running.
final class Child: @unchecked Sendable {
    let processIdentifier: pid_t
    private let lock = NSLock()
    private var status: Int32?

    fileprivate init(_ pid: pid_t) { processIdentifier = pid }

    /// The exit code once the child has ended (128 + the signal for one that was killed), else nil.
    func poll() -> Int32? {
        lock.lock(); defer { lock.unlock() }
        if let status { return status }
        var raw: Int32 = 0
        let r = waitpid(processIdentifier, &raw, WNOHANG)
        if r == processIdentifier {
            status = raw & 0x7f == 0 ? (raw >> 8) & 0xff : 128 + (raw & 0x7f)
        } else if r < 0 && errno == ECHILD {
            status = -1
        }
        return status
    }

    var isRunning: Bool { poll() == nil }
    var terminationStatus: Int32 { poll() ?? -1 }
    func terminate() { kill(processIdentifier, SIGTERM) }

    /// Waits for the end; false when the deadline passed first.
    func wait(seconds: TimeInterval) -> Bool {
        let until = Date().addingTimeInterval(seconds)
        while isRunning {
            if Date() >= until { return false }
            usleep(20_000)
        }
        return true
    }
}

/// Starts `argv` with its output on the two descriptors and nothing on its input. A shell
/// closes every other inherited descriptor first, so a daemon the command leaves behind (tmux
/// starting its server, the agent starting a session) holds nothing of the test runner's:
/// neither a pipe someone reads to its end, nor the runner's own output.
func launch(_ argv: [String], env extra: [String: String] = [:], out: Int32, err: Int32) throws -> Child {
    let prelude = "if [ -d /proc/$$/fd ]; then for f in /proc/$$/fd/*; do n=${f##*/}; case $n in 0|1|2|255) ;; *) eval \"exec $n>&-\" 2>/dev/null ;; esac; done; fi; exec \"$@\""
    let args = ["/bin/bash", "-c", prelude, "sh"] + (argv.first?.hasPrefix("/") == true ? argv : ["/usr/bin/env"] + argv)
    var environment = ProcessInfo.processInfo.environment
    // The suite's tmux servers are its own: nothing of a tmux the runner may sit in is passed on.
    environment["TMUX"] = nil
    environment["TMUX_PANE"] = nil
    for (k, v) in extra { environment[k] = v }
    #if canImport(Glibc)
    var actions = posix_spawn_file_actions_t()
    #else
    var actions: posix_spawn_file_actions_t?
    #endif
    posix_spawn_file_actions_init(&actions)
    defer { posix_spawn_file_actions_destroy(&actions) }
    posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
    posix_spawn_file_actions_adddup2(&actions, out, 1)
    posix_spawn_file_actions_adddup2(&actions, err, 2)
    var cArgs: [UnsafeMutablePointer<CChar>?] = args.map { strdup($0) } + [nil]
    var cEnv: [UnsafeMutablePointer<CChar>?] = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
    defer {
        for p in cArgs { free(p) }
        for p in cEnv { free(p) }
    }
    // Signals as a login shell would have them: nothing ignored, nothing blocked. A pane's shell
    // inherits these through tmux, and a program started there must die of a Ctrl+C.
    #if canImport(Glibc)
    var attr = posix_spawnattr_t()
    #else
    var attr: posix_spawnattr_t?
    #endif
    posix_spawnattr_init(&attr)
    defer { posix_spawnattr_destroy(&attr) }
    var all = sigset_t(), none = sigset_t()
    sigfillset(&all)
    sigemptyset(&none)
    posix_spawnattr_setsigdefault(&attr, &all)
    posix_spawnattr_setsigmask(&attr, &none)
    posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK))
    var pid: pid_t = 0
    let rc = posix_spawn(&pid, "/bin/bash", &actions, &attr, &cArgs, &cEnv)
    if rc != 0 { throw E2EFailure("could not start \(argv.first ?? "?"): errno \(rc)") }
    return Child(pid)
}

/// One command run to its end: its exit code and what it printed. A name that is no path is
/// looked up on the PATH. With `merge` the errors come on the output, as a terminal shows them.
/// A command that has not ended after `seconds` is killed and the call fails, saying which.
func exec(_ argv: [String], env extra: [String: String] = [:], merge: Bool = false, seconds: TimeInterval = 30) throws -> (status: Int32, out: String, err: String) {
    guard argv.first != nil else { throw E2EFailure("nothing to run") }
    // Output goes to files, not pipes: nothing has to be read while the command runs.
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("mxw-exec-\(UUID().uuidString)")
    let outFile = base.appendingPathExtension("out"), errFile = base.appendingPathExtension("err")
    let outFd = open(outFile.path, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
    let errFd = merge ? outFd : open(errFile.path, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
    defer {
        close(outFd)
        if !merge { close(errFd) }
        try? FileManager.default.removeItem(at: outFile)
        try? FileManager.default.removeItem(at: errFile)
    }
    guard outFd >= 0, errFd >= 0 else { throw E2EFailure("no file for the output of \(argv[0])") }
    let child = try launch(argv, env: extra, out: outFd, err: errFd)
    if !child.wait(seconds: seconds) {
        kill(child.processIdentifier, SIGKILL)
        _ = child.wait(seconds: 5)
        throw E2EFailure("\(argv.prefix(4).joined(separator: " ")) had not ended after \(Int(seconds)) s")
    }
    let printed = (try? Data(contentsOf: outFile)) ?? Data()
    let errors = (try? Data(contentsOf: errFile)) ?? Data()
    return (child.terminationStatus, String(decoding: printed, as: UTF8.self), String(decoding: errors, as: UTF8.self))
}

private func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

/// The C `close`, under a name no method here shadows.
private func closeFd(_ fd: Int32) { close(fd) }

/// A file to append to, as a process's output: its descriptor, or /dev/null's.
private func appending(_ file: URL) -> Int32 {
    let fd = open(file.path, O_WRONLY | O_CREAT | O_APPEND, 0o644)
    return fd >= 0 ? fd : open("/dev/null", O_WRONLY)
}

/// Ends a process: asked first, killed when it has not gone in five seconds.
private func end(_ p: Child, kill now: Bool = false) {
    if !p.isRunning { return }
    if now {
        kill(p.processIdentifier, SIGKILL)
    } else {
        p.terminate()
        let until = Date().addingTimeInterval(5)
        while p.isRunning && Date() < until { Thread.sleep(forTimeInterval: 0.05) }
        if p.isRunning { kill(p.processIdentifier, SIGKILL) }
    }
    let until = Date().addingTimeInterval(5)
    while p.isRunning && Date() < until { Thread.sleep(forTimeInterval: 0.05) }
}

/// Hub, agent and a throwaway tmux server for one test.
final class Core: @unchecked Sendable {
    private let logs: URL
    private let bin: String
    let dir: URL
    let port: Int
    let url: String
    /// The name of the test's own tmux server (`tmux -L`).
    let tmux: String
    private var procs: [(name: String, process: Child)] = []
    private var closed = false
    let hubDir: URL
    let agentDir: URL

    init(_ logs: URL) {
        self.logs = logs
        bin = Env.bin ?? ""
        dir = tempDir("mxw-")
        port = freePort()
        url = "http://127.0.0.1:\(port)"
        tmux = "mxw-ios-\(port)-\(UUID().uuidString.lowercased().prefix(6))"
        hubDir = dir.appendingPathComponent("hub")
        agentDir = dir.appendingPathComponent("agent")
    }

    @discardableResult
    func cli(_ args: String...) throws -> String { try cli(args) }

    @discardableResult
    func cli(_ args: [String]) throws -> String {
        let r = try exec([bin] + args)
        if r.status != 0 { throw E2EFailure("muxway \(args.prefix(3).joined(separator: " ")): \(trimmed(r.err))") }
        return trimmed(r.out)
    }

    private func spawn(_ name: String, _ args: [String]) throws {
        let log = appending(logs.appendingPathComponent("\(name).log"))
        defer { closeFd(log) }
        let p = try launch([bin] + args, out: log, err: log)
        procs.append((name, p))
    }

    func stop(_ name: String) {
        guard let i = procs.firstIndex(where: { $0.name == name }) else { return }
        end(procs.remove(at: i).process)
    }

    @discardableResult
    func tmux(_ args: String...) -> String { tmux(args) }

    @discardableResult
    func tmux(_ args: [String]) -> String {
        guard let r = try? exec(["tmux", "-L", tmux] + args, merge: true) else { return "" }
        return trimmed(r.out)
    }

    @discardableResult
    func start(expose: String? = "--write", allowSessions: Bool = false, sttUrl: String? = nil, allowClose: Bool = false,
               inbox: Bool = false, preview: URL? = nil) throws -> Core {
        let shell = "env -i PATH=/usr/bin:/bin TERM=xterm LANG=C.UTF-8 PS1='$ ' bash --norc --noprofile"
        tmux("-f", "/dev/null", "new-session", "-d", "-s", "work", "-n", "shell", "-x", "80", "-y", "24", shell)
        // Panes and sessions made later get the same clean shell.
        tmux("set-option", "-g", "default-command", shell)
        tmux("select-pane", "-t", "work:0.0", "-T", "test-pane")
        var hub = ["hub", "serve", "--dir", hubDir.path, "--listen", "127.0.0.1:\(port)", "--public-url", url]
        if let sttUrl { hub += ["--stt-url", sttUrl] }
        try spawn("hub", hub)
        let socket = hubDir.appendingPathComponent("admin.sock").path
        try waitFor("hub") { FileManager.default.fileExists(atPath: socket) }
        let code = try cli("hub", "pair-code", "--dir", hubDir.path, "--host", testHost)
        try cli("agent", "pair", "--dir", agentDir.path, code)
        try startAgent(allowSessions: allowSessions, allowClose: allowClose, inbox: inbox, preview: preview)
        var args = ["expose", "--tmux-name", tmux, "-t", "work:0.0"]
        if let expose { args.append(expose) }
        try cli(args)
        return self
    }

    func startAgent(allowSessions: Bool = false, allowClose: Bool = false, inbox: Bool = false, preview: URL? = nil) throws {
        var args = ["agent", "run", "--dir", agentDir.path, "--tmux-name", tmux]
        if allowSessions { args.append("--allow-sessions") }
        if allowClose { args.append("--allow-close") }
        if inbox { args += ["--inbox", "default"] }
        if let preview { args += ["--preview", preview.path] }
        try spawn("agent", args)
        try waitFor("agent online") { try cli("hub", "agents", "--dir", hubDir.path).contains("\(testHost)\tonline") }
    }

    /// The command-line client as a pane's process runs it: the hub and the token in the environment, the pane's id as tmux sets it.
    func client(_ tok: String, pane: String, _ args: String...) throws -> String {
        let r = try exec([bin, "client"] + args, env: ["MUXWAY_HUB": url, "MUXWAY_TOKEN": tok, "TMUX_PANE": pane, "MUXWAY_DIR": ""])
        if r.status != 0 { throw E2EFailure("muxway client \(args.prefix(2).joined(separator: " ")): \(trimmed(r.err))") }
        return trimmed(r.out)
    }

    /// `muxway mail` as the process in `pane` reads it, over the agent's socket; what it printed.
    func readMail(_ pane: String, _ args: String...) throws -> String {
        try cli(["mail"] + args + ["--dir", agentDir.path, "--pane", pane])
    }

    func token(read: String = "\(testHost)/*", write: String? = "\(testHost)/*") throws -> String {
        var args = ["hub", "token", "create", "--dir", hubDir.path, "--name", "phone", "--read", read]
        if let write { args += ["--write", write] }
        let tok = try cli(args)
        Env.secrets.add(tok)
        return tok
    }

    func revokeAll() throws {
        let listed = try cli("hub", "token", "list", "--dir", hubDir.path)
        for line in listed.split(whereSeparator: { $0 == "\n" || $0 == "\r\n" }).dropFirst() {
            guard let id = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).first else { continue }
            try cli("hub", "token", "revoke", "--dir", hubDir.path, String(id))
        }
    }

    /// The shell of a pane into `dir`, waited for.
    func cdTo(_ target: String, _ dir: URL) throws {
        tmux("send-keys", "-t", target, "cd \(dir.path)", "Enter")
        try waitFor("the shell in \(dir.lastPathComponent)") {
            tmux("display-message", "-p", "-t", target, "#{pane_current_path}") == dir.path
        }
    }

    /// Where the agent writes files when it runs with `--inbox default`.
    var inbox: URL { agentDir.appendingPathComponent("inbox") }

    func paneId() -> String { tmux("display-message", "-p", "-t", "work:0.0", "#{pane_id}") }

    func pane() -> String { tmux("capture-pane", "-p", "-t", "work:0.0") }

    func command() -> String { tmux("display-message", "-p", "-t", "work:0.0", "#{pane_current_command}") }

    func width() -> Int { Int(tmux("display-message", "-p", "-t", "work:0.0", "#{pane_width}")) ?? -1 }

    func zoomed() -> Bool { tmux("display-message", "-p", "-t", "work:0.0", "#{window_zoomed_flag}") == "1" }

    /// tmux's layout string for the first window, and a pane's size as `WxH`.
    func layout() -> String { tmux("display-message", "-p", "-t", "work:0", "#{window_layout}") }

    func size(_ target: String) -> String { tmux("display-message", "-p", "-t", target, "#{pane_width}x#{pane_height}") }

    /// Whether the first window is sized by hand (a fit holds it) rather than by its clients.
    func manual() -> Bool { tmux("show-options", "-wv", "-t", "work:0", "window-size") == "manual" }

    @discardableResult
    func notify(_ kind: String, text: String, pane: String? = nil) throws -> String {
        try cli("notify", "--dir", agentDir.path, "--pane", pane ?? paneId(), "--kind", kind, "--text", text)
    }

    /// `muxway ask` in a pane, waiting for a client's answer; `Ask.wait` gives its exit code and what it printed.
    func ask(_ pane: String, text: String, _ choices: String..., timeout: String = "60s") throws -> Ask {
        var args = ["ask", "--dir", agentDir.path, "--pane", pane, "--text", text, "--timeout", timeout]
        for c in choices { args += ["--choice", c] }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("mxw-ask-\(UUID().uuidString).out")
        let outFd = open(out.path, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        let errFd = appending(logs.appendingPathComponent("ask.log"))
        defer { closeFd(outFd); closeFd(errFd) }
        let p = try launch([bin] + args, out: outFd, err: errFd)
        return Ask(p, out)
    }

    func close() {
        if closed { return }
        closed = true
        for name in procs.map({ $0.name }) { stop(name) }
        tmux("kill-server")
        for key in ["hub/hub.key", "agent/agent.key"] {
            if let data = FileManager.default.contents(atPath: dir.appendingPathComponent(key).path) {
                Env.secrets.add(trimmed(String(decoding: data, as: UTF8.self)))
            }
        }
        try? FileManager.default.removeItem(at: dir)
    }
}

final class Ask: @unchecked Sendable {
    private let process: Child
    private let out: URL

    fileprivate init(_ process: Child, _ out: URL) {
        self.process = process
        self.out = out
    }

    var alive: Bool { process.isRunning }

    /// The exit code and stdout once the ask ended; -1 when it is still waiting after `seconds`.
    func wait(_ seconds: Int = 15) -> (code: Int, out: String) {
        let until = Date().addingTimeInterval(TimeInterval(seconds))
        while process.isRunning && Date() < until { Thread.sleep(forTimeInterval: 0.05) }
        if process.isRunning { return (-1, "") }
        let printed = (try? Data(contentsOf: out)) ?? Data()
        try? FileManager.default.removeItem(at: out)
        return (Int(process.terminationStatus), trimmed(String(decoding: printed, as: UTF8.self)))
    }

    func kill() { end(process, kill: true) }
}

/// Git in `dir` as a made-up person, with no configuration of the machine's.
func git(_ dir: URL, _ args: String...) throws {
    let r = try exec(["git", "-C", dir.path] + args, env: [
        "GIT_AUTHOR_NAME": "alice", "GIT_AUTHOR_EMAIL": "alice@example.com", "GIT_COMMITTER_NAME": "alice",
        "GIT_COMMITTER_EMAIL": "alice@example.com", "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1",
    ], merge: true)
    if r.status != 0 { throw E2EFailure("git \(args.joined(separator: " ")): \(r.out)") }
}

/// Writes `s` as the file `p` under `dir`, making the directories on the way.
func writeFile(_ dir: URL, _ p: String, _ s: String) throws {
    let f = dir.appendingPathComponent(p)
    try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(s.utf8).write(to: f)
}

/// A repository with a trail of changes, as the core's own test makes it: one of each kind, odd names included.
func gitRepo(_ dir: URL) throws {
    let fm = FileManager.default
    try writeFile(dir, "src/a.go", "package a\n")
    try writeFile(dir, "src/gone.go", "package gone\n")
    try writeFile(dir, "src/old.go", "package old\n")
    try writeFile(dir, "src/same.go", "package same\n")
    try git(dir, "init", "-q", "-b", "main")
    try git(dir, "add", ".")
    try git(dir, "commit", "-q", "-m", "first")
    try writeFile(dir, "src/a.go", "package a\n\nfunc A() {}\n")
    try fm.removeItem(at: dir.appendingPathComponent("src/gone.go"))
    try writeFile(dir, "src/new.go", "package new\n")
    try writeFile(dir, "notes.txt", "loose\n")
    try writeFile(dir, "with space.txt", "space\n")
    try fm.moveItem(at: dir.appendingPathComponent("src/old.go"), to: dir.appendingPathComponent("src/moved.go"))
    try git(dir, "add", "src/new.go", "src/old.go", "src/moved.go")
}

/// An answer to a request the suite made itself, header names in lower case.
struct Answer: Sendable {
    let status: Int
    let headers: [String: String]
    let body: Data

    func header(_ name: String) -> String? { headers[name.lowercased()] }
    var text: String { String(decoding: body, as: UTF8.self) }
}

/// The suite's own requests, as a hostile or odd client would send them, and the relay's to the
/// hub. They go to loopback and nowhere else; no cookie is kept and no redirect followed.
enum Http {
    private final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c, delegate: NoRedirect(), delegateQueue: nil)
    }()

    static func send(_ method: String, _ url: String, headers: [String: String] = [:], body: Data? = nil, timeout: TimeInterval = 60,
                     done: @escaping @Sendable (Answer?) -> Void) {
        guard url.hasPrefix("http://127.0.0.1:"), let u = URL(string: url) else {
            done(nil)
            return
        }
        var r = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        r.httpMethod = method
        r.httpShouldHandleCookies = false
        for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
        if let body { r.httpBody = body }
        session.dataTask(with: r) { data, response, _ in
            guard let http = response as? HTTPURLResponse else {
                done(nil)
                return
            }
            var named: [String: String] = [:]
            for (k, v) in http.allHeaderFields { named["\(k)".lowercased()] = "\(v)" }
            done(Answer(status: http.statusCode, headers: named, body: data ?? Data()))
        }.resume()
    }

    /// For a thread that is no task's: the relay's.
    static func sync(_ method: String, _ url: String, headers: [String: String] = [:], body: Data? = nil, timeout: TimeInterval = 60) -> Answer? {
        let got = Got()
        let wait = DispatchSemaphore(value: 0)
        send(method, url, headers: headers, body: body, timeout: timeout) { a in
            got.answer = a
            wait.signal()
        }
        wait.wait()
        return got.answer
    }

    static func call(_ method: String, _ url: String, headers: [String: String] = [:], body: Data? = nil) async throws -> Answer {
        let answer: Answer? = await withCheckedContinuation { c in
            send(method, url, headers: headers, body: body) { c.resume(returning: $0) }
        }
        guard let answer else { throw E2EFailure("no answer to \(method) \(url.prefix(60))") }
        return answer
    }

    private final class Got: @unchecked Sendable { var answer: Answer? }
}

struct Seen: Sendable {
    let method: String
    /// The request's target as it was sent, its query included.
    let path: String
    let headers: [String: String]
}

/// A recording proxy in front of the hub, like a reverse proxy a user might run.
/// Modes make it misbehave on purpose for the security tests.
final class Relay: @unchecked Sendable {
    private let hub: String
    private let log: URL
    private let lock = NSLock()
    private var current = "normal"
    private var requests: [Seen] = []
    private(set) var server: TinyServer!

    init(_ hub: String, _ logs: URL) {
        self.hub = hub
        log = logs.appendingPathComponent("relay.log")
        server = TinyServer { [weak self] r in self?.handle(r) ?? Response(500) }
    }

    var url: String { server.url }

    var mode: String {
        get {
            lock.lock()
            defer { lock.unlock() }
            return current
        }
        set {
            lock.lock()
            current = newValue
            lock.unlock()
        }
    }

    var seen: [Seen] {
        lock.lock()
        defer { lock.unlock() }
        return requests
    }

    func clear() {
        lock.lock()
        requests.removeAll()
        lock.unlock()
    }

    private func handle(_ r: Request) -> Response {
        lock.lock()
        requests.append(Seen(method: r.method, path: r.uri, headers: r.headers))
        let mode = current
        lock.unlock()
        let line = "\(r.method) \(r.uri) headers=[\(r.headers.keys.sorted().joined(separator: ", "))] body=\(r.body.count)\n"
        let out = appending(log)
        _ = line.withCString { write(out, $0, strlen($0)) }
        closeFd(out)
        let reading = r.method == "GET" && r.path.hasPrefix("/v1/panes/")
        let json = ["Content-Type": "application/json"]
        if reading {
            switch mode {
            case "big":
                var body = Data("{\"pane\":{},\"content\":\"".utf8)
                body.append(Data(repeating: 0x78, count: 10 << 20))
                body.append(Data("\"}".utf8))
                return Response(200, body: body, headers: json)
            case "garbage":
                return Response(200, body: Data([0x6f, 0x6b, 0x20, 0xff, 0xfe, 0x1b, 0x5b, 0x33, 0x31, 0x6d, 0x07, 0x00, 0x0a]), headers: json)
            case "html":
                return Response(200, body: Data("<html>gateway</html>".utf8), headers: ["Content-Type": "text/html"])
            case "control":
                let body = "{\"pane\":{\"address\":\"\(testHost)/work/0.0\",\"mode\":\"write\"},\"content\":\"ok \\u001b[31mred\\u0007 \\u0000nul\\r\\nend\\n\"}"
                return Response(200, body: Data(body.utf8), headers: json)
            default:
                break
            }
        }
        var headers: [String: String] = [:]
        for (k, v) in r.headers where !["host", "connection", "content-length"].contains(k) { headers[k] = v }
        guard let a = Http.sync(r.method, hub + r.uri, headers: headers, body: r.body.isEmpty ? nil : r.body) else {
            return Response(500, body: Data("no answer from the hub".utf8))
        }
        var back: [String: String] = [:]
        if let v = a.header("ETag") { back["ETag"] = v }
        if let v = a.header("Content-Type") { back["Content-Type"] = v }
        if let v = a.header("Muxway-File") { back["Muxway-File"] = v }
        return Response(a.status, body: a.body, headers: back)
    }

    func close() { server.close() }
}
