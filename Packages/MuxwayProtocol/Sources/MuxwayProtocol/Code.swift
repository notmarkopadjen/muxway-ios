import Foundation

/// Colours for code: a small scanner per language that tells comments, strings, numbers,
/// keywords and names apart, nothing more. A language it does not know is shown plain. The
/// fence's language in Markdown and a file's extension pick the scanner. The browser's `code.ts`.
public enum Code {
    public enum Kind: Sendable { case comment, string, number, keyword, name, punct, text }

    public struct Run: Equatable, Hashable, Sendable {
        public var kind: Kind
        public var text: String
        public init(kind: Kind, text: String) { self.kind = kind; self.text = text }
    }

    private struct Lang {
        let keywords: Set<String>
        let line: [[Unicode.Scalar]]
        let block: [(open: [Unicode.Scalar], close: [Unicode.Scalar])]
        let quotes: Set<Unicode.Scalar>
        // Words before a colon are keys (json, yaml); html: tags and attributes; sh, make, php: $name is a name.
        let keys: Bool
        let tags: Bool
        let dollar: Bool

        init(_ keywords: String, _ line: [String], _ block: [(String, String)], _ quotes: String,
             keys: Bool = false, tags: Bool = false, dollar: Bool = false) {
            self.keywords = Set(JavaText.split(keywords, " ").filter { !$0.isEmpty })
            self.line = line.map { Array($0.unicodeScalars) }
            self.block = block.map { (Array($0.0.unicodeScalars), Array($0.1.unicodeScalars)) }
            self.quotes = Set(quotes.unicodeScalars)
            self.keys = keys; self.tags = tags; self.dollar = dollar
        }
    }

    private static func both(_ s: String) -> String { s + " " + s.uppercased() }
    // Lower, upper and capitalised, for languages that do not care.
    private static func cased(_ s: String) -> String {
        both(s) + " " + JavaText.split(s, " ").map { w -> String in
            guard let first = w.unicodeScalars.first else { return w }
            return String(first).uppercased() + String(w.unicodeScalars.dropFirst())
        }.joined(separator: " ")
    }

