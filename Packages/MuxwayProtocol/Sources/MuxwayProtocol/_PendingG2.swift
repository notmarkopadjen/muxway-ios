import Foundation

// Stand-ins for what other files of the port own. Each goes when its owner lands; nothing here
// is the port of anything, and nothing else may be added to a stand-in.

// PENDING: Api.kt
/// The one call `Wheel.deliver` makes of the hub's client, so that it builds. The real `Api` is a
/// class; its `mouse` takes the same arguments (and a `client` label after them) and throws `ApiError`.
public protocol Api {
    func mouse(_ address: String, button: String, x: Int, y: Int, count: Int) throws
}

// PENDING: Json.kt
/// The three readers the ported tests of Desk and Groups go through, no more of each than those
/// tests ask: the desk as the hub keeps it and as the client writes it, and of a listed pane its
/// session, talk and mail.
extension Json {
    private static func object(_ body: String) throws -> [String: Any] {
        guard let o = (try? JSONSerialization.jsonObject(with: Data(body.utf8))) as? [String: Any] else { throw ApiError(status: 200, code: "bad_answer") }
        return o
    }

    private static func long(_ x: Any?) -> Int64 { number(x)?.int64Value ?? 0 }

    /// A JSON number, which a boolean is not.
    private static func number(_ x: Any?) -> NSNumber? {
        guard let n = x as? NSNumber, String(cString: n.objCType) != "c" else { return nil }
        return n
    }

    static func desk(_ body: String) throws -> Desk {
        guard let o = try object(body)["desk"] as? [String: Any] else { throw ApiError(status: 200, code: "bad_answer") }
        func addresses(_ name: String, _ max: Int) -> [String] {
            var out: [String] = []
            for a in (o[name] as? [Any] ?? []).compactMap({ $0 as? String }) where Address.valid(a) && !out.contains(a) { out.append(a) }
            return out.count > max ? [] : out
        }
        let named = o["view"] as? String ?? ""
        let view = ["panes", "window", "list"].contains(named) ? named : "panes"
        let panes = view == "panes" ? addresses("panes", Desks.maxPanes) : []
        var arrangement = o["arrangement"] as? String ?? ""
        if !Desks.arrangements.contains(arrangement) { arrangement = "" }
        var tree = treeOf(o["tree"])
        if let t = tree, !Desks.validTree(t, n: panes.count) { tree = nil }
        if tree == nil && arrangement == "custom" { arrangement = "" }
        var weights: [String: [Double]] = [:]
        for (k, v) in o["weights"] as? [String: Any] ?? [:] {
            guard let arr = v as? [Any] else { continue }
            weights[k] = arr.map { number($0)?.doubleValue ?? -1 }
        }
        let window = o["window"] as? String ?? ""
        let focused = o["focused"] as? String ?? ""
        return Desk(
            view: view, panes: panes,
            focused: Address.valid(focused) && (view == "window" || panes.contains(focused)) ? focused : "",
            arrangement: panes.count > 1 ? arrangement : "",
            tree: tree,
            weights: Desks.validWeights(weights) ? weights : [:],
            order: addresses("order", Desks.maxOrder),
            window: view == "window" && windowAddress.matches(window) ? window : "",
            updated: max(long(o["updated"]), 0),
            by: String(Input.printable(o["by"] as? String ?? "").prefix(Desks.maxBy)),
            rev: max(long(o["rev"]), 0)
        )
    }

    private static let windowAddress = Rx("^[a-z0-9-]{1,32}/[A-Za-z0-9._-]{1,64}/[A-Za-z0-9._-]{1,64}$")

    private static func treeOf(_ x: Any?, _ depth: Int = 0) -> WindowLayout.Node? {
        if depth > Desks.maxDepth { return nil }
        if let d = number(x)?.doubleValue { return d == d.rounded(.down) && d >= 0 && d <= 3 ? .leaf(index: Int(d)) : nil }
        guard let o = x as? [String: Any], let kind = o["kind"] as? String, kind == "h" || kind == "v",
              let kids = o["children"] as? [Any], (2...Desks.maxPanes).contains(kids.count) else { return nil }
        var children: [WindowLayout.Node] = []
        for k in kids {
            guard let c = treeOf(k, depth + 1) else { return nil }
            children.append(c)
        }
        return .split(horizontal: kind == "h", children: children, key: o["key"] as? String ?? "")
    }

    static func deskBody(_ d: Desk) -> String {
        var o: [String: Any] = ["view": d.view]
        if d.view == "window" {
            o["window"] = d.window
            if !d.focused.isEmpty { o["focused"] = d.focused }
        } else if d.view == "list" {
            if !d.order.isEmpty { o["order"] = d.order }
        } else {
            o["panes"] = d.panes
            if !d.arrangement.isEmpty { o["arrangement"] = d.arrangement }
            if let t = d.tree { o["tree"] = treeJson(t) }
            if !d.weights.isEmpty { o["weights"] = d.weights }
            if !d.order.isEmpty { o["order"] = d.order }
            if !d.focused.isEmpty { o["focused"] = d.focused }
        }
        guard let data = try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys]) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    private static func treeJson(_ n: WindowLayout.Node) -> Any {
        switch n {
        case .leaf(let index): return index
        case .split(let horizontal, let children, let key):
            return ["kind": horizontal ? "h" : "v", "key": key, "children": children.map { treeJson($0) }] as [String: Any]
        }
    }

    static func panes(_ body: String) throws -> [Pane] {
        let list = try object(body)["panes"] as? [Any] ?? []
        return list.compactMap { $0 as? [String: Any] }.map { o in
            var talk: [Talk] = []
            for t in (o["talk"] as? [Any] ?? []).compactMap({ $0 as? [String: Any] }) {
                if talk.count >= Groups.maxPartners { break }
                let address = t["address"] as? String ?? ""
                let way = t["way"] as? String ?? ""
                if !Address.valid(address) || !Groups.ways.contains(way) { continue }
                talk.append(Talk(address: address, paneId: String((t["pane_id"] as? String ?? "").prefix(16)), at: long(t["at"]), way: way))
            }
            var mail: Mail?
            if let m = o["mail"] as? [String: Any], long(m["unread"]) > 0 { mail = Mail(unread: Int(clamping: long(m["unread"])), at: long(m["at"])) }
            return Pane(host: o["host"] as? String ?? "", address: o["address"] as? String ?? "", session: o["session"] as? String ?? "",
                        windowIndex: 0, window: "", paneIndex: 0, paneId: "", width: 0, height: 0, title: "", command: "", mode: "",
                        alias: "", activity: 0, attention: nil, talk: talk, mail: mail)
        }
    }
}
