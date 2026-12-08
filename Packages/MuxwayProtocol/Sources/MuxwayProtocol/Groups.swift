import Foundation

/// Groups: panes that talked to each other in the last ten minutes, the partners of partners
/// too, from the listing's `talk` alone, as the web draws them. Keys are the app's (see `Keys`),
/// a partner joined with its pane's hub, so two hubs never form one group. A group is numbered
/// by its first member in the panes' order, so numbers are stable while the order is.
public enum Groups {
    public static let maxPartners = 64
    public static let ways: Set<String> = ["to", "from", "both"]

    /// One stretch of rows that share a group (`group` nil outside any), for one frame per stretch.
    public struct Run<T> {
        public var group: Int?
        public var rows: [T]
        public init(group: Int?, rows: [T]) { self.group = group; self.rows = rows }
    }

    public static func of(_ panes: [Pane]) -> [String: Int] {
        var parent: [String: String] = [:]
        func find(_ a: String) -> String {
            var r = a
            while true {
                guard let p = parent[r], p != r else { return r }
                r = p
            }
        }
        func union(_ a: String, _ b: String) {
            if parent[a] == nil { parent[a] = a }
            if parent[b] == nil { parent[b] = b }
            let ra = find(a)
            let rb = find(b)
            if ra != rb { parent[rb] = ra }
        }
        for p in panes { for t in p.talk { union(p.key, Keys.make(p.hub, t.address)) } }
        if parent.isEmpty { return [:] }
        // A pane whose partners are all out of the listing forms no group.
        var members: [String: Int] = [:]
        for p in panes where parent[p.key] != nil { members[find(p.key), default: 0] += 1 }
        var numbers: [String: Int] = [:]
        var groups: [String: Int] = [:]
        for p in panes {
            if parent[p.key] == nil { continue }
            let root = find(p.key)
            if (members[root] ?? 0) < 2 { continue }
            if numbers[root] == nil { numbers[root] = numbers.count + 1 }
            groups[p.key] = numbers[root]
        }
        return groups
    }

    /// The members of a group side by side after the group's first member; everything else keeps its place.
    public static func pullTogether<T>(_ rows: [T], groups: [String: Int], key: (T) -> String) -> [T] {
        var out: [T] = []
        out.reserveCapacity(rows.count)
        var done = Set<String>()
        for r in rows {
            let k = key(r)
            if !done.insert(k).inserted { continue }
            out.append(r)
            guard let g = groups[k] else { continue }
            for s in rows {
                let sk = key(s)
                if !done.contains(sk) && groups[sk] == g { out.append(s); done.insert(sk) }
            }
        }
        return out
    }

    /// The strip: the awake rows pulled together and cut into runs, then the parked rows, each a run of its own outside any frame.
    public static func strip<T>(_ rows: [T], groups: [String: Int], key: (T) -> String, parked: (T) -> Bool) -> [Run<T>] {
        runs(pullTogether(rows.filter { !parked($0) }, groups: groups, key: key), groups: groups, key: key)
            + rows.filter(parked).map { Run(group: nil, rows: [$0]) }
    }

    /// The rows cut into stretches that share a group; a row outside any group is a stretch of its own.
    public static func runs<T>(_ rows: [T], groups: [String: Int], key: (T) -> String) -> [Run<T>] {
        var out: [Run<T>] = []
        for r in rows {
            let g = groups[key(r)]
            if let last = out.last, let g, last.group == g {
                out[out.count - 1].rows.append(r)
            } else {
                out.append(Run(group: g, rows: [r]))
            }
        }
        return out
    }
}

extension Groups.Run: Equatable where T: Equatable {}
extension Groups.Run: Hashable where T: Hashable {}
extension Groups.Run: Sendable where T: Sendable {}