    // The browser's table (web/src/term/code.ts), kept the same.
    private static let langs: [String: Lang] = [
        "js": Lang("async await break case catch class const continue debugger default delete do else enum export extends false finally for function if import in instanceof let new null of return static super switch this throw true try typeof undefined var void while with yield", ["//"], [("/*", "*/")], "\"'`"),
        "ts": Lang("abstract any as async await boolean break case catch class const continue declare default delete do else enum export extends false finally for from function if implements import in infer instanceof interface is keyof let namespace never new null number object of override private protected public readonly return satisfies static string super switch symbol this throw true try type typeof undefined unique unknown var void while with yield", ["//"], [("/*", "*/")], "\"'`"),
        "cs": Lang("abstract as async await base bool break byte case catch char checked class const continue decimal default delegate do double else enum event explicit extern false finally fixed float for foreach get goto if implicit in init int interface internal is lock long namespace new null object operator out override params private protected public readonly record ref return sbyte sealed set short sizeof stackalloc static string struct switch this throw true try typeof uint ulong unchecked unsafe ushort using var virtual void volatile where while yield", ["//"], [("/*", "*/")], "\"'"),
        "go": Lang("break case chan const continue default defer else fallthrough false for func go goto if import interface iota map nil package range return select struct switch true type var", ["//"], [("/*", "*/")], "\"`'"),
        "py": Lang("False None True and as assert async await break class continue def del elif else except finally for from global if import in is lambda nonlocal not or pass raise return try while with yield self", ["#"], [("\"\"\"", "\"\"\""), ("'''", "'''")], "\"'"),
        "sh": Lang("if then else elif fi for while until do done case esac in function select return exit export local readonly set unset shift break continue true false", ["#"], [], "\"'", dollar: true),
        "json": Lang("true false null", [], [], "\"", keys: true),
        "yaml": Lang("true false null yes no on off", ["#"], [], "\"'", keys: true),
        "toml": Lang("true false", ["#"], [], "\"'", keys: true),
        "ini": Lang("true false yes no on off", ["#", ";"], [], "\"'", keys: true),
        "sql": Lang(both("select from where and or not in is null as join left right inner outer on group by order having limit offset insert into values update set delete create table drop alter index primary key unique default distinct union all case when then else end exists between like asc desc"), ["--"], [("/*", "*/")], "'\""),
        "css": Lang("important", [], [("/*", "*/")], "\"'", keys: true),
        "rs": Lang("as async await break const continue crate dyn else enum extern false fn for if impl in let loop match mod move mut pub ref return self Self static struct super trait true type unsafe use where while", ["//"], [("/*", "*/")], "\""),
        "java": Lang("abstract assert boolean break byte case catch char class const continue default do double else enum extends final finally float for goto if implements import instanceof int interface long native new null package private protected public return short static strictfp super switch synchronized this throw throws transient true false try void volatile while var record", ["//"], [("/*", "*/")], "\"'"),
        "kt": Lang("abstract as break by catch class companion const constructor continue data do else enum false final finally for fun if import in infix init inline interface internal is lateinit null object open operator out override package private protected public return sealed super suspend this throw true try typealias val var vararg when while", ["//"], [("/*", "*/")], "\"'"),
        "c": Lang("auto break case char const continue default do double else enum extern float for goto if inline int long register return short signed sizeof static struct switch typedef union unsigned void volatile while bool true false nullptr class namespace new delete public private protected template this throw try catch using virtual", ["//"], [("/*", "*/")], "\"'"),
        "html": Lang("", [], [("<!--", "-->")], "\"'", tags: true),
        "rb": Lang("alias and begin break case class def defined? do else elsif end ensure false for if in module next nil not or redo rescue retry return self super then true undef unless until when while yield require attr_accessor attr_reader private public protected", ["#"], [("=begin", "=end")], "\"'"),
        "php": Lang("abstract and array as break callable case catch class clone const continue declare default do echo else elseif empty enddeclare endfor endforeach endif endswitch endwhile extends final finally fn for foreach function global if implements include include_once instanceof insteadof interface isset list match namespace new or print private protected public readonly require require_once return static switch throw trait try unset use var while xor yield true false null", ["//", "#"], [("/*", "*/")], "\"'", dollar: true),
        "lua": Lang("and break do else elseif end false for function goto if in local nil not or repeat return then true until while", ["--"], [("--[[", "]]")], "\"'"),
        "pl": Lang("my our local sub if elsif else unless while until for foreach do last next redo return package use require no print printf die eq ne lt gt le ge and or not shift push pop splice", ["#"], [], "\"'", dollar: true),
        "r": Lang("if else repeat while function for in next break TRUE FALSE NULL Inf NaN NA library require return", ["#"], [], "\"'"),
        "jl": Lang("abstract baremodule begin break catch const continue do else elseif end export false finally for function global if import in let local macro module mutable primitive quote return struct true try type using while", ["#"], [("#=", "=#")], "\""),
        "swift": Lang("associatedtype class deinit enum extension fileprivate func import init inout internal let open operator private precedencegroup protocol public rethrows static struct subscript typealias var break case catch continue default defer do else fallthrough for guard if in repeat return throw switch where while as any await false is nil self Self super throws true try some", ["//"], [("/*", "*/")], "\""),
        "dart": Lang("abstract as assert async await break case catch class const continue covariant default deferred do dynamic else enum export extends extension external factory false final finally for Function get hide if implements import in interface is late library mixin new null on operator part required rethrow return set show static super switch sync this throw true try typedef var void while with yield", ["//"], [("/*", "*/")], "\"'"),
        "scala": Lang("abstract case catch class def do else extends false final finally for forSome if implicit import lazy match new null object override package private protected return sealed super this throw trait true try type val var while with yield given using enum then", ["//"], [("/*", "*/")], "\""),
        "groovy": Lang("abstract as assert boolean break byte case catch char class const continue def default do double else enum extends false final finally float for goto if implements import in instanceof int interface long native new null package private protected public return short static super switch synchronized this threadsafe throw throws transient true try void volatile while apply plugins dependencies implementation testImplementation android", ["//"], [("/*", "*/")], "\"'", dollar: true),
        "hs": Lang("case class data default deriving do else foreign if import in infix infixl infixr instance let module newtype of then type where forall qualified as hiding", ["--"], [("{-", "-}")], "\""),
        "ex": Lang("after and case catch cond def defimpl defmacro defmodule defp defprotocol defstruct do else end false fn for if import in nil not or quote raise receive require rescue true try unless unquote use when with", ["#"], [], "\"'"),
        "erl": Lang("after and andalso band begin bnot bor bsl bsr bxor case catch cond div end fun if let not of or orelse receive rem try when xor module export import record", ["%"], [], "\"'"),
        "ml": Lang("and as assert begin class constraint do done downto else end exception external false for fun function functor if in include inherit initializer lazy let match method module mutable new object of open or private rec sig struct then to true try type val virtual when while with abstract base default delegate elif extern finally global inline interface internal lazy member namespace null override return static use yield", ["//"], [("(*", "*)")], "\""),
        "vb": Lang(cased("addhandler addressof alias and andalso as boolean byref byte byval call case catch cbool cbyte cchar cdate cdbl cdec char cint class clng cobj const continue csbyte cshort csng cstr ctype cuint culng cushort date decimal declare default delegate dim directcast do double each else elseif end enum erase error event exit false finally for friend function get gettype getxmlnamespace global gosub goto handles if implements imports in inherits integer interface is isnot let lib like long loop me mod module mustinherit mustoverride mybase myclass namespace narrowing new next not nothing notinheritable notoverridable object of on operator option optional or orelse overloads overridable overrides paramarray partial private property protected public raiseevent readonly redim rem removehandler resume return sbyte select set shadows shared short single static step stop string structure sub synclock then throw to true try trycast typeof uinteger ulong ushort using variant wend when while widening with withevents writeonly xor"), ["'"], [], "\""),
        "ps1": Lang(both("begin break catch class continue data define do dynamicparam else elseif end enum exit filter finally for foreach from function hidden if in param process return static switch throw trap try until using var while true false null -eq -ne -gt -ge -lt -le -like -notlike -match -notmatch -and -or -not"), ["#"], [("<#", "#>")], "\"'", dollar: true),
        "bat": Lang(both("echo set if else exist not errorlevel goto call exit for in do pause start setlocal endlocal shift cd copy del dir move md rd ren type off on"), ["REM ", "rem ", "::"], [], "\""),
        "zig": Lang("align allowzero and anyframe anytype asm async await break catch comptime const continue defer else enum errdefer error export extern false fn for if inline noalias null or orelse packed pub resume return linksection struct suspend switch test threadlocal true try undefined union unreachable usingnamespace var volatile while", ["//"], [], "\""),
        "nim": Lang("addr and as asm bind block break case cast concept const continue converter defer discard distinct div do elif else end enum except export finally for from func if import in include interface is isnot iterator let macro method mixin mod nil not notin object of or out proc ptr raise ref return shl shr static template try tuple type using var when while xor yield true false", ["#"], [("#[", "]#")], "\""),
        "d": Lang("abstract alias align asm assert auto body bool break byte case cast catch char class const continue dchar debug default delegate delete deprecated do double else enum export extern false final finally float for foreach function goto if immutable import in inout int interface invariant is lazy long mixin module new nothrow null out override package pragma private protected public pure real ref return scope shared short static struct super switch synchronized template this throw true try typeof ubyte uint ulong union unittest ushort version void while with", ["//"], [("/*", "*/")], "\"'"),
        "lisp": Lang("defn defn- def defmacro let let* fn if when cond do loop recur ns require import lambda define defun defvar defparameter setq progn case else true false nil", [";"], [("#|", "|#")], "\""),
        "tex": Lang("begin end section subsection subsubsection chapter documentclass usepackage item", ["%"], [], ""),
        "fortran": Lang(cased("program end subroutine function module use implicit none integer real double precision character logical complex dimension allocatable allocate deallocate do if then else elseif endif enddo call return contains type intent in out inout parameter print write read open close stop continue select case while"), ["!"], [], "\"'"),
        "asm": Lang("section global extern db dw dd dq mov push pop call ret jmp je jne cmp add sub lea xor and or", [";", "#"], [], "\"'"),
        "make": Lang("ifeq ifneq ifdef ifndef else endif include define endef export unexport override vpath", ["#"], [], "\"'", keys: true, dollar: true),
        "dockerfile": Lang(both("from run cmd label maintainer expose env add copy entrypoint volume user workdir arg onbuild stopsignal healthcheck shell as"), ["#"], [], "\"'", dollar: true),
        "cmake": Lang("cmake_minimum_required project add_executable add_library target_link_libraries target_include_directories include set option if else elseif endif foreach endforeach function endfunction macro endmacro message find_package install add_subdirectory ON OFF TRUE FALSE", ["#"], [], "\"", dollar: true),
        "proto": Lang("syntax package import option message enum service rpc returns repeated optional required oneof map reserved stream extend extensions true false double float int32 int64 uint32 uint64 sint32 sint64 fixed32 fixed64 sfixed32 sfixed64 bool string bytes", ["//"], [("/*", "*/")], "\"'"),
        "graphql": Lang("query mutation subscription fragment on type interface union enum input scalar schema extend implements directive repeatable true false null", ["#"], [], "\""),
        "hcl": Lang("resource variable output module provider data locals terraform true false null for in if else each count depends_on", ["#", "//"], [("/*", "*/")], "\"", keys: true),
        "nix": Lang("let in rec with inherit if then else assert import true false null or", ["#"], [("/*", "*/")], "\"", keys: true),
        "http": Lang("GET POST PUT PATCH DELETE HEAD OPTIONS TRACE CONNECT HTTP", ["#", "//"], [], "\"", keys: true),
    ]

