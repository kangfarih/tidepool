import Foundation

public final class Node: Identifiable, @unchecked Sendable {
    public let name: String
    public let path: String
    public var bytes: Int64 = 0
    public let isDirectory: Bool
    public var children: [Node] = []
    public var unreadable = false
    public weak var parent: Node?
    public var isSummary = false
    /// For a folder, the newest change anywhere inside it.
    public var modified: Date?
    /// Which file this was when scanned; 0 when not known.
    var inode: UInt64 = 0
    public var id: String { isSummary ? path + "/:smaller-files" : path }
    public var url: URL { URL(fileURLWithPath: path) }
    init(name: String, path: String, isDirectory: Bool) {
        self.name = name; self.path = path; self.isDirectory = isDirectory
    }
}

private final class Progress: @unchecked Sendable {
    let lock = NSLock()
    var files = 0
    var bytes: Int64 = 0
    let report: @Sendable (Int, Int64) -> Void
    init(_ report: @escaping @Sendable (Int, Int64) -> Void) { self.report = report }
    func add(_ count: Int, _ size: Int64) {
        lock.lock(); files += count; bytes += size; let now = (files, bytes); lock.unlock()
        report(now.0, now.1)
    }
}

private func changed(_ info: stat) -> Date {
    Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec))
}

private func newer(_ a: Date?, _ b: Date?) -> Date? {
    guard let a else { return b }
    guard let b else { return a }
    return max(a, b)
}

public struct DiskTree: Sendable {
    static let smallFile: Int64 = 1_000_000
    public init() {}

    /// Reads the whole tree once. Links are not followed and the walk stays on the starting volume.
    public func scan(_ root: URL, progress: @escaping @Sendable (Int, Int64) -> Void = { _, _ in }) async throws -> Node {
        let rootPath = root.path
        let top = Node(name: root.lastPathComponent, path: rootPath, isDirectory: true)
        let names: [String]
        do { names = try FileManager.default.contentsOfDirectory(atPath: rootPath) }
        catch { top.unreadable = true; return top }
        var rootInfo = stat()
        lstat(rootPath, &rootInfo)
        let device = rootInfo.st_dev
        let links = LinkRegistry()
        let counter = Progress(progress)
        let prefix = rootPath == "/" ? "" : rootPath

        var smallBytes: Int64 = 0
        try await withThrowingTaskGroup(of: (Node?, Int64).self) { group in
            var pending = names.makeIterator()
            func addNext() {
                guard let name = pending.next() else { return }
                group.addTask { try walk(prefix + "/" + name, name: name, device: device, links: links, progress: counter) }
            }
            for _ in 0..<8 { addNext() }
            while let (node, small) = try await group.next() {
                smallBytes += small
                if let node { node.parent = top; top.children.append(node); top.bytes += node.bytes
                    top.modified = newer(top.modified, node.modified) }
                addNext()
            }
        }
        finish(top, smallBytes: smallBytes)
        return top
    }

    /// The biggest files anywhere under `root`, largest first. Files under 1 MB are not listed.
    public static func largestFiles(in root: Node, limit: Int = 100) -> [Node] {
        var files: [Node] = []
        var folders = [root]
        while let folder = folders.popLast() {
            for child in folder.children where !child.isSummary {
                if child.isDirectory { folders.append(child) } else { files.append(child) }
            }
        }
        return Array(files.sorted { $0.bytes > $1.bytes }.prefix(limit))
    }

    /// Adds the combined small-files row and sorts largest first.
    private func finish(_ node: Node, smallBytes: Int64) {
        if smallBytes > 0 {
            let small = Node(name: "smaller files", path: node.path, isDirectory: false)
            small.isSummary = true; small.bytes = smallBytes; small.parent = node
            node.children.append(small)
            node.bytes += smallBytes
        }
        node.children.sort { $0.bytes > $1.bytes }
    }

    /// Returns a node for a folder or large file, otherwise the size of a small file.
    private func walk(_ path: String, name: String, device: dev_t, links: LinkRegistry, progress: Progress) throws -> (Node?, Int64) {
        let cPath = strdup(path)
        defer { free(cPath) }
        var argv: [UnsafeMutablePointer<CChar>?] = [cPath, nil]
        guard let stream = fts_open(&argv, FTS_PHYSICAL | FTS_XDEV | FTS_NOCHDIR, nil) else { return (nil, 0) }
        defer { fts_close(stream) }

        var stack: [(node: Node, small: Int64)] = []
        var result: (Node?, Int64) = (nil, 0)
        var count = 0
        var size: Int64 = 0

        func emit(_ node: Node) {
            if stack.isEmpty { result = (node, 0); return }
            node.parent = stack[stack.count - 1].node
            stack[stack.count - 1].node.children.append(node)
            stack[stack.count - 1].node.bytes += node.bytes
            stack[stack.count - 1].node.modified = newer(stack[stack.count - 1].node.modified, node.modified)
        }

        while let entry = fts_read(stream) {
            let kind = Int32(entry.pointee.fts_info)
            let entryPath = String(cString: entry.pointee.fts_path)
            let entryName = stack.isEmpty ? name : (entryPath as NSString).lastPathComponent
            let info = entry.pointee.fts_statp?.pointee
            let own = info.map { Int64($0.st_blocks) * 512 } ?? 0
            switch kind {
            case FTS_D:
                if Task.isCancelled { throw CancellationError() }
                let node = Node(name: entryName, path: entryPath, isDirectory: true)
                node.bytes = own
                node.modified = info.map(changed)
                node.inode = info.map { UInt64($0.st_ino) } ?? 0
                // A mounted volume's folder stays listed but empty.
                if let info, info.st_dev != device { node.bytes = 0; fts_set(stream, entry, FTS_SKIP) }
                stack.append((node, 0))
            case FTS_DP, FTS_DNR:
                guard let frame = stack.popLast() else { continue }
                if kind == FTS_DNR { frame.node.unreadable = true }
                finish(frame.node, smallBytes: frame.small)
                emit(frame.node)
            default:
                if kind == FTS_ERR || kind == FTS_NS { continue }
                guard let info else { continue }
                if info.st_nlink > 1, !links.first(device: info.st_dev, inode: info.st_ino) { continue }
                count += 1; size += own
                if count == 2000 { progress.add(count, size); count = 0; size = 0 }
                if own >= Self.smallFile {
                    let node = Node(name: entryName, path: entryPath, isDirectory: false)
                    node.bytes = own
                    node.modified = changed(info)
                    node.inode = UInt64(info.st_ino)
                    emit(node)
                } else if stack.isEmpty {
                    result = (nil, own)
                } else {
                    stack[stack.count - 1].small += own
                    stack[stack.count - 1].node.modified = newer(stack[stack.count - 1].node.modified, changed(info))
                }
            }
        }
        progress.add(count, size)
        return result
    }
}
