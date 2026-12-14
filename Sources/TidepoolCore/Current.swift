import Foundation

/// What is at a scanned item's path now. A scan, above all a saved one, can be out of date.
public struct CurrentState: Sendable {
    public let bytes: Int64
    /// Why it must not be moved.
    public let refusal: String?
    /// A difference worth telling before moving it.
    public let change: String?
}

/// False when something else is at the path now, or nothing is.
public func isSameItem(_ node: Node) -> Bool {
    var info = stat()
    guard lstat(node.path, &info) == 0 else { return false }
    let kind = info.st_mode & S_IFMT
    return (kind == S_IFDIR) == node.isDirectory && kind != S_IFLNK && (node.inode == 0 || node.inode == UInt64(info.st_ino))
}

public func currentState(_ node: Node) -> CurrentState {
    guard isSameItem(node) else { return CurrentState(bytes: 0, refusal: "replaced or removed since the scan", change: nil) }
    let bytes = allocatedSize(node.path).bytes
    // Scans and measuring round a little differently.
    let differs = abs(bytes - node.bytes) > max(1_000_000, node.bytes / 100)
    let change = differs ? "Its size changed since the scan: it was \(ByteCountFormatter.string(fromByteCount: node.bytes, countStyle: .file)). Look inside before moving it." : nil
    return CurrentState(bytes: bytes, refusal: nil, change: change)
}
