import Foundation

public enum RemovalMode: String, Sendable { case trash, permanent }

public struct RemovalResult: Sendable {
    public var removedBytes: Int64 = 0
    public var removed = 0
    /// Items now waiting in the Trash, still using space.
    public var trashed = 0
    public var failures: [(URL, String)] = []
    public var skipped: [(String, String)] = []
    public init() {}
}

/// The only code in the app that deletes anything.
public struct Remover: Sendable {
    let home: URL
    let log: URL

    public init(home: URL, log: URL? = nil) {
        self.home = home.standardizedFileURL
        self.log = log ?? home.appendingPathComponent("Library/Logs/Tidepool/removals.log")
    }

    /// True when any folder between home and the item's parent is a link.
    func parentIsLinked(_ url: URL) -> Bool {
        var current = url.deletingLastPathComponent().path
        while current.count > home.path.count {
            if isLink(current) { return true }
            current = (current as NSString).deletingLastPathComponent
        }
        return false
    }

    /// True when the folder, or any folder between it and home, is another volume.
    func onMountedDrive(_ url: URL) -> Bool {
        var current = url.path
        while current.count > home.path.count {
            if isMountPoint(current) { return true }
            current = (current as NSString).deletingLastPathComponent
        }
        return false
    }

    /// Reason to refuse removing `url` for this catalogue row, or nil if allowed.
    public func check(_ url: URL, for item: CatalogItem) -> String? {
        if item.kind == .report { return "shown for size only" }
        if !url.path.hasPrefix("/") || url.path.split(separator: "/").contains("..") { return "not a clean absolute path" }
        let path = url.standardizedFileURL.path
        let allowed = item.relativePaths.contains { relative in
            let root = home.appendingPathComponent(relative).path
            guard path.hasPrefix(root + "/") else { return false }
            let depth = path.dropFirst(root.count + 1).split(separator: "/").count
            if item.kind == .installers {
                return depth <= 2 && installerExtensions.contains(url.pathExtension.lowercased()) && isRegularFile(path)
            }
            if !item.subfolders.isEmpty { return depth == 2 && item.subfolders.contains(url.lastPathComponent) }
            return depth == 1
        }
        if !allowed { return "outside the cleanable locations" }
        if parentIsLinked(url) { return "reached through a linked folder" }
        if holdsMountPoint(path) { return "contains a mounted drive" }
        if onMountedDrive(url.deletingLastPathComponent()) { return "on a mounted drive" }
        return nil
    }

    public func remove(_ findings: [Finding], mode: RemovalMode) async -> RemovalResult {
        var result = RemovalResult()
        let commands = processCommands()
        let open = openFiles()
        // The Trash is emptied first, so nothing moved there during this run can be deleted by it.
        for finding in findings.sorted(by: { $0.item.kind == .trash && $1.item.kind != .trash }) {
            let item = finding.item
            if let blocker = runningBlocker(item.guardRule, commands: commands) {
                result.skipped.append((item.title, "\(blocker) is running"))
                continue
            }
            guard let open else {
                result.skipped.append((item.title, "could not check for open files"))
                continue
            }
            if let user = userOfFiles(finding.paths, open: open) {
                result.skipped.append((item.title, "\(user) is using these files"))
                continue
            }
            let effective: RemovalMode = item.kind == .trash ? .permanent : item.kind == .installers ? .trash : mode
            for url in finding.paths {
                let unchanged = finding.identities[url] != nil && finding.identities[url] == identity(of: url.path)
                if let reason = check(url, for: item) ?? (unchanged ? nil : "changed since the scan") {
                    result.failures.append((url, reason))
                    write(effective, 0, "refused: \(reason)", url)
                    continue
                }
                let bytes = allocatedSize(url.path).bytes
                do {
                    if effective == .trash { try FileManager.default.trashItem(at: url, resultingItemURL: nil) }
                    else { try FileManager.default.removeItem(at: url) }
                    result.removed += 1
                    result.removedBytes += bytes
                    if effective == .trash { result.trashed += 1 }
                    write(effective, bytes, "removed", url)
                } catch {
                    result.failures.append((url, error.localizedDescription))
                    write(effective, bytes, "failed", url)
                }
            }
        }
        return result
    }

    /// Reason a build folder may not be removed, or nil if allowed. Repeats every rule of the search.
    public func check(_ folder: BuildFolder, roots: [URL]) -> String? {
        let url = folder.url
        let path = url.standardizedFileURL.path
        if url.path.split(separator: "/").contains("..") { return "not a clean absolute path" }
        let finder = ProjectFinder(home: home)
        if !roots.contains(where: { finder.accepts($0) && path.hasPrefix($0.standardizedFileURL.path + "/") }) {
            return "outside your project folders"
        }
        if isLink(path) || parentIsLinked(url) { return "reached through a linked folder" }
        if holdsMountPoint(path) || onMountedDrive(url.deletingLastPathComponent()) { return "on a mounted drive" }
        if identity(of: path) != folder.identity { return "changed since the scan" }
        if marker(for: url) == nil { return "no longer looks like a build folder" }
        if hasTrackedFiles(url) != false { return "holds files tracked by Git" }
        if holdsRepository(url) { return "holds a Git checkout" }
        return nil
    }

