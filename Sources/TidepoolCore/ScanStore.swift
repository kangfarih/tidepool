import Foundation

private struct SavedNode: Codable {
    let n: String
    let b: Int64
    var d, u, s: Bool?
    var m: Date?
    var c: [SavedNode]?

    init(_ node: Node) {
        n = node.name; b = node.bytes; m = node.modified
        d = node.isDirectory ? true : nil
        u = node.unreadable ? true : nil
        s = node.isSummary ? true : nil
        c = node.children.isEmpty ? nil : node.children.map(SavedNode.init)
    }

    func node(path: String) -> Node {
        let node = Node(name: n, path: path, isDirectory: d == true)
        node.bytes = b; node.modified = m; node.unreadable = u == true; node.isSummary = s == true
        let prefix = path == "/" ? "" : path
        node.children = (c ?? []).map { child in
            // The combined small-files row shares its folder's path.
            let built = child.node(path: child.s == true ? path : prefix + "/" + child.n)
            built.parent = node
            return built
        }
        return node
    }
}

private struct Saved: Codable {
    let date: Date
    let root: String
    let tree: SavedNode
}

/// The last Explore scan, kept on this Mac only. It lists file names.
public struct ScanStore: Sendable {
    public let file: URL
    public init(home: URL) {
        file = home.appendingPathComponent("Library/Application Support/Tidepool/explore.json")
    }

    public func save(_ tree: Node, root: URL, date: Date = Date()) {
        guard let data = try? JSONEncoder().encode(Saved(date: date, root: root.path, tree: SavedNode(tree))) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard (try? data.write(to: file, options: .atomic)) != nil else { return }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    /// Nil when there is none or it cannot be read.
    public func load() -> (tree: Node, root: URL, date: Date)? {
        guard let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return nil }
        return (saved.tree.node(path: saved.root), URL(fileURLWithPath: saved.root), saved.date)
    }

    public func forget() { try? FileManager.default.removeItem(at: file) }
}