    private static let aliases: [String: String] = [
        "javascript": "js", "jsx": "js", "mjs": "js", "cjs": "js", "coffee": "js", "sol": "js", "typescript": "ts", "tsx": "ts",
        "csharp": "cs", "csx": "cs", "golang": "go", "python": "py", "pyi": "py", "pyx": "py", "pxd": "py", "pxi": "py",
        "bash": "sh", "zsh": "sh", "shell": "sh", "fish": "sh", "awk": "sh", "yml": "yaml", "ics": "yaml", "rust": "rs",
        "kotlin": "kt", "kts": "kt", "cpp": "c", "cc": "c", "cxx": "c", "h": "c", "hpp": "c", "hh": "c",
        "hxx": "c", "inl": "c", "cu": "c", "cuh": "c", "m": "c", "mm": "c", "glsl": "c", "hlsl": "c",
        "vert": "c", "frag": "c", "htm": "html", "xhtml": "html", "xml": "html", "svg": "html", "xsd": "html", "xsl": "html",
        "xslt": "html", "dtd": "html", "plist": "html", "cshtml": "html", "razor": "html", "vue": "html", "svelte": "html", "astro": "html",
        "xaml": "html", "axaml": "html", "csproj": "html", "vbproj": "html", "fsproj": "html", "targets": "html", "props": "html", "nuspec": "html",
        "pubxml": "html", "resx": "html", "config": "html", "tpl": "html", "tmpl": "html", "mako": "html", "jinja": "html", "jinja2": "html",
        "j2": "html", "hbs": "html", "mustache": "html", "ejs": "html", "njk": "html", "liquid": "html", "scss": "css", "sass": "css",
        "less": "css", "styl": "css", "cfg": "ini", "conf": "ini", "properties": "ini", "service": "ini", "timer": "ini", "socket": "ini",
        "mount": "ini", "sln": "ini", "lock": "toml", "jsonl": "json", "ndjson": "json", "json5": "json", "jsonc": "json", "geojson": "json",
        "ipynb": "json", "map": "json", "webmanifest": "json", "ruby": "rb", "erb": "rb", "rake": "rb", "gemspec": "rb", "gemfile": "rb",
        "rakefile": "rb", "brewfile": "rb", "vagrantfile": "rb", "perl": "pl", "pm": "pl", "rmd": "r", "julia": "jl", "gradle": "groovy",
        "jenkinsfile": "groovy", "sbt": "scala", "haskell": "hs", "lhs": "hs", "elixir": "ex", "exs": "ex", "erlang": "erl", "hrl": "erl",
        "ocaml": "ml", "mli": "ml", "fs": "ml", "fsx": "ml", "fsi": "ml", "fsharp": "ml", "powershell": "ps1", "psm1": "ps1",
        "psd1": "ps1", "cmd": "bat", "batch": "bat", "cr": "rb", "v": "go", "elm": "hs", "clj": "lisp", "cljs": "lisp",
        "cljc": "lisp", "edn": "lisp", "el": "lisp", "scm": "lisp", "rkt": "lisp", "clojure": "lisp", "wat": "lisp", "latex": "tex",
        "bib": "tex", "f": "fortran", "f90": "fortran", "f95": "fortran", "f03": "fortran", "for": "fortran", "s": "asm", "mk": "make",
        "makefile": "make", "gnumakefile": "make", "docker": "dockerfile", "containerfile": "dockerfile", "tf": "hcl", "tfvars": "hcl", "terraform": "hcl", "gql": "graphql",
        "rest": "http", "protobuf": "proto",
    ]

