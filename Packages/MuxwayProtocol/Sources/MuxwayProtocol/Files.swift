import Foundation

/// A file for the program in a pane, as the host's inbox takes it: any type, 8 MiB at most, one
/// multipart part. A known type is named by its mime or the name's extension and checked by the
/// host; anything else goes as bytes under the extension the name ends in, when that is one
/// short lowercase word, which is all of the phone's name that travels. The browser's rules.
public enum Files {
    public static let maxBytes = 8 << 20

    /// What the status line shows of a file's name.
    public static let maxName = 60

    /// What any other file goes as.
    public static let octet = "application/octet-stream"

    private static let known: [(ext: String, mime: String)] = [
        ("png", "image/png"), ("jpg", "image/jpeg"), ("jpeg", "image/jpeg"), ("gif", "image/gif"), ("webp", "image/webp"),
        ("pdf", "application/pdf"), ("txt", "text/plain"), ("md", "text/markdown"), ("json", "application/json"),
        ("zip", "application/zip"),
    ]

    /// The types the host knows, by the name's extension.
    public static let types: [String: String] = Dictionary(known.map { ($0.ext, $0.mime) }, uniquingKeysWith: { a, _ in a })

    /// The known types, each once.
    public static let mimes: [String] = known.reduce(into: []) { out, t in if !out.contains(t.mime) { out.append(t.mime) } }

    /// The extension a host takes from a name: one short lowercase word.
    public static let ext = Rx("[a-z0-9]{1,8}")

    /// The type to send: `mime` when it is a known one, else the one `name`'s extension names, else bytes.
    public static func type(_ mime: String?, name: String?) -> String {
        if let mime {
            let m = JavaText.trim(JavaText.split(mime, ";")[0]).lowercased()
            if mimes.contains(m) { return m }
        }
        return ext(name).flatMap { types[$0] } ?? octet
    }

    /// The extension `name` ends in, lowercased, when it is a word the host takes; nil otherwise.
    public static func ext(_ name: String?) -> String? {
        guard let name else { return nil }
        let n = Array(name.unicodeScalars)
        guard let dot = n.lastIndex(of: "."), dot >= 1, dot != n.count - 1 else { return nil }
        let e = JavaText.string(n[(dot + 1)...]).lowercased()
        return Files.ext.matches(e) ? e : nil
    }

    public static func fits(_ bytes: Int64) -> Bool { bytes >= 0 && bytes <= Int64(maxBytes) }

    /// What refuses a file over the cap, with its size said: `too large: 41.0 MiB of 8.0 MiB`.
    public static func tooLarge(_ bytes: Int64) -> String { "too large: \(size(bytes)) of \(size(Int64(maxBytes)))" }

    public static func size(_ n: Int64) -> String {
        if n < 1024 { return "\(n) B" }
        if n < 1 << 20 { return tenths(n, 10) + " KiB" }
        return tenths(n, 20) + " MiB"
    }

    /// `n / 2^shift` to one decimal, a half rounded up as the other clients' formatter does.
    private static func tenths(_ n: Int64, _ shift: Int64) -> String {
        if n >= 1 << 53 { return String(format: "%.1f", Double(n) / Double(Int64(1) << shift)) }
        let t = (n * 10 + (Int64(1) << (shift - 1))) >> shift
        return "\(t / 10).\(t % 10)"
    }

    /// A name fit for the status line: printable, cut.
    public static func shown(_ name: String?) -> String {
        let n = JavaText.trim(Input.printable(name ?? ""))
        if n.isEmpty { return "file" }
        return n.utf16.count > maxName ? JavaText.take(n, maxName - 1) + "…" : n
    }

    public static func progress(_ name: String, bytes: Int64) -> String { "⇪ \(shown(name)) · \(size(bytes))…" }

    /// The path appended to the line, after a space when something is there, and a space after it.
    public static func onLine(_ line: String, path: String) -> String {
        let last = line.unicodeScalars.last
        let sep = last == nil || last == " " || last == "\n" ? "" : " "
        return "\(line)\(sep)\(path) "
    }

    public struct Multipart: Equatable, Sendable {
        public var contentType: String
        public var body: Data
        public init(contentType: String, body: Data) { self.contentType = contentType; self.body = body }
    }

    /// What `multipart` refuses: a type the host does not know, an extension that is no short
    /// lowercase word, more than the host takes, a boundary that is not 16 to 70 letters and digits.
    public enum Invalid: Error, Equatable, Sendable { case type, ext, tooLarge, boundary }

    /// The request body: one part named `file` of `type`, called `file`, or `file.<ext>` for the
    /// host to name a file of a kind it does not know; the phone's own name goes no further.
    /// A `boundary` of nil is a random one.
    public static func multipart(_ data: Data, type: String, ext: String? = nil, boundary: String? = nil) throws -> Multipart {
        let boundary = boundary ?? randomBoundary()
        guard mimes.contains(type) || type == octet else { throw Invalid.type }
        if let ext, !Files.ext.matches(ext) { throw Invalid.ext }
        guard data.count <= maxBytes else { throw Invalid.tooLarge }
        guard (16...70).contains(boundary.unicodeScalars.count), boundary.unicodeScalars.allSatisfy({ alphabet.contains($0) }) else { throw Invalid.boundary }
        let name = ext.map { "file.\($0)" } ?? "file"
        var body = Data(capacity: data.count + 256)
        body.append(contentsOf: Array("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(name)\"\r\nContent-Type: \(type)\r\n\r\n".utf8))
        body.append(data)
        body.append(contentsOf: Array("\r\n--\(boundary)--\r\n".utf8))
        return Multipart(contentType: "multipart/form-data; boundary=\(boundary)", body: body)
    }

    private static let alphabet: [Unicode.Scalar] = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789".unicodeScalars)

    private static func randomBoundary() -> String {
        var rnd = SystemRandomNumberGenerator()
        return JavaText.string((0..<32).map { _ in alphabet[Int.random(in: 0..<alphabet.count, using: &rnd)] })
    }
}

/// Where a file went on the host, and how many bytes the hub took.
public struct Sent: Equatable, Hashable, Sendable {
    public var path: String
    public var bytes: Int64
    public init(path: String, bytes: Int64) { self.path = path; self.bytes = bytes }
}
