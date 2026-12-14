import Foundation

private struct SavedNode: Codable {
    let n: String
    let b: Int64
    var d, u, s: Bool?
    var m: Date?
    var i: UInt64?
    var c: [SavedNode]?

    init(_ node: Node, depth: Int = 0) {
        n = node.name; b = node.bytes; m = node.modified; i = node.inode == 0 ? nil : node.inode
        d = node.isDirectory ? true : nil
        u = node.unreadable ? true : nil
        s = node.isSummary ? true : nil
        // The encoder recurses and runs out of stack near 200 levels.
        c = node.children.isEmpty || depth >= ScanStore.maxDepth ? nil : node.children.map { SavedNode($0, depth: depth + 1) }
    }

    func node(path: String) -> Node {
        let node = Node(name: n, path: path, isDirectory: d == true)
        node.bytes = b; node.modified = m; node.inode = i ?? 0; node.unreadable = u == true; node.isSummary = s == true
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
    static let maxDepth = 120
    /// So that forgetting cannot slip in while a scan is being written.
    private static let writing = NSLock()
    public let file: URL
    private var removedFile: URL { file.deletingPathExtension().appendingPathExtension("removed") }
    public init(home: URL) {
        file = home.appendingPathComponent("Library/Application Support/Tidepool/explore.json")
    }

    public func save(_ tree: Node, root: URL, date: Date = Date()) {
        guard let data = try? JSONEncoder().encode(Saved(date: date, root: root.path, tree: SavedNode(tree))) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        Self.writing.lock()
        defer { Self.writing.unlock() }
        // A scan that was cancelled or forgotten meanwhile must not leave a file.
        guard !Task.isCancelled, (try? data.write(to: file, options: .atomic)) != nil else { return }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        try? FileManager.default.removeItem(at: removedFile)
    }

    /// Nil when there is none or it cannot be read.
    public func load() -> (tree: Node, root: URL, date: Date)? {
        guard let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return nil }
        let tree = saved.tree.node(path: saved.root)
        let gone = removed()
        if !gone.isEmpty { prune(tree, gone) }
        return (tree, URL(fileURLWithPath: saved.root), saved.date)
    }

    private func removed() -> Set<String> {
        Set((try? Data(contentsOf: removedFile)).flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? [])
    }

    /// Notes what was moved away, without writing the whole scan again.
    public func markRemoved(_ paths: [String]) {
        guard !paths.isEmpty, FileManager.default.fileExists(atPath: file.path),
              let data = try? JSONEncoder().encode(Array(removed().union(paths))) else { return }
        try? data.write(to: removedFile, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: removedFile.path)
    }

    private func prune(_ node: Node, _ gone: Set<String>) {
        for child in node.children where !child.isSummary {
            if gone.contains(child.path) { node.bytes -= child.bytes } else {
                let before = child.bytes
                prune(child, gone)
                node.bytes -= before - child.bytes
            }
        }
        node.children.removeAll { !$0.isSummary && gone.contains($0.path) }
    }

    public func forget() {
        Self.writing.lock()
        defer { Self.writing.unlock() }
        try? FileManager.default.removeItem(at: file)
        try? FileManager.default.removeItem(at: removedFile)
    }
}
