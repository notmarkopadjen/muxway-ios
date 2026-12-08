import XCTest
@testable import MuxwayProtocol

/// The script's code, read back. The other clients decode the drawn modules with the decoder
/// their app scans with; this package has none (the app scans with the system's), so what is
/// read back here is the text the script puts in the code: its own `--text` where the script
/// and a python3 are at hand, else the same text built the way the script builds it.
final class ConnectQrTests: XCTestCase {
    private let script = ["../scripts/connect-qr.py", "scripts/connect-qr.py"].first { FileManager.default.fileExists(atPath: $0) }
    private let python = ["/usr/bin/python3", "/usr/local/bin/python3", "/opt/homebrew/bin/python3"].first { FileManager.default.isExecutableFile(atPath: $0) }
    private let token = "mxt_0123456789abcdefghijklmnopqrstuvwxyzABCDEFG"

    #if os(macOS) || os(Linux)
    private func run(_ args: [String], stdin: String = "") throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: try XCTUnwrap(python))
        p.arguments = ["-I", try XCTUnwrap(script)] + args
        let input = Pipe(), output = Pipe()
        p.standardInput = input
        p.standardOutput = output
        p.standardError = output
        try p.run()
        input.fileHandleForWriting.write(Data(stdin.utf8))
        try input.fileHandleForWriting.close()
        let out = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        XCTAssertEqual(0, p.terminationStatus, out)
        return out
    }
    #else
    private func run(_ args: [String], stdin: String = "") throws -> String { throw XCTSkip("no processes here") }
    #endif

    /// `urllib.parse.quote` with the script's safe characters kept.
    private func quote(_ s: String, safe: String) -> String {
        let keep = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_.-~".utf8).union(safe.utf8)
        return s.utf8.map { keep.contains($0) ? String(UnicodeScalar($0)) : "%" + (String($0, radix: 16, uppercase: true).count < 2 ? "0" : "") + String($0, radix: 16, uppercase: true) }.joined()
    }

    /// What the code holds for a hub and a token.
    private func text(_ hub: String, _ token: String?, stdin: String = "") throws -> String {
        if script != nil && python != nil {
            return try run([hub] + (token.map { [$0] } ?? []) + ["--text"], stdin: stdin).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return "muxway://connect?hub=\(quote(hub, safe: ":/"))&token=\(quote(token ?? self.token, safe: ""))"
    }

    func testTheCodeDecodesToTheHubAndTheToken() throws {
        let code = Setup.parse(try text("https://hub.example.com", token))
        XCTAssertEqual("https://hub.example.com", code?.hub)
        XCTAssertEqual(token, code?.token)
    }

    func testLongerHubUrlsAndTokensFromStdinStillDecode() throws {
        let hub = "https://tmux.hub.example.com:8443/some/longer/path"
        let code = Setup.parse(try text(hub, nil, stdin: "token phone\n\(token)\nexpires 2027\n"))
        XCTAssertEqual(hub, code?.hub)
        XCTAssertEqual(token, code?.token)
    }

    func testTheDrawnCodeNeverPrintsTheToken() throws {
        try XCTSkipIf(script == nil || python == nil, "the script or python3 is not here")
        let out = try run(["https://hub.example.com", token])
        XCTAssertFalse(out.contains("mxt_"))
        XCTAssertTrue(out.contains("▀") || out.contains("▄") || out.contains("█"))
    }
}
