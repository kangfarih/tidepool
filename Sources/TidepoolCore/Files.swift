import Foundation

public var userHome: URL {
    URL(fileURLWithPath: ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()).standardizedFileURL
}

public func formatBytes(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

public func isLink(_ path: String) -> Bool {
    var info = stat()
    return lstat(path, &info) == 0 && (info.st_mode & S_IFMT) == S_IFLNK
}

public func isRegularFile(_ path: String) -> Bool {
    var info = stat()
    return lstat(path, &info) == 0 && (info.st_mode & S_IFMT) == S_IFREG
}

/// Which file a path pointed at, to notice it being swapped for another of the same name.
public struct FileIdentity: Hashable, Sendable {
    let device: Int32
    let inode: UInt64
}

public func identity(of path: String) -> FileIdentity? {
    var info = stat()
    return lstat(path, &info) == 0 ? FileIdentity(device: info.st_dev, inode: info.st_ino) : nil
}

/// True when a different volume is mounted on this folder.
public func isMountPoint(_ path: String) -> Bool {
    var here = stat(), above = stat()
    guard lstat(path, &here) == 0, (here.st_mode & S_IFMT) == S_IFDIR,
          lstat((path as NSString).deletingLastPathComponent, &above) == 0 else { return false }
    return here.st_dev != above.st_dev
}

/// True when `path` or any folder inside it is a mounted volume.
public func holdsMountPoint(_ path: String) -> Bool {
    let root = resolved(path)
    guard let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: []) else { return true }
    return volumes.contains { $0.path == root || $0.path.hasPrefix(root + "/") }
}

/// Counts each hard-linked file once across parallel walks.
public final class LinkRegistry: @unchecked Sendable {
    private var seen = Set<String>()
    private let lock = NSLock()
    public init() {}
    func first(device: Int32, inode: UInt64) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return seen.insert("\(device):\(inode)").inserted
    }
}

/// Allocated size of a tree. Never follows links or leaves the volume.
public func allocatedSize(_ path: String, links: LinkRegistry = LinkRegistry()) -> (bytes: Int64, unreadable: Bool) {
    var total: Int64 = 0
    var unreadable = false
    let cPath = strdup(path)
    defer { free(cPath) }
    var argv: [UnsafeMutablePointer<CChar>?] = [cPath, nil]
    guard let stream = fts_open(&argv, FTS_PHYSICAL | FTS_XDEV | FTS_NOCHDIR, nil) else { return (0, true) }
    defer { fts_close(stream) }
    var seen = 0
    while let entry = fts_read(stream) {
        // Nobody waits for a cancelled measurement, and a big tree takes long.
        seen += 1
        if seen % 512 == 0 && Task.isCancelled { break }
        switch Int32(entry.pointee.fts_info) {
        case FTS_DP: continue
        case FTS_D where entry.pointee.fts_level > 0 && entry.pointee.fts_statp?.pointee.st_dev != entry.pointee.fts_parent?.pointee.fts_statp?.pointee.st_dev:
            // Another volume mounted here: not part of this folder's space.
            fts_set(stream, entry, FTS_SKIP)
        case FTS_DNR, FTS_ERR, FTS_NS:
            if entry.pointee.fts_errno == EPERM || entry.pointee.fts_errno == EACCES { unreadable = true }
        default:
            guard let info = entry.pointee.fts_statp?.pointee else { continue }
            if (info.st_mode & S_IFMT) != S_IFDIR, info.st_nlink > 1,
               !links.first(device: info.st_dev, inode: info.st_ino) { continue }
            total += Int64(info.st_blocks) * 512
        }
    }
    return (total, unreadable)
}