    /// The scanner for a language name or a file name, if there is one.
    public static func languageOf(_ name: String) -> String? {
        let base = JavaText.afterLast(name, "/")
        let ext = base.unicodeScalars.contains(".") ? JavaText.afterLast(base, ".") : base
        let key = ext.lowercased()
        let lang = aliases[key] ?? key
        return langs[lang] != nil ? lang : nil
    }

    private static func letter(_ c: Unicode.Scalar) -> Bool { ("a"..."z").contains(c) || ("A"..."Z").contains(c) }
    private static func digit(_ c: Unicode.Scalar) -> Bool { ("0"..."9").contains(c) }
    private static func identStart(_ c: Unicode.Scalar) -> Bool { letter(c) || c == "_" || c == "$" || c == "@" }
    private static func ident(_ c: Unicode.Scalar) -> Bool { letter(c) || digit(c) || c == "_" || c == "$" }
    /// A digit of any script of the basic plane, which starts a number.
    private static func anyDigit(_ c: Unicode.Scalar) -> Bool { digit(c) || (c.value > 0x7f && c.value <= 0xffff && c.properties.generalCategory == .decimalNumber) }
    /// The blank of the three patterns below: an ASCII one.
    private static func blank(_ c: Unicode.Scalar) -> Bool { c == " " || (c.value >= 0x09 && c.value <= 0x0d) }