    /// Moves build folders to the Trash. Never deletes permanently.
    public func remove(_ folders: [BuildFolder], roots: [URL]) async -> RemovalResult {
        var result = RemovalResult()
        let open = openFiles()
        for folder in folders {
            let name = "\(folder.project.lastPathComponent)/\(folder.url.lastPathComponent)"
            guard let open else { result.skipped.append((name, "could not check for open files")); continue }
            // Anything open in the project or its workspace, a dev server or a terminal, keeps it.
            if let user = userOfFiles([workspace(of: folder.project, home: home)], open: open) {
                result.skipped.append((name, "\(user) is using this project"))
                continue
            }
            if let reason = check(folder, roots: roots) {
                result.failures.append((folder.url, reason))
                write(.trash, 0, "refused: \(reason)", folder.url)
                continue
            }
            let bytes = allocatedSize(folder.url.path).bytes
            do {
                try FileManager.default.trashItem(at: folder.url, resultingItemURL: nil)
                result.removed += 1; result.trashed += 1; result.removedBytes += bytes
                write(.trash, bytes, "removed", folder.url)
            } catch {
                result.failures.append((folder.url, error.localizedDescription))
                write(.trash, bytes, "failed", folder.url)
            }
        }
        return result
    }

    /// Reason an item picked in Explore may not be trashed, or nil if allowed.
    public func checkUserChoice(_ url: URL) -> String? {
        if url.path.split(separator: "/").contains("..") { return "not a clean absolute path" }
        var path = url.standardizedFileURL.path
        if path.hasPrefix("/System/Volumes/Data/") { path.removeFirst("/System/Volumes/Data".count) }
        let homePath = home.path
        guard path.lowercased().hasPrefix(homePath.lowercased() + "/") else { return "only items inside your home folder can be moved" }
        let parts = path.dropFirst(homePath.count + 1).split(separator: "/").map { $0.lowercased() }
        if parts.first == "library" {
            if parts.count <= 2 { return "this Library folder is protected" }
            let sensitive = ["keychains", "mobile documents", "cloudstorage", "mail", "messages", "photos",
                             "preferences", "accounts", "containers", "group containers"]
            if sensitive.contains(parts[1]) { return "\(parts[1]) is protected" }
        }
        if let first = parts.first, [".ssh", ".gnupg", ".aws", ".trash"].contains(first) { return "\(first) is protected" }
        if isLink(path) { return "links are not moved" }
        if parentIsLinked(URL(fileURLWithPath: path)) { return "reached through a linked folder" }
        if holdsMountPoint(path) { return "contains a mounted drive" }
        return nil
    }

    /// Moves a user-picked item to the Trash. Returns the reason if it was not moved.
    public func trashUserChoice(_ url: URL, bytes: Int64) -> String? {
        if let reason = checkUserChoice(url) { write(.trash, 0, "refused: \(reason)", url); return reason }
        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            write(.trash, bytes, "removed", url)
            return nil
        } catch {
            write(.trash, bytes, "failed", url)
            return error.localizedDescription
        }
    }

    /// Moves an app and the picked leftovers to the Trash. Never deletes permanently.
    public func uninstall(_ app: InstalledApp, items: [URL]) async -> RemovalResult {
        var result = RemovalResult()
        if AppInventory.isRunning(app, commands: processCommands()) {
            result.skipped.append((app.name, "it is running"))
            return result
        }
        let inventory = AppInventory(home: home)
        let known = Set(inventory.leftovers(for: app).map(\.path))
        let inApplications = inventory.bundles().contains { $0.path == app.url.path } && AppInventory.removable(app.bundleID)
        // The app goes first: if it cannot be moved, its data stays.
        for url in [app.url] + items {
            let isApp = url.path == app.url.path
            if isApp ? !inApplications : (!known.contains(url.path) || parentIsLinked(url)) {
                result.failures.append((url, "not part of this app"))
                write(.trash, 0, "refused", url)
                if isApp { return result }
                continue
            }
            if !isApp && url.deletingLastPathComponent().lastPathComponent == "LaunchAgents" && !unloadAgent(url) {
                result.failures.append((url, "its background helper is still loaded"))
                write(.trash, 0, "refused: loaded", url)
                continue
            }
            let bytes = allocatedSize(url.path).bytes
            do {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                result.removed += 1; result.removedBytes += bytes
                write(.trash, bytes, "removed", url)
            } catch {
                result.failures.append((url, error.localizedDescription + " You may need to remove it in Finder."))
                write(.trash, bytes, "failed", url)
                if isApp { return result }
            }
        }
        return result
    }

    func write(_ mode: RemovalMode, _ bytes: Int64, _ outcome: String, _ url: URL) {
        let line = "\(Date().ISO8601Format())\t\(mode.rawValue)\t\(bytes)\t\(outcome)\t\(url.path)\n"
        try? FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: log.path) { FileManager.default.createFile(atPath: log.path, contents: nil) }
        guard let handle = try? FileHandle(forWritingTo: log) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data(line.utf8))
    }
}

extension RemovalResult {
    public mutating func add(_ other: RemovalResult) {
        removedBytes += other.removedBytes
        removed += other.removed
        trashed += other.trashed
        failures += other.failures
        skipped += other.skipped
    }
}
