import Foundation

/// Where something Tidepool moved to the Trash came from, so it can be put back.
struct TrashRecord: Codable {
    let original, trashed: String
    let device: Int32
    let inode: UInt64
}

public struct TrashItem: Sendable, Identifiable, Hashable {
    public let url: URL
    public let bytes: Int64
    /// Where it was, when Tidepool is the one that moved it.
    public let original: URL?
    let identity: FileIdentity
    public var id: String { url.path }
}

private let recordLock = NSLock()

extension Remover {
    var recordFile: URL { home.appendingPathComponent("Library/Application Support/Tidepool/trash.json") }
    var trashFolder: URL { home.appendingPathComponent(".Trash") }

    func records() -> [TrashRecord] {
        (try? Data(contentsOf: recordFile)).flatMap { try? JSONDecoder().decode([TrashRecord].self, from: $0) } ?? []
    }

    private func change(_ edit: (inout [TrashRecord]) -> Void) {
        recordLock.lock(); defer { recordLock.unlock() }
        var all = records()
        if all.isEmpty && FileManager.default.fileExists(atPath: recordFile.path)
            && (try? JSONDecoder().decode([TrashRecord].self, from: Data(contentsOf: recordFile))) == nil {
            try? FileManager.default.moveItem(at: recordFile, to: recordFile.appendingPathExtension("damaged"))
        }
        edit(&all)
        try? FileManager.default.createDirectory(at: recordFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(Array(all.suffix(5000))).write(to: recordFile, options: .atomic)
    }

    /// The only way anything is moved to the Trash: it notes where the item landed.
    func moveToTrash(_ url: URL) throws {
        var landed: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &landed)
        var info = stat()
        guard let path = landed?.path, lstat(path, &info) == 0 else { return }
        change { $0.append(TrashRecord(original: url.path, trashed: path, device: info.st_dev, inode: info.st_ino)) }
    }

    private func record(for url: URL, in all: [TrashRecord]) -> TrashRecord? {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return nil }
        // Same file, not just the same name: the Trash reuses names.
        return all.last { $0.device == info.st_dev && $0.inode == info.st_ino }
    }

    /// What is in the home Trash, largest first. Nil when macOS does not allow reading it.
    public func trashContents() -> [TrashItem]? {
        let urls: [URL]
        do { urls = try FileManager.default.contentsOfDirectory(at: trashFolder, includingPropertiesForKeys: nil) }
        catch { return FileManager.default.fileExists(atPath: trashFolder.path) ? nil : [] }
        let all = records()
        return urls.filter { $0.lastPathComponent != ".DS_Store" }.compactMap { url -> TrashItem? in
            guard let found = identity(of: url.path) else { return nil }
            return TrashItem(url: url, bytes: allocatedSize(url.path).bytes,
                             original: record(for: url, in: all).map { URL(fileURLWithPath: $0.original) },
                             identity: found)
        }.sorted { $0.bytes > $1.bytes }
    }

    /// Moves an item back where it was. Never overwrites. Returns the reason if it did not.
    public func putBack(_ item: TrashItem) -> String? {
        guard let found = record(for: item.url, in: records()) else { return "Tidepool did not move this to the Trash" }
        let target = URL(fileURLWithPath: found.original)
        var info = stat()
        if lstat(target.path, &info) == 0 { return "something is already there" }
        let parent = target.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: parent.path) { return "its old folder no longer exists" }
        if resolved(parent.path) != parent.path { return "its old folder is now reached through a link" }
        do { try FileManager.default.moveItem(at: item.url, to: target) }
        catch { return error.localizedDescription }
        change { $0.removeAll { $0.device == found.device && $0.inode == found.inode } }
        write(.trash, item.bytes, "put back", target)
        return nil
    }

    /// Deletes exactly the listed items for good. Anything added since the list was made stays.
    public func emptyTrash(_ items: [TrashItem]) -> RemovalResult {
        var result = RemovalResult()
        for item in items {
            let url = item.url
            var reason: String?
            if url.deletingLastPathComponent().path != trashFolder.path || isLink(trashFolder.path) { reason = "not in the Trash" }
            else if identity(of: url.path) != item.identity { reason = "changed since the list was made" }
            else if holdsMountPoint(url.path) { reason = "contains a mounted drive" }
            if reason == nil {
                do { try FileManager.default.removeItem(at: url) }
                catch { reason = error.localizedDescription }
            }
            if let reason {
                result.failures.append((url, reason))
                write(.permanent, 0, "failed", url)
            } else {
                change { $0.removeAll { $0.device == item.identity.device && $0.inode == item.identity.inode } }
                result.removed += 1
                result.removedBytes += item.bytes
                write(.permanent, item.bytes, "removed", url)
            }
        }
        return result
    }
}

#if DEBUG
extension Remover {
    /// Round trip through the real Trash, then empties the throwaway home's own `.Trash`.
    public func trashCheck() {
        let file = home.appendingPathComponent("tidepool-check-file")
        try? Data("x".utf8).write(to: file)
        do { try moveToTrash(file) } catch { print("move failed: \(error.localizedDescription)"); return }
        guard let landed = records().last?.trashed else { print("no record"); return }
        let item = TrashItem(url: URL(fileURLWithPath: landed), bytes: 1, original: file, identity: identity(of: landed)!)
        try? Data("y".utf8).write(to: file)
        print("over an existing file: \(putBack(item) ?? "moved")")
        try? FileManager.default.removeItem(at: file)
        print("put back: \(putBack(item) ?? "ok"), restored: \(FileManager.default.fileExists(atPath: file.path))")
        let listed = trashContents() ?? []
        try? Data("z".utf8).write(to: trashFolder.appendingPathComponent("added-later"))
        // A listed name that now belongs to a different file must survive.
        if let reused = listed.first?.url {
            try? FileManager.default.moveItem(at: reused, to: home.appendingPathComponent("moved-away"))
            try? Data("new".utf8).write(to: reused)
        }
        print("emptied \(emptyTrash(listed).removed) of \(listed.count) listed, left: \(trashContents()?.map { $0.url.lastPathComponent } ?? [])")
    }
}
#endif