    public static func tokenize(_ lang: String, text source: String) -> [Run] {
        guard let l = langs[lang] else { return [Run(kind: .text, text: source)] }
        let text = Array(source.unicodeScalars)
        var out: [Run] = []
        func push(_ kind: Kind, _ from: Int, _ to: Int) {
            let a = min(max(from, 0), text.count), b = min(max(to, a), text.count)
            if a == b { return }
            let s = JavaText.string(text[a..<b])
            if let last = out.last, last.kind == kind { out[out.count - 1].text += s } else { out.append(Run(kind: kind, text: s)) }
        }
        var i = 0
        let n = text.count
        func at(_ k: Int) -> Unicode.Scalar? { k >= 0 && k < n ? text[k] : nil }
        func startsWith(_ s: [Unicode.Scalar], _ from: Int) -> Bool {
            if from < 0 || from + s.count > n { return false }
            for k in 0..<s.count where text[from + k] != s[k] { return false }
            return true
        }
        func here(_ s: String) -> Bool { startsWith(Array(s.unicodeScalars), i) }
        // The first place at or after `from` where `s` stands, or -1.
        func indexOf(_ s: [Unicode.Scalar], _ from: Int) -> Int {
            var k = max(from, 0)
            while k + s.count <= n {
                if startsWith(s, k) { return k }
                k += 1
            }
            return -1
        }
        // The first character after the blanks at `from`, and where it stands: what the
        // patterns `^\s*:`, `^\s*[:=]` and `^\s*==` of the other clients look at.
        func afterBlanks(_ from: Int) -> Int {
            var k = from
            while k < n && blank(text[k]) { k += 1 }
            return k
        }
        func keyAfter(_ from: Int) -> Bool { at(afterBlanks(from)) == ":" }
        func keyAssign(_ from: Int) -> Bool { let c = at(afterBlanks(from)); return c == ":" || c == "=" }
        func equals(_ from: Int) -> Bool { let k = afterBlanks(from); return at(k) == "=" && at(k + 1) == "=" }
        // Inside an html tag: names are attributes, the first one the tag.
        var inTag = false
        while i < n {
            let c = text[i]
            if let b = l.block.first(where: { startsWith($0.open, i) }) {
                let end = indexOf(b.close, i + b.open.count)
                let stop = end < 0 ? n : end + b.close.count
                push(.comment, i, stop)
                i = stop
                continue
            }
            if let lc = l.line.first(where: { startsWith($0, i) }), !(lc == ["#"] && l.dollar && i > 0 && text[i - 1] == "$") {
                let end = indexOf(["\n"], i)
                let stop = end < 0 ? n : end
                push(.comment, i, stop)
                i = stop
                continue
            }
            if l.quotes.contains(c) && !(c == "'" && (lang == "rs" || lang == "go") && at(i + 2) != "'") {
                var j = i + 1
                while j < n && text[j] != c {
                    if text[j] == "\\" { j += 1 }
                    if j < n && text[j] == "\n" && c != "`" { break }
                    j += 1
                }
                let stop = min(n, j + 1)
                push(l.keys && keyAfter(stop) ? .name : .string, i, stop)
                i = stop
                continue
            }
            if l.tags {
                if c == "<" {
                    let close = here("</") || here("<?") || here("<!")
                    push(.punct, i, i + (close ? 2 : 1))
                    i += close ? 2 : 1
                    var j = i
                    while j < n && ident(text[j]) { j += 1 }
                    push(.keyword, i, j)
                    i = j
                    inTag = true
                    continue
                }
                if inTag && (c == ">" || here("/>") || here("?>")) {
                    let len = c == ">" ? 1 : 2
                    push(.punct, i, i + len)
                    i += len
                    inTag = false
                    continue
                }
                if !inTag {
                    let next = indexOf(["<"], i)
                    let stop = next < 0 ? n : next
                    push(.text, i, stop)
                    i = stop
                    continue
                }
            }
            if anyDigit(c) || (c == "." && at(i + 1).map(anyDigit) == true) {
                var j = i + 1
                while j < n && (letter(text[j]) || digit(text[j]) || text[j] == "_" || text[j] == ".") { j += 1 }
                push(.number, i, j)
                i = j
                continue
            }
            if l.dollar && c == "$" && (at(i + 1) == "{" || at(i + 1) == "(") {
                let end = indexOf([at(i + 1) == "{" ? "}" : ")"], i)
                let stop = end < 0 ? n : end + 1
                push(.name, i, stop)
                i = stop
                continue
            }
            if identStart(c) {
                var j = i + 1
                while j < n && (ident(text[j]) || (lang == "css" && text[j] == "-")) { j += 1 }
                let word = JavaText.string(text[i..<j])
                if l.tags && inTag {
                    push(.name, i, j)
                } else if l.keywords.contains(word) {
                    push(.keyword, i, j)
                } else if l.keys && keyAssign(j) && !equals(j) {
                    push(.name, i, j)
                } else if l.dollar && c == "$" {
                    push(.name, i, j)
                } else {
                    push(.text, i, j)
                }
                i = j
                continue
            }
            push(JavaText.isWhitespace(c) ? .text : .punct, i, i + 1)
            i += 1
        }
        return out
    }

    /// The runs of one text cut into lines, each line its own runs.
    public static func lines(_ runs: [Run]) -> [[Run]] {
        var out: [[Run]] = [[]]
        for r in runs {
            for (k, p) in JavaText.split(r.text, "\n").enumerated() {
                if k > 0 { out.append([]) }
                if !p.isEmpty { out[out.count - 1].append(Run(kind: r.kind, text: p)) }
            }
        }
        return out
    }
}
